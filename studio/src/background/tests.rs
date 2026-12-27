use super::*;
use crate::{
    assignments::AttemptId,
    ids::{HeroId, ItemId},
    settlement::{Encounter, EncounterId, Outcome},
};
use std::num::NonZeroU64;

#[derive(Clone, Copy, Debug, Default, Eq, PartialEq)]
struct Change {
    reward: u64,
    spent: u64,
}

#[derive(Clone, Debug, Eq, PartialEq)]
struct Account {
    owner: HeroId,
    balance: u64,
    supplies: u64,
}

type Job = Background<Account, Change>;

struct Sample {
    defeat: Option<u64>,
}

const WINS: Sample = Sample { defeat: None };

impl Evaluator for Sample {
    type Reward = u64;
    type Earnings = Change;
    type Error = &'static str;

    fn encounter(&self, id: EncounterId) -> Result<Encounter<u64>, Self::Error> {
        Ok(Encounter {
            id,
            duration_secs: NonZeroU64::new(120).unwrap(),
            elite: false,
            outcome: if self.defeat == Some(id.number) {
                Outcome::Defeat
            } else {
                Outcome::Victory(3)
            },
        })
    }

    fn accumulate(
        &self,
        total: &mut Change,
        _: EncounterId,
        reward: u64,
    ) -> Result<(), Self::Error> {
        total.reward = total.reward.checked_add(reward).ok_or("переполнение")?;
        total.spent = total.spent.checked_add(1).ok_or("переполнение")?;
        Ok(())
    }
}

fn post(
    account: &Account,
    party: &Assignment,
    report: &Report<Change>,
) -> Result<Account, &'static str> {
    if party.attempt != report.attempt || party.members[0].hero != account.owner {
        return Err("другое назначение");
    }
    let mut next = account.clone();
    next.balance = next
        .balance
        .checked_add(report.earned.reward)
        .ok_or("переполнение")?;
    next.supplies = next
        .supplies
        .checked_sub(report.earned.spent)
        .ok_or("не хватает запаса")?;
    Ok(next)
}

fn member(id: u64) -> Member {
    Member {
        hero: HeroId::new(id).unwrap(),
        equipped: vec![ItemId::new(u128::from(id)).unwrap()],
    }
}

fn setup(supplies: u64) -> Job {
    let mut groups = Assignments::default();
    groups.start(Group::Active, vec![member(1)]).unwrap();
    let data = Account {
        owner: member(2).hero,
        balance: 0,
        supplies,
    };
    Job::start(&groups, vec![member(2)], 0, data).unwrap()
}

fn advance(job: &mut Job, now: u64, event: Event) -> Report<Change> {
    let pending = job.propose(now, event, &WINS).unwrap();
    job.confirm(pending, post).unwrap()
}

#[test]
fn два_предложения_одного_интервала_должны_изменить_счёт_один_раз() {
    let mut job = setup(5);
    let first = job.propose(240, Event::Continue, &WINS).unwrap();
    let second = job.propose(240, Event::Continue, &WINS).unwrap();
    job.confirm(first, post).unwrap();
    assert_eq!(
        job.confirm(second, post),
        Err(Error::Settlement(settlement::Error::StaleProposal))
    );
    let data = job.snapshot().data;
    assert_eq!((data.balance, data.supplies), (6, 3));
}

#[test]
fn повтор_после_двух_загрузок_не_должен_менять_выдачу_и_отчёт() {
    let mut job = setup(5);
    let report = advance(&mut job, 240, Event::Continue);
    let saved = job.snapshot();
    for _ in 0..2 {
        job = Job::restore(job.snapshot(), OnLoad::Continue).unwrap();
        let pending = job.propose(240, Event::Continue, &WINS).unwrap();
        job.confirm(pending, |_, _, _| -> Result<Account, ()> {
            panic!("повторное списание")
        })
        .unwrap();
        assert_eq!(job.last_report(), Some(&report));
        assert_eq!(job.snapshot(), saved);
    }
}

#[test]
fn ошибка_списания_не_должна_подтверждать_время_или_часть_выдачи() {
    let mut job = setup(2);
    advance(&mut job, 150, Event::Continue);
    let before = job.snapshot();
    let pending = job.propose(360, Event::Stop, &WINS).unwrap();
    assert_eq!(
        job.confirm(pending, post),
        Err(Error::Projection("не хватает запаса"))
    );
    assert_eq!(job.snapshot(), before);

    let mut restored = Job::restore(job.snapshot(), OnLoad::Continue).unwrap();
    let retry = advance(&mut restored, 240, Event::Continue);
    assert_eq!((retry.worked_secs, retry.completed), (90, 1));
}

#[test]
fn пауза_при_загрузке_должна_сохранить_остаток_без_оплаты_перерыва() {
    let mut job = setup(5);
    advance(&mut job, 110, Event::Continue);
    let mut job = Job::restore(job.snapshot(), OnLoad::Pause).unwrap();
    advance(&mut job, 900, Event::Continue);
    advance(&mut job, 1000, Event::Enable);
    let report = advance(&mut job, 1010, Event::Continue);
    assert_eq!((report.completed, report.worked_secs), (1, 10));
    assert_eq!(job.snapshot().data.balance, 3);
}

#[test]
fn остановка_должна_исключать_начисления_даже_после_загрузки() {
    let mut job = setup(5);
    advance(&mut job, 180, Event::Stop);
    let saved = job.snapshot();
    let mut job = Job::restore(saved.clone(), OnLoad::Continue).unwrap();
    advance(&mut job, 900, Event::NextInterval);
    assert_eq!(job.snapshot(), saved);
    assert_eq!(saved.data.balance, 3);
}

#[test]
fn вмешательство_должно_требовать_подтверждения_времени_до_команды() {
    let mut job = setup(5);
    assert_eq!(job.intervene(), Err(Error::StopRequired));
}

#[test]
fn возврат_управления_не_должен_восстанавливать_право_старого_ответа() {
    let mut job = setup(5);
    let pending = job.propose(120, Event::Continue, &WINS).unwrap();
    let before = job.snapshot();
    advance(&mut job, 0, Event::Stop);
    job.intervene().unwrap();
    job.return_control().unwrap();
    advance(&mut job, 0, Event::Enable);
    assert_eq!(job.snapshot().progress, before.progress);
    assert_eq!(
        job.confirm(pending, post),
        Err(Error::Settlement(settlement::Error::StaleProposal))
    );
    assert_eq!(job.snapshot().data, before.data);
}

#[test]
fn вмешательство_после_загрузки_должно_сохранять_паузу_активной_группы() {
    let mut job = setup(5);
    advance(&mut job, 30, Event::Stop);
    job.intervene().unwrap();
    let mut job = Job::restore(job.snapshot(), OnLoad::Continue).unwrap();
    assert_eq!(job.groups().controlled_group(), Some(Group::Background));
    assert_eq!(
        job.propose(300, Event::Enable, &WINS).unwrap_err(),
        settlement::Error::Intervening
    );
    job.return_control().unwrap();
    assert_eq!(job.groups().controlled_group(), Some(Group::Active));
    assert_eq!(job.snapshot().progress.partial_secs, 30);
}

#[test]
fn перезапуск_не_должен_принимать_ответ_прежнего_сеанса() {
    let job = setup(5);
    let pending = job.propose(120, Event::Continue, &WINS).unwrap();
    let mut restored = Job::restore(job.snapshot(), OnLoad::Continue).unwrap();
    assert_eq!(
        restored.confirm(pending, post),
        Err(Error::Settlement(settlement::Error::StaleProposal))
    );
}

#[test]
fn поражение_должно_закрыть_только_фон_с_оплатой_предыдущих_побед() {
    let mut job = setup(20);
    let active = job.groups().snapshot().active.clone();
    let pending = job
        .propose(36000, Event::Continue, &Sample { defeat: Some(12) })
        .unwrap();
    job.confirm(pending, post).unwrap();
    let restored = Job::restore(job.snapshot(), OnLoad::Continue).unwrap();
    let saved = restored.snapshot();
    let report = restored.last_report().unwrap();
    assert_eq!(
        (report.completed, report.stop),
        (12, Some(StopReason::Defeat))
    );
    assert_eq!((saved.data.balance, saved.data.supplies), (33, 9));
    assert_eq!(saved.groups.active, active);
    assert_eq!(saved.groups.background, None);
    assert_eq!(saved.progress.elapsed.interval_start(), None);
    assert_eq!(
        restored.propose(36001, Event::Enable, &WINS).unwrap_err(),
        settlement::Error::StaleAttempt
    );
}

#[test]
fn отказ_при_поражении_не_должен_освобождать_назначение() {
    let mut job = setup(0);
    let before = job.snapshot();
    let pending = job
        .propose(240, Event::Continue, &Sample { defeat: Some(2) })
        .unwrap();
    assert_eq!(
        job.confirm(pending, post),
        Err(Error::Projection("не хватает запаса"))
    );
    assert_eq!(job.snapshot(), before);
}

#[test]
fn перезапуск_внутри_перерыва_не_должен_обновлять_восьмичасовой_лимит() {
    let mut job = setup(300);
    advance(&mut job, 4 * 3600, Event::Continue);
    let mut job = Job::restore(job.snapshot(), OnLoad::Continue).unwrap();
    let report = advance(&mut job, 10 * 3600, Event::Continue);
    assert_eq!(report.excess_secs, 2 * 3600);
    let saved = job.snapshot();
    assert_eq!(saved.progress.completed, 240);
    assert_eq!((saved.data.balance, saved.data.supplies), (720, 60));
}

#[test]
fn откат_часов_после_загрузки_не_должен_открыть_оплаченное_время() {
    let mut job = setup(5);
    advance(&mut job, 239, Event::Continue);
    let mut job = Job::restore(job.snapshot(), OnLoad::Continue).unwrap();
    assert!(advance(&mut job, 1, Event::Continue).clock_went_back);
    let report = advance(&mut job, 240, Event::Continue);
    assert_eq!((report.worked_secs, job.snapshot().data.balance), (1, 6));
}

#[test]
fn загрузка_не_должна_соединять_прогресс_и_чужое_назначение() {
    let mut saved = setup(5).snapshot();
    saved.progress.attempt = AttemptId::new(1).unwrap();
    assert_eq!(
        Job::restore(saved, OnLoad::Continue).unwrap_err(),
        Error::InvalidSnapshot
    );
}

#[test]
fn загрузка_не_должна_принимать_отчёт_от_другой_границы() {
    let mut job = setup(5);
    advance(&mut job, 120, Event::Continue);
    let mut saved = job.snapshot();
    saved.last.as_mut().unwrap().completed_before = u64::MAX;
    assert_eq!(
        Job::restore(saved, OnLoad::Continue).unwrap_err(),
        Error::InvalidSnapshot
    );
}

#[test]
fn вмешательство_должно_отменять_заранее_подготовленное_возобновление() {
    let mut job = setup(5);
    advance(&mut job, 30, Event::Stop);
    let pending = job.propose(300, Event::Enable, &WINS).unwrap();
    job.intervene().unwrap();
    job.return_control().unwrap();
    assert_eq!(
        job.confirm(pending, post),
        Err(Error::Settlement(settlement::Error::StaleProposal))
    );
}

#[test]
fn пауза_при_загрузке_не_должна_маскировать_одновременное_управление_и_автономный_учёт() {
    let mut saved = setup(5).snapshot();
    saved.groups.intervening = true;
    assert_eq!(
        Job::restore(saved, OnLoad::Pause).unwrap_err(),
        Error::InvalidSnapshot
    );
}
