use super::*;
use Outcome::{AutonomousWin, Defeat, ManualWin};

fn id(n: u64) -> NonZeroU64 {
    NonZeroU64::new(n).unwrap()
}

fn setup() -> Setup {
    Setup {
        boss: Code::MIN,
        difficulty: Code::MIN,
        formation: [None, Some(HeroId::FIRST), None, None, None],
        equipment: id(1),
        talents: id(1),
        tactics: id(1),
        rules: id(1),
    }
}

fn fresh() -> Repeat {
    Repeat::new(setup(), false, 0).unwrap()
}

fn ready() -> Repeat {
    let mut state = fresh();
    for n in 1..=3 {
        state.single(id(n), setup(), AutonomousWin).unwrap();
    }
    state
}

fn started(goals: Goals) -> Repeat {
    let mut state = ready();
    state.start(id(4), setup(), goals).unwrap();
    state
}

fn reload(state: &Repeat) -> Repeat {
    Repeat::restore(state.snapshot(), state.next()).unwrap()
}

fn win(state: &mut Repeat, items: &[Arrival]) -> Confirmation {
    let attempt = state.next().unwrap();
    state
        .confirm(attempt, Some(setup()), AutonomousWin, items)
        .unwrap()
}

fn item(number: u128, part: u32) -> Arrival {
    Arrival {
        item: ItemId::new(number).unwrap(),
        part: Code::new(part),
    }
}

fn stopped(state: &Repeat) -> Stop {
    let restored = Repeat::restore(state.snapshot(), None).unwrap();
    assert_eq!(&restored, state);
    restored.snapshot().series.unwrap().stop.unwrap()
}

const PANEL: [Trial; SAMPLE] = [Trial {
    ticks: u64::MAX,
    defeat: None,
}; SAMPLE];

#[test]
fn тренировка_не_должна_открываться_до_первой_победы() {
    let mut state = fresh();
    state.single(id(1), setup(), Defeat).unwrap();
    assert_eq!(state.training(&PANEL), Err(Error::TrainingLocked));
}

#[test]
fn перенос_должен_открыть_только_тренировку() {
    let mut state = Repeat::new(setup(), true, 10).unwrap();
    let before = state.snapshot();
    assert_eq!(state.training(&PANEL).unwrap().wins, SAMPLE);
    assert_eq!(
        state.start(id(11), setup(), Goals::default()),
        Err(Error::NotQualified)
    );
    assert_eq!(state.snapshot(), before);
}

#[test]
fn тренировка_должна_сравнивать_панель_без_переполнения_и_изменения_серии() {
    let state = started(Goals::default());
    let before = state.snapshot();
    let mut panel = PANEL;
    for trial in &mut panel[10..] {
        trial.ticks -= 3;
    }
    panel[1].defeat = Code::new(1);
    panel[2].defeat = Code::new(2);
    panel[3].defeat = Code::new(2);
    assert_eq!(
        state.training(&panel).unwrap(),
        Comparison {
            wins: 17,
            median_ticks: u64::MAX - 2,
            common_defeat: Code::new(2),
        }
    );
    assert_eq!(state.snapshot(), before);
}

#[test]
fn ручная_победа_должна_сохранить_факт_победы_и_прервать_серию() {
    let mut state = fresh();
    for (n, outcome) in [(1, AutonomousWin), (2, AutonomousWin), (3, ManualWin)] {
        state.single(id(n), setup(), outcome).unwrap();
    }
    assert!(state.snapshot().won_before);
    assert_eq!(state.snapshot().consecutive, 0);
    for n in 4..=6 {
        assert_eq!(
            state.start(id(n), setup(), Goals::default()),
            Err(Error::NotQualified)
        );
        state.single(id(n), setup(), AutonomousWin).unwrap();
    }
    state.start(id(7), setup(), Goals::default()).unwrap();
}

#[test]
fn допуск_не_должен_сам_запускать_повтор() {
    let mut state = reload(&ready());
    let attempt = Attempt {
        assignment: id(4),
        number: id(1),
    };
    assert_eq!(state.next(), None);
    assert_eq!(
        state.confirm(attempt, Some(setup()), AutonomousWin, &[]),
        Err(Error::Inactive)
    );
}

#[test]
fn старая_попытка_не_должна_подтверждать_автономность_заново() {
    let mut state = Repeat::new(setup(), true, 7).unwrap();
    let stale = Err(Error::StaleAssignment);
    assert_eq!(state.single(id(7), setup(), AutonomousWin), stale);
    state.single(id(8), setup(), AutonomousWin).unwrap();
    for n in [8, 6] {
        assert_eq!(state.single(id(n), setup(), AutonomousWin), stale);
    }
    assert_eq!(state.snapshot().consecutive, 1);
}

#[test]
fn смена_боевых_условий_должна_требовать_новой_серии() {
    let mut formation = setup().formation;
    formation.swap(0, 1);
    for changed in [
        Setup {
            difficulty: Code::new(2).unwrap(),
            ..setup()
        },
        Setup {
            formation,
            ..setup()
        },
        Setup {
            equipment: id(2),
            ..setup()
        },
        Setup {
            talents: id(2),
            ..setup()
        },
        Setup {
            tactics: id(2),
            ..setup()
        },
        Setup {
            rules: id(2),
            ..setup()
        },
    ] {
        let mut state = ready();
        assert_eq!(
            state.start(id(4), changed, Goals::default()),
            Err(Error::NotQualified)
        );
        state.single(id(4), changed, AutonomousWin).unwrap();
        assert_eq!(state.snapshot().consecutive, 1);
    }
}

#[test]
fn чужой_бой_не_должен_менять_допуск() {
    let mut state = ready();
    let other = Setup {
        boss: Code::new(2).unwrap(),
        ..setup()
    };
    assert_eq!(
        state.single(id(4), other, ManualWin),
        Err(Error::InvalidSetup)
    );
    assert_eq!(state, ready());
}

#[test]
fn подмена_состава_не_должна_проходить_при_загрузке() {
    for formation in [[None; 5], [Some(HeroId::FIRST); 5]] {
        let mut saved = ready().snapshot();
        saved.setup.formation = formation;
        assert_eq!(Repeat::restore(saved, None), Err(Error::InvalidSnapshot));
    }
}

#[test]
fn активный_повтор_не_должен_заменяться_другим_выходом() {
    let mut state = started(Goals::default());
    let before = state.snapshot();
    assert_eq!(
        state.start(id(5), setup(), Goals::default()),
        Err(Error::Running)
    );
    assert_eq!(state.single(id(5), setup(), Defeat), Err(Error::Running));
    assert_eq!(state.snapshot(), before);
}

#[test]
fn подтверждение_должно_идти_по_порядку_даже_после_загрузки() {
    let mut state = started(Goals::default());
    let first = state.next().unwrap();
    assert_eq!(
        first,
        Attempt {
            assignment: id(4),
            number: id(1)
        }
    );
    assert!(matches!(win(&mut state, &[]), Confirmation::Victory { .. }));
    let mut state = reload(&state);
    let before = state.snapshot();
    for wrong in [
        first,
        Attempt {
            number: id(3),
            ..first
        },
        Attempt {
            assignment: id(5),
            number: id(2),
        },
    ] {
        assert_eq!(
            state.confirm(wrong, None, Defeat, &[]),
            Err(Error::UnexpectedAttempt)
        );
        assert_eq!(state.snapshot(), before);
    }
    assert_eq!(state.next().unwrap().number, id(2));
}

#[test]
fn откат_номера_в_снимке_не_должен_открывать_оплаченную_попытку() {
    let mut state = started(Goals::default());
    let old = state.snapshot();
    let _ = win(&mut state, &[]);
    assert_eq!(
        Repeat::restore(old, state.next()),
        Err(Error::UnexpectedAttempt)
    );
}

#[test]
fn поддельный_повтор_не_должен_оживать_без_фонового_назначения() {
    let state = started(Goals::default());
    assert_eq!(
        Repeat::restore(state.snapshot(), None),
        Err(Error::UnexpectedAttempt)
    );
}

#[test]
fn снимок_не_должен_подменять_порог_допуска() {
    let mut saved = ready().snapshot();
    saved.last_assignment = u64::MAX;
    saved.consecutive = u8::MAX;
    assert_eq!(Repeat::restore(saved, None), Err(Error::InvalidSnapshot));
}

#[test]
fn незаписанная_попытка_должна_оставаться_открытой_до_фиксации_кампанией() {
    let state = started(Goals {
        wins: Some(id(1)),
        part: None,
    });
    let mut draft = reload(&state);
    let _ = win(&mut draft, &[]);
    let mut retry = reload(&state);
    assert_eq!(retry.next(), state.next());
    let _ = win(&mut retry, &[]);
    assert_eq!(retry, draft);
    assert_eq!(stopped(&retry), Stop::Limit);
}

#[test]
fn повтор_не_должен_восстанавливаться_без_подтверждения_серии() {
    let state = started(Goals::default());
    let mut saved = state.snapshot();
    saved.consecutive = 2;
    assert_eq!(
        Repeat::restore(saved, state.next()),
        Err(Error::InvalidSnapshot)
    );
}

#[test]
fn цель_должна_защищать_все_совпадения_до_разбора_даже_на_пределе() {
    let mut state = started(Goals {
        wins: Some(id(2)),
        part: Code::new(2),
    });
    assert_eq!(
        win(&mut state, &[item(1, 1)]),
        Confirmation::Victory {
            protected: BTreeSet::new()
        }
    );
    let items = [item(2, 2), item(3, 1), item(4, 2)];
    let last = state.next().unwrap();
    let Confirmation::Victory { protected } = win(&mut state, &items) else {
        panic!()
    };
    let kept: Vec<_> = items
        .iter()
        .copied()
        .filter(|a| protected.contains(&a.item))
        .collect();
    assert_eq!(kept, [items[0], items[2]]);
    assert_eq!(stopped(&state), Stop::Target(items[0]));
    let mut state = reload(&state);
    assert_eq!(
        state.confirm(last, Some(setup()), AutonomousWin, &items),
        Err(Error::Inactive)
    );
}

#[test]
fn подменённая_цель_не_должна_приниматься_при_загрузке() {
    let mut state = started(Goals {
        part: Code::new(1),
        wins: None,
    });
    let _ = win(&mut state, &[item(1, 1)]);
    let mut saved = state.snapshot();
    saved.series.as_mut().unwrap().goals.part = Code::new(2);
    assert_eq!(Repeat::restore(saved, None), Err(Error::InvalidSnapshot));
}

#[test]
fn один_экземпляр_не_должен_приходить_дважды() {
    let mut state = started(Goals::default());
    let before = state.snapshot();
    assert_eq!(
        state.confirm(
            state.next().unwrap(),
            Some(setup()),
            AutonomousWin,
            &[item(1, 1), item(1, 2)]
        ),
        Err(Error::InvalidArrivals)
    );
    assert_eq!(state.snapshot(), before);
}

#[test]
fn предел_должен_останавливать_ровно_на_заданной_победе() {
    let mut state = started(Goals {
        wins: Some(id(2)),
        part: None,
    });
    let _ = win(&mut state, &[item(1, 0)]);
    let _ = win(&mut state, &[]);
    assert_eq!(stopped(&state), Stop::Limit);
    let mut saved = state.snapshot();
    saved.series.as_mut().unwrap().stop = None;
    assert_eq!(Repeat::restore(saved, None), Err(Error::InvalidSnapshot));
}

#[test]
fn потеря_доступа_должна_останавливать_до_следующего_боя() {
    let mut state = started(Goals::default());
    let _ = win(&mut state, &[]);
    assert_eq!(
        state.recheck(state.next().unwrap(), None),
        Ok(Some(Stop::Unavailable))
    );
    assert_eq!(stopped(&state), Stop::Unavailable);
    assert_eq!(state.snapshot().series.unwrap().completed(), 1);
}

#[test]
fn несовместимость_при_подтверждении_должна_остановить_без_зачёта() {
    let mut state = reload(&started(Goals::default()));
    let changed = Setup {
        tactics: id(2),
        ..setup()
    };
    let result = state.confirm(state.next().unwrap(), Some(changed), AutonomousWin, &[]);
    assert_eq!(result, Ok(Confirmation::Halted(Stop::Incompatible)));
    assert_eq!(stopped(&state), Stop::Incompatible);
    assert_eq!(state.snapshot().series.unwrap().completed(), 0);
    assert_eq!(
        state.start(id(5), setup(), Goals::default()),
        Err(Error::NotQualified)
    );
}

#[test]
fn первое_поражение_должно_закрыть_расчёт_с_сохранением_побед() {
    let mut state = started(Goals::default());
    for _ in 1..12 {
        let _ = win(&mut state, &[]);
    }
    assert_eq!(
        state.confirm(state.next().unwrap(), Some(setup()), Defeat, &[]),
        Ok(Confirmation::Defeat)
    );
    assert_eq!(stopped(&state), Stop::Defeat);
    let report = state.snapshot().series.unwrap();
    assert_eq!((report.completed(), report.wins), (12, 11));
    state.single(id(5), setup(), AutonomousWin).unwrap();
    assert_eq!(stopped(&state), Stop::Defeat);
    assert_eq!(state.snapshot().consecutive, 1);
}

#[test]
fn поражение_не_должно_подтверждать_выдачу() {
    let mut state = started(Goals::default());
    let before = state.snapshot();
    assert_eq!(
        state.confirm(state.next().unwrap(), Some(setup()), Defeat, &[item(1, 1)]),
        Err(Error::InvalidArrivals)
    );
    assert_eq!(state.snapshot(), before);
}

#[test]
fn вмешательство_должно_сохранить_защиту_без_допуска() {
    let mut state = started(Goals {
        wins: None,
        part: Code::new(1),
    });
    let hit = item(1, 1);
    let result = state.confirm(state.next().unwrap(), Some(setup()), ManualWin, &[hit]);
    assert_eq!(
        result,
        Ok(Confirmation::Victory {
            protected: BTreeSet::from([hit.item])
        })
    );
    assert_eq!(stopped(&state), Stop::Intervention);
    assert_eq!(state.snapshot().consecutive, 0);
}

#[test]
fn остановка_не_должна_зачесть_начатый_бой_или_затронуть_новую_серию() {
    let mut state = started(Goals::default());
    let first = state.next().unwrap();
    state.stop(first).unwrap();
    assert_eq!(stopped(&state), Stop::Manual);
    assert_eq!(state.snapshot().series.unwrap().completed(), 0);
    assert_eq!(
        state.start(id(4), setup(), Goals::default()),
        Err(Error::StaleAssignment)
    );
    state.start(id(5), setup(), Goals::default()).unwrap();
    assert_eq!(state.stop(first), Err(Error::UnexpectedAttempt));
    assert_eq!(state.next().unwrap().assignment, id(5));
}

#[test]
fn последняя_попытка_должна_завершаться_без_перехода_через_ноль() {
    let mut state = ready();
    state
        .start(id(u64::MAX), setup(), Goals::default())
        .unwrap();
    let mut saved = state.snapshot();
    saved.series.as_mut().unwrap().wins = u64::MAX - 1;
    let last = Attempt {
        assignment: id(u64::MAX),
        number: id(u64::MAX),
    };
    let mut state = Repeat::restore(saved, Some(last)).unwrap();
    let _ = win(&mut state, &[]);
    assert_eq!(stopped(&state), Stop::Exhausted);
    assert_eq!(state.snapshot().series.unwrap().completed(), u64::MAX);
    assert_eq!(
        state.start(id(1), setup(), Goals::default()),
        Err(Error::StaleAssignment)
    );
}
