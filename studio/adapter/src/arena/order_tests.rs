use super::*;
use scenario_tests::{plan_for, rules, starter};

fn workshop(room: u8) -> Plan {
    plan_for(rules(4, 0).with_tactics(), room, vec![starter(1)])
}

#[test]
fn добыча_должна_сохранить_боевые_события_и_зафиксировать_отдельную_точку() {
    let plain = workshop(1);
    let p = plain.clone().with_order(Order::Mining).unwrap();
    let a = advance(&plain, plain.start().unwrap(), 19).unwrap();
    let b = advance(&p, p.start().unwrap(), 19).unwrap();
    assert_eq!(a.events, b.events);
    assert!(json!(a.state.checkpoint()).get("order").is_none());
    assert_eq!(b.state.view()["order"], "mining");
    let point: BattleCheckpoint = serde_json::from_value(json!(b.state.checkpoint())).unwrap();
    assert_eq!(point.order(), Some(Order::Mining));
    assert!(plain.restore(&point).is_err());
    assert_eq!(p.restore(&point).unwrap().view(), b.state.view());
}

#[test]
fn заказ_не_должен_принимать_другую_сложность_или_повторный_выбор() {
    let p = plan_for(rules(4, 1).with_tactics(), 1, vec![starter(1)]);
    assert!(p.with_order(Order::Mining).is_err());
    assert!(
        workshop(1)
            .with_order(Order::Mining)
            .unwrap()
            .with_order(Order::Mining)
            .is_err()
    );
}

use guild_systems::{grants::Key, tempo::Playback};
use scheduler::batch::{self, Run};

fn crossing(room: u8) -> Plan {
    let data = Scenario::new(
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
    .unwrap();
    let mut second = starter(2);
    second.1.secondary = Some(Secondary::Sweep);
    second.1.passive = Some(Passive::Vigor);
    plan_for(data, room, vec![starter(1), second])
}

#[test]
fn потеря_охраняемого_не_должна_отменять_победу_или_сбрасываться_в_новом_зале() {
    let p = crossing(1)
        .with_order(Order::Escort {
            hero: FOUNDER,
            failed: false,
        })
        .unwrap();
    let setup = Setup {
        hero_hp: 2,
        enemies: vec![
            Enemy {
                id: 3,
                hp: 13,
                damage: 2,
            },
            Enemy {
                id: 1,
                hp: 13,
                damage: 1,
            },
        ],
    };
    let mut a = Arena::from_setup(p, setup, 0).unwrap();
    assert_eq!(a.view()["protected_actor_id"], 0);
    let run = Run::live(4, 1, &mut a, 43, Playback::BACKGROUND).unwrap();
    let mut row = batch::advance(vec![run], None).unwrap().remove(0);
    assert!(row.member_reports[0].won);
    assert_eq!(row.member_reports[0].hero_hp, 0);
    row.member_reports.reverse();
    let failed = row.escort_failed().unwrap().unwrap();
    assert!(failed);
    let next = crossing(2)
        .with_order(Order::Escort {
            hero: FOUNDER,
            failed,
        })
        .unwrap();
    let b = next.start().unwrap();
    assert!(b.visible.heroes[0].hero.hp > 0);
    assert_eq!(
        next.restore(&b.checkpoint()).unwrap().view()["escort_failed"],
        true
    );
    let fresh = crossing(2)
        .with_order(Order::Escort {
            hero: FOUNDER,
            failed: false,
        })
        .unwrap();
    assert!(fresh.restore(&b.checkpoint()).is_err());
}

#[test]
fn охрана_должна_отклонять_участника_вне_строя() {
    let hero = starter(3).1.hero_id;
    assert!(
        crossing(1)
            .with_order(Order::Escort {
                hero,
                failed: false
            })
            .is_err()
    );
}

#[test]
fn одиночка_должен_охранять_себя_без_раннего_итога() {
    let p = plan_for(crossing(1).scenario.unwrap(), 1, vec![starter(1)])
        .with_order(Order::Escort {
            hero: FOUNDER,
            failed: false,
        })
        .unwrap();
    let mut a = p.start().unwrap();
    let run = Run::live(1, 1, &mut a, 2, Playback::BACKGROUND).unwrap();
    let row = batch::advance(vec![run], None).unwrap().remove(0);
    assert_eq!(row.escort_failed().unwrap(), None);
    assert_eq!(a.view()["protected_hero_id"], FOUNDER.get().to_string());
}

use guild_systems::{
    elapsed::{Elapsed, Event},
    tempo::Speed,
};
use scheduler::fleet::{Fleet, Interval, Meta};
use std::collections::BTreeMap;

fn fast_party() -> Plan {
    let mut s = state(3);
    equip(&mut s, ItemDef::Blade, 9, None);
    equip(&mut s, ItemDef::Gloves, 5, None);
    let members = (1..=3)
        .map(|id| {
            (
                stats(s.inventory.equipped(FOUNDER).unwrap(), &s.progress),
                starter(id).1,
            )
        })
        .collect();
    plan_for(rules(4, 0).with_tactics(), 3, members)
        .with_order(Order::Blueprint)
        .unwrap()
}

fn meta(speed: Speed) -> Meta {
    Meta {
        cycle: 1,
        playback: Playback {
            speed,
            paused: false,
        },
        clock: Elapsed::default(),
        budget: None,
    }
}

#[test]
fn добавка_должна_начаться_после_победы_отдельно_от_обычной_встречи() {
    let p = fast_party();
    let mut ordinary = p.start().unwrap();
    assert!(ordinary.bonus_plan().is_err());
    ordinary.run(25, None);
    let next = ordinary.bonus_plan().unwrap();
    assert_eq!(next, p.clone().bonus().unwrap());
    assert!(next.clone().bonus().is_err());
    assert!(next.restore(&ordinary.checkpoint()).is_err());
    assert_eq!(ordinary.report().unwrap().mastery.power_strike, 1);
    let bonus = next.start().unwrap();
    let view = bonus.view();
    assert_eq!(view["bonus"], true);
    assert_eq!(view["room"], BONUS_ROOM);
    assert_eq!(view["targets"][0]["shield"], 32);
    assert_eq!(view["targets"][0]["hp"], 48);
    assert_eq!(bonus.visible.targets[0].base.damage, 4);
    assert!(bonus.checkpoint().is_bonus());
    assert!(p.restore(&bonus.checkpoint()).is_err());
}

#[test]
fn добавка_должна_сохранить_свой_темп_и_не_давать_мастерство_второй_раз() {
    let p = fast_party().bonus().unwrap();
    let mut fleet = Fleet::default();
    fleet.insert(2, p.start().unwrap()).unwrap();
    fleet.insert(1, workshop(1).start().unwrap()).unwrap();
    let meta = BTreeMap::from([(1, meta(Speed::Normal)), (2, meta(Speed::Quad))]);
    let rows = fleet.advance(Interval::Live(7), &meta, None).unwrap();
    assert_eq!(
        (
            rows[0].tick,
            rows[1].tick,
            rows[1].remaining_budget.remaining()
        ),
        (6, 25, 3)
    );
    assert!(rows[1].checkpoint.is_bonus());
    assert!(rows[1].events.is_empty());
    assert_eq!(rows[1].member_reports.len(), 3);
    for row in &rows[1].member_reports {
        assert!(row.won);
        assert_eq!(row.mastery, Uses::default());
        assert_eq!(row.school_mastery, [0, 0]);
        assert_eq!(row.healing.mastery, 0);
    }
    let mut resumed = p.restore(&rows[1].checkpoint).unwrap();
    let duplicate = Run::resume(2, 1, &mut resumed, rows[1].remaining_budget);
    assert!(
        batch::advance(vec![duplicate], None).unwrap()[0]
            .member_reports
            .is_empty()
    );
}

#[test]
fn добавка_должна_восстановить_замах_и_выбор_поддержки() {
    let mut members = vec![starter(1), starter(2)];
    members[0].1.secondary = Some(Secondary::Mend);
    members[1].1.secondary = Some(Secondary::Sunder);
    let id = members[1].1.hero_id;
    let p = plan_for(rules(4, 0).with_tactics(), 3, members)
        .with_specializations(vec![(id, Specialization::Relay)])
        .unwrap()
        .with_order(Order::Blueprint)
        .unwrap()
        .bonus()
        .unwrap();
    let mut a = p.start().unwrap();
    a.run(12, None);
    let point: BattleCheckpoint = serde_json::from_value(json!(a.checkpoint())).unwrap();
    let restored = p.restore(&point).unwrap();
    let first = advance(&p, a, 9).unwrap();
    let second = advance(&p, restored, 9).unwrap();
    assert_eq!(first.events, second.events);
    assert_eq!(first.state.view(), second.state.view());
    assert_eq!(first.state.view()["heroes"][1]["specialization"], "relay");
    assert_eq!(
        first.state.view()["heroes"][0]["mastery"]["power_strike"],
        0
    );
}

#[test]
fn перерыв_не_должен_продвинуть_заказ_на_чертёж_даже_из_остатка() {
    let mut fleet = Fleet::default();
    fleet.insert(1, workshop(1).start().unwrap()).unwrap();
    fleet
        .insert(2, fast_party().bonus().unwrap().start().unwrap())
        .unwrap();
    let mut m = meta(Speed::Normal);
    m.clock = Elapsed::default().propose(9, Event::Enable).next;
    let mut lanes = BTreeMap::from([(1, m), (2, m)]);
    assert!(fleet.away_slice(10, &lanes, 1).is_err());
    for x in lanes.values_mut() {
        x.clock = x.clock.propose(10, Event::Continue).next;
        x.budget = Some(scheduler::Budget::restore(Some(9), 1, 60, 30).unwrap());
    }
    assert!(fleet.advance(Interval::Resume, &lanes, None).is_err());
    assert_eq!(fleet.get(1).unwrap().tick(), 0);
    assert_eq!(fleet.get(2).unwrap().tick(), 0);
}

#[test]
fn оплаченная_встреча_должна_восстановить_название_из_своей_точки() {
    let p = workshop(3)
        .with_order(Order::Blueprint)
        .unwrap()
        .bonus()
        .unwrap();
    let stamp: BattleCheckpoint = serde_json::from_value(json!(p.checkpoint(0))).unwrap();
    let key = Key {
        route: 4,
        difficulty: 0,
        version: 2,
    };
    let historical = Scenario::for_bonus(&stamp, key).unwrap();
    let next = plan_for(historical, 3, vec![starter(1)])
        .with_order(Order::Blueprint)
        .unwrap()
        .bonus()
        .unwrap();
    assert_eq!(next.checkpoint(0), stamp);
    assert_eq!(next.restore(&stamp).unwrap().plan.title(), "Пример");
}

#[test]
fn другая_квитанция_не_должна_подменять_сценарий_добавки() {
    let p = workshop(3)
        .with_order(Order::Blueprint)
        .unwrap()
        .bonus()
        .unwrap();
    let key = Key {
        route: 4,
        difficulty: 0,
        version: 2,
    };
    assert!(Scenario::for_bonus(&p.checkpoint(0), Key { version: 3, ..key }).is_err());
    assert!(Scenario::for_bonus(&workshop(3).checkpoint(0), key).is_err());
    let mut stamp = json!(p.checkpoint(0));
    stamp["scenario"]["scene_id"] = 3.into();
    assert!(Scenario::for_bonus(&serde_json::from_value(stamp).unwrap(), key).is_err());
}
