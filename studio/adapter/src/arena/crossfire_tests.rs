use super::*;
use guild_systems::{
    elapsed::{Elapsed, Event},
    formation::{Formation, Roster},
    grants::Key,
    tempo::{Playback, Speed},
};
use scenario_tests::starter;
use scheduler::fleet::{Fleet, Meta};
use std::collections::BTreeMap;

fn data() -> Scenario {
    Scenario::new(
        Key {
            route: 7,
            difficulty: 0,
            version: 4,
        },
        13,
        7,
        7,
        "Пример",
    )
    .unwrap()
}
fn team(count: usize, ids: [u8; 3]) -> Vec<(Stats, Build)> {
    let mut members = (1..=count).map(|id| starter(id as u64)).collect::<Vec<_>>();
    members[0].1 = Build::from_ids(FOUNDER, ids);
    members
}
fn plan(room: u8, members: Vec<(Stats, Build)>) -> Plan {
    let ids = members.iter().map(|(_, b)| b.hero_id).collect::<Vec<_>>();
    let mut slots = [None; 5];
    for (&id, slot) in ids.iter().zip([0, 2, 3]) {
        slots[slot] = Some(id);
    }
    let formation = Formation::restore(
        slots,
        Roster {
            available: &ids,
            limit: 3,
        },
    )
    .unwrap();
    Plan::with_scenario(data(), room, 57, &formation, members).unwrap()
}
fn first(plan: &Plan, ticks: u64) -> Advance {
    advance(plan, plan.start().unwrap(), ticks).unwrap()
}

#[test]
fn два_замаха_должны_выбрать_разные_ряды_до_лечения() {
    let p = plan(1, team(2, [5, 0, 0]));
    let a = first(&p, 77);
    let view = a.state.view();
    assert_eq!(view["rules_version"], 8);
    assert_eq!(view["condition"], "crossfire");
    let hits = a
        .events
        .iter()
        .filter(|e| e["kind"] == "contact" && e["attack"] == "counter")
        .map(|e| {
            json!([
                e["actor_id"],
                e["victim_id"],
                e["start_tick"],
                e["tick"],
                e["damage"]
            ])
        })
        .collect::<Vec<_>>();
    assert_eq!(hits, [json!([3, 101, 26, 46, 3]), json!([1, 0, 38, 54, 2])]);
    let heal = a.events.iter().find(|e| e["kind"] == "heal").unwrap();
    assert_eq!(
        json!([heal["tick"], heal["victim_id"], heal["restored"]]),
        json!([76, 101, 3])
    );
    assert_eq!(view["heroes"][0]["hp"], 28);
    assert_eq!(view["heroes"][1]["hp"], 30);
}

#[test]
fn одиночка_должен_вернуть_обе_потери_одним_приёмом() {
    let a = first(&plan(1, team(1, [5, 0, 0])), 77);
    let h = &a.state.visible.heroes[0];
    assert_eq!(
        (
            h.hero.hp,
            h.damage_taken,
            h.healing.received,
            h.healing.uses
        ),
        (30, 5, 5, 1)
    );
}

#[test]
fn лекарь_должен_передать_остаток_переднему_без_второго_зачёта() {
    let a = first(&plan(1, team(3, [5, 0, 5])), 77);
    let rows = a
        .state
        .visible
        .heroes
        .iter()
        .map(|h| (h.hero.hp, h.healing.received, h.healing.uses))
        .collect::<Vec<_>>();
    assert_eq!(rows, [(30, 2, 1), (30, 3, 0), (30, 0, 0)]);
}

#[test]
fn вторая_пара_должна_различать_обычный_блок_пассивку_и_прикрытие() {
    for (ids, loss) in [([0, 0, 0], 3), ([0, 3, 0], 1), ([3, 0, 0], 0)] {
        let a = first(&plan(2, team(1, ids)), 87);
        let h = &a.state.visible.heroes[0];
        assert_eq!((h.damage_taken, h.blocked), (loss, 4 - loss));
        assert_eq!(
            a.events
                .iter()
                .filter(|e| e["kind"] == "contact"
                    && e["attack"] == "counter"
                    && e["start_tick"] == 70
                    && e["tick"] == 86)
                .count(),
            2
        );
    }
}

#[test]
fn финальный_щит_должен_принять_пробой_и_допустить_перехват() {
    let p = plan(3, team(1, [4, 4, 0]))
        .with_specializations(vec![(FOUNDER, Specialization::Relay)])
        .unwrap();
    let a = first(&p, 83);
    assert_eq!(a.state.view()["rules_version"], 7);
    let foe = &a.state.visible.targets[0];
    assert_eq!(
        (foe.health.hp, foe.max_shield, foe.health.shield),
        (42, 38, 21)
    );
    let interrupted = a
        .events
        .iter()
        .find(|e| e["kind"] == "interrupted")
        .unwrap();
    assert_eq!(
        json!([
            interrupted["threat"],
            interrupted["raw_damage"],
            interrupted["contact_tick"],
            interrupted["tick"]
        ]),
        json!(["heavy", 5, 82, 76])
    );
    let h = &a.state.visible.heroes[0];
    assert_eq!((h.shield_bonus, h.interrupted, h.damage_taken), (6, 1, 0));
}

#[test]
fn сильный_залп_должен_завершить_зал_без_фиктивного_лечения() {
    let mut members = team(3, [5, 0, 5]);
    for (stats_value, _) in &mut members {
        let mut s = state(1);
        equip(&mut s, ItemDef::Blade, 8, None);
        *stats_value = stats(s.inventory.equipped(FOUNDER).unwrap(), &s.progress);
    }
    let rows = data().opening(&members).unwrap();
    assert_eq!(
        (rows[0].targets, rows[1].targets, rows[2].shield),
        (0, 0, 0)
    );
    let p = plan(1, members);
    let a = first(&p, 25);
    let r = a.result.unwrap();
    assert!(r.won);
    assert_eq!(r.healing, Healing::default());
    assert!(
        !a.events
            .iter()
            .any(|e| e["attack"] == "counter" || e["kind"] == "heal")
    );
    assert!(advance(&p, a.state, 1).unwrap().result.is_none());
}

#[test]
fn пауза_и_возврат_в_замахе_должны_сохранить_сумму_лечения() {
    let p = plan(1, team(2, [5, 0, 5]));
    let mut a = first(&p, 72).state;
    let point = a.checkpoint();
    let paused = a.pulse(0).unwrap();
    assert_eq!(paused["windups"][0]["attack"], "mend");
    assert_eq!(point, a.checkpoint());
    let expected = advance(&p, a, 5).unwrap();
    let resumed = advance(&p, p.restore(&point).unwrap(), 5).unwrap();
    assert_eq!(resumed.events, expected.events);
    let mut fleet = Fleet::default();
    fleet.insert(1, p.restore(&point).unwrap()).unwrap();
    let meta = BTreeMap::from([(
        1,
        Meta {
            cycle: 2,
            playback: Playback {
                speed: Speed::Normal,
                paused: false,
            },
            clock: Elapsed::default().propose(9, Event::Enable).next,
            budget: None,
        },
    )]);
    let slice = fleet.away_slice(10, &meta, 5).unwrap().remove(0);
    assert!(slice.row.events.is_empty());
    assert_eq!(slice.row.remaining_budget.remaining(), 55);
    assert_eq!(fleet.get(1).unwrap().view(), expected.state.view());
    assert_eq!(
        p.start().unwrap().visible.heroes[0].healing,
        Healing::default()
    );
}
