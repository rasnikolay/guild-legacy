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

fn defense(count: u64) -> Plan {
    let mut team = (1..=count).map(|i| early(i, false)).collect::<Vec<_>>();
    team[0].1.branch = Some(Branch::Defense);
    example(1, team)
        .with_reactions(vec![(FOUNDER, Reaction::Defense)])
        .unwrap()
}

#[test]
fn реакция_должна_требовать_ветвь_и_явный_выбор() {
    let old = example(1, vec![early(1, false)]);
    assert!(json!(old.checkpoint(0)).get("reaction_by_hero").is_none());
    assert!(
        old.with_reactions(vec![(FOUNDER, Reaction::Defense)])
            .is_err()
    );
    let mut team = early(1, false);
    team.1.branch = Some(Branch::Defense);
    assert!(
        example(1, vec![team])
            .restore(&defense(1).checkpoint(0))
            .is_err()
    );
}

#[test]
fn размах_должен_один_раз_заменить_вторую_цель_без_смены_основной() {
    let mut first = scenario_tests::starter(1);
    first.1.secondary = Some(Secondary::Sweep);
    first.1.branch = Some(Branch::Assault);
    let p = example(2, vec![first])
        .with_reactions(vec![(FOUNDER, Reaction::Assault)])
        .unwrap();
    let mut s = p.start().unwrap().visible;
    let h = &mut s.heroes[0];
    h.selected = 2;
    h.cooldown_until = 180;
    s.targets[3].health.hp = 2;
    s.targets[4].health.hp = 2;
    let mut mark = options::Mark::default();
    assert_eq!(h.choose(&s.targets, 60, &mut mark).1, [2, 4]);
    assert!(mark.assault);
    assert_eq!(h.choose(&s.targets, 150, &mut Default::default()).1, [2, 1]);
}

#[test]
fn два_обхода_на_одном_шаге_должны_разделить_один_оставшийся_заряд() {
    let p = defense(2);
    let mut a = p.start().unwrap();
    let owner = &mut a.visible.heroes[0];
    owner.brace.start(7, true, false);
    owner.receive(2, &mut false, false, false, None, &mut Value::Null);
    assert_eq!(owner.brace.remaining, 1);
    a.visible.heroes[1].hero.hp = 2;
    let clocks = [1, 4].map(|id| {
        let mut c = Clock::new(id, 44);
        c.start(
            0,
            10 + u64::from(id),
            Move::Counter,
            vec![101],
            Some(Intent {
                threat: Threat::Flank,
                damage: 2,
                phase: "opening",
            }),
        );
        c
    });
    a.encounter = Simulation::new(
        Combat {
            unpublished: false,
            state: a.visible.clone(),
            clocks: clocks.into(),
            next_id: 15,
            stats: vec![p.stats.clone(), p.allies[0].stats.clone()],
            varied: true,
            party: true,
            tactical: true,
        },
        17,
    );
    let out = advance(&p, a, 21).unwrap();
    let hits = out
        .events
        .iter()
        .filter(|e| e["kind"] == "contact")
        .collect::<Vec<_>>();
    assert_eq!(hits.len(), 2);
    assert_eq!(
        json!([
            hits[0]["reaction"],
            hits[0]["brace_action_id"],
            hits[0]["brace_actor_id"],
            hits[0]["brace_blocked"]
        ]),
        json!(["defense", 7, 0, 1])
    );
    assert!(hits[1].get("reaction").is_none());
    let h = &out.state.visible.heroes;
    assert_eq!(
        (
            h[0].brace.remaining,
            h[0].useful.brace_hit,
            h[1].useful.brace_hit
        ),
        (0, 1, 0)
    );
    assert_eq!(
        (h[1].damage_taken, h[1].blocked, h[1].brace_blocked),
        (2, 2, 1)
    );
}

#[test]
fn второй_заряд_должен_спасти_союзника_без_нового_зачёта() {
    let mut s = defense(2).start().unwrap().visible;
    s.heroes[0].brace.start(7, true, true);
    s.heroes[0].useful.brace_hit = 1;
    s.heroes[0].receive(3, &mut false, false, false, None, &mut Value::Null);
    s.heroes[1].hero.hp = 2;
    let (victim, ally) = s.defenders(1, true);
    victim.receive(3, &mut false, false, true, ally, &mut Value::Null);
    assert_eq!(victim.hero.hp, 1);
    assert_eq!(s.heroes[0].useful.brace_hit, 1);
    assert_eq!(s.heroes[0].brace.remaining, 0);
}

#[test]
fn одиночка_должен_оставить_оба_заряда_себе_даже_в_фоне() {
    let p = defense(1);
    let preview = p.comparison(FOUNDER).unwrap().exchange.unwrap();
    let mut a = p.start().unwrap();
    a.run(87, None);
    let h = &a.visible.heroes[0];
    assert_eq!((h.hero.hp, h.blocked, h.useful.brace_hit), (35, 4, 1));
    assert_eq!((preview.hp_after_pair, preview.blocked), (35, 4));
    assert_eq!(a.view()["heroes"][0]["reaction_spent"], false);
}

#[test]
fn независимые_группы_должны_сохранить_свой_выбор_при_перерыве_и_повторе() {
    use guild_systems::{
        elapsed::{Elapsed, Event},
        tempo::{Playback, Speed},
    };
    use scheduler::fleet::{Fleet, Meta};
    use std::collections::BTreeMap;
    let p = reserve(1, false);
    let q = example(1, vec![early(2, false)]);
    let mut fleet = Fleet::default();
    let mut inputs = BTreeMap::new();
    for (id, plan) in [(1, &p), (2, &q)] {
        fleet
            .insert(id, plan.restore(&plan.checkpoint(119)).unwrap())
            .unwrap();
        inputs.insert(
            id,
            Meta {
                cycle: 2,
                playback: Playback {
                    speed: Speed::Double,
                    paused: false,
                },
                clock: Elapsed::default().propose(9, Event::Enable).next,
                budget: None,
            },
        );
    }
    let slices = fleet.away_slice(10, &inputs, 10).unwrap();
    for (i, plan) in [&p, &q].into_iter().enumerate() {
        let row = &slices[i].row;
        assert!(row.events.is_empty());
        assert_eq!((row.tick, row.remaining_budget.remaining()), (139, 100));
        let next = advance(plan, plan.start().unwrap(), 139).unwrap();
        assert_eq!(fleet.get(row.run_id).unwrap().view(), next.state.view());
        assert_eq!(next.state.useful_actions().sweep, u32::from(i == 0));
    }
}

#[test]
fn резерв_не_должен_расходовать_усиление_обычного_удара() {
    let mut first = early(1, false);
    first.1.secondary = Some(Secondary::Sunder);
    let next = early(2, true);
    let id = next.1.hero_id;
    let p = example(3, vec![first, next])
        .with_specializations(vec![(FOUNDER, Specialization::Relay)])
        .unwrap()
        .with_reserves(vec![(id, Secondary::BraceHit)])
        .unwrap();
    let a = advance(&p, p.start().unwrap(), 85).unwrap();
    let source = a
        .events
        .iter()
        .find(|e| e["relay_actor_id"] == 101)
        .unwrap();
    let hit = a
        .events
        .iter()
        .find(|e| e["kind"] == "contact" && e["slot"] == "reserve")
        .unwrap();
    assert_eq!(hit["tick"], 84);
    assert!(hit.get("relay_damage").is_none());
    assert_eq!(
        a.state.view()["heroes"][1]["relay_action_id"],
        source["action_id"]
    );
}

#[test]
fn обход_до_личного_удара_должен_оставить_первый_заряд_владельцу() {
    let mut s = defense(2).start().unwrap().visible;
    s.heroes[0].brace.start(7, true, true);
    let (victim, ally) = s.defenders(1, true);
    victim.receive(3, &mut false, false, true, ally, &mut Value::Null);
    assert_eq!(s.heroes[0].brace.remaining, 1);
    assert!(s.defenders(1, true).1.is_none());
    let owner = &mut s.heroes[0];
    let (hit, _) = owner.receive(3, &mut false, false, false, None, &mut Value::Null);
    assert_eq!((hit.hp_loss, owner.brace.remaining), (1, 0));
}

#[test]
fn первый_блок_должен_остаться_у_автора_при_передаче_защиты() {
    let mut a = defense(2).start().unwrap();
    let author = a.visible.heroes[0].id();
    let target = a.visible.heroes[1].id();
    let owner = &mut a.visible.heroes[0];
    owner.brace.start(7, true, true);
    owner.brace.tick = 76;
    owner.useful.brace_hit = 1;
    for id in [11, 14] {
        let action = Action {
            id,
            actor: if id == 11 { 1 } else { 4 },
            skill: Move::Counter,
            victims: vec![101],
            contact: 80,
            intent: None,
            mark: Default::default(),
        };
        let (victim, ally) = a.visible.defenders(1, true);
        let (hit, source) = victim.receive(3, &mut false, false, true, ally, &mut Value::Null);
        source.record(&mut a.visible, 1, &action, 3 - hit.hp_loss, hit.hp_loss);
    }
    let b = a.brace_block(author).unwrap();
    assert_eq!(
        (b.action_id, b.counter_id, b.victim_id.0, b.absorbed),
        (7, 11, target, 2)
    );
    assert!(a.brace_block(target).is_none());
    assert_eq!(a.visible.heroes[0].useful.brace_hit, 1);
}
