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
