//! Сопоставимые повторы. Подготовка проходит через начисления ядра,
//! каждый контрольный бой — через Session в отдельном временном профиле.
use guild_studio::{
    domain::{
        campaign::{Command, ENCOUNTERS, FOUNDER, State},
        chapters::Stage,
        inventory::Slot,
        skills::{Action, Plan, Secondary},
    },
    library::Library,
    session::Session,
    store::Store,
};
use serde_json::{Value, json};
use std::num::NonZeroU128;

fn prepared(lessons: [u8; 2]) -> State {
    let mut s = State::new(NonZeroU128::MIN, "r02", "Тест", "Основатель").unwrap();
    for i in 1..=80 {
        if i == 41 {
            s.trails.chapters.advance().unwrap();
        }
        let reward = s.earn_road_with_loot(Stage::new(i).unwrap()).unwrap();
        if let Some(item) = reward.items.first() {
            s.inventory.equip(FOUNDER, item.id).unwrap();
        }
    }
    for (index, n) in lessons.into_iter().enumerate() {
        for _ in 0..n {
            s.train_road(index).unwrap();
        }
    }
    // Первые срабатывания второй строки в кампании 1.
    for n in [50, 60, 60, 60, 70, 80] {
        s.earn_road(Stage::new(n).unwrap()).unwrap();
    }
    s.finish_road_change().unwrap();
    s
}

fn equip(s: &State, family: u8) -> State {
    let mut next = s.clone();
    for item in s.inventory.storage() {
        if item.part().is_some_and(|p| p.family() == family) {
            next = next
                .apply(next.revision, Command::Equip(item.id()))
                .unwrap()
                .unwrap();
        }
    }
    next
}

fn repeat(s: &State, n: u8) -> Value {
    let dir = tempfile::tempdir().unwrap();
    let library = Library::open(dir.path()).unwrap();
    Store::open(&dir.path().join("next-1"))
        .unwrap()
        .initialize(s)
        .unwrap();
    library.select("next-1").unwrap();
    let mut client = Session::open(dir.path()).unwrap();
    let map = client.request(json!({"op":"chapters"}));
    let mut result = client.request(json!({"op":"chapter","key":map["view"]["key"],
        "order":{"kind":"repeat","stage":n,"count":1}}));
    assert_eq!(result["page"], "chapters", "{}", result["error"]);
    result["view"]["receipt"]["last"].take()
}

#[test]
fn первая_пара_должна_ускорить_бой_с_одной_целью_ценой_темпа_против_двух() {
    let ordinary = prepared([2, 0]);
    let pair = equip(&ordinary, 1);
    let times = [&ordinary, &pair].map(|s| {
        [70, 64].map(|n| {
            let battle = repeat(s, n);
            assert_eq!(battle["status"], "win");
            battle["ticks"].as_u64().unwrap()
        })
    });
    assert_eq!(times, [[557, 137], [497, 197]]);
}

#[test]
fn защитный_удар_должен_получить_обычный_бонус_а_начальный_приём_не_должен() {
    let mut s = prepared([2, 0]);
    s = s.apply(s.revision, Command::Begin).unwrap().unwrap();
    for _ in 0..ENCOUNTERS {
        s = s
            .apply(
                s.revision,
                Command::Finish {
                    point: s.active.unwrap(),
                    won: true,
                    steps: 50,
                },
            )
            .unwrap()
            .unwrap();
    }
    for action in [Action::Training, Action::Secondary(Secondary::BraceHit)] {
        let plan = Plan::new(&s, &s.skills, FOUNDER, action).unwrap();
        s = s
            .apply(s.revision, Command::Skill(Box::new(plan)))
            .unwrap()
            .unwrap();
    }
    let hits = [s.clone(), equip(&s, 1)].map(|state| {
        let battle = repeat(&state, 70);
        ["power_strike", "brace_hit", "basic"].map(|kind| {
            battle["events"]
                .as_array()
                .unwrap()
                .iter()
                .find(|e| e["kind"] == "contact" && e["actor_id"] == 0 && e["attack"] == kind)
                .unwrap()["damage"]
                .as_u64()
                .unwrap()
        })
    });
    assert_eq!(hits, [[28, 14, 14], [24, 17, 17]]);
}

#[test]
fn вторая_пара_должна_дать_дожить_до_последнего_удара() {
    let mut s = prepared([1, 4]);
    let id = s
        .inventory
        .equipped(FOUNDER)
        .unwrap()
        .get(Slot::Helm)
        .unwrap()
        .id();
    s = s.apply(s.revision, Command::Unequip(id)).unwrap().unwrap();
    let before = repeat(&s, 80);
    let after = repeat(&equip(&s, 2), 80);
    assert_eq!(before["status"], "fallen");
    assert_eq!(after["status"], "win");
    assert_eq!(before["ticks"], 551);
    assert_eq!(after["ticks"], 557);
}
