//! У каждого владельца сохраняются текущий выбор и обе копии в наборах.
use guild_systems::{
    inventory::Inventory,
    loadouts::{Loadouts, Preset},
    skills::{Book, Branch, Passive, Record, Secondary, Selection},
};
use serde::{Deserialize, Serialize};

const BAD: &str = "Некорректная запись развития.";

#[derive(Serialize, Deserialize)]
struct Choice(u8, u8, u8);

impl From<Selection> for Choice {
    fn from(s: Selection) -> Self {
        Self(
            match s.secondary {
                None => 0,
                Some(Secondary::Sweep) => 1,
                Some(Secondary::BraceHit) => 2,
            },
            match s.passive {
                None => 0,
                Some(Passive::Momentum) => 1,
                Some(Passive::Vigor) => 2,
            },
            match s.branch {
                None => 0,
                Some(Branch::Assault) => 1,
                Some(Branch::Defense) => 2,
            },
        )
    }
}
impl Choice {
    fn restore(self) -> Result<Selection, &'static str> {
        Ok(Selection {
            secondary: match self.0 {
                0 => None,
                1 => Some(Secondary::Sweep),
                2 => Some(Secondary::BraceHit),
                _ => return Err(BAD),
            },
            passive: match self.1 {
                0 => None,
                1 => Some(Passive::Momentum),
                2 => Some(Passive::Vigor),
                _ => return Err(BAD),
            },
            branch: match self.2 {
                0 => None,
                1 => Some(Branch::Assault),
                2 => Some(Branch::Defense),
                _ => return Err(BAD),
            },
        })
    }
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
        skills::{Action, Plan},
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
}
