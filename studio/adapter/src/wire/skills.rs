//! У каждого владельца сохраняются текущий выбор и обе копии в наборах.
use guild_systems::{
    inventory::Inventory,
    loadouts::{Loadouts, Preset},
    skills::{Book, Record, Selection},
};
use serde::{Deserialize, Serialize};

const BAD: &str = "Некорректная запись развития.";

#[derive(Serialize, Deserialize)]
struct Choice(u8, u8, u8);

impl From<Selection> for Choice {
    fn from(s: Selection) -> Self {
        let [a, b, c] = s.ids();
        Self(a, b, c)
    }
}
impl Choice {
    fn restore(self) -> Result<Selection, &'static str> {
        Selection::from_ids([self.0, self.1, self.2]).map_err(|_| BAD)
    }
}

#[derive(Serialize, Deserialize)]
pub(super) struct SavedSchools([bool; 2], Vec<(u64, [u64; 2])>);

pub(super) fn capture_schools(book: &Book) -> Option<SavedSchools> {
    let schools = &book.schools;
    (!schools.is_empty()).then(|| {
        SavedSchools(
            schools.nodes,
            schools
                .uses_by_hero
                .iter()
                .filter(|(_, counts)| **counts != [0; 2])
                .map(|(hero, counts)| (hero.get(), *counts))
                .collect(),
        )
    })
}

pub(super) fn restore_schools(
    book: &mut Book,
    saved: Option<SavedSchools>,
) -> Result<(), &'static str> {
    let Some(SavedSchools(nodes, rows)) = saved else {
        return Ok(());
    };
    if rows.len() > book.heroes.len() || nodes == [false; 2] {
        return Err(BAD);
    }
    book.schools.nodes = nodes;
    for (id, counts) in rows {
        let hero = *book
            .heroes
            .keys()
            .find(|hero| hero.get() == id)
            .ok_or(BAD)?;
        if counts == [0; 2] || book.schools.uses_by_hero.insert(hero, counts).is_some() {
            return Err(BAD);
        }
    }
    Ok(())
}

#[derive(Serialize, Deserialize)]
struct Hero(u64, Option<([u64; 4], Option<(u64, u8)>)>, [Choice; 3]);

#[derive(Serialize, Deserialize)]
pub(super) struct SavedBook(bool, bool, Vec<Hero>);

pub(super) fn present<'de, D: serde::Deserializer<'de>>(
    d: D,
) -> Result<Option<SavedBook>, D::Error> {
    SavedBook::deserialize(d).map(Some)
}

pub(super) fn capture(book: &Book, sets: &[Loadouts]) -> Option<SavedBook> {
    if book == &Book::default() {
        return None;
    }
    Some(SavedBook(
        book.training,
        book.guild_drill,
        sets.iter()
            .map(|pair| {
                let owner = pair.owner();
                Hero(
                    owner.get(),
                    book.heroes.get(&owner).map(|r| (r.mastery, r.last)),
                    [
                        pair.selection().into(),
                        pair.get(Preset::First).selection.into(),
                        pair.get(Preset::Second).selection.into(),
                    ],
                )
            })
            .collect(),
    ))
}

pub(super) fn restore(
    saved: Option<SavedBook>,
    sets: &mut [Loadouts],
    inventory: &Inventory,
) -> Result<Book, &'static str> {
    let Some(SavedBook(training, guild_drill, rows)) = saved else {
        return Ok(Book::default());
    };
    if rows.len() != sets.len() {
        return Err(BAD);
    }
    let mut book = Book {
        training,
        guild_drill,
        ..Default::default()
    };
    for (pair, Hero(id, record, [current, first, second])) in sets.iter_mut().zip(rows) {
        let owner = pair.owner();
        if owner.get() != id {
            return Err(BAD);
        }
        if let Some((mastery, last)) = record {
            book.heroes.insert(owner, Record { mastery, last });
        }
        let mut presets = [Preset::First, Preset::Second].map(|p| pair.get(p).clone());
        presets[0].selection = first.restore()?;
        presets[1].selection = second.restore()?;
        *pair = Loadouts::restore(owner, presets, inventory).map_err(|_| BAD)?;
        pair.set_selection(current.restore()?);
    }
    Ok(book)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::wire::{decode, encode};
    use guild_systems::{
        campaign::{Command, FOUNDER, State},
        loadouts,
        skills::{Action, Passive, Plan, Secondary},
    };
    use std::num::NonZeroU128;

    fn start() -> State {
        State::new(NonZeroU128::MIN, "test", "А", "Б").unwrap()
    }
    fn step(state: &State, command: Command) -> State {
        state.apply(state.revision, command).unwrap().unwrap()
    }
    fn report(state: &State) -> Command {
        Command::Report {
            point: state.active.unwrap(),
            won: true,
            steps: 120,
            summary: guild_systems::room::Summary {
                hero_hp: 10,
                damage_taken: 20,
                blocked: 1,
                brace_blocked: 0,
                interrupted: 1,
                useful: [5, 1, 0, 0],
            },
        }
    }
    fn select(state: &State, action: Action) -> State {
        let plan = Plan::new(state, &state.skills, FOUNDER, action).unwrap();
        step(state, Command::Skill(Box::new(plan)))
    }
    fn save(state: &State, preset: Preset, name: &str) -> State {
        let plan = loadouts::Plan::new(state, FOUNDER, preset, Some(name)).unwrap();
        step(state, Command::Loadout(Box::new(plan)))
    }

    #[test]
    fn перенос_должен_сохранить_текущий_выбор_и_два_разных_набора() {
        let mut state = step(&start(), Command::Begin);
        for _ in 0..3 {
            state = step(&state, report(&state));
        }
        state = select(&state, Action::Training);
        state = select(&state, Action::Secondary(Secondary::Sweep));
        state = save(&state, Preset::First, "А");
        state = select(&state, Action::Secondary(Secondary::BraceHit));
        state = save(&state, Preset::Second, "Б");
        state = select(&state, Action::Passive(Passive::Vigor));
        let copy = decode(&encode(&state).unwrap()).unwrap();
        assert_eq!(copy, state);
        assert_ne!(
            copy.loadouts[0].get(Preset::First).selection,
            copy.loadouts[0].get(Preset::Second).selection
        );
        assert_eq!(copy.loadouts[0].selection().passive, Some(Passive::Vigor));
    }

    #[test]
    fn один_зал_должен_зачесть_владение_один_раз_с_ограничением() {
        let state = step(&start(), Command::Begin);
        let command = report(&state);
        let next = step(&state, command.clone());
        let saved = decode(&encode(&next).unwrap()).unwrap();
        assert_eq!(saved.skills.record(FOUNDER).mastery, [3, 1, 0, 0]);
        assert!(saved.apply(saved.revision, command).is_err());
    }

    #[test]
    fn запись_не_должна_зачесть_будущий_зал() {
        let mut state = step(&start(), Command::Begin);
        state
            .skills
            .credit(FOUNDER, 1, 2, [1, 0, 0, 0], Selection::default())
            .unwrap();
        assert!(encode(&state).is_err());
    }

    #[test]
    fn школы_должны_сохранить_счётчик_героя() {
        let mut state = step(&start(), Command::Begin);
        state = step(&state, report(&state));
        state.skills.training = true;
        state.skills.guild_drill = true;
        state.skills.schools.nodes = [true, true];
        state.skills.schools.uses_by_hero.insert(FOUNDER, [1, 0]);
        assert_eq!(decode(&encode(&state).unwrap()).unwrap(), state);
    }
    #[test]
    fn прежние_коды_должны_сохраниться() {
        for code in 0..=2 {
            let choice = Choice(code, code, code).restore().unwrap();
            assert_eq!(choice.ids(), [code; 3]);
        }
        assert!(Choice(255, 0, 0).restore().is_err());
    }
}
