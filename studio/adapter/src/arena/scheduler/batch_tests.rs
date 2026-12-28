use super::*;
use batch::Run;
use guild_systems::formation::{Formation, Roster};
use scenario_tests::{plan_for, rules, starter};

fn single(id: u64) -> Formation {
    let hero = starter(id).1.hero_id;
    Formation::restore(
        [Some(hero), None, None, None, None],
        Roster {
            available: &[hero],
            limit: 1,
        },
    )
    .unwrap()
}

fn contact(plan: Plan, hp: u32) -> Arena {
    Arena::from_setup(
        plan,
        Setup {
            hero_hp: 12,
            enemies: vec![Enemy {
                id: 1,
                hp,
                damage: 1,
            }],
        },
        0,
    )
    .unwrap()
}

#[test]
fn общая_граница_должна_вернуть_два_итога_и_остаток_третьей_группы() {
    let mut a = contact(plan_for(rules(3, 0), 1, vec![starter(1)]), 1);
    let mut b = contact(plan_for(rules(4, 0).with_tactics(), 1, vec![starter(2)]), 1);
    let p = plan_for(rules(5, 0).with_tactics(), 1, vec![starter(3)]);
    let mut c = p.start().unwrap();
    let rows = batch::advance(
        vec![
            Run::live(9, 2, &mut a, 12, FAST).unwrap(),
            Run::live(5, 7, &mut c, 12, Playback::BACKGROUND).unwrap(),
            Run::live(2, 1, &mut b, 12, FAST).unwrap(),
        ],
        Some(5),
    )
    .unwrap();
    let results: Vec<_> = rows
        .iter()
        .filter(|row| !row.member_reports.is_empty())
        .map(|r| {
            (
                r.at,
                r.run_id,
                r.cycle,
                r.room,
                r.member_reports[0].hero_id.get(),
            )
        })
        .collect();
    assert_eq!(results, [(17, 2, 1, 1, 2), (17, 9, 2, 1, 1)]);
    assert_eq!(rows[0].checkpoint, b.checkpoint());
    assert_eq!(rows[2].checkpoint, a.checkpoint());
    assert!(rows[0].events.is_empty() && rows[2].events.is_empty());
    let partial = &rows[1];
    assert!(!partial.events.is_empty());
    assert_eq!(
        (
            partial.tick,
            partial.used,
            partial.remaining_budget.remaining()
        ),
        (8, 8, 16)
    );

    // В памяти передаём ровно то, что попадёт в одну ревизию.
    let bytes = serde_json::to_vec(&(&partial.checkpoint, partial.remaining_budget)).unwrap();
    let (point, budget): (BattleCheckpoint, Budget) = serde_json::from_slice(&bytes).unwrap();
    let mut resumed = batch::restore(&point, 5, 1, 57, &single(3), vec![starter(3)]).unwrap();
    assert_eq!(resumed.view(), c.view());
    let next = batch::advance(vec![Run::resume(5, 7, &mut resumed, budget)], Some(5)).unwrap();
    assert_eq!(
        (
            next[0].tick,
            next[0].used,
            next[0].remaining_budget.remaining()
        ),
        (24, 16, 0)
    );
    let control = advance(&p, c, 16).unwrap();
    assert_eq!(next[0].events, control.events);
    assert_eq!(resumed.view(), control.state.view());
}

#[test]
fn завершение_должно_вернуть_личные_строки_всех_участников_только_один_раз() {
    let mut state = contact(party_tests::trio(), 1);
    let rows = batch::advance(vec![Run::live(1, 1, &mut state, 6, FAST).unwrap()], None).unwrap();
    let row = &rows[0];
    assert_eq!(row.member_reports, state.member_reports());
    assert_eq!(row.member_reports.len(), 3);
    assert!(row.member_reports.iter().all(|r| r.won && r.steps == 17));
    let again = batch::advance(
        vec![Run::resume(1, 1, &mut state, row.remaining_budget)],
        Some(1),
    )
    .unwrap();
    assert!(again[0].member_reports.is_empty() && again[0].events.is_empty());
    assert_eq!(again[0].remaining_budget, row.remaining_budget);
    assert_eq!(again[0].checkpoint, row.checkpoint);
}

#[test]
fn сохранённый_план_должен_восстановить_замах_всех_трёх_версий() {
    let formation = single(1);
    for p in [
        Plan::with_party(1, 1, 57, &formation, vec![starter(1)]).unwrap(),
        plan_for(rules(4, 0), 1, vec![starter(1)]),
        plan_for(rules(4, 0).with_tactics(), 1, vec![starter(1)]),
    ] {
        let mut state = p.start().unwrap();
        let rows =
            batch::advance(vec![Run::live(2, 1, &mut state, 3, FAST).unwrap()], None).unwrap();
        let saved = &rows[0].checkpoint;
        let restored = batch::restore(saved, p.route, 1, 57, &formation, vec![starter(1)]).unwrap();
        assert_eq!(restored.view(), state.view());
        assert_eq!(restored.tick(), 12);
        assert!(batch::restore(saved, p.route, 1, 58, &formation, vec![starter(1)]).is_err());
    }
}

#[test]
fn перерыв_должен_сохранить_отметки_всех_походов_включая_паузу() {
    let clock = Elapsed::restore(40, Some(40)).unwrap();
    let mut a = contact(party_tests::trio(), 1);
    let mut b = plan(1).start().unwrap();
    let rows = batch::advance(
        vec![
            Run::away(1, 1, &mut a, clock, 41, Event::Continue, FAST),
            Run::away(2, 1, &mut b, clock, 41, Event::Continue, PAUSE),
        ],
        None,
    )
    .unwrap();
    assert_eq!(
        (rows[0].at, rows[0].remaining_budget.remaining()),
        (40 * 240 + 17, 223)
    );
    assert_eq!((rows[1].tick, rows[1].remaining_budget.remaining()), (0, 0));
    for row in rows {
        let next = row.proposal.unwrap().next;
        assert_eq!(next.confirmed_through(), 41);
        assert_eq!(next.propose(41, Event::Continue).credited_secs, 0);
    }
}

#[test]
fn разные_интервалы_должны_отклоняться_до_первого_шага() {
    let mut a = plan(1).start().unwrap();
    let mut b = plan(1).start().unwrap();
    assert!(
        batch::advance(
            vec![
                Run::live(1, 1, &mut a, 1, FAST).unwrap(),
                Run::live(2, 1, &mut b, 2, FAST).unwrap()
            ],
            None
        )
        .is_err()
    );
    assert_eq!((a.tick(), b.tick()), (0, 0));
}

#[test]
fn восстановление_до_и_после_границы_должно_различать_новый_и_подтверждённый_итог() {
    let mut profile = state(1);
    equip(&mut profile, ItemDef::Blade, 9, None);
    let gear = profile.inventory.equipped(FOUNDER).unwrap();
    let members = vec![(stats(gear, &profile.progress), starter(1).1)];
    let plan = plan_for(rules(3, 0).with_tactics(), 1, members.clone());
    let before = plan.checkpoint(15);
    let open = |point| batch::restore(point, 3, 1, 57, &single(1), members.clone()).unwrap();
    let propose = |arena: &mut Arena| {
        batch::advance(vec![Run::live(7, 3, arena, 2, FAST).unwrap()], None)
            .unwrap()
            .remove(0)
    };
    let discarded = propose(&mut open(&before));
    let accepted = propose(&mut open(&before));
    assert_eq!(accepted.member_reports.len(), 1);
    assert_eq!(discarded.member_reports, accepted.member_reports);
    assert_eq!(discarded.remaining_budget, accepted.remaining_budget);
    assert_eq!(discarded.checkpoint, accepted.checkpoint);

    let mut restored = open(&accepted.checkpoint);
    let after = batch::advance(
        vec![Run::resume(7, 3, &mut restored, accepted.remaining_budget)],
        None,
    )
    .unwrap();
    assert_eq!(after[0].used, 0);
    assert!(after[0].member_reports.is_empty());
    assert_eq!(after[0].remaining_budget, accepted.remaining_budget);
}

#[test]
fn время_группы_должно_сохранить_личную_паузу_один_раз_при_ранней_границе() {
    let mut fast = contact(plan_for(rules(3, 0), 1, vec![starter(1)]), 1);
    let p = plan_for(rules(5, 0).with_tactics(), 1, vec![starter(2)]);
    let mut slow = p.start().unwrap();
    let mut waiting = plan_for(rules(4, 0), 1, vec![starter(3)]).start().unwrap();
    let first = batch::advance(
        vec![
            Run::live(1, 1, &mut fast, 10, FAST).unwrap(),
            Run::live(2, 1, &mut slow, 10, Playback::BACKGROUND).unwrap(),
            Run::live(3, 1, &mut waiting, 10, PAUSE).unwrap(),
        ],
        None,
    )
    .unwrap();
    assert_eq!(first[0].activity(false).active_units, 17);
    assert_eq!(first[0].member_reports.len(), 1);
    assert_eq!(first[1].activity(false).active_units, 16);
    assert_eq!(
        first[2].activity(true),
        batch::Activity {
            active_units: 0,
            paused_units: 40
        }
    );
    assert_eq!(first[2].activity(false), batch::Activity::default());

    let mut slow = p.restore(&first[1].checkpoint).unwrap();
    let next = batch::advance(
        vec![
            Run::resume(1, 1, &mut fast, first[0].remaining_budget),
            Run::resume(2, 1, &mut slow, first[1].remaining_budget),
            Run::resume(3, 1, &mut waiting, first[2].remaining_budget),
        ],
        None,
    )
    .unwrap();
    assert!(next.iter().all(|row| row.member_reports.is_empty()));
    assert_eq!(next[0].activity(false), batch::Activity::default());
    assert_eq!(
        next[1].activity(true),
        batch::Activity {
            active_units: 24,
            paused_units: 0
        }
    );
    assert_eq!(next[2].activity(true), batch::Activity::default());
    assert_eq!((slow.tick(), waiting.tick()), (20, 0));
    let finished = Run::live(1, 1, &mut fast, 10, PAUSE).unwrap();
    assert_eq!(
        batch::advance(vec![finished], None).unwrap()[0].activity(true),
        batch::Activity::default()
    );
}
