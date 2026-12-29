use super::*;
use crate::formation::Roster;

fn heroes() -> [HeroId; 3] {
    [
        HeroId::FIRST,
        HeroId::new(4).unwrap(),
        HeroId::new(9).unwrap(),
    ]
}

fn encounter(slots: Slots) -> Danger {
    let formation = Formation::restore(
        slots,
        Roster {
            available: &heroes(),
            limit: 3,
        },
    )
    .unwrap();
    Danger::new(&formation, NonZeroU32::new(100).unwrap())
}

fn trio() -> Danger {
    let [a, b, c] = heroes();
    encounter([None, Some(a), Some(b), None, Some(c)])
}

fn ready(_: HeroId) -> Option<Ready> {
    Some(Ready {
        guard: true,
        interrupt: true,
    })
}

fn start(danger: &mut Danger, tick: u64, hp: u32, pattern: Pattern) -> Warning {
    let frame = danger.step(tick, hp, Some(pattern), &[], ready).unwrap();
    let Some(Event::Started(warning)) = frame.event else {
        panic!("Ожидался замах")
    };
    warning
}

fn response(warning: Warning, actor: HeroId, action: Action) -> Response {
    Response {
        started_at: warning.started_at,
        actor,
        action,
    }
}

fn resolved(frame: Frame) -> Report {
    let Some(Event::Resolved(report)) = frame.event else {
        panic!("Ожидался итог приёма")
    };
    report
}

#[test]
fn должен_различать_сигналы_по_движению_и_форме() {
    let (a, lane) = Pattern::Directed.signal();
    let (b, area) = Pattern::Group.signal();
    assert_ne!(a, b);
    assert_ne!(lane, area);
}

#[test]
fn не_должен_менять_порог_и_сроки_из_за_численности() {
    let a = HeroId::FIRST;
    for (hp, phase) in [(51, Phase::First), (50, Phase::Second)] {
        let mut solo = encounter([None, None, None, None, Some(a)]);
        let one = start(&mut solo, 7, hp, Pattern::Directed);
        let three = start(&mut trio(), 7, hp, Pattern::Directed);
        assert_eq!((one.phase, three.phase), (phase, phase));
        assert_eq!(one.contact_at, three.contact_at);
        assert_eq!(one.targets[4], Some(a));
    }
}

#[test]
fn должен_применять_смену_фазы_только_к_следующему_замаху() {
    let mut danger = trio();
    let first = start(&mut danger, 0, 51, Pattern::Directed);
    danger.step(1, 50, None, &[], ready).unwrap();
    assert_eq!(danger.phase(), Phase::Second);
    assert_eq!(danger.pending().unwrap().warning, first);
    let interrupt = response(first, heroes()[2], Action::Interrupt);
    danger.step(2, 51, None, &[interrupt], ready).unwrap();
    let next = start(&mut danger, 3, 51, Pattern::Directed);
    assert_eq!(next.phase, Phase::Second);
    assert!(next.contact_at - next.started_at < first.contact_at - first.started_at);
}

#[test]
fn не_должен_переносить_удар_с_выбывшего_на_следующего() {
    let mut danger = trio();
    let [a, b, _] = heroes();
    let first = start(&mut danger, 0, 100, Pattern::Directed);
    assert_eq!(first.targets, [None, Some(a), None, None, None]);
    let remaining = |id| if id == a { None } else { ready(id) };
    for tick in 1..first.contact_at {
        danger.step(tick, 100, None, &[], remaining).unwrap();
    }
    let report = resolved(
        danger
            .step(first.contact_at, 100, None, &[], remaining)
            .unwrap(),
    );
    assert_eq!(
        report.outcome,
        Outcome::Contact {
            hit: [None; 5],
            blocked: [None; 5]
        }
    );
    let next = danger
        .step(
            first.contact_at + 1,
            100,
            Some(Pattern::Directed),
            &[],
            remaining,
        )
        .unwrap();
    let Some(Event::Started(warning)) = next.event else {
        panic!()
    };
    assert_eq!(warning.targets, [None, None, Some(b), None, None]);
}

#[test]
fn должен_принимать_только_первое_применимое_прерывание_и_снимать_контакт() {
    let mut danger = trio();
    let [_, b, c] = heroes();
    let warning = start(&mut danger, 0, 100, Pattern::Directed);
    let commands = [b, c, c].map(|actor| response(warning, actor, Action::Interrupt));
    let frame = danger
        .step(1, 100, None, &commands, |id| {
            if id == b { None } else { ready(id) }
        })
        .unwrap();
    assert_eq!(
        frame.replies,
        [
            Err(Rejection::Unavailable),
            Ok(()),
            Err(Rejection::NoWarning)
        ]
    );
    let report = resolved(frame);
    assert_eq!(report.outcome, Outcome::Interrupted { by: c });
    assert_eq!(report.resolved_at, 1);
    assert!(danger.pending().is_none());
    for tick in 2..=warning.contact_at {
        assert_eq!(
            danger.step(tick, 100, None, &[], ready).unwrap().event,
            None
        );
    }
    assert_eq!(danger.last(), Some(&report));
}

#[test]
fn должен_зачесть_стойку_один_раз_на_последнем_доступном_шаге() {
    let mut danger = trio();
    let [a, b, _] = heroes();
    let warning = start(&mut danger, 0, 100, Pattern::Directed);
    let guard = response(warning, a, Action::Guard);
    for tick in 1..warning.contact_at {
        assert_eq!(
            danger.step(tick, 100, None, &[], ready).unwrap().event,
            None
        );
    }
    let commands = [response(warning, b, Action::Guard), guard, guard];
    let frame = danger
        .step(warning.contact_at, 100, None, &commands, ready)
        .unwrap();
    assert_eq!(
        frame.replies,
        [
            Err(Rejection::Unavailable),
            Ok(()),
            Err(Rejection::Unavailable)
        ]
    );
    let report = resolved(frame);
    assert_eq!(report.resolved_at, warning.contact_at);
    assert_eq!(
        report.outcome,
        Outcome::Contact {
            hit: [None; 5],
            blocked: warning.targets
        }
    );
    assert_eq!(report.hint(), Hint::NoHit);
    let late = danger
        .step(warning.contact_at + 1, 100, None, &[guard], ready)
        .unwrap();
    assert_eq!(late.replies, [Err(Rejection::NoWarning)]);
    assert_eq!(late.event, None);
}

#[test]
fn должен_учесть_оба_ряда_и_личную_защиту_в_групповом_контакте() {
    let mut danger = trio();
    let [a, b, c] = heroes();
    let warning = start(&mut danger, 0, 100, Pattern::Group);
    assert_eq!(warning.targets, [None, Some(a), Some(b), None, Some(c)]);
    let commands = [
        response(warning, c, Action::Interrupt),
        response(warning, b, Action::Guard),
    ];
    let frame = danger.step(1, 100, None, &commands, ready).unwrap();
    assert_eq!(frame.replies, [Err(Rejection::Unavailable), Ok(())]);
    for tick in 2..=warning.contact_at {
        danger
            .step(tick, 100, None, &[], |_| Some(Ready::default()))
            .unwrap();
    }
    assert_eq!(
        danger.last().unwrap().outcome,
        Outcome::Contact {
            hit: [None, Some(a), None, None, Some(c)],
            blocked: [None, None, Some(b), None, None],
        }
    );
}

#[test]
fn должен_оставить_в_области_только_живых_из_предупреждения() {
    let mut danger = trio();
    let [a, b, c] = heroes();
    danger
        .step(0, 100, Some(Pattern::Group), &[], |id| {
            if id == a { None } else { ready(id) }
        })
        .unwrap();
    let warning = danger.pending().unwrap().warning;
    for tick in 1..=warning.contact_at {
        danger
            .step(
                tick,
                100,
                None,
                &[],
                |id| if id == b { None } else { ready(id) },
            )
            .unwrap();
    }
    assert_eq!(
        danger.last().unwrap().outcome,
        Outcome::Contact {
            hit: [None, None, None, None, Some(c)],
            blocked: [None; 5],
        }
    );
}

#[test]
fn должен_помнить_возможность_ответа_в_середине_замаха() {
    let mut danger = trio();
    let c = heroes()[2];
    let warning = start(&mut danger, 0, 100, Pattern::Directed);
    for tick in 1..=warning.contact_at {
        danger
            .step(tick, 100, None, &[], |id| {
                Some(Ready {
                    guard: false,
                    interrupt: id == c && tick == 6,
                })
            })
            .unwrap();
    }
    let report = *danger.last().unwrap();
    assert_eq!(report.warning, warning);
    assert_eq!(
        report.available.interrupt,
        [None, None, None, None, Some(c)]
    );
    assert_eq!(report.hint(), Hint::InterruptDuringWindup);
    start(&mut danger, warning.contact_at + 1, 100, Pattern::Group);
    assert_eq!(danger.last(), Some(&report));
}

#[test]
fn не_должен_принимать_приказ_от_прошлого_замаха() {
    let mut danger = trio();
    let first = start(&mut danger, 0, 100, Pattern::Directed);
    let interrupt = response(first, heroes()[2], Action::Interrupt);
    danger.step(1, 100, None, &[interrupt], ready).unwrap();
    let second = start(&mut danger, 2, 100, Pattern::Directed);
    let frame = danger.step(3, 100, None, &[interrupt], ready).unwrap();
    assert_eq!(frame.replies, [Err(Rejection::StaleWarning)]);
    assert_eq!(danger.pending().unwrap().warning, second);
}

#[test]
fn не_должен_принимать_пропуск_или_повтор_шага() {
    let mut danger = trio();
    let first = start(&mut danger, 7, 100, Pattern::Directed);
    for tick in [7, 9] {
        assert_eq!(
            danger.step(tick, 25, None, &[], ready),
            Err(StepError::OutOfOrder)
        );
    }
    danger.step(8, 100, None, &[], ready).unwrap();
    assert_eq!(danger.pending().unwrap().warning, first);
    assert_eq!(danger.phase(), Phase::First);
}

#[test]
fn не_должен_заменять_уже_показанную_угрозу() {
    let mut danger = trio();
    let first = start(&mut danger, 0, 100, Pattern::Directed);
    assert_eq!(
        danger.step(1, 50, Some(Pattern::Group), &[], ready),
        Err(StepError::OverlappingWindup)
    );
    danger.step(1, 100, None, &[], ready).unwrap();
    assert_eq!(danger.pending().unwrap().warning, first);
}

#[test]
fn не_должен_объявлять_недостижимый_контакт() {
    let mut danger = trio();
    assert_eq!(
        danger.step(u64::MAX, 50, Some(Pattern::Directed), &[], ready),
        Err(StepError::TickOverflow)
    );
    assert!(danger.pending().is_none());
}

#[test]
fn не_должен_принимать_приём_без_живых_целей() {
    let mut danger = trio();
    for pattern in [Pattern::Directed, Pattern::Group] {
        assert_eq!(
            danger.step(0, 100, Some(pattern), &[], |_| None),
            Err(StepError::NoTargets)
        );
    }
    assert!(danger.pending().is_none());
}

#[test]
fn не_должен_наносить_удар_после_выбытия_источника() {
    let mut danger = trio();
    let warning = start(&mut danger, 0, 100, Pattern::Directed);
    for tick in 1..=warning.contact_at {
        assert_eq!(danger.step(tick, 0, None, &[], ready).unwrap().event, None);
    }
    assert!(danger.pending().is_none());
    assert!(danger.last().is_none());
}

#[test]
fn должен_давать_одни_события_при_разном_числе_шагов_за_кадр() {
    fn play(pulses: &[u64]) -> Vec<Frame> {
        let mut danger = trio();
        let mut frames = Vec::new();
        let mut tick = 0;
        for &steps in pulses.iter().cycle() {
            let paused = danger.pending().copied();
            for _ in 0..steps {
                let pattern = (tick == 0).then_some(Pattern::Directed);
                let commands = if tick == 8 {
                    vec![response(
                        danger.pending().unwrap().warning,
                        HeroId::FIRST,
                        Action::Guard,
                    )]
                } else {
                    vec![]
                };
                frames.push(danger.step(tick, 100, pattern, &commands, ready).unwrap());
                tick += 1;
                if danger.last().is_some() {
                    return frames;
                }
                assert!(tick < 300);
            }
            if steps == 0 {
                assert_eq!(danger.pending().copied(), paused);
            }
        }
        unreachable!()
    }
    let normal = play(&[1]);
    for pulses in [&[2][..], &[4], &[0, 4, 1, 2, 0]] {
        assert_eq!(play(pulses), normal);
    }
}

#[test]
fn должен_объяснить_пропущенный_удар_одиночному_герою() {
    let a = HeroId::FIRST;
    let mut danger = encounter([None, None, None, None, Some(a)]);
    let warning = start(&mut danger, 0, 100, Pattern::Directed);
    for tick in 1..=warning.contact_at {
        danger
            .step(tick, 100, None, &[], |_| {
                Some(Ready {
                    guard: true,
                    interrupt: false,
                })
            })
            .unwrap();
    }
    let report = danger.last().unwrap();
    assert_eq!(
        report.outcome,
        Outcome::Contact {
            hit: warning.targets,
            blocked: [None; 5]
        }
    );
    assert_eq!(report.available.guard, warning.targets);
    assert_eq!(report.hint(), Hint::GuardTarget);
}

#[test]
fn не_должен_засчитывать_готовность_только_до_открытия_приёма_команд() {
    let mut danger = trio();
    let warning = start(&mut danger, 0, 100, Pattern::Directed);
    let command = response(warning, HeroId::FIRST, Action::Guard);
    let unavailable = |_| Some(Ready::default());
    let first = danger.step(1, 100, None, &[command], unavailable).unwrap();
    assert_eq!(first.replies, [Err(Rejection::Unavailable)]);
    for tick in 2..=warning.contact_at {
        danger.step(tick, 100, None, &[], unavailable).unwrap();
    }
    let report = danger.last().unwrap();
    assert_eq!(report.available, Counters::default());
    assert_eq!(report.hint(), Hint::KeepActionReady);
}
