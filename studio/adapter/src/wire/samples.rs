use super::{Deserialize, INVALID, Serialize, State};
use guild_systems::{
    campaign::measure::{Personal, Sample},
    ids::HeroId,
};

#[derive(Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub(super) struct Saved {
    id: u64,
    window: u64,
    grant: (u8, u8, u16),
    key: [u8; 32],
    slots: [u64; 5],
    time: [u64; 3],
    #[serde(default, skip_serializing_if = "Option::is_none")]
    paused: Option<u64>,
    totals: [u64; 5],
    members: Vec<[[u64; 7]; 2]>,
    rooms: u8,
    pending_ticks: u64,
}

fn check(s: &State, id: u64, a: &Sample) -> Result<(), &'static str> {
    let c = &s.trails.company;
    let (route, difficulty, version) = a.grant;
    let key = guild_systems::grants::Key {
        route,
        difficulty,
        version,
    };
    let reward = guild_systems::grants::CURRENT.reward(key).ok_or(INVALID)?;
    if reward.gold.checked_mul(a.wins) != Some(a.gold)
        || reward.experience.checked_mul(a.wins) != Some(a.xp)
        || a.wins > s.trails.history.wins.get(&key).copied().unwrap_or_default()
        || a.wins == 0 && a.metal != 0
        || a.ticks.saturating_add(a.pending_ticks) > a.active
    {
        return Err(INVALID);
    }
    let ids: Vec<_> = a.slots.iter().copied().filter(|x| *x != 0).collect();
    if c.samples.len() > 3
        || a.window == 0
        || a.window > id
        || id > s.sequence()
        || a.active > a.elapsed
        || a.paused
            .is_some_and(|p| p > a.elapsed.saturating_sub(a.active))
        || a.rooms > 2
        || (a.rooms == 0) != (a.pending_ticks == 0)
        || a.losses > 1
        || a.wins > s.treasury.wins()
        || a.wins
            .checked_add(a.losses)
            .is_none_or(|v| v > s.sequence() || v > a.ticks)
        || ids.len() != a.members.len()
        || !(1..=3).contains(&ids.len())
        || c.samples
            .values()
            .any(|b| b.window == a.window && b.elapsed != a.elapsed)
    {
        return Err(INVALID);
    }
    let roster = s.roster()?;
    for (i, &n) in ids.iter().enumerate() {
        let hero = HeroId::new(n).ok_or(INVALID)?;
        let p = &a.members[i];
        let [b, power, sw, br] = s.skills.record(hero).mastery;
        let [cover, sunder] = s.skills.schools.uses(hero);
        let totals = [
            b,
            power,
            sw,
            br,
            cover,
            sunder,
            s.skills.support.healing(hero).mastery,
        ];
        if totals.into_iter().enumerate().any(|(i, total)| {
            p.earned[i]
                .checked_add(p.pending[i])
                .is_none_or(|v| v > total)
        }) {
            return Err(INVALID);
        }
        if ids[..i].contains(&n)
            || a.xp
                > roster
                    .hero(hero)
                    .map_err(|_| INVALID)?
                    .progress
                    .total_experience()
            || p.pending.iter().any(|&v| v > 3 * u64::from(a.rooms))
            || p.earned.iter().any(|&v| v > a.ticks)
        {
            return Err(INVALID);
        }
    }
    if let Some(n) = s.attempt_for(id) {
        let run = c.runs.get(&n).ok_or(INVALID)?;
        if s.context(n).ok_or(INVALID)?.key != key
            || run.room != a.rooms + 1
            || run.formation.slots().map(|h| h.map_or(0, HeroId::get)) != a.slots
            || s.context(n).ok_or(INVALID)?.point.completed_steps != a.pending_ticks
            || run.paid_cycle != a.wins
            || a.losses != 0
        {
            return Err(INVALID);
        }
    } else if a.rooms != 0 || a.ticks == 0 {
        return Err(INVALID);
    }
    Ok(())
}
pub(super) fn capture(s: &State) -> Result<Vec<Saved>, &'static str> {
    s.trails
        .company
        .samples
        .iter()
        .map(|(&id, a)| {
            check(s, id, a)?;
            Ok(Saved {
                id,
                window: a.window,
                grant: a.grant,
                key: a.key,
                slots: a.slots,
                time: [a.elapsed, a.active, a.ticks],
                paused: a.paused,
                totals: [a.wins, a.losses, a.gold, a.metal, a.xp],
                members: a.members.iter().map(|p| [p.earned, p.pending]).collect(),
                rooms: a.rooms,
                pending_ticks: a.pending_ticks,
            })
        })
        .collect()
}
pub(super) fn restore(s: &mut State, rows: Vec<Saved>) -> Result<(), &'static str> {
    for r in rows {
        let [elapsed, active, ticks] = r.time;
        let [wins, losses, gold, metal, xp] = r.totals;
        if s.trails
            .company
            .samples
            .insert(
                r.id,
                Sample {
                    window: r.window,
                    grant: r.grant,
                    key: r.key,
                    slots: r.slots,
                    elapsed,
                    active,
                    paused: r.paused,
                    ticks,
                    wins,
                    losses,
                    gold,
                    metal,
                    xp,
                    rooms: r.rooms,
                    pending_ticks: r.pending_ticks,
                    members: r
                        .members
                        .into_iter()
                        .map(|[earned, pending]| Personal { earned, pending })
                        .collect(),
                },
            )
            .is_some()
        {
            return Err(INVALID);
        }
    }
    for (&id, a) in &s.trails.company.samples {
        check(s, id, a)?;
    }
    Ok(())
}
