use super::{Choice, Equipment, FOUNDER, INVALID, PersonalProgress, SavedItem, State};
use guild_systems::{ids::HeroId, roster::Hero};
use serde::{Deserialize, Serialize};

#[derive(Serialize, Deserialize)]
pub(super) struct Companion(u64, String, u64, Option<Choice>, Vec<SavedItem>);

pub(super) fn capture(state: &State) -> Result<Vec<Companion>, &'static str> {
    state
        .trails
        .company
        .companions
        .iter()
        .map(|hero| {
            let gear = state.inventory.equipped(hero.id).ok_or(INVALID)?;
            Ok(Companion(
                hero.id.get(),
                hero.name.clone(),
                hero.progress.total_experience(),
                hero.progress.choice().map(Choice),
                gear.items().map(SavedItem::from).collect(),
            ))
        })
        .collect()
}

pub(super) fn restore(
    rows: Vec<Companion>,
    founder: Equipment,
) -> Result<(Vec<Hero>, Vec<(HeroId, Equipment)>), &'static str> {
    if rows.len() >= super::limits::MEMBERS {
        return Err(INVALID);
    }
    let mut heroes = Vec::new();
    let mut equipment = vec![(FOUNDER, founder)];
    for Companion(id, name, xp, choice, gear) in rows {
        if gear.len() > super::Slot::COUNT {
            return Err(INVALID);
        }
        let id = HeroId::new(id).ok_or(INVALID)?;
        let progress = PersonalProgress::restore(xp, choice.map(|c| c.0)).map_err(|_| INVALID)?;
        let items = gear
            .into_iter()
            .map(SavedItem::restore)
            .collect::<Result<Vec<_>, _>>()?;
        let worn = Equipment::restore(items.into_iter().map(|item| (item.slot(), item)))
            .map_err(|_| INVALID)?;
        heroes.push(Hero { id, name, progress });
        equipment.push((id, worn));
    }
    Ok((heroes, equipment))
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::wire::{Body, decode, encode};
    use guild_systems::{
        campaign::Command,
        roster::company::{Change, Exchange},
    };
    use std::num::NonZeroU128;

    fn step(state: &State, command: Command) -> State {
        state.apply(state.revision, command).unwrap().unwrap()
    }
    fn joined() -> State {
        let mut state = State::new(NonZeroU128::MIN, "test", "А", "Б").unwrap();
        for n in [3, 2] {
            state = step(
                &state,
                Command::Company(Change::Join(HeroId::new(n).unwrap())),
            );
        }
        state
    }
    fn exchange(s: &State) -> Command {
        let item = s
            .inventory
            .equipped(HeroId::new(2).unwrap())
            .unwrap()
            .items()
            .next()
            .unwrap();
        Command::Company(Change::Exchange(
            Exchange::new(
                &s.roster().unwrap(),
                &s.inventory,
                &s.locks().unwrap(),
                s.revision,
                FOUNDER,
                item.id(),
            )
            .unwrap(),
        ))
    }

    #[test]
    fn профиль_должен_сохранить_состав_обмен_и_счётчик() {
        let state = joined();
        let changed = step(&state, exchange(&state));
        assert_eq!(decode(&encode(&changed).unwrap()).unwrap(), changed);
        assert_eq!(
            changed.inventory.last_item_id(),
            state.inventory.last_item_id()
        );
    }
    #[test]
    fn подтверждение_не_должно_повторить_обмен() {
        let state = joined();
        let command = exchange(&state);
        let changed = step(&state, command.clone());
        assert!(changed.apply(changed.revision, command).is_err());
    }
    #[test]
    fn загрузка_должна_отвергнуть_повтор_владельца() {
        let mut body = Body::capture(&joined()).unwrap();
        body.companions[1].0 = body.companions[0].0;
        assert!(body.restore().is_err());
    }
}

use super::{item_id, room::SavedBattle};
use guild_systems::{
    campaign::company::Run,
    formation::{Formation, Slots},
    roster::company::Locks,
};

#[derive(Serialize, Deserialize)]
// Первые семь полей прежние. У старой строки восьмого элемента нет.
struct Assignment(
    u64,
    u8,
    u8,
    u64,
    u64,
    [u64; 5],
    Vec<String>,
    #[serde(default, skip_serializing_if = "std::ops::Not::not")] bool,
);
#[derive(Serialize, Deserialize)]
pub(super) struct Team(
    String,
    Vec<Assignment>,
    Option<([u64; 5], Vec<SavedBattle>)>,
);

fn positions(formation: &Formation) -> [u64; 5] {
    formation.slots().map(|id| id.map_or(0, HeroId::get))
}
pub(super) fn team(state: &State) -> Option<Team> {
    let c = &state.trails.company;
    if c.runs.is_empty() && c.last_team.is_none() && c.away_xp == 0 {
        return None;
    }
    Some(Team(
        c.away_xp.to_string(),
        c.runs
            .iter()
            .map(|(&attempt, r)| {
                Assignment(
                    attempt,
                    r.route,
                    r.room,
                    r.tick,
                    r.paid_cycle,
                    positions(&r.formation),
                    r.item_ids.iter().map(|id| id.get().to_string()).collect(),
                    r.focused_power,
                )
            })
            .collect(),
        c.last_team
            .as_ref()
            .map(|(f, rows)| (positions(f), rows.iter().copied().map(Into::into).collect())),
    ))
}
pub(super) fn restore_team(saved: Option<Team>, state: &mut State) -> Result<(), &'static str> {
    let Some(Team(away, runs, last)) = saved else {
        return Ok(());
    };
    let roster = state.roster()?;
    let formation = |slots: [u64; 5]| {
        let slots: Slots = slots.map(HeroId::new);
        Locks::default()
            .prepare(&roster, &state.inventory, slots)
            .map(|p| p.0)
    };
    let company = &mut state.trails.company;
    company.away_xp = away.parse().map_err(|_| INVALID)?;
    if company.away_xp.to_string() != away || runs.len() > super::limits::RUNS {
        return Err(INVALID);
    }
    for Assignment(attempt, route, room, tick, paid_cycle, slots, items, focused_power) in runs {
        if items.len() > super::limits::TEAM * super::Slot::COUNT {
            return Err(INVALID);
        }
        let item_ids = items
            .iter()
            .map(|id| item_id(id))
            .collect::<Result<Vec<_>, _>>()?;
        if company.runs.contains_key(&attempt) {
            return Err(INVALID);
        }
        company.runs.insert(
            attempt,
            Run {
                focused_power,
                mission: None,
                route,
                room,
                tick,
                paid_cycle,
                formation: formation(slots)?,
                item_ids,
            },
        );
    }
    if let Some((slots, rows)) = last {
        if rows.len() > super::limits::TEAM {
            return Err(INVALID);
        }
        company.last_team = Some((
            formation(slots)?,
            rows.into_iter().map(Into::into).collect(),
        ));
    }
    Ok(())
}
