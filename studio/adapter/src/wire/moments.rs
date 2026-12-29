//! Только подтверждённый последний зал. Номер шага отсчитывается от нуля.
use super::{INVALID, State};
use crate::arena::{Arena, Moment, SCENARIO_RULES, tactical_version};
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};

#[derive(Serialize, Deserialize)]
pub(crate) struct Saved(
    u8,
    pub(super) u64,
    Option<Moment>,
    #[serde(default, skip_serializing_if = "Option::is_none")] Option<bool>,
);

fn accepts(rules: u8, focused: Option<bool>) -> bool {
    tactical_version(rules) || (rules == SCENARIO_RULES && focused != Some(true))
}

impl Saved {
    fn check(&self, s: &State, n: u64) -> Result<(), &'static str> {
        let c = &s.trails.company;
        let (end, team) = if let Some(e) = s.last.filter(|e| e.attempt == n) {
            (e, c.last_team.as_ref().ok_or(INVALID)?)
        } else {
            let r = c
                .previous
                .iter()
                .find(|r| r.end.attempt == n)
                .ok_or(INVALID)?;
            (r.end, &r.team)
        };
        let prior = u64::from(end.encounter.checked_sub(1).ok_or(INVALID)?);
        if !accepts(self.0, self.3)
            || !(1..=guild_systems::room::MAX_TICK).contains(&self.1)
            || !(prior..=prior * guild_systems::room::MAX_TICK)
                .contains(&end.steps.checked_sub(self.1).ok_or(INVALID)?)
            || s.target_departure(n).is_none()
        {
            return Err(INVALID);
        }
        if let Some(hit) = &self.2 {
            let idx = team
                .0
                .participants()
                .position(|id| id.get().to_string() == hit.hero_id)
                .ok_or(INVALID)?;
            let actor = if hit.attack == "counter" {
                hit.victim_id
            } else {
                hit.actor_id
            };
            if !hit.valid()
                || hit.tick >= self.1
                || super::volley::actor(s, n, idx)?.is_some_and(|id| id != actor)
            {
                return Err(INVALID);
            }
        }
        Ok(())
    }
}

pub(crate) fn finish(s: &mut State, n: u64, a: &Arena, ticks: u64) -> Result<(), &'static str> {
    let Some(focused) = a.checkpoint().scenario().map(|plan| plan.focused_power) else {
        return Ok(());
    };
    let rules = a.rules_version();
    record(s, n, Saved(rules, ticks, a.moment(), Some(focused)))
}

pub(super) fn record(s: &mut State, n: u64, v: Saved) -> Result<(), &'static str> {
    v.check(s, n)?;
    if s.trails.company.moments.contains_key(&n) {
        return Err(INVALID);
    }
    s.trails
        .company
        .moments
        .insert(n, serde_json::to_vec(&v).map_err(|_| INVALID)?);
    Ok(())
}
pub(super) fn read(s: &State, n: u64) -> Result<Saved, &'static str> {
    let v: Saved = serde_json::from_slice(s.trails.company.moments.get(&n).ok_or(INVALID)?)
        .map_err(|_| INVALID)?;
    v.check(s, n)?;
    Ok(v)
}
pub(super) fn capture(s: &State) -> Result<Vec<(u64, Saved)>, &'static str> {
    s.trails
        .company
        .moments
        .keys()
        .map(|&n| Ok((n, read(s, n)?)))
        .collect()
}
pub(crate) fn attach(s: &State, n: u64, battle: &mut Value) -> Result<(), &'static str> {
    if s.trails.company.moments.contains_key(&n) {
        let Saved(rules, ticks, hit, focused) = read(s, n)?;
        battle["focused_power"] = focused.into();
        battle["rules_version"] = rules.into();
        battle["ticks"] = ticks.into();
        if let Some(hit) = hit {
            battle["moment"] = json!(hit);
        }
    }
    Ok(())
}

#[test]
fn отметка_не_должна_разрешать_нетактические_или_неизвестные_правила() {
    for version in 0..=u8::MAX {
        assert_eq!(accepts(version, Some(true)), matches!(version, 6..=8));
        assert_eq!(accepts(version, None), matches!(version, 5..=8));
    }
}
