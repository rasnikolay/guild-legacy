use super::*;
use fleet::{Fleet, Interval, Meta};
use scenario_tests::{plan_for, rules, starter};
use std::collections::BTreeMap;

fn meta(playback: Playback) -> Meta {
    Meta {
        cycle: 2,
        playback,
        clock: Elapsed::default(),
        budget: None,
    }
}

fn short(hero_hp: u32, members: usize) -> Arena {
    let inputs = (1..=members as u64).map(starter).collect();
    let plan = plan_for(rules(3, 0).with_tactics(), 1, inputs);
    let setup = Setup {
        hero_hp,
        enemies: vec![
            Enemy {
                id: 1,
                hp: 1,
                damage: 5,
            },
            Enemy {
                id: 2,
                hp: 1,
                damage: 2,
            },
        ],
    };
    Arena::from_setup(plan, setup, 0).unwrap()
}

#[test]
fn два_исхода_должны_сохранить_сводки_в_порядке_участников_и_остаток_третьей_группы() {
    let mut fleet = Fleet::default();
    let third = plan_for(rules(4, 0).with_tactics(), 1, vec![starter(3)]);
    fleet.insert(9, short(20, 2)).unwrap();
    fleet.insert(3, third.start().unwrap()).unwrap();
    fleet.insert(1, short(1, 1)).unwrap();
    let mut inputs = BTreeMap::from([
        (9, meta(FAST)),
        (1, meta(FAST)),
        (3, meta(Playback::BACKGROUND)),
    ]);
    let rows = fleet.advance(Interval::Live(10), &inputs, Some(3)).unwrap();
    let outcomes: Vec<_> = rows
        .iter()
        .filter(|row| !row.member_reports.is_empty())
        .map(|r| (r.at, r.run_id, r.member_reports[0].won))
        .collect();
    assert_eq!(outcomes, [(17, 1, false), (17, 9, true)]);
    let fatal = rows[0].threats[0].fatal.as_ref().unwrap();
    assert_eq!(
        (
            fatal.actor_id,
            fatal.tick,
            fatal.threat.as_str(),
            fatal.phase.as_str()
        ),
        (1, 16, "pressure", "opening")
    );
    assert_eq!(rows[2].threats.len(), 2);
    for (r, t) in rows[2].member_reports.iter().zip(&rows[2].threats) {
        assert_eq!(t.pressure.hp_loss, r.damage_taken);
    }
    assert!(rows[0].events.is_empty() && rows[2].events.is_empty());
    let partial = &rows[1];
    assert!(partial.threats.is_empty() && !partial.events.is_empty());
    assert_eq!(
        (partial.tick, partial.remaining_budget.remaining()),
        (8, 12)
    );
    for id in [1, 9] {
        fleet.remove(id).unwrap();
        inputs.remove(&id);
    }
    let m = inputs.get_mut(&3).unwrap();
    m.budget = Some(partial.remaining_budget);
    m.playback = PAUSE;
    assert!(fleet.advance(Interval::Live(1), &inputs, None).is_err());
    let resumed = fleet.advance(Interval::Resume, &inputs, None).unwrap();
    assert_eq!((resumed[0].tick, resumed[0].used), (20, 12));
    assert!(fleet.advance(Interval::Resume, &inputs, None).is_err());
    let before = fleet.get(3).unwrap().view();
    fleet.clear();
    assert!(fleet.get(3).is_none());
    fleet
        .insert(3, third.restore(&partial.checkpoint).unwrap())
        .unwrap();
    let retry = fleet.advance(Interval::Resume, &inputs, Some(3)).unwrap();
    assert_eq!(retry[0].checkpoint, resumed[0].checkpoint);
    assert_eq!(fleet.get(3).unwrap().view(), before);
}

#[test]
fn несовпадение_номеров_должно_отклоняться_до_изменения_арен() {
    let mut fleet = Fleet::default();
    fleet.insert(2, plan(1).start().unwrap()).unwrap();
    fleet.insert(5, plan(1).start().unwrap()).unwrap();
    let original = fleet.get(2).unwrap().checkpoint();
    assert!(fleet.insert(2, plan(3).start().unwrap()).is_err());
    for ids in [vec![2], vec![2, 6], vec![2, 5, 7]] {
        let inputs = ids.into_iter().map(|id| (id, meta(FAST))).collect();
        assert!(fleet.advance(Interval::Live(1), &inputs, None).is_err());
    }
    let inputs = BTreeMap::from([(2, meta(FAST)), (5, meta(FAST))]);
    assert!(fleet.advance(Interval::Live(1), &inputs, Some(7)).is_err());
    assert_eq!(fleet.get(2).unwrap().checkpoint(), original);
    assert_eq!(fleet.get(5).unwrap().tick(), 0);
}

#[test]
fn ошибка_остатка_последнего_похода_не_должна_расходовать_первый() {
    let mut fleet = Fleet::default();
    let mut inputs = BTreeMap::new();
    for id in [1, 2] {
        fleet.insert(id, plan(1).start().unwrap()).unwrap();
        inputs.insert(
            id,
            Meta {
                budget: Some(Budget::live(1, FAST).unwrap()),
                ..meta(FAST)
            },
        );
    }
    let mut raw = serde_json::to_value(inputs[&2].budget).unwrap();
    raw["remaining"] = 5.into();
    inputs.get_mut(&2).unwrap().budget = serde_json::from_value(raw).unwrap();
    assert!(fleet.advance(Interval::Resume, &inputs, None).is_err());
    assert_eq!(fleet.get(1).unwrap().tick(), 0);
    inputs.get_mut(&2).unwrap().budget = None;
    assert!(fleet.advance(Interval::Resume, &inputs, None).is_err());
    assert_eq!(fleet.get(1).unwrap().tick(), 0);
}

#[test]
fn пауза_и_перерыв_должны_закрыть_один_интервал_без_повторного_начисления() {
    let mut fleet = Fleet::default();
    fleet.insert(1, short(12, 1)).unwrap();
    fleet.insert(2, plan(2).start().unwrap()).unwrap();
    let mut inputs = BTreeMap::from([(1, meta(FAST)), (2, meta(PAUSE))]);
    let live = fleet.advance(Interval::Live(1), &inputs, Some(1)).unwrap();
    assert_eq!((live[0].tick, live[1].tick), (4, 0));
    for m in inputs.values_mut() {
        m.clock = Elapsed::restore(20, Some(20)).unwrap();
    }
    let away = Interval::Away {
        now: 21,
        event: Event::Continue,
    };
    let rows = fleet.advance(away, &inputs, None).unwrap();
    assert_eq!(
        (rows[0].used, rows[0].remaining_budget.remaining()),
        (13, 227)
    );
    assert_eq!(
        (
            rows[1].tick,
            rows[1].proposal.unwrap().next.confirmed_through()
        ),
        (0, 21)
    );
    fleet.remove(1);
    inputs.remove(&1);
    assert!(fleet.advance(away, &inputs, None).is_err());
    let m = inputs.get_mut(&2).unwrap();
    m.clock = rows[1].proposal.unwrap().next;
    m.playback = FAST;
    let repeated = fleet.advance(away, &inputs, None).unwrap();
    assert_eq!(repeated[0].used, 0);
    let row = fleet.advance(Interval::Live(1), &inputs, Some(2)).unwrap();
    assert_eq!(row[0].tick, 4);
    assert_eq!(fleet.get(2).unwrap().view(), fleet.get(2).unwrap().view());
    assert_eq!(fleet.get(2).unwrap().tick(), 4);
}

#[test]
fn смена_зала_должна_израсходовать_остаток_перерыва_до_нового_темпа() {
    let mut fleet = Fleet::default();
    fleet.insert(1, short(15, 1)).unwrap();
    let clock = Elapsed::restore(4, Some(4)).unwrap();
    let mut inputs = BTreeMap::from([(
        1,
        Meta {
            clock,
            ..meta(FAST)
        },
    )]);
    let rows = fleet
        .advance(
            Interval::Away {
                now: 5,
                event: Event::Stop,
            },
            &inputs,
            None,
        )
        .unwrap();
    let row = &rows[0];
    assert_eq!(row.remaining_budget.remaining(), 223);
    fleet.remove(1);
    fleet
        .insert(1, fixture(&state(1), 20, &[(1, 1)], 0))
        .unwrap();
    inputs.insert(
        1,
        Meta {
            budget: Some(row.remaining_budget),
            clock: row.proposal.unwrap().next,
            ..meta(PAUSE)
        },
    );
    let next = fleet.advance(Interval::Resume, &inputs, None).unwrap();
    assert_eq!(
        (next[0].at, next[0].remaining_budget.remaining()),
        (4 * 240 + 34, 206)
    );
    assert!(next[0].proposal.is_none() && next[0].threats.is_empty());
    let empty = fleet
        .advance(
            Interval::Resume,
            &BTreeMap::from([(
                1,
                Meta {
                    budget: Some(next[0].remaining_budget),
                    ..inputs[&1]
                },
            )]),
            None,
        )
        .unwrap();
    assert!(empty[0].member_reports.is_empty() && empty[0].threats.is_empty());
}

#[test]
fn загрузка_не_должна_принимать_остаток_из_будущей_ревизии_часов() {
    let mut fleet = Fleet::default();
    fleet.insert(3, short(12, 1)).unwrap();
    let clock = Elapsed::restore(9, Some(9)).unwrap();
    let (proposal, budget) = Budget::away(clock, 10, Event::Continue, FAST);
    let mut inputs = BTreeMap::from([(
        3,
        Meta {
            clock,
            budget: Some(budget),
            ..meta(FAST)
        },
    )]);
    assert!(fleet.advance(Interval::Resume, &inputs, None).is_err());
    assert_eq!(fleet.get(3).unwrap().tick(), 0);
    inputs.get_mut(&3).unwrap().clock = proposal.next;
    let rows = fleet.advance(Interval::Resume, &inputs, None).unwrap();
    assert_eq!(rows[0].tick, 17);
    assert!(rows[0].proposal.is_none());
}

#[test]
fn четыре_контакта_должны_сохраниться_при_разной_нарезке_от_15_до_19() {
    let p = plan_for(rules(5, 0), 1, vec![starter(1)]);
    let mut start = p.start().unwrap();
    start.run(15, None);
    let point: BattleCheckpoint = serde_json::from_value(json!(start.checkpoint())).unwrap();
    let expected = advance(&p, start, 4).unwrap();
    let contacts = expected
        .events
        .iter()
        .filter(|e| e["kind"] == "contact")
        .map(|e| json!([e["tick"], e["action_id"], e["actor_id"], e["victim_id"]]))
        .collect::<Vec<_>>();
    assert_eq!(
        json!(contacts),
        json!([[16, 1, 1, 0], [16, 2, 2, 0], [16, 3, 0, 1], [16, 3, 0, 2]])
    );
    assert_eq!(expected.state.useful_actions().power_strike, 1);

    for (speed, chunks) in [
        (Speed::Normal, &[1, 1, 2][..]),
        (Speed::Double, &[1, 1][..]),
        (Speed::Quad, &[1][..]),
    ] {
        let mut fleet = Fleet::default();
        fleet.insert(7, p.restore(&point).unwrap()).unwrap();
        let mut events = Vec::new();
        for &frames in chunks {
            let before = fleet.get(7).unwrap().view();
            let paused = BTreeMap::from([(
                7,
                meta(Playback {
                    speed,
                    paused: true,
                }),
            )]);
            let idle = fleet
                .advance(Interval::Live(3), &paused, Some(7))
                .unwrap()
                .remove(0);
            assert_eq!(idle.used, 0);
            assert!(idle.events.is_empty());
            assert_eq!(fleet.get(7).unwrap().view(), before);

            let running = BTreeMap::from([(
                7,
                meta(Playback {
                    speed,
                    paused: false,
                }),
            )]);
            let row = fleet
                .advance(Interval::Live(frames), &running, Some(7))
                .unwrap()
                .remove(0);
            assert!(row.member_reports.is_empty());
            events.extend(row.events);
        }
        let state = fleet.get(7).unwrap();
        assert_eq!(state.tick(), 19);
        assert_eq!(events, expected.events);
        assert_eq!(state.view(), expected.state.view());
        assert_eq!(state.checkpoint(), expected.state.checkpoint());
    }
}

#[test]
fn возврат_перед_выдачей_должен_сохранить_последний_шаг_и_паузу_соседа() {
    use guild_systems::drops::atlas_data;
    let data = Scenario::for_departure(atlas_data::Departure {
        key: atlas_data::latest(0, 0).unwrap(),
        completed: 1,
        goal: None,
    })
    .unwrap()
    .with_tactics();
    let mut s = state(1);
    equip(&mut s, ItemDef::Blade, 8, Some(Property::Group(3)));
    let hero = (
        stats(s.inventory.equipped(FOUNDER).unwrap(), &s.progress),
        starter(1).1,
    );
    let plans = [
        plan_for(data.clone(), 3, vec![hero]),
        plan_for(data, 1, vec![starter(2)]),
    ];
    let normal = Playback {
        speed: Speed::Normal,
        paused: false,
    };
    let mut inputs = BTreeMap::from([(1, meta(normal)), (2, meta(normal))]);
    let mut fleet = Fleet::default();
    for (id, p) in [1, 2].into_iter().zip(&plans) {
        fleet.insert(id, p.start().unwrap()).unwrap();
    }
    fleet.advance(Interval::Live(15), &inputs, None).unwrap();
    inputs.get_mut(&2).unwrap().playback.paused = true;
    let before = fleet.advance(Interval::Live(181), &inputs, None).unwrap();
    assert_eq!((before[0].tick, before[1].tick), (196, 15));
    assert!(
        before
            .iter()
            .all(|row| row.member_reports.is_empty() && row.remaining_budget.remaining() == 0)
    );
    let points: Vec<BattleCheckpoint> =
        serde_json::from_value(json!([before[0].checkpoint, before[1].checkpoint])).unwrap();

    // Черновик отклонён целиком. Восстанавливаем обе арены, без такта на входе.
    let discarded = fleet.advance(Interval::Live(1), &inputs, Some(1)).unwrap();
    assert!(discarded[0].member_reports[0].won);
    assert_eq!(
        (discarded[0].room, discarded[0].tick, discarded[0].used),
        (3, 197, 1)
    );
    fleet.clear();
    for (id, p) in [1, 2].into_iter().zip(&plans) {
        let saved = &points[id as usize - 1];
        fleet.insert(id, p.restore(saved).unwrap()).unwrap();
        let a = fleet.get(id).unwrap();
        assert_eq!(a.checkpoint(), *saved);
        assert!(a.result().is_none());
    }
    let retry = fleet.advance(Interval::Live(1), &inputs, None).unwrap();
    assert_eq!(retry[0].member_reports, discarded[0].member_reports);
    assert_eq!(retry[0].threats, discarded[0].threats);
    assert_eq!(retry[0].checkpoint, discarded[0].checkpoint);
    assert_eq!(retry[1].checkpoint, points[1]);
    assert_eq!(retry[1].used, 0);
    assert!(retry[1].member_reports.is_empty());
    assert_eq!(retry[1].activity(true).paused_units, 4);

    // Даже при повторном открытии уже подтверждённого итога нет второго исхода.
    fleet.clear();
    for (row, p) in retry.iter().zip(&plans) {
        fleet
            .insert(row.run_id, p.restore(&row.checkpoint).unwrap())
            .unwrap();
    }
    let after = fleet.advance(Interval::Live(1), &inputs, None).unwrap();
    assert!(
        after
            .iter()
            .all(|row| row.used == 0 && row.member_reports.is_empty())
    );
}

#[test]
fn остаток_перед_выдачей_должен_дождаться_явного_продолжения_после_отказа() {
    use guild_systems::drops::atlas_data;
    let data = Scenario::for_departure(atlas_data::Departure {
        key: atlas_data::latest(0, 0).unwrap(),
        completed: 1,
        goal: None,
    })
    .unwrap()
    .with_tactics();
    let mut hero = preview_tests::early(1, true);
    hero.1 = starter(1).1;
    let p = plan_for(data.clone(), 3, vec![hero]);
    let q = plan_for(data.clone(), 1, vec![starter(2)]);
    let mut third = approach_tests::member(3, 9);
    third.1 = starter(3).1;
    let r = plan_for(data, 1, vec![third]);
    let mut inputs = BTreeMap::from([
        (
            1,
            meta(Playback {
                speed: Speed::Normal,
                paused: false,
            }),
        ),
        (2, meta(PAUSE)),
        (3, meta(FAST)),
    ]);
    let mut fleet = Fleet::default();
    for (id, plan, tick) in [(1, &p, 195), (2, &q, 15), (3, &r, 13)] {
        fleet
            .insert(id, plan.restore(&plan.checkpoint(tick)).unwrap())
            .unwrap();
    }
    // Третий отряд закрыл зал через один кадр из двух, до исхода первого.
    let rows = fleet.advance(Interval::Live(2), &inputs, None).unwrap();
    assert_eq!((rows[2].used, rows[2].member_reports.len()), (4, 1));
    assert_eq!(
        (rows[0].tick, rows[0].remaining_budget.remaining()),
        (196, 1)
    );
    inputs.remove(&3);
    for row in &rows[..2] {
        let m = inputs.get_mut(&row.run_id).unwrap();
        m.budget = Some(serde_json::from_value(json!(row.remaining_budget)).unwrap());
        m.playback.paused = true;
    }
    let mut previous = None;
    for _ in 0..2 {
        fleet.clear();
        for (row, plan) in rows.iter().zip([&p, &q]) {
            fleet
                .insert(row.run_id, plan.restore(&row.checkpoint).unwrap())
                .unwrap();
        }
        assert!(fleet.advance(Interval::Live(0), &inputs, None).is_err());
        assert_eq!(fleet.get(1).unwrap().checkpoint(), rows[0].checkpoint);
        assert!(fleet.get(1).unwrap().result().is_none());
        let next = fleet.advance(Interval::Resume, &inputs, None).unwrap();
        assert_eq!(
            (next[0].used, next[0].tick, next[0].member_reports.len()),
            (1, 197, 1)
        );
        assert_eq!(next[1].checkpoint, rows[1].checkpoint);
        assert_eq!(next[1].activity(true), batch::Activity::default());
        if let Some(discarded) = previous {
            assert_eq!(next[0].member_reports, discarded);
        }
        previous = Some(next[0].member_reports.clone());
        assert!(fleet.advance(Interval::Resume, &inputs, None).is_err());
    }
}
