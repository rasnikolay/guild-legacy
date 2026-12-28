//! Один зал на квитанцию. Остаток прогноза и попадания по времени контакта
//! независимы: после контакта защита может измениться на том же шаге.
use super::{INVALID, State};
use crate::arena::Arena;
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};

#[derive(Serialize, Deserialize)]
struct Hit(u64, u64, u32, u32, u32, u32, u32, u32);

#[derive(Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct Saved {
    room: u8,
    actors: Vec<u32>,
    remaining: Vec<(u32, u32, u32)>,
    hits: Vec<Hit>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    after: Option<Vec<(u32, u32, u32)>>,
}

pub(crate) fn snapshot(s: &State, a: &Arena, room: u8) -> Result<Option<Saved>, String> {
    let hits = a.volley_hits();
    if hits.is_empty() {
        return Ok(None);
    }
    let point = a.checkpoint();
    let Some(scenario) = point.scenario() else {
        return Ok(None);
    };
    let formation = &s.run().ok_or(INVALID)?.formation;
    let team = crate::company::members(&s.roster()?, &s.inventory, &s.loadouts, formation)?;
    let forecast = scenario
        .formation_opening(&team, formation)?
        .into_iter()
        .find(|r| r.room == room)
        .ok_or(INVALID)?;
    let view = a.view();
    let heroes = view["heroes"].as_array().ok_or(INVALID)?;
    if view["room"] != room || s.active.is_none_or(|p| p.encounter != room) {
        return Err(INVALID.into());
    }
    let mut actors = Vec::new();
    for (slot, id) in formation.slots().into_iter().enumerate() {
        let Some(id) = id else { continue };
        let i = actors.len();
        let hero = heroes.get(i).ok_or(INVALID)?;
        if hero["hero_id"] != id.get().to_string() || hero["slot"] != slot {
            return Err(INVALID.into());
        }
        actors.push(u32::try_from(hero["actor_id"].as_u64().ok_or(INVALID)?).map_err(|_| INVALID)?);
    }
    Ok(Some(Saved {
        room,
        actors,
        remaining: forecast
            .remaining
            .iter()
            .flatten()
            .map(|t| (t.id, t.hp, t.shield))
            .collect(),
        after: a
            .volley_remaining()
            .map(|rows| rows.iter().map(|t| (t.id, t.hp, t.shield)).collect()),
        hits: hits
            .iter()
            .map(|h| {
                Hit(
                    h.tick,
                    h.action_id,
                    h.actor_id,
                    h.victim_id,
                    h.damage,
                    h.hp,
                    h.shield_loss,
                    h.shield,
                )
            })
            .collect(),
    }))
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
        if self.room != end.encounter
            || self.actors.len() != team.1.len()
            || self
                .actors
                .iter()
                .enumerate()
                .any(|(i, id)| self.actors[..i].contains(id))
            || !(1..=5).contains(&self.remaining.len())
            || self
                .remaining
                .iter()
                .enumerate()
                .any(|(i, t)| self.remaining[..i].iter().any(|x| x.0 == t.0))
            || self.after.as_ref().is_some_and(|rows| {
                rows.len() != self.remaining.len()
                    || rows
                        .iter()
                        .zip(&self.remaining)
                        .any(|(actual, forecast)| actual.0 != forecast.0)
            })
            || self.hits.is_empty()
            || self.hits.len() > self.actors.len() * self.remaining.len()
            || self.hits.windows(2).any(|p| p[0].0 > p[1].0)
            || self.hits.iter().enumerate().any(|(i, h)| {
                h.0 > end.steps
                    || !self.actors.contains(&h.2)
                    || !self.remaining.iter().any(|t| t.0 == h.3)
                    || self.hits[..i].iter().any(|p| p.2 == h.2 && p.3 == h.3)
            })
        {
            return Err(INVALID);
        }
        Ok(())
    }
}

pub(crate) fn record(s: &mut State, n: u64, v: Saved) -> Result<(), &'static str> {
    v.check(s, n)?;
    if s.trails.company.volleys.contains_key(&n) {
        return Err(INVALID);
    }
    s.trails
        .company
        .volleys
        .insert(n, serde_json::to_vec(&v).map_err(|_| INVALID)?);
    Ok(())
}
fn read(s: &State, n: u64) -> Result<Saved, &'static str> {
    let v: Saved = serde_json::from_slice(s.trails.company.volleys.get(&n).ok_or(INVALID)?)
        .map_err(|_| INVALID)?;
    v.check(s, n)?;
    Ok(v)
}
pub(super) fn actor(s: &State, n: u64, index: usize) -> Result<Option<u32>, &'static str> {
    if !s.trails.company.volleys.contains_key(&n) {
        return Ok(None);
    }
    Ok(Some(*read(s, n)?.actors.get(index).ok_or(INVALID)?))
}
pub(super) fn capture(s: &State) -> Result<Vec<(u64, Saved)>, &'static str> {
    s.trails
        .company
        .volleys
        .keys()
        .map(|&n| Ok((n, read(s, n)?)))
        .collect()
}
pub(crate) fn attach(
    s: &State,
    n: u64,
    view: &mut Value,
) -> Result<Option<Vec<crate::arena::Remaining>>, &'static str> {
    if !s.trails.company.volleys.contains_key(&n) {
        return Ok(None);
    }
    let v = read(s, n)?;
    for (member, id) in view["members"]
        .as_array_mut()
        .ok_or(INVALID)?
        .iter_mut()
        .zip(v.actors)
    {
        member["actor_id"] = id.into();
    }
    let remaining = v
        .remaining
        .iter()
        .map(|(id, hp, shield)| json!({"id":id,"hp":hp,"shield":shield}))
        .collect::<Vec<_>>();
    view["battle"]["opening"] = json!({"room":v.room,"remaining":remaining});
    let after = v.after.map(|rows| {
        rows.into_iter()
            .map(|(id, hp, shield)| crate::arena::Remaining { id, hp, shield })
            .collect::<Vec<_>>()
    });
    if let Some(rows) = &after {
        view["battle"]["volley_remaining"] = json!(rows);
    }
    view["battle"]["volley_hits"] = Value::Array(
        v.hits
            .into_iter()
            .map(
                |Hit(tick, action_id, actor_id, victim_id, damage, hp, shield_loss, shield)| {
                    json!({
                        "tick":tick,"action_id":action_id,"actor_id":actor_id,"victim_id":victim_id,
                        "damage":damage,"hp":hp,"shield_loss":shield_loss,"shield":shield
                    })
                },
            )
            .collect(),
    );
    Ok(after)
}
