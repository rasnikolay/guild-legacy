use super::*;
use scenario_tests::{plan_for, rules, starter};

fn tactical(room: u8) -> Plan {
    plan_for(rules(5, 0).with_tactics(), room, vec![starter(1)])
}

#[test]
fn прежняя_версия_должна_восстановить_замах_без_новых_условий() {
    let old = plan_for(rules(5, 0), 1, vec![starter(1)]);
    let first = advance(&old, old.start().unwrap(), 5).unwrap();
    let point = first.state.checkpoint();
    assert!(tactical(1).restore(&point).is_err());
    let saved = old.restore(&point).unwrap();
    assert_eq!(saved.view(), first.state.view());
    assert!(saved.view()["windups"][0].get("threat").is_none());
}

#[test]
fn готовый_контакт_должен_пройти_а_будущий_прерваться_массовым_ударом() {
    let p = tactical(1);
    let frame = advance(&p, p.start().unwrap(), 17).unwrap();
    let hits: Vec<_> = frame
        .events
        .iter()
        .filter(|e| e["kind"] == "contact")
        .collect();
    assert_eq!(hits.len(), 3);
    assert_eq!(hits[0]["threat"], "pressure");
    assert_eq!(hits[0]["damage"], 4);
    assert_eq!(hits[1]["victim_id"], 2);
    assert_eq!(hits[1]["action_id"], hits[2]["action_id"]);
    let cancel = frame
        .events
        .iter()
        .find(|e| e["kind"] == "interrupted")
        .unwrap();
    assert_eq!(cancel["by_action_id"], hits[1]["action_id"]);
    assert_eq!(cancel["by_actor_id"], 0);
    assert_eq!(cancel["contact_tick"], 28);
    assert_eq!(cancel["raw_damage"], 5);
    assert_eq!(frame.state.view()["windups"], json!([]));
}

#[test]
fn порядок_входных_противников_не_должен_менять_решения_и_контакты() {
    let p = tactical(2);
    let (mut setup, shield) = p.setup().unwrap();
    let reference = advance(&p, p.start().unwrap(), 26).unwrap();
    setup.enemies.reverse();
    let other = advance(&p, Arena::from_setup(p.clone(), setup, shield).unwrap(), 26).unwrap();
    assert_eq!(reference.events, other.events);
    assert_eq!(reference.state.view(), other.state.view());
}

#[test]
fn обход_должен_выбрать_живого_героя_заднего_ряда_независимо_от_порядка() {
    let p = plan_for(
        rules(5, 0).with_tactics(),
        2,
        vec![starter(1), starter(2), starter(3)],
    );
    let mut arena = p.start().unwrap();
    let frame = arena.pulse(4).unwrap();
    assert_eq!(frame["windups"][0]["victim_id"], 0);
    let mut heroes = arena.visible.heroes.clone();
    heroes.reverse();
    let intent = arena.visible.targets[2].intent(false);
    assert_eq!(intent.duration(), 20);
    assert_eq!(intent.victim(&heroes), 102);
    heroes[0].hero.hp = 0;
    heroes[1].hero.hp = 1;
    assert_eq!(intent.victim(&heroes), 101);
}

#[test]
fn потеря_щита_должна_менять_лишь_следующее_решение() {
    let mut arena = tactical(3).start().unwrap();
    let enemy = &mut arena.visible.targets[0];
    let opening = enemy.intent(true);
    enemy.health.shield = 0;
    let next = enemy.intent(true);
    assert_eq!(
        (opening.phase, opening.duration(), opening.damage),
        ("opening", 28, 6)
    );
    assert_eq!(
        (next.phase, next.duration(), next.damage),
        ("last_stand", 16, 4)
    );
}
