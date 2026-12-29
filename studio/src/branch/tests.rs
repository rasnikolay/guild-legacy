use super::*;

fn effect(id: u32) -> Choice {
    Choice::Effect(NonZeroU32::new(id).unwrap())
}

fn resolve(run: &mut Branch) -> Encounter {
    run.resolve(run.version()).unwrap()
}

fn choose(run: &mut Branch, choice: Choice) {
    run.choose(run.version(), choice).unwrap();
}

fn at_offer(mask: u8, path: usize) -> Branch {
    let mut run = Branch::start(team(mask)).unwrap();
    resolve(&mut run);
    choose(&mut run, Choice::Path(Fork::First, PATHS[path]));
    resolve(&mut run);
    run
}

fn third(mask: u8, id: u32) -> Branch {
    let mut run = at_offer(mask, usize::from(id > 3));
    choose(&mut run, effect(id));
    run
}

fn finish(mut run: Branch, path: usize) -> Branch {
    resolve(&mut run);
    choose(&mut run, Choice::Path(Fork::Second, PATHS[path]));
    resolve(&mut run);
    run
}

#[test]
fn контрольный_маршрут_должен_завершиться_за_семь_действий() {
    let mut run = Branch::control();
    let mut seconds = 0;
    for (revision, answer) in [
        Choice::Path(Fork::First, PATHS[0]),
        effect(1),
        Choice::Path(Fork::Second, PATHS[0]),
    ]
    .into_iter()
    .enumerate()
    {
        let encounter = resolve(&mut run);
        seconds += encounter.party.seconds;
        assert_eq!(encounter.room.number as usize, revision + 1);
        assert_eq!(run.version().revision, revision as u64 * 2 + 1);
        assert!(run.encounter().is_none());
        choose(&mut run, answer);
        assert_eq!(run.version().revision, revision as u64 * 2 + 2);
    }
    let last = resolve(&mut run);
    assert_eq!(last.room.number, 4);
    assert_eq!(seconds + last.party.seconds, 342);
    assert_eq!(run.version().revision, 7);
    assert_eq!(run.outcome(), Some(Outcome::Victory));
    assert!(run.journey().snapshot().finished);
    assert_eq!(run.journey().effect(), None);
    assert_eq!(run.encounter(), None);
}

#[test]
fn сравнение_должно_показать_цену_и_риск_без_замены_участников() {
    let mut run = Branch::control();
    let entry = run.encounter().unwrap();
    let best = entry.optimal.unwrap();
    assert_eq!(best.slots, team(5));
    assert_eq!((best.cost, best.damage), (19, 2));
    assert_eq!((entry.party.cost, entry.party.damage), (22, 0));
    assert_eq!(resolve(&mut run), entry);
    choose(&mut run, Choice::Path(Fork::First, PATHS[0]));
    let next = run.encounter().unwrap();
    assert_eq!(next.party.slots, team(7));
    assert_eq!(next.energy, ENERGY - entry.party.cost);
}

#[test]
fn первая_развилка_должна_определить_тройку_из_каталога() {
    for (path, expected) in [
        (0, [(1, 5), (2, 5), (3, 10)]),
        (1, [(4, 10), (5, 15), (6, 5)]),
    ] {
        let run = at_offer(7, path);
        let Some(Offer::Effects(options)) = run.journey().pending() else {
            panic!("ожидалось предложение")
        };
        assert_eq!(options.map(|e| (e.id.get(), e.magnitude)), expected);
    }
}

#[test]
fn первая_развилка_должна_менять_остаток_сил() {
    assert_eq!(third(7, 1).encounter().unwrap().energy, 56);
    assert_eq!(third(7, 4).encounter().unwrap().energy, 50);
}

#[test]
fn прогноз_должен_совпасть_с_расчётом_без_расхода_сил_при_просмотре() {
    let mut run = at_offer(7, 1);
    let before = run.clone();
    let forecast = run.preview(run.version(), effect(6)).unwrap();
    assert_eq!(run, before);
    choose(&mut run, effect(6));
    assert_eq!(forecast, resolve(&mut run));
}

#[test]
fn усиление_атаки_должно_повысить_силу_группы() {
    assert_eq!(third(7, 1).encounter().unwrap().party.attack, 34);
}

#[test]
fn усиление_защиты_должно_уменьшить_урон_до_нуля() {
    assert_eq!(third(7, 2).encounter().unwrap().party.damage, 0);
}

#[test]
fn усиление_здоровья_должно_увеличить_запас_группы() {
    assert_eq!(third(7, 3).encounter().unwrap().party.health, 62);
}

#[test]
fn ускорение_должно_сократить_время_встречи() {
    assert_eq!(third(7, 4).encounter().unwrap().party.seconds, 93);
}

#[test]
fn выносливость_должна_снизить_расход_сил() {
    assert_eq!(third(7, 5).encounter().unwrap().party.cost, 23);
}

#[test]
fn восстановление_должно_начисляться_один_раз_на_остановку() {
    let mut run = third(7, 6);
    let first = run.encounter().unwrap();
    assert_eq!(first.energy, 55);
    assert_eq!(first, run.encounter().unwrap());
    resolve(&mut run);
    choose(&mut run, Choice::Path(Fork::Second, PATHS[1]));
    assert_eq!(
        run.encounter().unwrap().energy,
        first.energy - first.party.cost + 5
    );
}

#[test]
fn выбор_усиления_должен_изменить_исход_третьей_встречи() {
    let mut losing = third(5, 1);
    let mut winning = third(5, 2);
    assert!(!resolve(&mut losing).party.victory);
    assert_eq!(losing.outcome(), Some(Outcome::Defeat(3)));
    assert!(resolve(&mut winning).party.victory);
    assert!(matches!(
        winning.journey().pending(),
        Some(Offer::Paths(Fork::Second, _))
    ));
}

#[test]
fn вторая_развилка_должна_менять_исход_при_одинаковом_запасе_сил() {
    let run = third(7, 4);
    assert_eq!(finish(run.clone(), 0).outcome(), Some(Outcome::Victory));
    assert_eq!(finish(run, 1).outcome(), Some(Outcome::Defeat(4)));
}

#[test]
fn поражение_должно_закрыть_попытку_до_следующей_развилки() {
    let mut run = third(5, 1);
    resolve(&mut run);
    let before = run.clone();
    assert_eq!(run.journey().pending(), None);
    assert_eq!(run.journey().effect(), None);
    assert_eq!(run.resolve(run.version()), Err(Error::WrongPhase));
    assert_eq!(run, before);
}

#[test]
fn новая_попытка_должна_начаться_без_решений_и_расходов_прежней() {
    let mut run = finish(third(7, 4), 1);
    run.restart(run.version(), team(3)).unwrap();
    assert_eq!(run.version().attempt.get(), 2);
    assert_eq!(run.version().revision, 8);
    assert_eq!(run.encounter(), Branch::start(team(3)).unwrap().encounter());
    assert_eq!(Branch::restore(run.version(), run.snapshot()).unwrap(), run);
}

#[test]
fn старая_ревизия_не_должна_подтверждать_текущий_вариант() {
    let mut run = at_offer(7, 0);
    let mut old = run.version();
    old.revision -= 1;
    let before = run.clone();
    assert_eq!(run.choose(old, effect(1)), Err(Error::Stale));
    assert_eq!(run, before);
}

#[test]
fn чужой_номер_попытки_не_должен_подтверждать_вариант() {
    let mut run = at_offer(7, 0);
    let mut old = run.version();
    old.attempt = NonZeroU64::new(2).unwrap();
    let before = run.clone();
    assert_eq!(run.choose(old, effect(1)), Err(Error::Stale));
    assert_eq!(run, before);
}

#[test]
fn маршрут_не_должен_принимать_усиление_с_другого_пути() {
    let mut run = at_offer(7, 0);
    let before = run.clone();
    assert_eq!(
        run.choose(run.version(), effect(5)),
        Err(Error::Journey(journey::Error::NotOffered))
    );
    assert_eq!(run, before);
}

#[test]
fn снимок_должен_восстановить_каждый_доступный_шаг_всех_составов() {
    fn check(run: Branch) {
        let restored = Branch::restore(run.version(), run.snapshot()).unwrap();
        assert_eq!(restored, run);
        let next = |choice| {
            let mut branch = restored.clone();
            choose(&mut branch, choice);
            check(branch);
        };
        match restored.journey().pending() {
            Some(Offer::Paths(fork, paths)) => paths
                .into_iter()
                .for_each(|id| next(Choice::Path(fork, id))),
            Some(Offer::Effects(options)) => {
                options.into_iter().for_each(|e| next(Choice::Effect(e.id)))
            }
            None if restored.outcome().is_none() => {
                let mut branch = restored;
                resolve(&mut branch);
                check(branch);
            }
            None => (),
        }
    }
    for mask in 1..=7 {
        check(Branch::start(team(mask)).unwrap());
    }
}

#[test]
fn снимок_не_должен_принимать_подмену_величины_предложения() {
    let run = at_offer(7, 0);
    let mut saved = run.snapshot();
    let Offer::Effects(options) = &mut saved.journey.stops[1].offer else {
        unreachable!()
    };
    options[0].magnitude += 1;
    assert_eq!(
        Branch::restore(run.version(), saved),
        Err(Error::InvalidSnapshot)
    );
}

#[test]
fn снимок_не_должен_принимать_пропущенную_развилку() {
    let run = at_offer(7, 0);
    let mut saved = run.snapshot();
    saved.journey.stops.remove(0);
    assert_eq!(
        Branch::restore(run.version(), saved),
        Err(Error::InvalidSnapshot)
    );
}

#[test]
fn снимок_не_должен_принимать_повтор_участника() {
    let run = Branch::control();
    let mut saved = run.snapshot();
    saved.slots[1] = saved.slots[0];
    assert!(matches!(
        Branch::restore(run.version(), saved),
        Err(Error::Formation(FormationError::Duplicate(_)))
    ));
}

#[test]
fn снимок_не_должен_принимать_состав_вне_списка() {
    let run = Branch::control();
    let mut saved = run.snapshot();
    saved.slots[1] = HeroId::new(4);
    assert!(matches!(
        Branch::restore(run.version(), saved),
        Err(Error::Formation(FormationError::Unavailable(_)))
    ));
}

#[test]
fn снимок_не_должен_пропускать_состав_через_непройденную_встречу() {
    let run = at_offer(7, 0);
    let mut saved = run.snapshot();
    saved.slots = team(1);
    assert_eq!(
        Branch::restore(run.version(), saved),
        Err(Error::InvalidSnapshot)
    );
}

#[test]
fn снимок_не_должен_принимать_невозможную_ревизию() {
    let run = at_offer(7, 0);
    let mut saved = run.snapshot();
    saved.revision += 1;
    let expected = Version {
        revision: saved.revision,
        ..run.version()
    };
    assert_eq!(
        Branch::restore(expected, saved),
        Err(Error::InvalidSnapshot)
    );
}
