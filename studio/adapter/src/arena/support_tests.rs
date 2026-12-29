use super::*;
use guild_systems::{
    elapsed::{Elapsed, Event},
    tempo::{Playback, Speed},
};
use scenario_tests::{plan_for, rules, starter};
use scheduler::fleet::{Fleet, Interval, Meta};
use std::collections::BTreeMap;

fn healer(id: u64) -> (Stats, Build) {
    let (stats, b) = starter(id);
    (stats, Build::from_ids(b.hero_id, [5, 0, 0]))
}
fn support(team: Vec<(Stats, Build)>) -> Plan {
    plan_for(rules(5, 0).with_tactics(), 3, team)
}

#[test]
fn только_план_поддержки_должен_получить_версию_восемь() {
    let old = support(vec![starter(1)]);
    let p = support(vec![healer(1)]);
    assert_eq!(old.start().unwrap().view()["rules_version"], 6);
    assert_eq!(p.start().unwrap().view()["rules_version"], 8);
    assert!(old.restore(&p.checkpoint(0)).is_err());
    let mut ally = starter(2);
    ally.1.secondary = Some(Secondary::Cover);
    let id = ally.1.hero_id;
    let team = support(vec![healer(1), ally])
        .with_specializations(vec![(id, Specialization::Rally)])
        .unwrap();
    let view = team.start().unwrap().view();
    assert_eq!(view["rules_version"], 8);
    assert_eq!(view["heroes"][1]["specialization"], "rally");
}

#[test]
fn решение_должно_сохранить_приоритет_усиления_и_готовность_без_ран() {
    let mut s = support(vec![healer(1)]).start().unwrap().visible;
    s.heroes[0].hero.hp -= 3;
    assert!(s.prepare_mend(0, 0).is_none());
    assert!(s.heroes[0].prepare(&s.targets, 0).0 == Move::Power);
    s.heroes[0].hero.hp += 1;
    assert!(s.prepare_mend(0, 60).is_none());
    assert!(s.heroes[0].prepare(&s.targets, 60).0 == Move::Basic);
    assert_eq!(s.heroes[0].secondary_until, 0);
    s.heroes[0].hero.hp -= 1;
    assert_eq!(s.prepare_mend(0, 120).unwrap().1, [0]);
    assert_eq!(s.heroes[0].secondary_until, 210);
}

#[test]
fn выбор_должен_учитывать_долю_здоровья_затем_место() {
    let mut second = starter(2);
    second.1.passive = Some(Passive::Vigor);
    let mut s = support(vec![healer(1), second, starter(3)])
        .start()
        .unwrap()
        .visible;
    s.heroes[0].hero.hp = 24;
    s.heroes[1].hero.hp = 28;
    s.heroes[2].hero.hp = 0;
    s.heroes[0].cooldown_until = 180;
    let mut lower = s.clone();
    lower.heroes[1].hero.hp = 27;
    assert_eq!(lower.prepare_mend(0, 60).unwrap().1, [101]);
    assert_eq!(s.prepare_mend(0, 60).unwrap().1, [0]);
}

// Ровно один набор совпавших контактов. В обычном строю замахи разнесены.
fn contacts(hp: [u32; 2], moves: &[(u32, Move, u32)], last_hp: u32) -> Advance {
    let p = support(vec![healer(1), healer(2)]);
    let mut a = p.start().unwrap();
    for (h, left) in a.visible.heroes.iter_mut().zip(hp) {
        h.hero.hp = left;
    }
    a.visible.targets[0].health = Target {
        shield: 0,
        hp: last_hp,
    };
    let clocks = moves
        .iter()
        .enumerate()
        .map(|(i, &(actor, skill, target))| {
            let mut clock = Clock::new(actor, 44);
            clock.start(0, i as u64 + 1, skill, vec![target], None);
            clock
        })
        .collect();
    a.encounter = Simulation::new(
        Combat {
            unpublished: false,
            state: a.visible.clone(),
            clocks,
            next_id: 10,
            stats: vec![p.stats.clone(), p.allies[0].stats.clone()],
            varied: true,
            party: true,
            tactical: true,
        },
        17,
    );
    advance(&p, a, 17).unwrap()
}

#[test]
fn два_лекаря_должны_вернуть_только_три_и_один_зачёт() {
    let a = contacts([27, 30], &[(0, Move::Mend, 0), (101, Move::Mend, 0)], 30);
    assert_eq!(a.events[0]["restored"], 3);
    assert_eq!(a.events[1]["restored"], 0);
    assert_eq!(a.events[1]["reason"], "full_hp");
    assert_eq!(
        a.state.visible.heroes[0].healing,
        Healing {
            given: 3,
            received: 3,
            uses: 1,
            mastery: 1
        }
    );
    assert_eq!(a.state.visible.heroes[1].healing, Healing::default());
    let first = a.state.visible.heroes[0].facts.best_heal.unwrap();
    assert_eq!((first.action_id, first.total()), (1, 3));
    assert!(a.state.visible.heroes[1].facts.best_heal.is_none());
}

#[test]
fn гибель_цели_в_момент_контакта_не_должна_перенести_лечение() {
    let a = contacts([3, 24], &[(1, Move::Counter, 0), (101, Move::Mend, 0)], 30);
    assert_eq!(a.events[1]["reason"], "target_unavailable");
    assert_eq!(a.state.visible.heroes[0].hero.hp, 0);
    assert_eq!(a.state.visible.heroes[1].hero.hp, 24);
}

#[test]
fn погибший_на_этом_шаге_лекарь_не_должен_лечить() {
    let a = contacts([3, 24], &[(1, Move::Counter, 0), (0, Move::Mend, 101)], 30);
    assert_eq!(a.events[1]["reason"], "death");
    assert_eq!(a.state.visible.heroes[1].hero.hp, 24);
}

#[test]
fn последний_удар_должен_отменить_лечение_до_единственного_итога() {
    let mut a = contacts([27, 30], &[(0, Move::Mend, 0), (101, Move::Basic, 1)], 1);
    assert_eq!(
        a.events
            .iter()
            .map(|e| e["kind"].as_str().unwrap())
            .collect::<Vec<_>>(),
        ["contact", "heal", "finished"]
    );
    assert_eq!(a.events[1]["reason"], "finished");
    let report = a.result.unwrap();
    assert_eq!(report.healing, Healing::default());
    assert!(json!(report).get("healing").is_none());
    assert_eq!(a.state.run(4, None), 0);
    assert_eq!(a.state.report(), Some(report));
}

#[test]
fn самолечение_должно_сохранить_фактические_потери_и_вклад_после_загрузки() {
    let p = support(vec![healer(1)]);
    let mut a = p.start().unwrap();
    a.run(72, None);
    let saved: BattleCheckpoint = serde_json::from_value(json!(a.checkpoint())).unwrap();
    let windup = &a.view()["windups"][0];
    assert_eq!(windup["attack"], "mend");
    assert_eq!(windup["victim_ids"], json!([0]));
    let next = advance(&p, p.restore(&saved).unwrap(), 5).unwrap();
    assert_eq!(next.events, advance(&p, a, 5).unwrap().events);
    let event = next.events.iter().find(|e| e["kind"] == "heal").unwrap();
    assert_eq!(event["action_id"], windup["action_id"]);
    assert_eq!(event["restored"], 5);
    let h = &next.state.visible.heroes[0];
    let row = h.report(false, 77);
    assert_eq!(row.damage_taken, 5);
    assert_eq!(
        row.hero_hp + row.damage_taken,
        h.hero_max + row.healing.received
    );
    assert_eq!(row.healing.given, 5);
    assert_eq!(row.healing.uses, 1);
    assert_eq!(row.useful.counts(), [0, 1, 0, 0]);
    assert_eq!(
        next.state.view()["heroes"][0]["threat_report"]["heavy"]["hp_loss"],
        5
    );
}

#[test]
fn порции_двух_походов_должны_совпасть_с_наблюдением_без_повторного_зачёта() {
    let p = support(vec![healer(1)]);
    let expected = advance(&p, p.start().unwrap(), 120).unwrap().state.view();
    let mut fleet = Fleet::default();
    let mut meta = BTreeMap::new();
    for (id, speed) in [(2, Speed::Quad), (1, Speed::Normal)] {
        fleet.insert(id, p.start().unwrap()).unwrap();
        meta.insert(
            id,
            Meta {
                cycle: 1,
                playback: Playback {
                    speed,
                    paused: false,
                },
                clock: Elapsed::default().propose(9, Event::Enable).next,
                budget: None,
            },
        );
    }
    let rows = fleet.advance(Interval::Live(30), &meta, Some(2)).unwrap();
    assert!(rows[0].events.is_empty());
    assert_eq!(fleet.get(2).unwrap().view(), expected);
    assert_eq!(fleet.get(1).unwrap().tick(), 30);
    let mut away = Fleet::default();
    meta.remove(&2);
    away.insert(1, p.start().unwrap()).unwrap();
    for frames in [60, 12, 48] {
        let slice = away.away_slice(11, &meta, frames).unwrap().remove(0);
        assert!(slice.row.events.is_empty());
        meta.get_mut(&1).unwrap().clock = slice.clock;
        meta.get_mut(&1).unwrap().budget = Some(slice.row.remaining_budget);
        if slice.row.tick == 72 {
            away.clear();
            away.insert(1, p.restore(&slice.row.checkpoint).unwrap())
                .unwrap();
        }
    }
    assert_eq!(away.get(1).unwrap().view(), expected);
    let again = away.away_slice(11, &meta, 1).unwrap().remove(0);
    assert_eq!(again.row.used, 0);
    assert_eq!(away.get(1).unwrap().view(), expected);
}

fn medic() -> Snapshot {
    let (stats, b) = healer(1);
    let doctor = (stats, Build::from_ids(b.hero_id, [5, 0, 5]));
    support(vec![doctor, starter(2), starter(3)])
        .start()
        .unwrap()
        .visible
}

fn locked() -> Action {
    Action {
        id: 7,
        actor: 0,
        skill: Move::Mend,
        victims: vec![101],
        contact: 76,
        intent: None,
        mark: Default::default(),
    }
}

#[test]
fn остаток_должен_дать_вторую_помощь_без_нового_зачёта() {
    let mut s = medic();
    s.heroes[0].hero.hp = 28;
    s.heroes[1].hero.hp = 27;
    s.heroes[2].hero.hp = 26;
    let mut events = Some(vec![]);
    s.mend(&locked(), false, &mut events);
    let rows = events
        .unwrap()
        .into_iter()
        .map(|e| json!([e["action_id"], e["victim_id"], e["restored"], e["hp"]]))
        .collect::<Vec<_>>();
    assert_eq!(rows, [json!([7, 101, 3, 30]), json!([7, 102, 2, 28])]);
    assert_eq!(
        s.heroes[0].healing,
        Healing {
            given: 5,
            received: 0,
            uses: 1,
            mastery: 1
        }
    );
    assert_eq!(s.heroes[1].healing.received, 3);
    assert_eq!(s.heroes[2].healing.received, 2);
}

#[test]
fn полная_основная_цель_не_должна_переносить_замах_на_другую() {
    let mut s = medic();
    s.heroes[2].hero.hp = 20;
    s.mend(&locked(), false, &mut None);
    assert_eq!(s.heroes[2].hero.hp, 20);
    assert_eq!(s.heroes[0].healing, Healing::default());
    assert!(s.heroes[0].facts.best_heal.is_none());
}

#[test]
fn лекарь_должен_сохранить_первое_максимальное_лечение_без_фиктивного_остатка() {
    let mut s = medic();
    for (id, missing) in [(7, 3), (8, 4), (9, 4), (10, 3)] {
        s.heroes[1].hero.hp = 30 - missing;
        s.mend(
            &Action {
                id,
                contact: 76 + 120 * (id - 7),
                ..locked()
            },
            false,
            &mut None,
        );
    }
    let h = &s.heroes[0];
    let best = h.facts.best_heal.unwrap();
    assert_eq!((best.action_id, best.tick, best.total()), (8, 196, 4));
    assert!(best.extra.is_none());
    assert_eq!((h.healing.uses, h.healing.mastery), (4, 3));
    let mut invalid = best;
    invalid.extra = Some(HealTarget {
        restored: 1,
        ..best.primary
    });
    assert!(!invalid.valid());
    invalid.extra = Some(HealTarget {
        hero_id: FOUNDER,
        restored: 2,
    });
    assert!(!invalid.valid());
}

#[test]
fn четвёртое_применение_должно_увеличить_помощь_без_четвёртого_зачёта() {
    let mut s = medic();
    for id in 1..=4 {
        s.heroes[1].hero.hp = 27;
        s.heroes[2].hero.hp = 29;
        s.mend(&Action { id, ..locked() }, false, &mut None);
    }
    assert_eq!(
        s.heroes[0].healing,
        Healing {
            given: 16,
            received: 0,
            uses: 4,
            mastery: 3
        }
    );
}

#[test]
fn помощь_должна_сохранить_союзника_ценой_пропущенного_удара() {
    let mut s = medic();
    s.heroes[1].hero.hp = 3;
    let mut ordinary = s.clone();
    s.mend(&locked(), false, &mut None);
    for team in [&mut s, &mut ordinary] {
        team.heroes[1].receive(6, &mut false, false, false, None, &mut Value::Null);
    }
    assert_eq!(ordinary.heroes[1].hero.hp, 0);
    assert_eq!(s.heroes[1].hero.hp, 2);
    assert_eq!(s.heroes[0].useful.counts(), [0; 4]);
}
