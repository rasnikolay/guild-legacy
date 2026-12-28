use super::*;
use guild_systems::grants::Key;
use scenario_tests::{plan_for, starter};

pub(super) fn data(route: u8) -> Scenario {
    Scenario::new(
        Key {
            route,
            difficulty: 0,
            version: 5,
        },
        14,
        route,
        route,
        "Пример",
    )
    .unwrap()
}
pub(super) fn member(id: u64, attack: u32) -> (Stats, Build) {
    let mut s = state(1);
    if attack == 12 {
        equip(&mut s, ItemDef::Blade, 9, None);
        equip(&mut s, ItemDef::Gloves, 1, None);
        for slot in [
            guild_systems::inventory::Slot::Blade,
            guild_systems::inventory::Slot::Gloves,
        ] {
            let item = s
                .inventory
                .equipped(FOUNDER)
                .unwrap()
                .get(slot)
                .unwrap()
                .id();
            s.inventory.sharpen(item).unwrap();
        }
        equip(&mut s, ItemDef::Chest, 3, None);
        equip(&mut s, ItemDef::Boots, 3, None);
    } else {
        equip(&mut s, ItemDef::Blade, attack, None);
    }
    let mut b = starter(id).1;
    b.secondary = Some(Secondary::BraceHit);
    (
        stats(s.inventory.equipped(FOUNDER).unwrap(), &s.progress),
        b,
    )
}

#[test]
fn первый_замах_должен_совпасть_с_прогнозом_даже_при_смене_фазы() {
    let team = vec![member(1, 12), member(2, 8), member(3, 8)];
    let rows = data(8).opening(&team).unwrap();
    assert_eq!(
        rows[0].risk,
        Some(OpeningRisk {
            front: 2,
            back: 6,
            heavy: 0
        })
    );
    assert_eq!(rows[1].targets, 0);
    assert_eq!(rows[1].risk, Some(OpeningRisk::default()));
    let p = plan_for(data(8), 1, team);
    let a = advance(&p, p.start().unwrap(), 55).unwrap();
    let hits = a
        .events
        .iter()
        .filter(|e| e["kind"] == "contact" && e["attack"] == "counter")
        .map(|e| json!([e["start_tick"], e["tick"], e["victim_id"], e["damage"]]))
        .collect::<Vec<_>>();
    assert_eq!(hits, [json!([26, 46, 102, 6]), json!([38, 54, 0, 2])]);
}

#[test]
fn совпавшие_удары_должны_снимать_семь_или_пять_у_переднего() {
    for passive in [None, Some(Passive::FormationGuard)] {
        let mut h = member(1, 12);
        h.1.passive = passive;
        let team = vec![h, member(2, 8), member(3, 8)];
        assert_eq!(data(9).opening(&team).unwrap()[0].risk.unwrap().front, 8);
        let p = plan_for(data(9), 1, team);
        let mut a = p.start().unwrap();
        a.run(41, None);
        assert_eq!(
            a.visible.heroes[0].damage_taken,
            if passive.is_none() { 7 } else { 5 }
        );
        assert_eq!(a.visible.heroes[1].damage_taken, 0);
    }
}

#[test]
fn снятие_щита_должно_дать_единственный_тяжёлый_замах_даже_после_срыва() {
    let team = vec![member(1, 12)];
    let forecast = data(8).opening(&team).unwrap()[2];
    assert_eq!((forecast.shield, forecast.risk.unwrap().front), (0, 5));
    let p = plan_for(data(8), 3, team);
    let a = advance(&p, p.start().unwrap(), 133).unwrap();
    let attacks = a
        .events
        .iter()
        .filter(|e| e["kind"] == "started" && e["attack"] == "counter")
        .collect::<Vec<_>>();
    assert_eq!(attacks.len(), 3);
    assert_eq!(attacks[0]["contact_tick"], 16);
    assert_eq!(attacks[1]["threat"], "heavy");
    assert_eq!(attacks[1]["raw_damage"], 7);
    assert!((84..=88).contains(&attacks[1]["contact_tick"].as_u64().unwrap()));
    assert_eq!(attacks[2]["contact_tick"], 132);
    assert_eq!(attacks[2]["threat"], "pressure");
    let e = a
        .events
        .iter()
        .find(|e| e["kind"] == "interrupted")
        .unwrap();
    assert_eq!(
        json!([e["tick"], e["by_actor_id"], e["reason"]]),
        json!([76, 0, "stagger"])
    );
    let h = &a.state.visible.heroes[0];
    assert_eq!(
        (h.damage_taken, h.brace_blocked, h.useful.brace_hit),
        (8, 2, 1)
    );
}

#[test]
fn лечение_вместо_удара_должно_пропустить_шесть_после_защиты() {
    let mut h = member(1, 12);
    h.1.secondary = Some(Secondary::Mend);
    let p = plan_for(data(9), 3, vec![h]);
    let mut a = p.start().unwrap();
    a.run(89, None);
    let h = &a.visible.heroes[0];
    assert_eq!(
        (h.healing.given, h.damage_taken, h.blocked, h.interrupted),
        (5, 11, 1, 0)
    );
}

#[test]
fn запоздалое_снятие_щита_должно_сохранить_объявленный_удар() {
    let p = plan_for(data(9), 3, vec![member(1, 8)]);
    let a = advance(&p, p.start().unwrap(), 134).unwrap();
    let started = a
        .events
        .iter()
        .filter(|e| e["kind"] == "started" && e["attack"] == "counter")
        .map(|e| e["threat"].as_str().unwrap())
        .collect::<Vec<_>>();
    assert_eq!(started, ["pressure", "pressure", "heavy"]);
}

fn paired_roles(room: u8, front: Secondary) -> Plan {
    use guild_systems::formation::{Formation, Roster};
    let mut a = member(1, 12);
    let mut b = member(2, 8);
    a.1.secondary = Some(front);
    b.1.secondary = Some(Secondary::Mend);
    b.1.branch = Some(Branch::Medic);
    let ids = [a.1.hero_id, b.1.hero_id];
    let formation = Formation::restore(
        [Some(ids[0]), None, Some(ids[1]), None, None],
        Roster {
            available: &ids,
            limit: 3,
        },
    )
    .unwrap();
    Plan::with_scenario(data(8), room, 57, &formation, vec![a, b]).unwrap()
}

#[test]
fn тыловой_лекарь_должен_получить_одно_применение_при_одном_и_двух_адресатах() {
    for front in [Secondary::Mend, Secondary::BraceHit] {
        let p = paired_roles(1, front);
        let a = advance(&p, p.start().unwrap(), 85).unwrap();
        let heroes = &a.state.visible.heroes;
        assert_eq!((heroes[0].hero_max, heroes[1].hero_max), (36, 30));
        let best = heroes[1].facts.best_heal.unwrap();
        let rear = a
            .events
            .iter()
            .filter(|e| e["kind"] == "heal" && e["actor_id"] == 101)
            .map(|e| {
                assert_eq!(e["action_id"], best.action_id);
                json!([e["tick"], e["victim_id"], e["restored"]])
            })
            .collect::<Vec<_>>();
        assert_eq!((heroes[1].healing.uses, heroes[1].healing.mastery), (1, 1));
        assert_eq!(best.primary.hero_id, heroes[1].id());
        if front == Secondary::Mend {
            let first = heroes[0].facts.best_heal.unwrap();
            assert_eq!(
                (first.tick, first.primary.hero_id, first.total()),
                (76, heroes[1].id(), 5)
            );
            assert_ne!(first.action_id, best.action_id);
            assert_eq!(rear, [json!([84, 101, 1]), json!([84, 0, 2])]);
            assert_eq!(best.extra.unwrap().hero_id, heroes[0].id());
            assert_eq!(best.total(), 3);
        } else {
            assert!(heroes[0].facts.best_heal.is_none());
            assert_eq!(heroes[0].useful.brace_hit, 1);
            assert_eq!(rear, [json!([84, 101, 5])]);
            assert_eq!(best.total(), 5);
            assert!(best.extra.is_none());
        }
    }
}

#[test]
fn срыв_должен_связать_защитный_удар_с_объявленной_угрозой_в_личном_итоге() {
    let p = paired_roles(3, Secondary::BraceHit);
    let mut a = p.start().unwrap();
    let mut events = Vec::new();
    a.run(89, Some(&mut events));
    let fact = a.visible.heroes[0].facts.heavy_stagger.unwrap();
    assert_eq!((fact.tick, fact.by_attack()), (76, "brace_hit"));
    assert!((84..=88).contains(&fact.contact_tick));
    assert!(events.iter().any(|e| e["kind"] == "contact"
        && e["actor_id"] == HERO
        && e["attack"] == fact.by_attack()
        && e["action_id"] == fact.by_action_id
        && e["tick"] == fact.tick));
    assert!(events.iter().any(|e| e["kind"] == "interrupted"
        && e["reason"] == "stagger"
        && e["threat"] == "heavy"
        && e["action_id"] == fact.action_id
        && e["contact_tick"] == fact.contact_tick
        && e["by_actor_id"] == HERO
        && e["by_action_id"] == fact.by_action_id));
    let mut restored = p.restore(&a.checkpoint()).unwrap();
    restored.run(360, None);
    let rows = restored.decision_facts();
    assert_eq!(rows.len(), 2);
    assert_eq!(rows[0].heavy_stagger, Some(fact));
    assert!(rows[1].heavy_stagger.is_none());
    assert!(rows[0].consistent_with(&restored.threat_reports()[0]));
    let mut saved = json!(rows[0]);
    assert_eq!(saved["heavy_stagger"]["by_attack"], "brace_hit");
    assert_eq!(
        serde_json::from_value::<DecisionFacts>(saved.clone()).unwrap(),
        rows[0]
    );
    saved.as_object_mut().unwrap().remove("heavy_stagger");
    assert!(
        serde_json::from_value::<DecisionFacts>(saved)
            .unwrap()
            .heavy_stagger
            .is_none()
    );

    let other = paired_roles(3, Secondary::Mend);
    let mut a = other.start().unwrap();
    a.run(89, None);
    assert!(
        a.visible
            .heroes
            .iter()
            .all(|h| h.facts.heavy_stagger.is_none())
    );
    assert_eq!(a.visible.heroes[0].damage_taken, 11);
}
