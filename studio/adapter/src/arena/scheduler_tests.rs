use super::*;
use guild_systems::{
    elapsed::{Elapsed, Event, LIMIT_SECS},
    tempo::{Playback, Speed},
};
use scheduler::*;

const FAST: Playback = Playback {
    speed: Speed::Quad,
    paused: false,
};
const PAUSE: Playback = Playback {
    paused: true,
    ..FAST
};

fn lane<'a>(run_id: u64, state: &'a mut Arena, budget: &'a mut Budget) -> Lane<'a> {
    Lane {
        run_id,
        cycle: 3,
        state,
        budget,
    }
}

#[test]
fn десять_секунд_должны_дать_целые_шаги_по_темпу() {
    let clock = Elapsed::default().propose(9, Event::Enable).next;
    for (tempo, expected) in [(PAUSE, 0), (FAST, 2400), (Playback::BACKGROUND, 1200)] {
        let (p, b) = Budget::away(clock, 19, Event::Continue, tempo);
        assert_eq!(b.remaining(), expected);
        assert_eq!(p.next.confirmed_through(), 19);
        assert_eq!(b.remaining(), Budget::live(600, tempo).unwrap().remaining());
    }
}

#[test]
fn предел_должен_действовать_на_реальное_время_до_умножения() {
    let clock = Elapsed::restore(LIMIT_SECS - 1, Some(0)).unwrap();
    let (p, b) = Budget::away(clock, LIMIT_SECS + 9, Event::Continue, FAST);
    assert_eq!((p.excess_secs, b.remaining()), (9, 240));
    for now in [LIMIT_SECS - 1, LIMIT_SECS + 9, LIMIT_SECS + 20] {
        assert_eq!(
            Budget::away(p.next, now, Event::Continue, FAST)
                .1
                .remaining(),
            0
        );
    }
}

#[test]
fn смена_темпа_должна_учесть_старый_интервал_и_пропустить_паузу() {
    let mut clock = Elapsed::restore(5, Some(5)).unwrap();
    let mut sum = 0;
    for (now, speed) in [(6, FAST), (7, PAUSE), (6, FAST), (8, Playback::BACKGROUND)] {
        let (p, b) = Budget::away(clock, now, Event::Continue, speed);
        sum += b.remaining();
        clock = p.next;
    }
    assert_eq!(sum, 360);
}

#[test]
fn фон_и_частое_наблюдение_должны_дать_тот_же_снимок_и_продолжение() {
    use scenario_tests::{plan_for, rules, starter};
    for plan in [
        party_tests::trio(),
        plan_for(rules(4, 1), 2, vec![starter(1), starter(2)]),
    ] {
        let mut hidden = plan.start().unwrap();
        let mut visible = plan.start().unwrap();
        let mut events = Vec::new();
        for _ in 0..6 {
            let mut b = Budget::live(1, FAST).unwrap();
            let rows =
                advance_until_boundary(&mut [lane(1, &mut visible, &mut b)], Some(1)).unwrap();
            events.extend(rows.into_iter().next().unwrap().events);
        }
        let mut b = Budget::live(6, FAST).unwrap();
        let rows = advance_until_boundary(&mut [lane(1, &mut hidden, &mut b)], None).unwrap();
        assert!(rows[0].events.is_empty());
        assert_eq!(visible.view(), hidden.view());
        let control = advance(&plan, plan.start().unwrap(), 24).unwrap();
        assert_eq!(control.events, events);
        let resumed = plan.restore(&hidden.checkpoint()).unwrap();
        let next = advance(&plan, resumed, 6).unwrap();
        let watched = advance(&plan, visible, 6).unwrap();
        assert_eq!(next.events, watched.events);
        assert_eq!(next.state.view(), watched.state.view());
    }
}

#[test]
fn общий_предел_должен_оставить_медленной_группе_точный_остаток() {
    let mut a = fixture(&state(1), 30, &[(1, 1)], 0);
    let mut b = fixture(&state(1), 30, &[(1, 1)], 0);
    let mut fast = Budget::live(10, FAST).unwrap();
    let mut slow = Budget::live(10, Playback::BACKGROUND).unwrap();
    let rows = advance_until_boundary(
        &mut [lane(2, &mut a, &mut fast), lane(1, &mut b, &mut slow)],
        None,
    )
    .unwrap();
    assert_eq!((rows[1].run_id, rows[1].at, rows[1].used), (2, 17, 17));
    assert!(rows[1].result.unwrap().won);
    assert_eq!((b.tick(), slow.remaining()), (8, 12));
    let mut saved: Budget = serde_json::from_value(serde_json::to_value(slow).unwrap()).unwrap();
    let rows = advance_until_boundary(
        &mut [lane(1, &mut b, &mut saved), lane(2, &mut a, &mut fast)],
        None,
    )
    .unwrap();
    assert_eq!((rows[0].at, rows[0].used, saved.remaining()), (34, 9, 3));
    assert!(rows[0].result.unwrap().won);
    assert_eq!(
        (rows[1].result, rows[1].used, fast.remaining()),
        (None, 0, 23)
    );
}

#[test]
fn одновременные_исходы_должны_появиться_по_номеру_похода_ровно_один_раз() {
    let mut a = fixture(&state(1), 30, &[(1, 1)], 0);
    let mut b = fixture(&state(1), 1, &[(100, 1)], 0);
    let mut c = fixture(&state(1), 30, &[(1, 1)], 0);
    let mut x = Budget::live(5, FAST).unwrap();
    let mut y = x;
    let mut z = x;
    let mut lanes = [
        lane(9, &mut a, &mut x),
        lane(2, &mut b, &mut y),
        lane(4, &mut c, &mut z),
    ];
    let rows = advance_until_boundary(&mut lanes, Some(4)).unwrap();
    assert_eq!(
        rows.iter()
            .map(|r| (r.at, r.run_id, r.result.unwrap().won))
            .collect::<Vec<_>>(),
        [(17, 2, false), (17, 4, true), (17, 9, true)]
    );
    assert!(!rows[1].events.is_empty() && rows[0].events.is_empty() && rows[2].events.is_empty());
    assert!(
        advance_until_boundary(&mut lanes, None)
            .unwrap()
            .iter()
            .all(|r| r.result.is_none() && r.used == 0)
    );
}

#[test]
fn повтор_номера_не_должен_частично_продвинуть_походы() {
    let mut a = plan(1).start().unwrap();
    let mut b = plan(1).start().unwrap();
    let mut x = Budget::live(1, FAST).unwrap();
    let mut y = x;
    assert!(
        advance_until_boundary(
            &mut [lane(1, &mut a, &mut x), lane(1, &mut b, &mut y)],
            None
        )
        .is_err()
    );
    assert_eq!(
        (a.tick(), b.tick(), x.remaining(), y.remaining()),
        (0, 0, 4, 4)
    );
}

#[path = "scheduler/batch_tests.rs"]
mod batch_tests;

#[path = "scheduler/fleet_tests.rs"]
mod fleet_tests;

#[path = "scheduler/away_tests.rs"]
mod away_tests;

#[test]
fn остаток_должен_восстановиться_без_округления_до_кадра() {
    let parts = (Some(17), 4, 240, 223);
    assert_eq!(
        Budget::restore(Some(17), 4, 240, 223).unwrap().parts(),
        parts
    );
}

#[test]
fn остаток_не_должен_принимать_лишний_шаг() {
    assert!(Budget::restore(Some(17), 4, 240, 241).is_err());
}

#[test]
fn фон_должен_копировать_только_последний_снимок_порции_трёх_групп() {
    use scenario_tests::{plan_for, starter};
    let plan = |id| {
        plan_for(
            scenario_tests::rules(5, 0).with_tactics(),
            2,
            vec![starter(id)],
        )
    };
    let [mut a, mut b, mut c] = [1, 2, 3].map(|id| plan(id).start().unwrap());
    let mut x = Budget::live(4, FAST).unwrap();
    let mut y = x;
    let mut z = x;
    let rows = advance_until_boundary(
        &mut [
            lane(1, &mut a, &mut x),
            lane(2, &mut b, &mut y),
            lane(3, &mut c, &mut z),
        ],
        None,
    )
    .unwrap();
    assert!(rows.iter().all(|r| r.used == 16 && r.events.is_empty()));
    for (id, mut hidden) in [(1, a), (2, b), (3, c)] {
        let p = plan(id);
        let mut reference = p.start().unwrap();
        for _ in 0..16 {
            reference.run(1, None);
        }
        assert_eq!((reference.published, hidden.published), (2, 1));
        assert_eq!(hidden.view(), reference.view());
        let mut resumed = p.restore(&hidden.checkpoint()).unwrap();
        let next = reference.pulse(4).unwrap();
        assert_eq!(hidden.pulse(4).unwrap(), next);
        assert_eq!(resumed.pulse(4).unwrap(), next);
    }
}

#[test]
fn досрочный_исход_должен_сразу_закрыть_тихую_порцию() {
    let mut hidden = fixture(&state(1), 30, &[(1, 1)], 0);
    let mut watched = fixture(&state(1), 30, &[(1, 1)], 0);
    assert_eq!(hidden.run(20, None), 17);
    watched.run(20, Some(&mut Vec::new()));
    assert_eq!((hidden.published, watched.published), (1, 2));
    assert_eq!(hidden.report(), watched.report());
    assert_eq!(hidden.view(), watched.view());
    assert_eq!(hidden.run(3, None), 0);
}

#[test]
fn перерыв_должен_передать_тот_же_отчёт_и_остаток_после_одной_копии() {
    let clock = Elapsed::default().propose(9, Event::Enable).next;
    let mut hidden = fixture(&state(1), 30, &[(1, 1)], 0);
    let mut watched = fixture(&state(1), 30, &[(1, 1)], 0);
    let run = batch::Run::away(1, 1, &mut hidden, clock, 10, Event::Continue, FAST);
    let row = batch::advance(vec![run], None).unwrap().pop().unwrap();
    let control = batch::Run::live(1, 1, &mut watched, 60, FAST).unwrap();
    let live = batch::advance(vec![control], Some(1))
        .unwrap()
        .pop()
        .unwrap();
    assert_eq!((row.used, row.remaining_budget.remaining()), (17, 223));
    assert_eq!(row.proposal.unwrap().next.confirmed_through(), 10);
    assert_eq!((hidden.published, watched.published), (1, 2));
    assert!(row.events.is_empty());
    assert_eq!(row.checkpoint, live.checkpoint);
    assert_eq!(row.member_reports, live.member_reports);
    assert_eq!(hidden.volley_hits(), watched.volley_hits());
}
