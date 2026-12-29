use super::{Elapsed, Event::*, LIMIT_SECS, Proposal};

const HOUR: u64 = 3600;

fn enabled(at: u64) -> Elapsed {
    Elapsed::default().propose(at, Enable).next
}

fn reload(state: Elapsed) -> Elapsed {
    Elapsed::restore(state.confirmed_through(), state.interval_start()).unwrap()
}

fn seconds(proposal: Proposal) -> (u64, u64, u64) {
    (
        proposal.elapsed_secs,
        proposal.credited_secs,
        proposal.excess_secs,
    )
}

#[test]
fn прежний_профиль_не_должен_засчитывать_время_до_включения() {
    let now = 1_800_000_000;
    let old = Elapsed::default().propose(now - 1, Continue);
    assert_eq!(old.next.interval_start(), None);
    assert_eq!(seconds(old), (0, 0, 0));
    let first = old.next.propose(now, Enable);
    assert_eq!(seconds(first), (0, 0, 0));
    assert_eq!(first.next.interval_start(), Some(now));
    assert_eq!(seconds(first.next.propose(now + 1, Continue)), (1, 1, 0));
}

#[test]
fn расчёт_должен_отделять_превышение_восьми_часов() {
    let result = enabled(5).propose(5 + 10 * HOUR, Continue);
    assert_eq!(seconds(result), (10 * HOUR, 8 * HOUR, 2 * HOUR));
    assert_eq!(result.next.confirmed_through(), 5 + 10 * HOUR);
}

#[test]
fn расчёт_должен_повторять_предложение_только_до_его_записи() {
    let before = enabled(20);
    let first = before.propose(140, Continue);
    assert_eq!(seconds(first), (120, 120, 0));
    assert_eq!(before.propose(140, Continue), first);
    let saved = reload(first.next);
    let retry = saved.propose(140, Continue);
    assert_eq!(seconds(retry), (0, 0, 0));
    assert_eq!(retry.next, saved);
}

#[test]
fn расчёт_должен_сохранять_каждую_секунду_при_дроблении_перерыва() {
    let mut state = enabled(0);
    let mut credited = 0;
    let mut excess = 0;
    for now in 1..=LIMIT_SECS + 2 {
        let part = state.propose(now, Continue);
        credited += part.credited_secs;
        excess += part.excess_secs;
        state = reload(part.next);
        let whole = enabled(0).propose(now, Continue);
        assert_eq!((now, credited, excess), seconds(whole));
        assert_eq!(state, whole.next);
    }
}

#[test]
fn повторное_включение_не_должно_сбрасывать_лимит_работающего_задания() {
    let full = enabled(0).propose(LIMIT_SECS, Continue).next;
    let repeated = full.propose(LIMIT_SECS + 1, Enable);
    assert_eq!(repeated.next, full);
    assert_eq!(
        seconds(repeated.next.propose(LIMIT_SECS + 2, Continue)),
        (2, 0, 2)
    );
}

#[test]
fn новый_перерыв_до_лимита_должен_иметь_собственные_восемь_часов() {
    let first = enabled(0).propose(HOUR, NextInterval);
    assert_eq!(seconds(first), (HOUR, HOUR, 0));
    let next = reload(first.next).propose(9 * HOUR, Continue);
    assert_eq!(seconds(next), (8 * HOUR, 8 * HOUR, 0));
}

#[test]
fn новый_перерыв_после_лимита_не_должен_возвращать_сверхлимитные_секунды() {
    let part = enabled(0).propose(7 * HOUR, Continue);
    let end = reload(part.next).propose(10 * HOUR, NextInterval);
    assert_eq!(seconds(end), (3 * HOUR, HOUR, 2 * HOUR));
    let replay = reload(end.next).propose(10 * HOUR, NextInterval);
    assert_eq!(seconds(replay), (0, 0, 0));
    assert_eq!(
        seconds(replay.next.propose(10 * HOUR + 1, Continue)),
        (1, 1, 0)
    );
}

#[test]
fn перевод_часов_назад_не_должен_открывать_закрытые_секунды() {
    let saved = enabled(10).propose(100, Continue).next;
    let rollback = saved.propose(5, Continue);
    assert!(rollback.clock_went_back);
    assert_eq!(seconds(rollback), (0, 0, 0));
    assert_eq!(rollback.next, saved);
    assert_eq!(seconds(rollback.next.propose(101, Continue)), (1, 1, 0));
}

#[test]
fn устаревший_запрос_нового_перерыва_не_должен_обновлять_лимит() {
    let saved = enabled(0).propose(10 * HOUR, Continue).next;
    let stale = reload(saved).propose(9 * HOUR, NextInterval);
    assert_eq!(stale.next, saved);
    assert_eq!(
        seconds(stale.next.propose(10 * HOUR + 1, Continue)),
        (1, 0, 1)
    );
}

#[test]
fn остановленный_учёт_должен_возобновляться_только_явно_без_оплаты_простоя() {
    let stopped = enabled(100).propose(105, Stop);
    assert_eq!(seconds(stopped), (5, 5, 0));
    let idle = reload(stopped.next);
    assert_eq!(idle.interval_start(), None);
    for event in [Continue, NextInterval, Stop] {
        let attempt = idle.propose(200, event);
        assert_eq!(seconds(attempt), (0, 0, 0));
        assert_eq!(attempt.next, idle);
    }
    let resumed = idle.propose(300, Enable);
    assert_eq!(seconds(resumed), (0, 0, 0));
    assert_eq!(seconds(resumed.next.propose(301, Continue)), (1, 1, 0));
}

#[test]
fn остановка_и_включение_при_откате_часов_не_должны_сдвигать_границу_назад() {
    let saved = enabled(0).propose(10 * HOUR, Continue).next;
    let stopped = saved.propose(7 * HOUR, Stop);
    assert_eq!(stopped.next.interval_start(), None);
    let resumed = reload(stopped.next).propose(8 * HOUR, Enable);
    assert!(resumed.clock_went_back);
    assert_eq!(
        seconds(resumed.next.propose(10 * HOUR + 1, Continue)),
        (1, 1, 0)
    );
}

#[test]
fn скачок_до_максимума_должен_ограничиваться_без_переполнения() {
    let jump = enabled(0).propose(u64::MAX, Continue);
    assert_eq!(seconds(jump), (u64::MAX, LIMIT_SECS, u64::MAX - LIMIT_SECS));
    let saved = reload(jump.next);
    assert_eq!(saved.confirmed_through(), u64::MAX);
    assert_eq!(seconds(saved.propose(u64::MAX, Continue)), (0, 0, 0));
}

#[test]
fn последний_интервал_шкалы_должен_сохранять_доступную_секунду() {
    let result = enabled(u64::MAX - 1).propose(u64::MAX, NextInterval);
    assert_eq!(seconds(result), (1, 1, 0));
    assert_eq!(result.next.interval_start(), Some(u64::MAX));
}

#[test]
fn загрузчик_должен_отклонять_начало_позже_подтверждённой_границы() {
    assert_eq!(Elapsed::restore(9, Some(10)), None);
}
