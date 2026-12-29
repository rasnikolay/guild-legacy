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

#[test]
fn фон_и_восстановление_должны_сохранить_реальный_блок_и_срок_тяжёлого_удара() {
    use guild_systems::tempo::Playback;
    use scheduler::{Budget, Lane, advance_until_boundary};
    let p = tactical(3);
    let watch = advance(&p, p.start().unwrap(), 53).unwrap();
    let mut hidden = p.start().unwrap();
    let mut budget = Budget::live(16, Playback::BACKGROUND).unwrap();
    let rows = advance_until_boundary(
        &mut [Lane {
            run_id: 3,
            cycle: 1,
            state: &mut hidden,
            budget: &mut budget,
        }],
        None,
    )
    .unwrap();
    assert!(rows[0].events.is_empty());
    let saved = hidden.checkpoint();
    let mut resumed = p.restore(&saved).unwrap();
    let windup = &resumed.view()["windups"][0];
    assert_eq!(windup["start_tick"], 24);
    assert_eq!(windup["contact_tick"], 52);
    resumed.run(21, None);
    assert_eq!(resumed.view(), watch.state.view());
    let heavy = &resumed.view()["heroes"][0]["threat_report"]["heavy"];
    assert_eq!(
        heavy,
        &json!({"contacts":1,"hp_loss":5,"blocked":1,"interrupted":0})
    );
}

#[test]
fn отменённая_угроза_не_должна_войти_в_полученный_урон_или_блок() {
    let mut arena = tactical(1).start().unwrap();
    arena.run(29, None);
    let report = &arena.view()["heroes"][0]["threat_report"];
    assert_eq!(
        report["heavy"],
        json!({"contacts":0,"hp_loss":0,"blocked":0,"interrupted":1})
    );
    assert_eq!(report["pressure"]["hp_loss"], 4);
    assert!(report["fatal"].is_null());
}

#[test]
fn совпавшие_удары_не_должны_переписать_причину_гибели_или_отменить_ответ() {
    let p = tactical(1);
    let setup = Setup {
        hero_hp: 1,
        enemies: vec![
            Enemy {
                id: 4,
                hp: 40,
                damage: 12,
            },
            Enemy {
                id: 1,
                hp: 40,
                damage: 12,
            },
        ],
    };
    let frame = advance(&p, Arena::from_setup(p.clone(), setup, 0).unwrap(), 17).unwrap();
    let report = &frame.state.view()["heroes"][0]["threat_report"];
    assert_eq!(report["fatal"]["actor_id"], 1);
    assert_eq!(report["fatal"]["tick"], 16);
    assert_eq!(
        report["pressure"]["hp_loss"],
        frame.result.unwrap().damage_taken
    );
    assert_eq!(report["pressure"]["blocked"], 1);
    assert_eq!(
        frame
            .events
            .iter()
            .filter(|e| e["kind"] == "contact")
            .count(),
        4
    );
    assert_eq!(
        frame
            .events
            .iter()
            .filter(|e| e["kind"] == "finished")
            .count(),
        1
    );
    assert_eq!(frame.events.last().unwrap()["kind"], "finished");
}

#[test]
fn перехват_должен_выбирать_сильнейший_достижимый_замах_без_отмены_равного_контакта() {
    fn threat(actor: u32, tick: u64, damage: u32) -> Clock {
        let mut clock = Clock::new(actor, 44);
        let intent = Intent {
            threat: Threat::Heavy,
            phase: "opening",
            damage,
        };
        clock.start(tick, actor.into(), Move::Counter, vec![0], Some(intent));
        clock
    }
    // Ответ на шаге 12 попадёт на 28-м. Первый удар уже неизбежен.
    let mut clocks = [threat(1, 0, 9), threat(2, 3, 4), threat(3, 5, 6)];
    assert_eq!(tactics::intercept(&clocks, 12), Some(3));
    clocks.reverse();
    assert_eq!(tactics::intercept(&clocks, 12), Some(3));
    assert_eq!(tactics::intercept(&clocks, 17), None);
}
