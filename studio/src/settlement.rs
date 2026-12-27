//! Расчёт одного фонового назначения в секундах реального времени.
//!
//! В R06 перед выходом передаём Stop, при загрузке используем Pause и после
//! согласия Enable. В R07 для разрешённого перерыва сохраняем часы (Continue),
//! на границе нового перерыва передаём NextInterval. Пауза и скорость показа
//! другого боя сюда не поступают. Перед ручным вмешательством нужен Stop.
//!
//! Для переменной длительности повторно запрашиваем исход неполной встречи
//! по тому же ключу. Это экономит место в снимке и требует неизменных правил
//! попытки. Внутри расчёта храним одну встречу и сводку внешнего вычислителя.
//! Каждый шаг тратит минимум секунду из лимита Elapsed, даже после скачка часов.

use crate::assignments::{Assignments, AttemptId, Group};
use crate::elapsed::{Elapsed, Event, LIMIT_SECS};
use std::convert::Infallible;
use std::num::NonZeroU64;

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct EncounterId {
    pub attempt: AttemptId,
    /// Нумерация с единицы внутри назначения.
    pub number: u64,
}

pub struct Encounter<R> {
    pub id: EncounterId,
    pub duration_secs: NonZeroU64,
    pub elite: bool,
    pub outcome: Outcome<R>,
}

pub enum Outcome<R> {
    Victory(R),
    Defeat,
}

/// Чистый расчёт по закреплённым условиям попытки. Повтор ключа даёт тот же
/// исход. Сводка начинается пустой, переполнение возвращается как ошибка.
/// Оба метода работают без выдачи имущества и без записи в кампанию.
pub trait Evaluator {
    type Reward;
    type Earnings: Default;
    type Error;

    fn encounter(&self, id: EncounterId) -> Result<Encounter<Self::Reward>, Self::Error>;
    fn accumulate(
        &self,
        earnings: &mut Self::Earnings,
        id: EncounterId,
        reward: Self::Reward,
    ) -> Result<(), Self::Error>;
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum OnLoad {
    /// В том числе после аварийного выхода и до согласия на новый режим.
    Pause,
    Continue,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct Snapshot {
    pub attempt: AttemptId,
    pub elapsed: Elapsed,
    pub completed: u64,
    pub partial_secs: u64,
    pub defeated: bool,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct Settlement(Snapshot);

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum StopReason {
    Requested,
    Defeat,
}

/// Только новые результаты. Для повторного просмотра кампания хранит этот
/// отчёт вместе с выдачей. Пустой повтор не заменяет прошлую выдачу.
#[derive(Clone, Debug, Eq, PartialEq)]
pub struct Report<T> {
    pub attempt: AttemptId,
    pub completed_before: u64,
    /// Включая последнюю проигранную встречу, если она была.
    pub completed: u64,
    pub elite: u64,
    pub earned: T,
    /// Весь интервал равен worked_secs + after_defeat_secs + excess_secs.
    pub elapsed_secs: u64,
    pub worked_secs: u64,
    /// Остаток разрешённого времени после первой неудачи, без превышения лимита.
    pub after_defeat_secs: u64,
    /// Лимит всего перерыва по правилам на момент расчёта.
    pub limit_secs: u64,
    pub excess_secs: u64,
    pub clock_went_back: bool,
    pub stop: Option<StopReason>,
}

#[derive(Debug)]
#[must_use = "Примените расчёт к черновику кампании или отбросьте целиком"]
pub struct Proposal<T> {
    before: Settlement,
    next: Settlement,
    report: Report<T>,
}

#[derive(Debug, Eq, PartialEq)]
pub enum Error<E = Infallible> {
    StaleAttempt,
    Intervening,
    Defeated,
    InvalidSnapshot,
    UnexpectedEncounter,
    CounterOverflow,
    Evaluation(E),
    StaleProposal,
}

impl Settlement {
    /// Только при явном старте нового назначения. Для продолжения нужен restore.
    pub fn start(groups: &Assignments, attempt: AttemptId, now: u64) -> Result<Self, Error> {
        check_background(groups, attempt)?;
        Ok(Self(Snapshot {
            attempt,
            elapsed: Elapsed::default().propose(now, Event::Enable).next,
            completed: 0,
            partial_secs: 0,
            defeated: false,
        }))
    }

    pub fn snapshot(self) -> Snapshot {
        self.0
    }

    /// Проверку длительности незавершённой встречи выполняем при её расчёте.
    pub fn restore(mut saved: Snapshot, on_load: OnLoad) -> Result<Self, Error> {
        let through = saved.elapsed.confirmed_through();
        if saved
            .completed
            .checked_add(saved.partial_secs)
            .is_none_or(|min| min > through)
            || (saved.defeated
                && (saved.completed == 0
                    || saved.partial_secs != 0
                    || saved.elapsed.interval_start().is_some()))
        {
            return Err(Error::InvalidSnapshot);
        }
        if on_load == OnLoad::Pause {
            saved.elapsed = saved.elapsed.propose(through, Event::Stop).next;
        }
        Ok(Self(saved))
    }

    pub fn propose<C: Evaluator>(
        self,
        groups: &Assignments,
        now: u64,
        event: Event,
        evaluator: &C,
    ) -> Result<Proposal<C::Earnings>, Error<C::Error>> {
        let mut next = self.0;
        check_background(groups, next.attempt)?;
        if next.defeated {
            return Err(Error::Defeated);
        }

        let time = next.elapsed.propose(now, event);
        next.elapsed = time.next;
        let mut remaining = time.credited_secs;
        let mut earned = C::Earnings::default();
        let mut elite = 0;
        while remaining > 0 {
            let id = EncounterId {
                attempt: next.attempt,
                number: next
                    .completed
                    .checked_add(1)
                    .ok_or(Error::CounterOverflow)?,
            };
            let encounter = evaluator.encounter(id).map_err(Error::Evaluation)?;
            if encounter.id != id {
                return Err(Error::UnexpectedEncounter);
            }
            // Вычитаем уже пройденное, чтобы не складывать два больших интервала.
            let duration = encounter.duration_secs.get();
            if next.partial_secs >= duration {
                return Err(Error::InvalidSnapshot);
            }
            let needed = duration - next.partial_secs;
            if remaining < needed {
                next.partial_secs += remaining;
                remaining = 0;
                break;
            }
            remaining -= needed;
            next.partial_secs = 0;
            next.completed = id.number;
            elite += u64::from(encounter.elite);
            match encounter.outcome {
                Outcome::Victory(reward) => evaluator
                    .accumulate(&mut earned, id, reward)
                    .map_err(Error::Evaluation)?,
                Outcome::Defeat => {
                    next.defeated = true;
                    next.elapsed = self.0.elapsed.propose(now, Event::Stop).next;
                    break;
                }
            }
        }

        let stop = if next.defeated {
            Some(StopReason::Defeat)
        } else if event == Event::Stop && self.0.elapsed.interval_start().is_some() {
            Some(StopReason::Requested)
        } else {
            None
        };
        Ok(Proposal {
            before: self,
            next: Self(next),
            report: Report {
                attempt: next.attempt,
                completed_before: self.0.completed,
                completed: next.completed - self.0.completed,
                elite,
                earned,
                elapsed_secs: time.elapsed_secs,
                worked_secs: time.credited_secs - remaining,
                after_defeat_secs: remaining,
                limit_secs: LIMIT_SECS,
                excess_secs: time.excess_secs,
                clock_went_back: time.clock_went_back,
                stop,
            },
        })
    }
}

impl<T> Proposal<T> {
    /// Владелец кампании проверяет поколение и ревизию, применяет к черновику
    /// и одной записью подтверждает часы, награды, отчёт и при поражении
    /// завершение назначения. При сбое отбрасывает весь черновик.
    pub fn apply(self, groups: &Assignments, draft: &mut Settlement) -> Result<Report<T>, Error> {
        check_background(groups, self.before.0.attempt)?;
        if *draft != self.before {
            return Err(Error::StaleProposal);
        }
        *draft = self.next;
        Ok(self.report)
    }
}

fn check_background<E>(groups: &Assignments, attempt: AttemptId) -> Result<(), Error<E>> {
    if groups.group(Group::Background).map(|a| a.attempt) != Some(attempt) {
        return Err(Error::StaleAttempt);
    }
    if groups.snapshot().intervening {
        return Err(Error::Intervening);
    }
    Ok(())
}

#[cfg(test)]
#[path = "settlement/tests.rs"]
mod tests;
