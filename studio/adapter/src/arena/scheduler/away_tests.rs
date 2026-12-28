use super::*;
use fleet::{Fleet, Interval, Meta};
use guild_systems::repeat::Stop;
use std::collections::BTreeMap;

fn enabled(at: u64, playback: Playback) -> Meta {
    Meta {
        cycle: 1,
        playback,
        clock: Elapsed::default().propose(at, Event::Enable).next,
        budget: None,
    }
}

fn keep(meta: &mut Meta, s: &away::Slice) {
    meta.clock = s.clock;
    meta.budget = Some(s.row.remaining_budget);
}

#[test]
fn длинный_перерыв_должен_закрепить_время_один_раз_и_продолжить_старый_темп() {
    let p = groups(1);
    let mut fleet = Fleet::default();
    fleet.insert(1, p.start().unwrap()).unwrap();
    let mut inputs = BTreeMap::from([(1, enabled(100, FAST))]);
    let first = fleet.away_slice(u64::MAX, &inputs, 2).unwrap().remove(0);
    let proposal = first.row.proposal.unwrap();
    assert_eq!(proposal.credited_secs, LIMIT_SECS);
    assert_eq!(proposal.excess_secs, u64::MAX - 100 - LIMIT_SECS);
    assert_eq!(
        (first.row.used, first.row.remaining_budget.remaining()),
        (8, LIMIT_SECS * 240 - 8)
    );
    assert!(first.pending() && first.stop.is_none() && first.row.events.is_empty());
    keep(inputs.get_mut(&1).unwrap(), &first);
    inputs.get_mut(&1).unwrap().playback = PAUSE;
    fleet.clear();
    fleet
        .insert(1, p.restore(&first.row.checkpoint).unwrap())
        .unwrap();
    let second = fleet.away_slice(1, &inputs, 2).unwrap().remove(0);
    assert_eq!(second.row.tick, 16);
    assert_eq!(
        second.row.remaining_budget.remaining(),
        LIMIT_SECS * 240 - 16
    );
    assert_eq!(second.clock.confirmed_through(), u64::MAX);
    assert!(second.row.proposal.is_none());
    assert!(fleet.away_slice(1, &inputs, 2).is_err());
    let control = advance(&p, p.start().unwrap(), 16).unwrap();
    assert_eq!(fleet.get(1).unwrap().view(), control.state.view());
}

#[test]
fn обычная_и_приостановленная_группы_не_должны_двигаться_за_перерыв() {
    let mut fleet = Fleet::default();
    for id in [1, 2, 3] {
        fleet.insert(id, plan(1).start().unwrap()).unwrap();
    }
    let ordinary = Meta {
        clock: Elapsed::default(),
        ..enabled(30, FAST)
    };
    let inputs = BTreeMap::from([
        (2, enabled(30, PAUSE)),
        (3, enabled(30, Playback::BACKGROUND)),
        (1, ordinary),
    ]);
    let rows = fleet.away_slice(31, &inputs, 4).unwrap();
    assert_eq!(
        rows.iter()
            .map(|s| (s.row.used, s.clock.confirmed_through()))
            .collect::<Vec<_>>(),
        [(0, 0), (0, 31), (8, 31)]
    );
    assert_eq!(rows[0].clock, ordinary.clock);
    assert_eq!(rows[2].row.remaining_budget.remaining(), 112);
    assert!(rows.iter().all(|s| s.row.events.is_empty()));
}

#[test]
fn откат_и_повторная_отметка_не_должны_добавить_шагов() {
    let mut fleet = Fleet::default();
    fleet.insert(7, plan(1).start().unwrap()).unwrap();
    let inputs = BTreeMap::from([(7, enabled(40, FAST))]);
    for now in [38, 40] {
        let row = fleet.away_slice(now, &inputs, 1).unwrap().remove(0);
        assert_eq!(row.row.used, 0);
        assert_eq!(row.clock, inputs[&7].clock);
        assert_eq!(row.row.proposal.unwrap().clock_went_back, now < 40);
    }
}

#[test]
fn проигрыш_должен_остановить_только_проигравший_поход_на_общей_границе() {
    let mut fleet = Fleet::default();
    fleet
        .insert(2, fixture(&state(1), 1, &[(100, 10)], 0))
        .unwrap();
    fleet.insert(1, plan(1).start().unwrap()).unwrap();
    let mut inputs = BTreeMap::from([(1, enabled(0, Playback::BACKGROUND)), (2, enabled(0, FAST))]);
    let rows = fleet.away_slice(1, &inputs, 6).unwrap();
    assert_eq!(rows[1].stop, Some(Stop::Defeat));
    assert!(!rows[1].pending());
    assert_eq!(rows[1].clock.interval_start(), None);
    assert_eq!(
        (rows[0].row.tick, rows[0].row.remaining_budget.remaining()),
        (8, 112)
    );
    assert!(fleet.away_slice(1, &inputs, 1).is_err());
    fleet.remove(2);
    inputs.remove(&2);
    keep(inputs.get_mut(&1).unwrap(), &rows[0]);
    let next = fleet.away_slice(1, &inputs, 1).unwrap().remove(0);
    assert_eq!((next.row.tick, next.row.at), (10, 20));
}

#[test]
fn отказ_в_повторе_должен_оставить_подтверждаемый_итог_и_закрыть_остаток() {
    let mut fleet = Fleet::default();
    fleet
        .insert(1, fixture(&state(1), 25, &[(1, 1)], 0))
        .unwrap();
    let inputs = BTreeMap::from([(1, enabled(50, FAST))]);
    let mut slice = fleet.away_slice(51, &inputs, 6).unwrap().remove(0);
    assert!(slice.pending());
    slice.stop(Stop::Unavailable);
    assert_eq!(slice.stop, Some(Stop::Unavailable));
    assert!(slice.row.member_reports[0].won && !slice.pending());
    assert_eq!(slice.clock.interval_start(), None);
    assert_eq!(slice.row.proposal.unwrap().next, slice.clock);
    assert_eq!(slice.clock.confirmed_through(), 51);
}

#[test]
fn предел_должен_сработать_после_расхода_последних_подтверждённых_шагов() {
    let mut fleet = Fleet::default();
    fleet.insert(1, plan(1).start().unwrap()).unwrap();
    let mut m = enabled(0, FAST);
    m.clock = Elapsed::restore(LIMIT_SECS - 1, Some(0)).unwrap();
    let (p, b) = Budget::away(m.clock, LIMIT_SECS + 9, Event::Continue, FAST);
    m.clock = p.next;
    let mut raw = serde_json::to_value(b).unwrap();
    raw["remaining"] = 5.into();
    m.budget = Some(serde_json::from_value(raw).unwrap());
    let mut inputs = BTreeMap::from([(1, m)]);
    let first = fleet.away_slice(0, &inputs, 1).unwrap().remove(0);
    assert_eq!((first.row.used, first.stop), (1, None));
    keep(inputs.get_mut(&1).unwrap(), &first);
    let last = fleet.away_slice(0, &inputs, 1).unwrap().remove(0);
    assert_eq!((last.row.used, last.stop), (4, Some(Stop::Limit)));
    assert_eq!(last.clock.interval_start(), None);
    assert_eq!(last.row.at, u128::from(LIMIT_SECS) * 240);
}

#[test]
fn недействительный_остаток_не_должен_разрешать_расчёт_или_менять_живой_режим() {
    let mut fleet = Fleet::default();
    fleet.insert(1, plan(1).start().unwrap()).unwrap();
    let mut m = enabled(10, FAST);
    let (p, b) = Budget::away(m.clock, 11, Event::Continue, FAST);
    for clock in [
        Elapsed::default(),
        Elapsed::restore(11, Some(11)).unwrap(),
        Elapsed::restore(12, Some(10)).unwrap(),
    ] {
        m.clock = clock;
        m.budget = Some(b);
        assert!(fleet.away_slice(11, &BTreeMap::from([(1, m)]), 1).is_err());
    }
    m.clock = p.next;
    m.budget = Some(Budget::live(1, FAST).unwrap());
    assert!(fleet.away_slice(11, &BTreeMap::from([(1, m)]), 1).is_err());
    m.budget = None;
    let inputs = BTreeMap::from([(1, m)]);
    for frames in [0, 61] {
        assert!(fleet.away_slice(11, &inputs, frames).is_err());
    }
    assert_eq!(fleet.get(1).unwrap().tick(), 0);
    let live = fleet.advance(Interval::Live(1), &inputs, Some(1)).unwrap();
    assert_eq!(live[0].tick, 4);
    assert!(!live[0].events.is_empty());
}

#[test]
fn дробление_должно_сохранить_совпавшие_исходы_и_остаток_медленной_группы() {
    fn setup() -> Fleet {
        let mut fleet = Fleet::default();
        for id in [5, 1] {
            fleet
                .insert(id, fixture(&state(1), 15, &[(1, 1)], 0))
                .unwrap();
        }
        fleet.insert(3, groups(2).start().unwrap()).unwrap();
        fleet
    }
    let mut inputs = BTreeMap::from([
        (5, enabled(6, FAST)),
        (1, enabled(6, FAST)),
        (3, enabled(6, Playback::BACKGROUND)),
    ]);
    let once = setup().away_slice(7, &inputs, 8).unwrap();
    let mut fleet = setup();
    let part = fleet.away_slice(7, &inputs, 4).unwrap();
    for slice in &part {
        assert!(slice.row.member_reports.is_empty());
        keep(inputs.get_mut(&slice.row.run_id).unwrap(), slice);
    }
    let split = fleet.away_slice(8, &inputs, 4).unwrap();
    assert_eq!(
        split
            .iter()
            .filter(|s| !s.row.member_reports.is_empty())
            .map(|s| (s.row.at, s.row.run_id))
            .collect::<Vec<_>>(),
        [(6 * 240 + 17, 1), (6 * 240 + 17, 5)]
    );
    for (a, b) in once.iter().zip(&split) {
        assert_eq!(a.row.remaining_budget, b.row.remaining_budget);
        assert_eq!(a.row.member_reports, b.row.member_reports);
        assert_eq!(a.row.checkpoint, b.row.checkpoint);
        assert_eq!(a.clock, b.clock);
    }
    assert_eq!(split[1].row.tick, 8);
    assert_eq!(split[1].row.remaining_budget.remaining(), 112);
}

// Черновик вызывающей стороны на коротких численных примерах. Вместо выдачи
// фиксируем только ключи и реальные личные результаты, чтобы сравнить порядок.
#[derive(Debug, PartialEq, Eq)]
struct Draft {
    outcomes: Vec<(u128, u64, u64, u8, Vec<BattleReport>)>,
    checkpoints: BTreeMap<u64, BattleCheckpoint>,
    meta: BTreeMap<u64, Meta>,
    used: u64,
}

fn combine(frames: &[u16], reopen: Option<usize>) -> Draft {
    use scenario_tests::{plan_for, rules, starter};
    let mut s = state(1);
    equip(&mut s, ItemDef::Blade, 9, None);
    let gear = stats(s.inventory.equipped(FOUNDER).unwrap(), &s.progress);
    let room = |id, number| {
        plan_for(
            rules(3, 0).with_tactics(),
            number,
            vec![(gear.clone(), starter(id).1)],
        )
    };
    let mut fleet = Fleet::default();
    let mut plans = BTreeMap::new();
    let mut draft = Draft {
        outcomes: vec![],
        checkpoints: BTreeMap::new(),
        used: 0,
        meta: BTreeMap::from([
            (8, enabled(0, FAST)),
            (2, enabled(0, Playback::BACKGROUND)),
            (
                4,
                enabled(
                    0,
                    Playback {
                        speed: Speed::Normal,
                        paused: false,
                    },
                ),
            ),
        ]),
    };
    for &id in draft.meta.keys() {
        plans.insert(id, room(id, 1));
        fleet.insert(id, plans[&id].start().unwrap()).unwrap();
    }
    for (index, &size) in frames.iter().enumerate() {
        let slices = fleet.away_slice(1, &draft.meta, size).unwrap();
        assert!(slices.iter().any(away::Slice::pending));
        for part in slices {
            let row = &part.row;
            let id = row.run_id;
            draft.used += row.used;
            keep(draft.meta.get_mut(&id).unwrap(), &part);
            if !row.member_reports.is_empty() {
                draft
                    .outcomes
                    .push((row.at, id, row.cycle, row.room, row.member_reports.clone()));
                assert!(row.member_reports[0].won);
                // Точка черновика после решения о продолжении относится уже
                // к следующему залу, даже если его первый шаг ещё не наступил.
                fleet.remove(id).unwrap();
                plans.insert(id, room(id, row.room + 1));
                fleet.insert(id, plans[&id].start().unwrap()).unwrap();
            }
            draft
                .checkpoints
                .insert(id, fleet.get(id).unwrap().checkpoint());
        }
        if reopen == Some(index) {
            fleet.clear();
            for (&id, checkpoint) in &draft.checkpoints {
                fleet
                    .insert(id, plans[&id].restore(checkpoint).unwrap())
                    .unwrap();
            }
        }
    }
    draft
}

#[test]
fn объединение_порций_должно_сохранять_порядок_и_личные_результаты_на_двух_границах() {
    let combined = combine(&[60, 60], None);
    assert_eq!(
        combined
            .outcomes
            .iter()
            .map(|(at, id, _, room, _)| (*at, *id, *room))
            .collect::<Vec<_>>(),
        [(17, 8, 1), (34, 2, 1), (34, 8, 2)]
    );
    assert_eq!(combined.used, 34 + 17 + 8);
    assert_eq!(combined, combine(&[4, 1, 1, 3, 1], None));
}

#[test]
fn прерывание_после_смены_зала_или_в_замахе_должно_сохранить_результат_пакета() {
    let reference = combine(&[60, 60], None);
    assert_eq!(reference, combine(&[60, 60], Some(0)));
    assert_eq!(reference, combine(&[4, 1, 1, 3, 1], Some(2)));
}

#[test]
fn время_группы_должно_отличать_паузу_до_закрытия_от_отключённого_перерыва() {
    let mut fleet = Fleet::default();
    let mut inputs = BTreeMap::from([
        (1, enabled(100, FAST)),
        (2, enabled(100, PAUSE)),
        (
            3,
            Meta {
                clock: Elapsed::default(),
                ..enabled(100, PAUSE)
            },
        ),
    ]);
    for id in 1..=3 {
        fleet.insert(id, plan(1).start().unwrap()).unwrap();
    }
    let first = fleet.away_slice(110, &inputs, 2).unwrap();
    assert_eq!(first[0].row.activity(false).active_units, 8);
    assert_eq!(first[1].row.activity(true).paused_units, 2400);
    assert_eq!(first[2].row.activity(true), batch::Activity::default());
    fleet.clear();
    for slice in first {
        let id = slice.row.run_id;
        keep(inputs.get_mut(&id).unwrap(), &slice);
        fleet
            .insert(id, plan(1).restore(&slice.row.checkpoint).unwrap())
            .unwrap();
    }
    inputs.get_mut(&1).unwrap().playback = PAUSE;
    let resumed = fleet.away_slice(120, &inputs, 2).unwrap();
    assert_eq!(
        resumed[0].row.activity(true),
        batch::Activity {
            active_units: 8,
            paused_units: 0
        }
    );
    assert_eq!(resumed[1].row.activity(true), batch::Activity::default());
    assert_eq!(resumed[2].row.activity(true), batch::Activity::default());
    assert!(
        resumed
            .iter()
            .all(|s| s.row.proposal.is_none() && s.row.member_reports.is_empty())
    );
}

#[test]
fn время_группы_должно_оставлять_простой_после_вычета_личной_паузы() {
    let units = 240_u128;
    let sample = batch::Activity {
        active_units: 45 * units,
        paused_units: 10 * units,
    };
    assert_eq!(sample.idle_units(60 * units), Some(1200));
    assert_eq!(sample.idle_units(54 * units), None);
}

#[test]
fn время_группы_за_девять_часов_должно_ограничиться_одним_бюджетом() {
    // Только арифметика предложения, без исполнения шагов.
    let nine = 9 * 3600;
    let (proposal, budget) = Budget::away(enabled(0, FAST).clock, nine, Event::Continue, FAST);
    assert_eq!(budget.remaining(), 6_912_000);
    assert_eq!(
        (proposal.credited_secs, proposal.excess_secs),
        (28_800, 3600)
    );
    let (again, _) = Budget::away(proposal.next, nine, Event::Continue, FAST);
    assert_eq!(again.credited_secs, 0);
}
