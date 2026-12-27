use super::{Deserialize, INVALID, Serialize, State, item_id};
use guild_systems::{
    campaign::pairs::{Choice, Effect},
    ids::HeroId,
    skills::Pair,
};

#[derive(Serialize, Deserialize)]
struct Entry(u64, u64, u8, [String; 2]);
#[derive(Serialize, Deserialize)]
struct ResultRow(u64, u64, u8, bool, u32, u64);
#[derive(Serialize, Deserialize)]
pub(super) struct Saved(u8, Vec<(u64, [u8; 3])>, Vec<Entry>, Vec<ResultRow>);

pub(super) fn capture(s: &State) -> Option<Saved> {
    if !s.skills.pair_study {
        return None;
    }
    let sets = s
        .loadouts
        .iter()
        .map(|l| (l.owner().get(), l.pair_ids()))
        .filter(|(_, ids)| *ids != [0; 3])
        .collect();
    let c = &s.trails.company;
    let runs = c
        .pairs
        .iter()
        .flat_map(|(&n, rows)| {
            rows.iter().map(move |r| {
                Entry(
                    n,
                    r.hero.get(),
                    r.pair as u8,
                    r.items.map(|i| i.get().to_string()),
                )
            })
        })
        .collect();
    let results = c
        .pair_results
        .iter()
        .map(|(&(n, id), e)| ResultRow(n, id.get(), e.pair as u8, e.spent, e.blocked, e.ticks))
        .collect();
    Some(Saved(1, sets, runs, results))
}
fn mode(v: u8) -> Result<Pair, &'static str> {
    match v {
        1 => Ok(Pair::Guard),
        2 => Ok(Pair::Tempo),
        _ => Err(INVALID),
    }
}
pub(super) fn restore(s: &mut State, saved: Option<Saved>) -> Result<(), &'static str> {
    let Some(Saved(version, sets, runs, results)) = saved else {
        return Ok(());
    };
    if version != 1
        || !guild_systems::skills::study_open(s)
        || sets.len() > s.loadouts.len()
        || runs.len() > 3
        || results.len() > 9
    {
        return Err(INVALID);
    }
    s.skills.pair_study = true;
    for (hero, ids) in sets {
        let l = s
            .loadouts
            .iter_mut()
            .find(|l| l.owner().get() == hero)
            .ok_or(INVALID)?;
        if ids == [0; 3] || l.pair_ids() != [0; 3] {
            return Err(INVALID);
        }
        l.restore_pairs(ids)?;
    }
    for Entry(n, hero, code, [a, b]) in runs {
        let row = Choice {
            hero: HeroId::new(hero).ok_or(INVALID)?,
            pair: mode(code)?,
            items: [item_id(&a)?, item_id(&b)?],
        };
        s.trails.company.pairs.entry(n).or_default().push(row);
    }
    for ResultRow(n, id, code, spent, blocked, ticks) in results {
        let e = Effect {
            pair: mode(code)?,
            spent,
            blocked,
            ticks,
        };
        if s.trails
            .company
            .pair_results
            .insert((n, HeroId::new(id).ok_or(INVALID)?), e)
            .is_some()
        {
            return Err(INVALID);
        }
    }
    s.skills.validate_roster(&s.loadouts, &s.roster()?)
}
