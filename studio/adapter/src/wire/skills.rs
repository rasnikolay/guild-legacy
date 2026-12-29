//! У каждого владельца сохраняются текущий выбор и обе копии в наборах.
use guild_systems::{
    inventory::Inventory,
    loadouts::{Loadouts, Preset},
    skills::{Book, Record, Selection},
};
use serde::{Deserialize, Serialize};
use std::num::NonZeroU64;

const BAD: &str = "Некорректная запись развития.";

// Прежняя тройка входит в контрольную сумму. Для другого порядка мест
// сохраняем и тройку, и все пять кодов, включая пропуски.
#[derive(Serialize, Deserialize)]
#[serde(untagged)]
enum Choice {
    Legacy([u8; 3]),
    Belt([u8; 3], [u8; 5]),
}

impl From<Selection> for Choice {
    fn from(s: Selection) -> Self {
        match s.belt {
            None => Self::Legacy(s.ids()),
            Some(slots) => Self::Belt(s.ids(), slots),
        }
    }
}
impl Choice {
    fn restore(self) -> Result<Selection, &'static str> {
        let (ids, slots) = match self {
            Self::Legacy(ids) => return Selection::from_ids(ids).map_err(|_| BAD),
            Self::Belt(ids, slots) => (ids, slots),
        };
        let selection = Selection::from_ids(ids)
            .and_then(|s| s.with_slots(slots))
            .map_err(|_| BAD)?;
        if selection.ids() != ids || selection.belt != Some(slots) {
            return Err(BAD);
        }
        Ok(selection)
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
struct SavedRecord(
    [u64; 4],
    Option<(u64, u8)>,
    #[serde(
        default,
        skip_serializing_if = "Option::is_none",
        deserialize_with = "present_extra"
    )]
    Option<u64>,
);

fn present_extra<'de, D: serde::Deserializer<'de>>(d: D) -> Result<Option<u64>, D::Error> {
    NonZeroU64::deserialize(d).map(|extra| Some(extra.get()))
}

#[derive(Serialize, Deserialize)]
struct Hero(u64, Option<SavedRecord>, [Choice; 3]);

#[derive(Serialize, Deserialize)]
pub(super) struct SavedBook(bool, bool, Vec<Hero>);

impl SavedBook {
    pub(super) fn has_extension(&self) -> bool {
        self.2.iter().any(|Hero(_, record, choices)| {
            record.as_ref().is_some_and(|r| r.2.is_some())
                || choices.iter().any(|c| matches!(c, Choice::Belt(..)))
        })
    }
}

pub(super) fn present<'de, D: serde::Deserializer<'de>>(
    d: D,
) -> Result<Option<SavedBook>, D::Error> {
    SavedBook::deserialize(d).map(Some)
}

fn selections(pair: &Loadouts) -> [Selection; 3] {
    [
        pair.selection(),
        pair.get(Preset::First).selection,
        pair.get(Preset::Second).selection,
    ]
}

pub(crate) fn extended_skills(state: &super::State) -> bool {
    !state.trails.company.belts.is_empty()
        || !state.skills.extra_mastery.is_empty()
        || state
            .loadouts
            .iter()
            .flat_map(selections)
            .any(|s| s.belt.is_some())
}

pub(super) fn capture(book: &Book, sets: &[Loadouts]) -> Option<SavedBook> {
    if book == &Book::default()
        && sets
            .iter()
            .all(|pair| selections(pair) == [Selection::default(); 3])
    {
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
                    book.heroes.get(&owner).map(|r| {
                        SavedRecord(r.mastery, r.last, book.extra_mastery.get(&owner).copied())
                    }),
                    selections(pair).map(Choice::from),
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
        if let Some(SavedRecord(mastery, last, extra)) = record {
            book.heroes.insert(owner, Record { mastery, last });
            if let Some(extra) = extra {
                book.extra_mastery.insert(owner, extra);
            }
        }
        let current = current.restore()?;
        let mut presets = [Preset::First, Preset::Second].map(|p| pair.get(p).clone());
        presets[0].selection = first.restore()?;
        presets[1].selection = second.restore()?;
        *pair = Loadouts::restore(owner, presets, inventory).map_err(|_| BAD)?;
        pair.set_selection(current);
    }
    Ok(book)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::wire::{Body, Envelope, KIND, decode, encode, version};
    use guild_systems::{
        campaign::{Command, FOUNDER, State},
        ids::HeroId,
        loadouts,
        roster::company::Change,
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

    fn belt(slots: [u8; 5]) -> Selection {
        Selection::default().with_slots(slots).unwrap()
    }

    fn read(body: Body, format: u32) -> Result<State, String> {
        let envelope = Envelope {
            kind: KIND.into(),
            format,
            checksum: body.checksum().unwrap(),
            body,
        };
        decode(&serde_json::to_vec(&envelope).unwrap())
    }

    #[test]
    fn новый_профиль_не_должен_добавлять_поле_навыков() {
        assert!(Body::capture(&start()).unwrap().skills.is_none());
    }

    #[test]
    fn перенос_v6_должен_сохранить_прежние_байты_навыков() {
        let old = "[true,false,[[1,[[0,0,0,0],null],[[1,2,0],[0,0,0],[0,0,0]]]]]";
        let mut body = Body::capture(&start()).unwrap();
        body.atlas = None;
        body.skills = Some(serde_json::from_str(old).unwrap());
        let state = read(body, 6).unwrap();
        assert_eq!(state.loadouts[0].selection().slots(), [1, 2, 8, 0, 0]);
        assert!(!extended_skills(&state));
        let bytes = encode(&state).unwrap();
        assert!(std::str::from_utf8(&bytes).unwrap().contains(old));
        assert_eq!(decode(&bytes).unwrap(), state);
    }

    #[test]
    fn v6_не_должна_принимать_пять_мест_даже_с_верной_суммой() {
        let mut state = start();
        state.loadouts[0].set_selection(belt([0; 5]));
        let mut body = Body::capture(&state).unwrap();
        body.atlas = None;
        assert!(read(body, 6).is_err());
    }

    #[test]
    fn без_обучения_должны_сохраниться_пять_пустых_мест() {
        let mut state = start();
        state.loadouts[0].set_selection(belt([0; 5]));
        assert_eq!(decode(&encode(&state).unwrap()).unwrap(), state);
    }

    #[test]
    fn без_обучения_должна_восстановиться_перестановка_только_во_втором_наборе() {
        let mut state = start();
        let slots = [0, 0, 0, 0, 1];
        state.loadouts[0].set_selection(belt(slots));
        state = save(&state, Preset::Second, "Б");
        state.loadouts[0].set_selection(Selection::default());
        assert_eq!(state.skills, Book::default());
        assert!(extended_skills(&state));
        let copy = decode(&encode(&state).unwrap()).unwrap();
        let plan = loadouts::Plan::new(&copy, FOUNDER, Preset::Second, None).unwrap();
        let restored = step(&copy, Command::Loadout(Box::new(plan)));
        assert_eq!(restored.loadouts[0].selection().slots(), slots);
    }

    #[test]
    fn перенос_v7_и_v8_должен_сохранить_три_выбора_каждого_героя() {
        let mut state = step(
            &start(),
            Command::Company(Change::Join(HeroId::new(2).unwrap())),
        );
        state.skills.training = true;
        let choices = [
            [[8, 2, 1, 7, 3], [0, 2, 8, 0, 3], [1, 2, 8, 0, 0]],
            [[0, 3, 0, 7, 1], [3, 7, 2, 8, 1], [0, 0, 0, 8, 7]],
        ];
        for (pair, [current, first, second]) in state.loadouts.iter_mut().zip(choices) {
            let gear = state.inventory.equipped(pair.owner()).unwrap();
            for (p, slots) in [(Preset::First, first), (Preset::Second, second)] {
                pair.set_selection(belt(slots));
                let set = pair.capture_current(&pair.get(p).name, gear);
                pair.save(p, set, &state.inventory).unwrap();
            }
            pair.set_selection(belt(current));
        }
        for format in [7, 8] {
            if format == 8 {
                state.inventory.retain_extension();
            }
            let bytes = encode(&state).unwrap();
            assert_eq!(version(&bytes), Some(format));
            let copy = decode(&bytes).unwrap();
            assert_eq!(copy, state);
            assert_eq!(encode(&copy).unwrap(), bytes);
        }
    }

    fn after_multiple_skills() -> State {
        let mut state = start();
        state.skills.training = true;
        state.loadouts[0].set_selection(belt([1, 2, 3, 0, 0]));
        let started = step(&state, Command::Begin);
        let mut command = report(&started);
        if let Command::Report { summary, .. } = &mut command {
            summary.useful = [5, 1, 3, 3];
        }
        let mut state = step(&started, command);
        state.loadouts[0].set_selection(Selection::default());
        state
    }

    #[test]
    fn смена_набора_не_должна_терять_дополнительное_владение_при_переносе() {
        let state = after_multiple_skills();
        assert!(extended_skills(&state));
        let copy = decode(&encode(&state).unwrap()).unwrap();
        assert_eq!(copy.skills.extra_mastery.get(&FOUNDER), Some(&3));
        assert_eq!(copy, state);
    }

    #[test]
    fn v6_не_должна_принимать_дополнительное_владение_после_смены_набора() {
        let mut body = Body::capture(&after_multiple_skills()).unwrap();
        body.atlas = None;
        assert!(read(body, 6).is_err());
    }

    #[test]
    fn ветвь_должна_сохраниться_отдельно_от_пяти_занятых_мест() {
        let row = "[[5,4,5],[6,10,9,5,4]]";
        let choice = serde_json::from_str::<Choice>(row)
            .unwrap()
            .restore()
            .unwrap();
        assert_eq!(choice.ids(), [5, 4, 5]);
        assert_eq!(choice.slots(), [6, 10, 9, 5, 4]);
        assert_eq!(serde_json::to_string(&Choice::from(choice)).unwrap(), row);
    }

    #[test]
    fn явный_избыток_владения_должен_быть_положительным() {
        for invalid in ["0", "null"] {
            let row = format!("[[3,1,3,3],[1,1],{invalid}]");
            assert!(serde_json::from_str::<SavedRecord>(&row).is_err());
        }
    }

    #[test]
    fn длина_набора_должна_быть_ровно_пять_мест() {
        for row in ["[[0,0,0],[0,0,0,0]]", "[[0,0,0],[0,0,0,0,0,0]]"] {
            assert!(serde_json::from_str::<Choice>(row).is_err());
        }
    }

    #[test]
    fn чтение_не_должно_допускать_повтор_через_пустое_место() {
        assert!(Choice::Belt([1, 0, 0], [2, 0, 0, 0, 2]).restore().is_err());
    }

    #[test]
    fn чтение_не_должно_принимать_неизвестный_код_в_конце_набора() {
        assert!(Choice::Belt([0; 3], [0, 0, 0, 0, 11]).restore().is_err());
    }

    #[test]
    fn чтение_не_должно_принимать_лишнюю_запись_стандартного_порядка() {
        assert!(Choice::Belt([1, 1, 0], [1, 2, 7, 0, 0]).restore().is_err());
    }

    #[test]
    fn чтение_не_должно_принимать_расхождение_с_тройкой_в_сохранённом_наборе() {
        let mut state = start();
        state.skills.training = true;
        let mut body = Body::capture(&state).unwrap();
        let Hero(_, _, choices) = &mut body.skills.as_mut().unwrap().2[0];
        choices[1] = Choice::Belt([1, 2, 0], [3, 8, 1, 2, 0]);
        assert!(read(body, 7).is_err());
    }

    #[test]
    fn запись_не_должна_принимать_расхождение_с_первым_пассивным_навыком() {
        let mut state = start();
        state.skills.training = true;
        let mut selection = belt([8, 0, 7, 0, 1]);
        selection.passive = Some(Passive::Momentum);
        state.loadouts[0].set_selection(selection);
        assert!(encode(&state).is_err());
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
            let choice = Choice::Legacy([code; 3]).restore().unwrap();
            assert_eq!(choice.ids(), [code; 3]);
        }
        assert!(Choice::Legacy([255, 0, 0]).restore().is_err());
    }
}
