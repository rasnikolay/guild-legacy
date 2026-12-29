//! Дополнительная встреча опирается на уже оплаченную квитанцию.
//! Не участвует в нумерации отправок, зачёте залов и выдаче добычи.
use crate::arena::Arena;
use crate::arena::{BattleCheckpoint, Order, Plan, Scenario};
use guild_systems::{campaign::State, ids::ItemId, tempo::Playback};
use guild_systems::{
    campaign::company::Bonus, formation::Formation, growth::PersonalProgress, stats::stats,
};
use serde::Deserialize;
use serde::Serialize;

const BAD: &str = "Не удалось сверить дополнительную встречу.";
#[derive(Serialize, Deserialize)]
pub(crate) struct Saved(u64, u8, bool, u64, Vec<String>, BattleCheckpoint);

fn evidence(s: &State, n: u64) -> Result<(&Formation, u64), &'static str> {
    let c = &s.trails.company;
    if s.last.is_some_and(|e| e.attempt == n) {
        return Ok((
            &c.last_team.as_ref().ok_or(BAD)?.0,
            s.trails.history.last_grant.ok_or(BAD)?.xp,
        ));
    }
    let a = c.previous.iter().find(|r| r.end.attempt == n).ok_or(BAD)?;
    Ok((&a.team.0, a.grant.ok_or(BAD)?.xp))
}

// После выплаты уровень мог вырасти. Сверяем исходный план с экипировкой,
// а для расчёта входных характеристик вычитаем только уже выданный опыт.
fn plan(s: &State, n: u64, stamp: Option<&BattleCheckpoint>) -> Result<Plan, String> {
    let (formation, xp) = evidence(s, n)?;
    let roster = s.roster()?;
    let mut members = crate::company::members(&roster, &s.inventory, &s.loadouts, formation)?;
    for (id, (st, _)) in formation.participants().zip(&mut members) {
        let now = roster.hero(id).map_err(|_| BAD)?.progress;
        let old = PersonalProgress::restore(
            now.total_experience().checked_sub(xp).ok_or(BAD)?,
            now.choice(),
        )
        .map_err(|_| BAD)?;
        *st = stats(s.inventory.equipped(id).ok_or(BAD)?, &old).with_guild(s.circle.bonuses(id));
    }
    let departure = s.target_departure(n).ok_or(BAD)?;
    let scenario = match stamp {
        Some(saved) => Scenario::for_bonus(saved, departure.key)?,
        None => Scenario::for_departure(departure)?.with_tactics(),
    };
    Plan::with_scenario(scenario, 3, 17, formation, members)?
        .with_specializations(crate::company::specialties::choices(s, formation)?)?
        .with_pairs(crate::company::pairs::choices(s, formation)?)?
        .with_reserves(crate::company::saved::saved_reserves(s, n)?)?
        .with_reactions(crate::company::saved::saved_reactions(s, n)?)?
        .with_order(Order::Blueprint)?
        .bonus()
}
pub(super) fn begin(
    s: &mut State,
    n: u64,
    playback: Playback,
    item_ids: Vec<ItemId>,
    live: Option<Plan>,
) -> Result<(), String> {
    let point = live.as_ref().map(|p| p.checkpoint(0));
    let frozen = plan(s, n, point.as_ref())?;
    if live.is_some_and(|p| p != frozen) {
        return Err(BAD.into());
    }
    let stamp = serde_json::to_vec(&frozen.checkpoint(0)).map_err(|_| BAD)?;
    let formation = evidence(s, n)?.0.clone();
    if s.trails
        .company
        .bonuses
        .insert(
            n,
            Bonus {
                formation,
                playback,
                item_ids,
                tick: 0,
                stamp,
            },
        )
        .is_some()
    {
        return Err(BAD.into());
    }
    s.locks()?;
    Ok(())
}
pub(super) fn open(s: &State, n: u64) -> Result<Arena, String> {
    let b = s.trails.company.bonuses.get(&n).ok_or(BAD)?;
    let point = serde_json::from_slice(&b.stamp).map_err(|_| BAD)?;
    let p = plan(s, n, Some(&point))?;
    if serde_json::to_vec(&p.checkpoint(0)).map_err(|_| BAD)? != b.stamp {
        return Err(BAD.into());
    }
    p.restore(&p.checkpoint(b.tick))
}
pub(crate) fn capture(s: &State) -> Result<Vec<Saved>, &'static str> {
    s.trails
        .company
        .bonuses
        .iter()
        .map(|(&n, b)| {
            if &b.formation != evidence(s, n)?.0 {
                return Err(BAD);
            }
            let stamp = serde_json::from_slice(&b.stamp).map_err(|_| BAD)?;
            if plan(s, n, Some(&stamp)).map_err(|_| BAD)?.checkpoint(0) != stamp {
                return Err(BAD);
            }
            Ok(Saved(
                n,
                b.playback.speed as u8,
                b.playback.paused,
                b.tick,
                b.item_ids.iter().map(|id| id.get().to_string()).collect(),
                stamp,
            ))
        })
        .collect()
}
pub(crate) fn restore(s: &mut State, rows: Vec<Saved>) -> Result<(), &'static str> {
    if rows.len() > crate::wire::limits::RUNS {
        return Err(BAD);
    }
    for Saved(n, speed, paused, tick, ids, stamp) in rows {
        if ids.len() > crate::wire::limits::TEAM_ITEMS || !stamp.is_bonus() {
            return Err(BAD);
        }
        let item_ids = ids
            .into_iter()
            .map(|v| v.parse().ok().and_then(ItemId::new).ok_or(BAD))
            .collect::<Result<_, _>>()?;
        let formation = evidence(s, n)?.0.clone();
        let b = Bonus {
            formation,
            item_ids,
            playback: Playback {
                speed: speed.try_into()?,
                paused,
            },
            tick,
            stamp: serde_json::to_vec(&stamp).map_err(|_| BAD)?,
        };
        if s.trails.company.bonuses.insert(n, b).is_some() {
            return Err(BAD);
        }
    }
    Ok(())
}
