use super::{Deserialize, INVALID, Serialize, State};
use guild_systems::{ids::HeroId, skills::Secondary};

#[derive(Serialize, Deserialize)]
pub(super) struct Saved(u8, Vec<(u64, [u8; 3])>, Vec<(u64, u64, u8)>);

pub(super) fn capture(s: &State) -> Option<Saved> {
    let sets: Vec<_> = s
        .loadouts
        .iter()
        .map(|l| (l.owner().get(), l.reserve_ids()))
        .filter(|(_, ids)| *ids != [0; 3])
        .collect();
    let choices: Vec<_> = s
        .trails
        .company
        .reserves
        .iter()
        .map(|(&(n, id), r)| (n, id.get(), *r as u8 + 1))
        .collect();
    (!sets.is_empty() || !choices.is_empty()).then_some(Saved(1, sets, choices))
}

pub(super) fn restore(s: &mut State, saved: Option<Saved>) -> Result<(), &'static str> {
    let Some(Saved(version, sets, choices)) = saved else {
        return Ok(());
    };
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
        if ids == [0; 3] || l.reserve_ids() != [0; 3] {
            return Err(INVALID);
        }
        l.restore_reserves(ids)?;
    }
    for (n, id, code) in choices {
        let choice = match code {
            1 => Secondary::Sweep,
            2 => Secondary::BraceHit,
            _ => return Err(INVALID),
        };
        if s.trails
            .company
            .reserves
            .insert((n, HeroId::new(id).ok_or(INVALID)?), choice)
            .is_some()
        {
            return Err(INVALID);
        }
    }
    s.skills.validate_roster(&s.loadouts, &s.roster()?)
}
