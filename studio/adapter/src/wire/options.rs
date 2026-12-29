use super::{Deserialize, INVALID, Serialize, State};
use guild_systems::{
    ids::HeroId,
    skills::{Branch, Secondary},
};
use std::collections::BTreeMap;

pub(super) fn restore_sets(
    state: &mut State,
    rows: Vec<(u64, u64, [u8; 5])>,
) -> Result<(), &'static str> {
    // Как и у резервов, до трёх занятых героев и трёх итогов по три участника.
    if rows.len() > 12 {
        return Err(INVALID);
    }
    let c = &mut state.trails.company;
    for (attempt, owner, slots) in rows {
        let hero = HeroId::new(owner).ok_or(INVALID)?;
        let selection = guild_systems::skills::Selection::default().with_slots(slots)?;
        if attempt == 0
            || selection.belt.is_none()
            || c.belts.insert((attempt, hero), slots).is_some()
        {
            return Err(INVALID);
        }
    }
    Ok(())
}

#[derive(Serialize, Deserialize)]
pub(super) struct Saved(u8, Vec<(u64, [u8; 3])>, Vec<(u64, u64, u8)>);

#[derive(Clone, Copy)]
pub(super) enum Kind {
    Reserve,
    Reaction,
}
impl Kind {
    pub(super) fn capture(self, s: &State) -> Option<Saved> {
        let sets: Vec<_> = s
            .loadouts
            .iter()
            .map(|l| {
                (
                    l.owner().get(),
                    match self {
                        Self::Reserve => l.reserve_ids(),
                        Self::Reaction => l.reaction_ids(),
                    },
                )
            })
            .filter(|(_, ids)| *ids != [0; 3])
            .collect();
        let c = &s.trails.company;
        let choices = match self {
            Self::Reserve => rows(&c.reserves, |r| r as u8 + 1),
            Self::Reaction => rows(&c.reactions, |r| r as u8 + 1),
        };
        (!sets.is_empty() || !choices.is_empty()).then_some(Saved(1, sets, choices))
    }
    pub(super) fn restore(self, s: &mut State, saved: Option<Saved>) -> Result<(), &'static str> {
        let Some(Saved(version, sets, choices)) = saved else {
            return Ok(());
        };
        // До трёх занятых героев и трёх квитанций по три участника.
        if version != 1
            || sets.len() > s.loadouts.len()
            || choices.len() > 12
            || sets.is_empty() && choices.is_empty()
        {
            return Err(INVALID);
        }
        for (hero, ids) in sets {
            let l = s
                .loadouts
                .iter_mut()
                .find(|p| p.owner().get() == hero)
                .ok_or(INVALID)?;
            if ids == [0; 3] {
                return Err(INVALID);
            }
            match self {
                Self::Reserve if l.reserve_ids() == [0; 3] => l.restore_reserves(ids)?,
                Self::Reaction if l.reaction_ids() == [0; 3] => l.restore_reactions(ids)?,
                _ => return Err(INVALID),
            }
        }
        let c = &mut s.trails.company;
        for (n, id, code) in choices {
            let key = (n, HeroId::new(id).ok_or(INVALID)?);
            let duplicate = match (self, code) {
                (Self::Reserve, 1) => c.reserves.insert(key, Secondary::Sweep).is_some(),
                (Self::Reserve, 2) => c.reserves.insert(key, Secondary::BraceHit).is_some(),
                (Self::Reaction, 1) => c.reactions.insert(key, Branch::Assault).is_some(),
                (Self::Reaction, 2) => c.reactions.insert(key, Branch::Defense).is_some(),
                _ => return Err(INVALID),
            };
            if duplicate {
                return Err(INVALID);
            }
        }
        s.skills.validate_roster(&s.loadouts, &s.roster()?)
    }
}
fn rows<T: Copy>(
    choices: &BTreeMap<(u64, HeroId), T>,
    code: impl Fn(T) -> u8,
) -> Vec<(u64, u64, u8)> {
    choices
        .iter()
        .map(|(&(n, id), &r)| (n, id.get(), code(r)))
        .collect()
}
