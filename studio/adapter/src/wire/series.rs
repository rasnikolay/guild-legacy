use super::{INVALID, State};
use crate::{
    arena::scheduler::Budget,
    company::income::{self, SavedIncome},
};
use guild_systems::{
    campaign::series::{Halt, Order, Remaining, Series},
    elapsed::{Elapsed, Event},
};
use serde::{Deserialize, Serialize};

#[derive(Serialize, Deserialize)]
struct SavedOrder(
    u64,
    u64,
    SavedIncome,
    u64,
    Option<u64>,
    u64,
    u8,
    #[serde(default, skip_serializing_if = "zero")] u64,
);
fn zero(value: &u64) -> bool {
    *value == 0
}
#[derive(Serialize, Deserialize)]
pub(super) struct SavedSeries(
    u64,
    u64,
    bool,
    Vec<SavedOrder>,
    Vec<(u64, Remaining)>,
    #[serde(default, skip_serializing_if = "Vec::is_empty")] Vec<(u64, u64)>,
);

pub(super) fn check_links(s: &State) -> Result<(), &'static str> {
    for o in s.trails.company.series.orders.values() {
        if let Some(goal) = o.until_focus {
            let status = goal.status(s);
            if !status.ready || o.halt.is_none() && (status.selected || status.funded) {
                return Err(INVALID);
            }
        }
    }
    Ok(())
}
fn check(s: &State) -> Result<(), &'static str> {
    let c = &s.trails.company;
    let series = &c.series;
    for (&n, o) in &series.orders {
        if !c.runs.contains_key(&n) && o.halt.is_none() {
            return Err(INVALID);
        }
    }
    if series.pending.is_empty() {
        return Ok(());
    }
    if series.pending.len() != c.runs.len() + c.bonuses.len()
        || !series.pending.values().any(|b| b.3 > 0)
    {
        return Err(INVALID);
    }
    for (&id, &(start, rate, total, left)) in &series.pending {
        Budget::restore(start, rate, total, left).map_err(|_| INVALID)?;
        if let Some(b) = c.bonuses.get(&id) {
            if start != Some(0) || total != 0 || left != 0 || rate != b.playback.rate() {
                return Err(INVALID);
            }
            continue;
        }
        let n = s.attempt_for(id).ok_or(INVALID)?;
        let clock = series.orders.get(&n).map(|o| o.clock).unwrap_or_default();
        let start = start.ok_or(INVALID)?;
        if start > clock.confirmed_through() {
            return Err(INVALID);
        }
        if left > 0 {
            let before = Elapsed::restore(start, Some(clock.interval_start().ok_or(INVALID)?))
                .ok_or(INVALID)?;
            let seconds = before
                .propose(clock.confirmed_through(), Event::Continue)
                .credited_secs;
            if total != seconds * 60 * u64::from(rate) {
                return Err(INVALID);
            }
        }
    }
    Ok(())
}
impl SavedSeries {
    pub(super) fn capture(s: &State) -> Result<Option<Self>, &'static str> {
        let series = &s.trails.company.series;
        if series == &Series::default() {
            return Ok(None);
        }
        check_links(s)?;
        check(s)?;
        Ok(Some(Self(
            series.manual,
            series.repeats,
            series.continuing,
            series
                .orders
                .iter()
                .map(|(&n, o)| {
                    let code = match o.halt {
                        None => 0,
                        Some(Halt::Manual) => 1,
                        Some(Halt::Defeat) => 2,
                        Some(Halt::Target) => 3,
                        Some(Halt::Limit) => 4,
                        Some(Halt::Unavailable) => 5,
                        Some(Halt::Capacity) => 6,
                        Some(Halt::Escort) => 7,
                        Some(Halt::Funded) => 8,
                        Some(Halt::Personal) => 9,
                    };
                    SavedOrder(
                        n,
                        o.id,
                        income::capture(&o.income),
                        o.clock.confirmed_through(),
                        o.clock.interval_start(),
                        o.away_units,
                        code,
                        o.last_away_units,
                    )
                })
                .collect(),
            series.pending.iter().map(|(&id, &v)| (id, v)).collect(),
            series
                .orders
                .iter()
                .filter(|(_, o)| o.alloy != 0)
                .map(|(&n, o)| (n, o.alloy))
                .collect(),
        )))
    }
    pub(super) fn restore(self, s: &mut State) -> Result<(), &'static str> {
        let mut series = Series {
            manual: self.0,
            repeats: self.1,
            continuing: self.2,
            ..Default::default()
        };
        if self.3.len() > 6 || self.4.len() > 3 || self.0 == 0 {
            return Err(INVALID);
        }
        for SavedOrder(n, id, saved, through, start, away_units, code, last_away_units) in self.3 {
            let halt = match code {
                0 => None,
                1 => Some(Halt::Manual),
                2 => Some(Halt::Defeat),
                3 => Some(Halt::Target),
                4 => Some(Halt::Limit),
                5 => Some(Halt::Unavailable),
                6 => Some(Halt::Capacity),
                7 => Some(Halt::Escort),
                8 => Some(Halt::Funded),
                9 => Some(Halt::Personal),
                _ => return Err(INVALID),
            };
            let order = Order {
                id,
                income: income::restore(saved)?,
                alloy: 0,
                until_personal: None,
                until_focus: None,
                clock: Elapsed::restore(through, start).ok_or(INVALID)?,
                away_units,
                last_away_units,
                halt,
            };
            if series.orders.insert(n, order).is_some() {
                return Err(INVALID);
            }
        }
        for (id, budget) in self.4 {
            if series.pending.insert(id, budget).is_some() {
                return Err(INVALID);
            }
        }
        for (n, alloy) in self.5 {
            let o = series.orders.get_mut(&n).ok_or(INVALID)?;
            if alloy == 0 || o.alloy != 0 {
                return Err(INVALID);
            }
            o.alloy = alloy;
        }
        s.trails.company.series = series;
        check(s)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::wire::{decode, encode};
    use guild_systems::{
        campaign::{Command, FOUNDER, mission::Mission, series::Halt},
        room::ThreatReport,
    };
    use std::num::NonZeroU128;
    fn start() -> State {
        let mut s = State::new(NonZeroU128::MIN, "test", "А", "Б").unwrap();
        s = s.apply(s.revision, Command::Begin).unwrap().unwrap();
        for _ in 0..3 {
            s = s
                .apply(
                    s.revision,
                    Command::Finish {
                        point: s.active.unwrap(),
                        won: true,
                        steps: 30,
                    },
                )
                .unwrap()
                .unwrap();
        }
        let d = guild_systems::drops::atlas_data::Departure {
            key: s.trails.last_key().unwrap(),
            completed: 1,
            goal: None,
        };
        let cmd = Command::Dispatch(
            Mission::new(d).unwrap(),
            [Some(FOUNDER), None, None, None, None],
        );
        s = s.apply(s.revision, cmd).unwrap().unwrap();
        s.enable_series(Some(100)).unwrap();
        s
    }
    fn complete(s: &mut State) {
        for _ in 0..3 {
            let cmd = Command::TeamReport {
                point: s.active.unwrap(),
                won: true,
                steps: 10,
                healing: vec![[0; 4]],
                school_uses: vec![[0, 0]],
                reports: vec![(
                    FOUNDER,
                    guild_systems::room::Summary {
                        hero_hp: 30,
                        damage_taken: 0,
                        blocked: 0,
                        brace_blocked: 0,
                        interrupted: 0,
                        useful: [1, 0, 0, 0],
                    },
                )],
                threats: vec![ThreatReport {
                    pressure: Default::default(),
                    flank: Default::default(),
                    heavy: Default::default(),
                    fatal: None,
                }],
            };
            *s = s.apply(s.revision, cmd).unwrap().unwrap();
        }
    }
    #[test]
    fn новый_цикл_должен_сохранить_номер_назначения_и_сменить_попытку() {
        let mut s = start();
        let ctx = s.context(2).unwrap();
        let mut d = s.run().unwrap().mission.as_ref().unwrap().departure;
        complete(&mut s);
        d.completed += 1;
        s.repeat_cycle(2, Mission::new(d).unwrap(), ctx.playback, ctx.rules)
            .unwrap();
        let mut s = decode(&encode(&s).unwrap()).unwrap();
        assert_eq!(s.attempt_for(2), Some(3));
        assert_eq!(s.cycle(3), 2);
        assert_eq!(s.latest_attempt(), 2);
        s.trails
            .company
            .series
            .orders
            .get_mut(&3)
            .unwrap()
            .stop(Halt::Manual);
        complete(&mut s);
        let saved = decode(&encode(&s).unwrap()).unwrap();
        let income = &saved.trails.company.series.orders[&3].income;
        assert_eq!(income.snapshot().wins, 2);
        assert_eq!(income.snapshot().mastery.as_ref().unwrap()[0].gained[0], 6);
        assert_eq!(saved.treasury.wins(), 3);
    }
    #[test]
    fn остаток_не_должен_добавлять_незачтённые_секунды() {
        let mut s = start();
        s.trails
            .company
            .series
            .pending
            .insert(2, (Some(100), 1, 60, 30));
        assert!(encode(&s).is_err());
    }

    #[test]
    fn первая_цель_должна_пережить_перенос_и_заменить_ссылку_один_раз() {
        use crate::company::targets;
        use guild_systems::loadouts::Preset;
        let s = State::new(NonZeroU128::MIN, "test", "А", "Б").unwrap();
        let row = targets::choices(&s, "progress", FOUNDER, Preset::Second).remove(0);
        let t =
            targets::select(&s, "progress", FOUNDER, row["key"].as_str().unwrap(), true).unwrap();
        let d = guild_systems::drops::atlas_data::Departure {
            key: t.key,
            completed: 0,
            goal: Some(t.spec),
        };
        let cmd = Command::Dispatch(
            Mission::new(d).unwrap(),
            [Some(FOUNDER), None, None, None, None],
        );
        let mut s = s.apply(s.revision, cmd).unwrap().unwrap();
        s.trails.company.serial = 1;
        s.trails.company.targets.insert(1, t);
        s.sort_rules.automatic = true;
        s = decode(&encode(&s).unwrap()).unwrap();
        complete(&mut s);
        let copy = decode(&encode(&s).unwrap()).unwrap();
        let found = copy.trails.company.targets[&1];
        assert!(copy.inventory.item(found.found.unwrap()).unwrap().pinned());
        let reply = targets::receipt(&copy, "receipt", &found);
        let key = reply["key"].as_str().unwrap();
        let cmd = targets::replace(&copy, "receipt", &found, key).unwrap();
        let next = copy.apply(copy.revision, cmd).unwrap().unwrap();
        let saved = decode(&encode(&next).unwrap()).unwrap();
        assert_eq!(
            saved.loadouts[0].get(Preset::Second).slots[t.spec.def.slot() as usize],
            found.found
        );
        assert!(targets::replace(&saved, "receipt", &found, key).is_err());
    }
}
