//! Ключ действует только для показанного состава. У повторной попытки
//! новый этап, даже когда номер наблюдаемого назначения не изменился.
use super::*;
use crate::{
    arena::Order,
    smith::workshop::{self, Stage},
};
use guild_systems::{
    campaign::series::Halt,
    drops::atlas_data::{self, Offer},
    formation::Formation,
    roster::company::payout::Cycle,
};
use serde::Serialize;

pub(super) const ENABLED: bool = true;
const BONUS_ENABLED: bool = true;
const BAD: &str = "Не удалось сверить этап заказа.";

#[derive(Clone, Copy, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct Contract {
    original: Order,
    failed: bool,
    stage: Stage,
}

pub(super) fn options(
    s: &State,
    prefix: &str,
    cmd: &Command,
) -> Result<(Offer, Formation), String> {
    let Command::Dispatch(mission, slots) = cmd else {
        return Err(STALE.into());
    };
    let k = mission.departure.key;
    let mut offer = atlas::offer(
        s,
        prefix,
        atlas_data::get(k.route, k.difficulty).ok_or(STALE)?,
    )?;
    if let Some(spec) = mission.departure.goal {
        offer.key = offer
            .loot
            .iter()
            .find(|row| row.spec == spec)
            .ok_or(STALE)?
            .goal_key
            .clone();
    }
    let (formation, _) = s.locks()?.prepare(&s.roster()?, &s.inventory, *slots)?;
    Ok((offer, formation))
}
pub(super) fn rows(o: &Offer, f: &Formation, repeat: bool, away: bool) -> Value {
    let mut list = workshop::orders(o, f, repeat, away);
    if !BONUS_ENABLED && let Some(rows) = list.as_array_mut() {
        rows.retain(|v| v["id"] != "blueprint");
    }
    list
}
pub(super) fn select(
    s: &State,
    prefix: &str,
    cmd: &Command,
    repeat: bool,
    away: bool,
    key: &str,
) -> Result<Order, String> {
    let (o, f) = options(s, prefix, cmd)?;
    let choice = workshop::order(&o, &f, repeat, away, key)?;
    if !ENABLED || choice == Order::Blueprint && (!BONUS_ENABLED || repeat || away) {
        return Err(STALE.into());
    }
    Ok(choice)
}
fn get(s: &State, n: u64) -> Result<Option<Contract>, &'static str> {
    s.trails
        .company
        .contracts
        .get(&n)
        .map(|b| serde_json::from_slice(b).map_err(|_| BAD))
        .transpose()
}
fn put(s: &mut State, n: u64, c: Contract) -> Result<(), &'static str> {
    s.trails
        .company
        .contracts
        .insert(n, serde_json::to_vec(&c).map_err(|_| BAD)?);
    Ok(())
}
fn capacity(s: &State) -> Result<(), &'static str> {
    let c = &s.trails.company;
    c.workshop.check_capacity(
        c.runs
            .keys()
            .filter(|n| c.contracts.contains_key(n))
            .count() as u64,
    )
}
pub(super) fn begin(s: &mut State, original: Order) -> Result<(), &'static str> {
    let n = s.active.ok_or(BAD)?.attempt;
    if s.trails.company.contracts.contains_key(&n) {
        return Err(BAD);
    }
    let stage = Stage::start(n, s.cycle(n), original)?;
    s.trails.company.serial = n;
    put(
        s,
        n,
        Contract {
            original,
            stage,
            failed: false,
        },
    )?;
    capacity(s)
}
pub(in crate::session) fn choice(s: &State, n: u64) -> Result<Option<Order>, &'static str> {
    Ok(get(s, n)?.map(|c| match c.original {
        Order::Escort { hero, .. } => Order::Escort {
            hero,
            failed: c.failed,
        },
        other => other,
    }))
}
pub(in crate::session) fn secure(
    s: &mut State,
    n: u64,
    cycle: &Cycle,
    failed: Option<bool>,
) -> Result<(), &'static str> {
    let Some(mut c) = get(s, n)? else {
        return Ok(());
    };
    let mut wallet = s.trails.company.workshop;
    let result = c.stage.secure(&mut wallet, s, cycle, failed)?.ok_or(BAD)?;
    if let Some(o) = s.trails.company.series.orders.get_mut(&n) {
        o.alloy = o.alloy.checked_add(result.alloy).ok_or(BAD)?;
    }
    s.trails.company.workshop = wallet;
    c.failed = result.escort_failed;
    put(s, n, c)
}
pub(in crate::session) fn update(
    s: &mut State,
    n: u64,
    failed: Option<bool>,
) -> Result<(), &'static str> {
    if failed == Some(true) {
        let mut c = get(s, n)?.ok_or(BAD)?;
        c.failed = true;
        put(s, n, c)?;
        if let Some(series) = s.trails.company.series.orders.get_mut(&n)
            && !s.trails.company.runs.contains_key(&n)
        {
            series.stop(Halt::Escort);
        }
    }
    Ok(())
}
pub(in crate::session) fn describe(v: &mut Value, s: &State, n: u64) {
    let Ok(Some(c)) = get(s, n) else { return };
    v["order"] = match c.original {
        Order::Mining => "mining",
        Order::Blueprint => "blueprint",
        Order::Escort { hero, .. } => {
            v["protected_hero_id"] = hero.get().to_string().into();
            "escort"
        }
    }
    .into();
    v["escort_failed"] = c.failed.into();
    let pending = s.trails.company.bonuses.contains_key(&n);
    v["bonus"] = pending.into();
    v["can_decline"] = pending.into();
    if let Some(r) = c.stage.result() {
        v["alloy"] = r.alloy.to_string().into();
        v["plan_escort"] = r.plan_escort.into();
        v["plan_mining"] = r.plan_mining.into();
        v["secured"] = r.secured.into();
        v["bonus_won"] = r.bonus_won.into();
        v["bonus_pending"] = r.bonus_pending.into();
    }
}

fn check(s: &State, n: u64, c: Contract) -> Result<(), &'static str> {
    let company = &s.trails.company;
    let k = s.target_departure(n).ok_or(BAD)?.key;
    let series = company.series.orders.get(&n);
    if c.stage.result().is_some_and(|r| r.bonus_pending) != company.bonuses.contains_key(&n) {
        return Err(BAD);
    }
    let (f, cycle) = if let Some(run) = company.runs.get(&n) {
        if c.stage.result().is_some()
            || s.context(n).ok_or(BAD)?.rules != guild_systems::room::Rules::Tactics
            || c.failed && run.room == 1
        {
            return Err(BAD);
        }
        (&run.formation, s.cycle(n))
    } else {
        let (end, team) = if let Some(end) = s.last.filter(|e| e.attempt == n) {
            (end, &company.last_team.as_ref().ok_or(BAD)?.0)
        } else {
            let a = company
                .previous
                .iter()
                .find(|a| a.end.attempt == n)
                .ok_or(BAD)?;
            (a.end, &a.team.0)
        };
        let r = c.stage.result().ok_or(BAD)?;
        if r.secured != end.reward.is_some()
            || c.failed != r.escort_failed
            || r.plan_escort && !company.workshop.plan_escort
            || r.bonus_won == Some(true) && !company.workshop.plan_mining
            || matches!(c.original, Order::Escort { .. })
                && r.alloy > 0
                && !company.workshop.plan_escort
        {
            return Err(BAD);
        }
        (team, series.map_or(1, |o| o.income.cycles()))
    };
    c.stage.validate(n, cycle, c.original)?;
    match (c.original, k.route, k.difficulty, k.version) {
        (Order::Escort { hero, .. }, 7, 0, 4) if f.participants().any(|id| id == hero) => Ok(()),
        (Order::Mining, 4, 0, 2) if !c.failed => Ok(()),
        (Order::Blueprint, 4, 0, 2) if !c.failed && series.is_none() => Ok(()),
        _ => Err(BAD),
    }
}
pub(crate) fn capture(s: &State) -> Result<Vec<(u64, Contract)>, &'static str> {
    capacity(s)?;
    s.trails
        .company
        .contracts
        .keys()
        .map(|&n| {
            let c = get(s, n)?.ok_or(BAD)?;
            check(s, n, c)?;
            Ok((n, c))
        })
        .collect()
}
pub(crate) fn restore(s: &mut State, rows: Vec<(u64, Contract)>) -> Result<(), &'static str> {
    if rows.len() > 2 * guild_systems::roster::company::LIMIT {
        return Err(BAD);
    }
    for (n, c) in rows {
        if s.trails.company.contracts.contains_key(&n) {
            return Err(BAD);
        }
        check(s, n, c)?;
        put(s, n, c)?;
    }
    capacity(s)
}

pub(super) fn finish_bonus(s: &mut State, n: u64, won: bool) -> Result<(), &'static str> {
    let mut contract = get(s, n)?.ok_or(BAD)?;
    if !s.trails.company.bonuses.contains_key(&n) {
        return Err(BAD);
    }
    contract
        .stage
        .bonus(n, 1, won, &mut s.trails.company.workshop)?
        .ok_or(BAD)?;
    put(s, n, contract)?;
    s.trails.company.bonuses.remove(&n);
    Ok(())
}
