use super::*;
use crate::assignments::Member;
use crate::ids::HeroId;
use Event::{Continue, Enable, NextInterval, Stop};

fn member(id: u64) -> Member {
    Member {
        hero: HeroId::new(id).unwrap(),
        equipped: vec![],
    }
}

fn setup() -> (Assignments, Settlement) {
    let mut groups = Assignments::default();
    let attempt = groups.start(Group::Background, vec![member(1)]).unwrap();
    let state = Settlement::start(&groups, attempt, 0).unwrap();
    (groups, state)
}

fn win(id: EncounterId) -> Encounter<u64> {
    Encounter {
        id,
        duration_secs: NonZeroU64::new(120).unwrap(),
        elite: id.number.is_multiple_of(3),
        outcome: Outcome::Victory(2),
    }
}

struct Sample<F>(F);

impl<F: Fn(EncounterId) -> Encounter<u64>> Evaluator for Sample<F> {
    type Reward = u64;
    type Earnings = u64;
    type Error = &'static str;

    fn encounter(&self, id: EncounterId) -> Result<Encounter<u64>, Self::Error> {
        Ok((self.0)(id))
    }

    fn accumulate(&self, total: &mut u64, _: EncounterId, reward: u64) -> Result<(), Self::Error> {
        *total = total.checked_add(reward).ok_or("переполнение")?;
        Ok(())
    }
}

fn advance(groups: &Assignments, state: &mut Settlement, now: u64, event: Event) -> Report<u64> {
    state
        .propose(groups, now, event, &Sample(win))
        .unwrap()
        .apply(groups, state)
        .unwrap()
}

#[test]
fn расчёт_за_десять_часов_должен_зачесть_только_восемь() {
    let (groups, mut state) = setup();
    let report = advance(&groups, &mut state, 36000, Continue);
    assert_eq!(report.limit_secs, 28800);
    assert_eq!(
        (report.completed, report.elite, report.earned),
        (240, 80, 480)
    );
    assert_eq!(
        (report.elapsed_secs, report.worked_secs, report.excess_secs),
        (36000, 28800, 7200)
    );
    assert_eq!(state.snapshot().elapsed.confirmed_through(), 36000);
}

#[test]
fn расчёт_должен_остановиться_на_первом_поражении_без_его_оплаты() {
    let (groups, mut state) = setup();
    let source = Sample(|id: EncounterId| {
        assert!(id.number <= 12);
        let mut result = win(id);
        if id.number == 12 {
            result.outcome = Outcome::Defeat;
        }
        result
    });
    let proposal = state
        .propose(&groups, 36000, NextInterval, &source)
        .unwrap();
    let report = proposal.apply(&groups, &mut state).unwrap();
    assert_eq!((report.completed, report.elite, report.earned), (12, 4, 22));
    assert_eq!(report.stop, Some(StopReason::Defeat));
    assert_eq!(
        (
            report.worked_secs,
            report.after_defeat_secs,
            report.excess_secs
        ),
        (1440, 27360, 7200)
    );
    assert_eq!(state.snapshot().elapsed.interval_start(), None);
    assert_eq!(state.snapshot().elapsed.confirmed_through(), 36000);
    let restored = Settlement::restore(state.snapshot(), OnLoad::Continue).unwrap();
    assert_eq!(
        restored
            .propose(&groups, 36001, Enable, &source)
            .unwrap_err(),
        Error::Defeated
    );
}

#[test]
fn неполная_встреча_не_должна_останавливать_задание_раньше_срока() {
    let (groups, mut state) = setup();
    let source = Sample(|id| Encounter {
        outcome: Outcome::Defeat,
        ..win(id)
    });
    let part = state
        .propose(&groups, 119, Continue, &source)
        .unwrap()
        .apply(&groups, &mut state)
        .unwrap();
    assert_eq!((part.completed, part.earned, part.stop), (0, 0, None));
    let end = state
        .propose(&groups, 150, Continue, &source)
        .unwrap()
        .apply(&groups, &mut state)
        .unwrap();
    assert_eq!(
        (end.worked_secs, end.after_defeat_secs, end.stop),
        (1, 30, Some(StopReason::Defeat))
    );
}

#[test]
fn дробление_перерыва_с_загрузками_должно_сохранять_исходы_и_остаток() {
    let (groups, mut split) = setup();
    let mut whole = split;
    let source = Sample(|id: EncounterId| Encounter {
        duration_secs: NonZeroU64::new(11 + id.number % 7).unwrap(),
        outcome: Outcome::Victory(id.number),
        ..win(id)
    });
    let totals = whole
        .propose(&groups, 36000, Continue, &source)
        .unwrap()
        .apply(&groups, &mut whole)
        .unwrap();
    let mut earned = 0;
    for now in [10, 11, 12, 99, 121, 28799, 29000, 36000] {
        let proposal = split.propose(&groups, now, Continue, &source).unwrap();
        earned += proposal.apply(&groups, &mut split).unwrap().earned;
        split = Settlement::restore(split.snapshot(), OnLoad::Continue).unwrap();
    }
    assert_eq!((split, earned), (whole, totals.earned));
}

#[test]
fn перезапуск_без_разрешения_не_должен_оплачивать_закрытое_приложение() {
    let (groups, mut state) = setup();
    advance(&groups, &mut state, 100, Continue);
    state = Settlement::restore(state.snapshot(), OnLoad::Pause).unwrap();
    assert_eq!(advance(&groups, &mut state, 600, Continue).earned, 0);
    assert_eq!(advance(&groups, &mut state, 700, Enable).earned, 0);
    let report = advance(&groups, &mut state, 720, Continue);
    assert_eq!(
        (report.worked_secs, report.completed, report.earned),
        (20, 1, 2)
    );
}

#[test]
fn остановка_должна_зачесть_только_завершённое_до_команды() {
    let (groups, mut state) = setup();
    let report = advance(&groups, &mut state, 121, Stop);
    assert_eq!(
        (report.completed, report.earned, report.stop),
        (1, 2, Some(StopReason::Requested))
    );
    state = Settlement::restore(state.snapshot(), OnLoad::Continue).unwrap();
    assert_eq!(
        advance(&groups, &mut state, 999, NextInterval).worked_secs,
        0
    );
    assert_eq!(state.snapshot().partial_secs, 1);
}

#[test]
fn повтор_после_записи_не_должен_давать_новую_выдачу() {
    let (groups, mut state) = setup();
    let report = advance(&groups, &mut state, 240, Continue);
    for _ in 0..2 {
        state = Settlement::restore(state.snapshot(), OnLoad::Continue).unwrap();
        let repeated = advance(&groups, &mut state, 240, Continue);
        assert_eq!((repeated.completed, repeated.earned), (0, 0));
        assert_eq!(report.earned, 4);
    }
}

#[test]
fn второй_ответ_на_ту_же_отметку_должен_быть_отклонён() {
    let (groups, mut state) = setup();
    let pending = state.propose(&groups, 120, Continue, &Sample(win)).unwrap();
    advance(&groups, &mut state, 120, Continue);
    assert_eq!(
        pending.apply(&groups, &mut state),
        Err(Error::StaleProposal)
    );
}

#[test]
fn активный_отряд_не_должен_получить_фоновый_расчёт() {
    let (mut groups, _) = setup();
    let active = groups.start(Group::Active, vec![member(2)]).unwrap();
    assert_eq!(
        Settlement::start(&groups, active, 0),
        Err(Error::StaleAttempt)
    );
}

#[test]
fn вмешательство_должно_исключать_автономное_завершение() {
    let (mut groups, state) = setup();
    groups.intervene(state.snapshot().attempt).unwrap();
    assert_eq!(
        state
            .propose(&groups, 120, Continue, &Sample(win))
            .unwrap_err(),
        Error::Intervening
    );
}

#[test]
fn смена_попытки_должна_отменять_запись_подготовленного_ответа() {
    let (mut groups, mut state) = setup();
    let pending = state.propose(&groups, 120, Continue, &Sample(win)).unwrap();
    groups
        .finish(Group::Background, state.snapshot().attempt)
        .unwrap();
    groups.start(Group::Background, vec![member(1)]).unwrap();
    assert_eq!(pending.apply(&groups, &mut state), Err(Error::StaleAttempt));
    assert_eq!(state.snapshot().completed, 0);
}

#[test]
fn расчёт_не_должен_зачесть_ответ_для_другой_встречи() {
    let (groups, state) = setup();
    let wrong = Sample(|id: EncounterId| win(EncounterId { number: 2, ..id }));
    assert_eq!(
        state.propose(&groups, 120, Continue, &wrong).unwrap_err(),
        Error::UnexpectedEncounter
    );
}

#[test]
fn откат_часов_не_должен_открывать_уже_оплаченное_время() {
    let (groups, mut state) = setup();
    advance(&groups, &mut state, 239, Continue);
    let rollback = advance(&groups, &mut state, 10, Continue);
    assert!(rollback.clock_went_back);
    assert_eq!(rollback.earned, 0);
    let next = advance(&groups, &mut state, 240, Continue);
    assert_eq!(
        (next.worked_secs, next.completed_before, next.earned),
        (1, 1, 2)
    );
}

#[test]
fn максимальный_скачок_должен_ограничить_число_вызовов_вычислителя() {
    let (groups, mut state) = setup();
    let source = Sample(|id: EncounterId| {
        assert!(id.number <= LIMIT_SECS);
        Encounter {
            duration_secs: NonZeroU64::MIN,
            ..win(id)
        }
    });
    let proposal = state.propose(&groups, u64::MAX, Continue, &source).unwrap();
    let report = proposal.apply(&groups, &mut state).unwrap();
    assert_eq!(
        (report.completed, report.excess_secs),
        (LIMIT_SECS, u64::MAX - LIMIT_SECS)
    );
}

#[test]
fn переполнение_сводки_должно_отклонить_всё_предложение() {
    let (groups, state) = setup();
    let source = Sample(|id| Encounter {
        outcome: Outcome::Victory(u64::MAX),
        ..win(id)
    });
    assert_eq!(
        state.propose(&groups, 240, Continue, &source).unwrap_err(),
        Error::Evaluation("переполнение")
    );
    let retry = state.propose(&groups, 120, Continue, &source).unwrap();
    let mut draft = state;
    assert_eq!(retry.apply(&groups, &mut draft).unwrap().earned, u64::MAX);
}

#[test]
fn загрузка_должна_отклонить_переполнение_счётчиков() {
    let (_, state) = setup();
    let invalid = Snapshot {
        completed: u64::MAX,
        partial_secs: 1,
        elapsed: Elapsed::restore(u64::MAX, Some(0)).unwrap(),
        ..state.snapshot()
    };
    assert_eq!(
        Settlement::restore(invalid, OnLoad::Continue),
        Err(Error::InvalidSnapshot)
    );
}

#[test]
fn расчёт_не_должен_заносить_полную_встречу_из_остатка() {
    let (groups, state) = setup();
    let invalid = Snapshot {
        partial_secs: 120,
        elapsed: Elapsed::restore(120, Some(0)).unwrap(),
        ..state.snapshot()
    };
    let loaded = Settlement::restore(invalid, OnLoad::Continue).unwrap();
    assert_eq!(
        loaded
            .propose(&groups, 121, Continue, &Sample(win))
            .unwrap_err(),
        Error::InvalidSnapshot
    );
}

#[test]
fn новый_перерыв_должен_сохранить_остаток_без_возврата_превышения() {
    let (groups, mut state) = setup();
    advance(&groups, &mut state, 119, NextInterval);
    let long = advance(&groups, &mut state, 119 + 36000, NextInterval);
    assert_eq!(
        (
            long.completed,
            long.excess_secs,
            state.snapshot().partial_secs
        ),
        (240, 7200, 119)
    );
    let next = advance(&groups, &mut state, 120 + 36000, Continue);
    assert_eq!((next.worked_secs, next.completed, next.earned), (1, 1, 2));
}
