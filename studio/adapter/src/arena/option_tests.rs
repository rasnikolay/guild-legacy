use super::*;
use preview_tests::{early, example};

fn reserve(room: u8, sweep: bool) -> Plan {
    example(room, vec![early(1, sweep)])
        .with_reserves(vec![(
            FOUNDER,
            if sweep {
                Secondary::BraceHit
            } else {
                Secondary::Sweep
            },
        )])
        .unwrap()
}

#[test]
fn резерв_должен_заменять_обычную_атаку_без_расхода_готовности() {
    let mut first = approach_tests::member(1, 12);
    first.1.secondary = Some(Secondary::Sweep);
    let p = scenario_tests::plan_for(approach_tests::data(8), 3, vec![first])
        .with_reserves(vec![(FOUNDER, Secondary::BraceHit)])
        .unwrap();
    let a = advance(&p, p.start().unwrap(), 83).unwrap();
    let h = &a.state.visible.heroes[0];
    assert_eq!(
        (h.secondary_until, h.useful.brace_hit, h.interrupted),
        (0, 1, 1)
    );
    let event = a
        .events
        .iter()
        .find(|e| e["kind"] == "contact" && e["tick"] == 76)
        .unwrap();
    assert_eq!(
        json!([event["attack"], event["slot"]]),
        json!(["brace_hit", "reserve"])
    );
    let mut hero = h.clone();
    assert!(
        hero.choose(&a.state.visible.targets, 120, &mut Default::default())
            .0
            == Move::Basic
    );
}

#[test]
fn резервный_размах_должен_оставить_один_зачёт_на_два_контакта() {
    let p = reserve(1, false);
    let a = advance(&p, p.start().unwrap(), 137).unwrap();
    let h = &a.state.visible.heroes[0];
    assert_eq!(
        (
            h.secondary_until,
            h.useful.brace_hit,
            h.useful.sweep,
            h.brace_blocked
        ),
        (150, 1, 1, 2)
    );
    let hits = a
        .events
        .iter()
        .filter(|e| e["slot"] == "reserve" && e["kind"] == "contact")
        .collect::<Vec<_>>();
    assert_eq!(hits.len(), 2);
    assert_eq!(hits[0]["action_id"], hits[1]["action_id"]);
    assert_eq!(
        json!([hits[0]["tick"], hits[0]["damage"], hits[1]["damage"]]),
        json!([136, 11, 5])
    );
}

#[test]
fn прежняя_точка_и_дублированный_приём_не_должны_разрешать_резерв() {
    let old = example(1, vec![early(1, false)]);
    assert!(json!(old.checkpoint(0)).get("reserve_by_hero").is_none());
    assert!(reserve(1, false).restore(&old.checkpoint(0)).is_err());
    assert!(
        old.with_reserves(vec![(FOUNDER, Secondary::BraceHit)])
            .is_err()
    );
}

#[test]
fn пауза_и_перенос_до_резерва_и_в_замахе_должны_сохранить_события() {
    let p = reserve(1, false);
    let mut a = p.start().unwrap();
    a.run(119, None);
    let expected = advance(&p, a, 20).unwrap();
    let mut a = p.restore(&p.checkpoint(119)).unwrap();
    a.pulse(0).unwrap();
    let first = advance(&p, a, 8).unwrap();
    assert_eq!(
        first.state.view()["windups"]
            .as_array()
            .unwrap()
            .iter()
            .find(|e| e["actor_id"] == 0)
            .unwrap()["slot"],
        "reserve"
    );
    let checkpoint = serde_json::from_value(json!(first.state.checkpoint())).unwrap();
    let mut quiet = p.restore(&checkpoint).unwrap();
    quiet.run(12, None);
    assert_eq!(quiet.view(), expected.state.view());
    for speed in [1, 2, 4] {
        let mut a = p.restore(&checkpoint).unwrap();
        let mut events = first.events.clone();
        for _ in 0..12 / speed {
            events.extend_from_slice(a.pulse(speed).unwrap()["events"].as_array().unwrap());
        }
        assert_eq!(events, expected.events);
        assert_eq!(a.view(), quiet.view());
    }
}

#[test]
fn ранний_исход_не_должен_расходовать_резерв() {
    let p = example(1, (1..=3).map(|i| early(i, false)).collect())
        .with_reserves(vec![(FOUNDER, Secondary::Sweep)])
        .unwrap();
    let a = advance(&p, p.start().unwrap(), 25).unwrap();
    assert_eq!(a.state.view()["heroes"][0]["reserve_spent"], false);
    assert_eq!(a.result.unwrap().mastery.sweep, 0);
}
