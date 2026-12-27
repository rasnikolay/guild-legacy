use super::*;
use guild_systems::{drops::atlas_data, grants::Key};
use scenario_tests::{plan_for, starter};

fn grove() -> Scenario {
    Scenario::for_departure(atlas_data::Departure {
        key: Key {
            route: 2,
            difficulty: 0,
            version: 1,
        },
        completed: 0,
        goal: None,
    })
    .unwrap()
    .with_tactics()
}

fn blade(id: u64, group: bool, gloves: bool) -> (Stats, Build) {
    let mut s = state(1);
    equip(
        &mut s,
        ItemDef::Blade,
        8,
        Some(if group {
            Property::Group(3)
        } else {
            Property::Shield(4)
        }),
    );
    if gloves {
        equip(&mut s, ItemDef::Gloves, 1, None);
    }
    let b = Build::from_ids(
        starter(id).1.hero_id,
        if group { [1, 1, 0] } else { [4, 4, 0] },
    );
    (
        stats(s.inventory.equipped(FOUNDER).unwrap(), &s.progress),
        b,
    )
}

#[test]
fn остатки_пяти_целей_должны_совпасть_с_фактическим_уроном_одного_действия() {
    for (gloves, expected) in [(false, [2, 3, 0, 1, 2]), (true, [0, 1, 0, 0, 0])] {
        let team = vec![blade(1, true, gloves)];
        let opening = grove().opening(&team).unwrap()[1];
        let p = plan_for(grove(), 2, team);
        let mut a = p.restore(&p.checkpoint(15)).unwrap();
        assert!(a.volley_hits().is_empty());
        let frame = a.pulse(4).unwrap();
        let hits = a.volley_hits();
        assert_eq!(hits.len(), 5);
        assert!(
            hits.iter()
                .all(|h| h.tick == 16 && h.action_id == hits[0].action_id)
        );
        let wire = json!(opening);
        for (i, hp) in expected.into_iter().enumerate() {
            let id = i as u32 + 1;
            let h = hits.iter().find(|h| h.victim_id == id).unwrap();
            assert_eq!(wire["remaining"][i], json!({"id":id,"hp":hp,"shield":0}));
            assert_eq!((h.hp, h.damage), (hp, [18, 19, 16, 17, 18][i] - hp));
            let e = frame["events"]
                .as_array()
                .unwrap()
                .iter()
                .find(|e| {
                    e["kind"] == "contact" && e["action_id"] == h.action_id && e["victim_id"] == id
                })
                .unwrap();
            assert_eq!(e["damage"], h.damage);
        }
        assert_eq!(a.useful_actions().power_strike, 1);
        assert_eq!(
            a.volley_hits(),
            p.restore(&a.checkpoint()).unwrap().volley_hits()
        );
        assert!(json!(a.checkpoint()).get("volley").is_none());
    }
}

#[test]
fn первый_размах_должен_сохранить_сводку_залпа_и_один_зачёт() {
    let p = plan_for(grove(), 1, vec![blade(1, true, false)]);
    let a = advance(&p, p.start().unwrap(), 77).unwrap();
    let hits = a
        .events
        .iter()
        .filter(|e| e["kind"] == "contact" && e["attack"] == "sweep")
        .map(|e| e["damage"].as_u64().unwrap())
        .collect::<Vec<_>>();
    assert_eq!(hits, [12, 6]);
    assert_eq!(a.state.volley_hits().len(), 2);
    assert_eq!(a.state.useful_actions().sweep, 1);
}

#[test]
fn пробой_должен_учитывать_только_остаток_после_залпа() {
    for group in [true, false] {
        let p = plan_for(grove(), 3, vec![blade(1, group, false)]);
        let mut a = p.start().unwrap();
        a.run(77, None);
        let hit = a.volley_hits()[0];
        assert_eq!((hit.damage, hit.shield_loss, hit.shield), (0, 16, 32));
        assert_eq!(
            a.visible.targets[0].health.shield,
            if group { 24 } else { 12 }
        );
    }
}

fn hard() -> Scenario {
    Scenario::new(
        Key {
            route: 2,
            difficulty: 1,
            version: 6,
        },
        2,
        2,
        2,
        "Пример",
    )
    .unwrap()
}

fn trio() -> Vec<(Stats, Build)> {
    vec![
        blade(1, false, false),
        blade(2, true, false),
        blade(3, true, false),
    ]
}

#[test]
fn новая_сложность_должна_сохранить_состав_и_контакты_первых_залов() {
    for room in [1, 2] {
        let old = plan_for(grove(), room, vec![blade(1, true, false)]);
        let new = plan_for(hard(), room, vec![blade(1, true, false)]);
        assert_eq!(old.setup().unwrap(), new.setup().unwrap());
        assert_eq!(
            advance(&old, old.start().unwrap(), 25).unwrap().events,
            advance(&new, new.start().unwrap(), 25).unwrap().events
        );
        assert!(new.restore(&old.checkpoint(0)).is_err());
    }
    let mut k = hard().key();
    k.version = 1;
    assert!(Scenario::new(k, 2, 2, 2, "Пример").is_err());
}

#[test]
fn второй_контакт_должен_поднять_щит_до_третьего_залпа() {
    let opening = hard().opening(&trio()).unwrap()[2];
    let p = plan_for(hard(), 3, trio());
    let a = advance(&p, p.start().unwrap(), 21).unwrap();
    let boss = &a.state.visible.targets[0];
    assert_eq!((boss.health.hp, boss.health.shield), (60, 36));
    let event = a
        .events
        .iter()
        .position(|e| e["kind"] == "shield_raised")
        .unwrap();
    assert_eq!(a.events[event]["tick"], 20);
    assert!(a.events[event + 1..].iter().all(|e| e["kind"] != "contact"));
    let b = advance(&p, a.state, 4).unwrap();
    assert_eq!(opening.targets, 1);
    assert_eq!(opening.shield, 20);
    for (row, f) in opening
        .remaining
        .iter()
        .flatten()
        .zip(&b.state.visible.targets)
    {
        assert_eq!(
            (row.id, row.hp, row.shield),
            (f.base.id, f.health.hp, f.health.shield)
        );
    }
    let hit = b.state.volley_hits().last().unwrap();
    assert_eq!(
        (hit.tick, hit.damage, hit.shield_loss, hit.shield),
        (24, 0, 16, 20)
    );
    let c = advance(&p, b.state, 52).unwrap();
    assert!(!c.events.iter().any(|e| e["kind"] == "shield_raised"));
    let h = &c.state.visible.heroes[0];
    assert_eq!(
        (h.shield_bonus, h.school_uses, h.interrupted),
        (6, [0, 1], 1)
    );
    let boss = &c.state.visible.targets[0];
    assert_eq!(
        (boss.health.hp, boss.health.shield, boss.max_shield),
        (60, 0, 36)
    );
}

#[test]
fn выбор_размаха_должен_снять_обход_до_контакта() {
    for group in [true, false] {
        let team = vec![blade(1, group, false)];
        let risk = hard().opening(&team).unwrap()[2].risk.unwrap();
        assert_eq!((risk.heavy, risk.back, risk.front), (5, 3, 2));
        let p = plan_for(hard(), 3, team);
        let a = advance(&p, p.start().unwrap(), 93).unwrap();
        let hits = a
            .events
            .iter()
            .filter(|e| e["kind"] == "contact" && e["tick"] == 76)
            .map(|e| json!([e["attack"], e["victim_id"], e["damage"]]))
            .collect::<Vec<_>>();
        assert_eq!(
            json!(hits),
            if group {
                json!([["sweep", 1, 12], ["sweep", 2, 6]])
            } else {
                json!([["basic", 1, 8]])
            }
        );
        let h = &a.state.visible.heroes[0];
        assert_eq!(
            (
                h.damage_taken,
                h.interrupted,
                h.useful.sweep,
                h.school_uses[1]
            ),
            (if group { 2 } else { 5 }, 1, u32::from(group), 0)
        );
        let stagger = a.events.iter().find(|e| e["reason"] == "stagger").unwrap();
        assert_eq!(
            json!([
                stagger["start_tick"],
                stagger["contact_tick"],
                stagger["raw_damage"]
            ]),
            json!([56, 84, 5])
        );
    }
}

#[test]
fn гибель_последних_целей_на_одном_шаге_не_должна_дать_щит() {
    let p = plan_for(hard(), 3, vec![blade(1, true, false)]);
    let (mut setup, shield) = p.setup().unwrap();
    for f in &mut setup.enemies {
        f.hp = 16;
    }
    let a = advance(&p, Arena::from_setup(p.clone(), setup, shield).unwrap(), 17).unwrap();
    assert!(a.result.unwrap().won);
    assert!(!a.events.iter().any(|e| e["kind"] == "shield_raised"));
    assert!(
        a.state
            .visible
            .targets
            .iter()
            .all(|f| f.health.hp == 0 && f.health.shield == 0)
    );
}

#[test]
fn пауза_и_перенос_до_и_после_подъёма_должны_сохранить_порядок_событий() {
    let p = plan_for(hard(), 3, trio());
    for tick in [17, 21] {
        let mut a = p.start().unwrap();
        a.run(tick, None);
        let point: BattleCheckpoint = serde_json::from_value(json!(a.checkpoint())).unwrap();
        let expected = advance(&p, a, 8).unwrap();
        assert_eq!(
            expected
                .events
                .iter()
                .filter(|e| e["kind"] == "shield_raised")
                .count(),
            usize::from(tick == 17)
        );
        for speed in [1, 2, 4] {
            let mut resumed = p.restore(&point).unwrap();
            resumed.pulse(0).unwrap();
            let mut events = vec![];
            for _ in 0..8 / speed {
                events
                    .extend_from_slice(resumed.pulse(speed).unwrap()["events"].as_array().unwrap());
            }
            assert_eq!(events, expected.events);
            assert_eq!(resumed.view(), expected.state.view());
        }
        let mut hidden = p.restore(&point).unwrap();
        hidden.run(8, None);
        assert_eq!(hidden.view(), expected.state.view());
        assert_eq!(hidden.volley_hits(), expected.state.volley_hits());
    }
}

#[test]
fn одинаковая_сумма_атак_должна_учитывать_порядок_мест_в_строю() {
    let mut team = trio();
    let mut s = state(1);
    equip(&mut s, ItemDef::Blade, 9, None);
    equip(&mut s, ItemDef::Gloves, 5, None);
    team[0].0 = stats(s.inventory.equipped(FOUNDER).unwrap(), &s.progress);
    for expected in [(64, 4), (60, 8)] {
        let row = hard().opening(&team).unwrap()[2].remaining[0].unwrap();
        assert_eq!((row.hp, row.shield), expected);
        let mut a = plan_for(hard(), 3, team.clone()).start().unwrap();
        a.run(25, None);
        let actual = a.visible.targets[0].health;
        assert_eq!((actual.hp, actual.shield), expected);
        team.reverse();
    }
}
