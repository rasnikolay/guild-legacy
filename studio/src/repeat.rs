//! R10. Один автомат на одну встречу. Храним последнюю проверенную сборку
//! и отчёт последнего повтора, без журнала боёв. Пробный порог допуска равен трём.
//!
//! Владелец кампании сверяет ревизию, резервирует фоновое место и даёт номер
//! назначения из assignments. Внутри него нумеруем только завершённые бои R07.
//! До боя вызвать recheck. Для готового боя в черновике вызвать confirm, выставить
//! sorting::Facts::target по защищённым ID до сортировки, записать вместе выдачу,
//! снимок, точку боя и учтённое время. При отказе отбросить весь черновик.
//! Снимок и отчёт сами по себе не разрешают выдачу или возобновление задания.

use crate::ids::{HeroId, ItemId};
use std::collections::{BTreeMap, BTreeSet};
use std::num::{NonZeroU32, NonZeroU64};

pub const REQUIRED_WINS: u8 = 3;
pub const SAMPLE: usize = 20;
pub type Code = NonZeroU32;

/// Значимые версии поставляет кампания. Включить привязку вещей к героям,
/// их усиления и боевые параметры. Имена и оформление версию не меняют.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct Setup {
    pub boss: Code,
    pub difficulty: Code,
    pub formation: [Option<HeroId>; 5],
    pub equipment: NonZeroU64,
    pub talents: NonZeroU64,
    pub tactics: NonZeroU64,
    pub rules: NonZeroU64,
}

impl Setup {
    fn valid(self) -> bool {
        self.formation.iter().any(Option::is_some)
            && self
                .formation
                .iter()
                .enumerate()
                .all(|(i, hero)| hero.is_none() || !self.formation[..i].contains(hero))
    }
}

/// Результаты одной и той же панели сценариев из симулятора, без команд кампании.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct Trial {
    pub ticks: u64,
    pub defeat: Option<Code>,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct Comparison {
    pub wins: usize,
    pub median_ticks: u64,
    pub common_defeat: Option<Code>,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Outcome {
    ManualWin,
    AutonomousWin,
    Defeat,
}

#[derive(Clone, Copy, Debug, Default, Eq, PartialEq)]
pub struct Goals {
    pub wins: Option<NonZeroU64>,
    pub part: Option<Code>,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct Attempt {
    pub assignment: NonZeroU64,
    pub number: NonZeroU64,
}

/// Только новые экземпляры текущего боя из черновика кампании.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct Arrival {
    pub item: ItemId,
    pub part: Option<Code>,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Stop {
    Target(Arrival),
    Limit,
    Unavailable,
    Defeat,
    Incompatible,
    Manual,
    Intervention,
    Exhausted,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct Series {
    pub assignment: NonZeroU64,
    pub setup: Setup,
    pub goals: Goals,
    pub wins: u64,
    pub stop: Option<Stop>,
}

impl Series {
    /// При поражении последний бой завершён, но победы за него нет.
    pub fn completed(&self) -> u64 {
        self.wins
            .saturating_add(u64::from(self.stop == Some(Stop::Defeat)))
    }

    fn next(&self) -> Option<Attempt> {
        if self.stop.is_some() {
            return None;
        }
        Some(Attempt {
            assignment: self.assignment,
            number: NonZeroU64::new(self.wins.checked_add(1)?)?,
        })
    }

    fn limit(&self) -> Option<Stop> {
        if self
            .goals
            .wins
            .is_some_and(|limit| self.wins == limit.get())
        {
            Some(Stop::Limit)
        } else if self.wins == u64::MAX {
            Some(Stop::Exhausted)
        } else {
            None
        }
    }

    fn valid(&self) -> bool {
        if self.assignment.get() <= u64::from(REQUIRED_WINS)
            || !self.setup.valid()
            || self.goals.wins.is_some_and(|limit| self.wins > limit.get())
        {
            return false;
        }
        match self.stop {
            Some(Stop::Target(hit)) => {
                self.wins > 0 && hit.part.is_some() && hit.part == self.goals.part
            }
            Some(Stop::Intervention) => self.wins > 0,
            Some(Stop::Limit | Stop::Exhausted) => self.stop == self.limit(),
            _ => self.limit().is_none(),
        }
    }
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct Snapshot {
    pub setup: Setup,
    pub won_before: bool,
    /// Достаточно хранить число побед до порога включительно.
    pub consecutive: u8,
    pub last_assignment: u64,
    pub series: Option<Series>,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Error {
    InvalidSetup,
    InvalidSnapshot,
    TrainingLocked,
    NotQualified,
    Running,
    Inactive,
    StaleAssignment,
    UnexpectedAttempt,
    InvalidArrivals,
}

#[derive(Debug, Eq, PartialEq)]
#[must_use = "Сначала защитить все отмеченные экземпляры, затем применить сортировку"]
pub enum Confirmation {
    Victory {
        protected: BTreeSet<ItemId>,
    },
    Defeat,
    /// Бой не принят. Закрыть только задание, без оплаты этой попытки.
    Halted(Stop),
}

#[derive(Debug, Eq, PartialEq)]
pub struct Repeat(Snapshot);

impl Repeat {
    /// Старые победы открывают тренировку, история самостоятельности начинается с нуля.
    /// last_assignment — уже использованный номер кампании на момент переноса.
    pub fn new(setup: Setup, won_before: bool, last_assignment: u64) -> Result<Self, Error> {
        if !setup.valid() {
            return Err(Error::InvalidSetup);
        }
        Ok(Self(Snapshot {
            setup,
            won_before,
            consecutive: 0,
            last_assignment,
            series: None,
        }))
    }

    pub fn snapshot(&self) -> Snapshot {
        self.0
    }

    /// Сверить с независимой точкой фонового задания кампании. Для закрытого
    /// задания передать None. Актуальность сборки проверяет recheck до первого боя.
    pub fn restore(saved: Snapshot, expected: Option<Attempt>) -> Result<Self, Error> {
        if !saved.setup.valid()
            || saved.consecutive > REQUIRED_WINS
            || u64::from(saved.consecutive) > saved.last_assignment
            || (!saved.won_before && saved.consecutive > 0)
        {
            return Err(Error::InvalidSnapshot);
        }
        if let Some(run) = saved.series {
            let id = run.assignment.get();
            if !run.valid()
                || !saved.won_before
                || run.setup.boss != saved.setup.boss
                || id > saved.last_assignment
                || (run.stop.is_none() && id != saved.last_assignment)
            {
                return Err(Error::InvalidSnapshot);
            }
            let proof = match run.stop {
                Some(Stop::Defeat | Stop::Intervention | Stop::Incompatible) => 0,
                _ => REQUIRED_WINS,
            };
            let later = saved.last_assignment - id;
            if later == 0 && (saved.setup != run.setup || saved.consecutive != proof) {
                return Err(Error::InvalidSnapshot);
            }
            if (proof == 0 || saved.setup != run.setup) && later < u64::from(saved.consecutive) {
                return Err(Error::InvalidSnapshot);
            }
        }
        let state = Self(saved);
        if state.next() != expected {
            return Err(Error::UnexpectedAttempt);
        }
        Ok(state)
    }

    /// Медиана по всем боям округляется вниз. При равной частоте выбираем меньший код.
    pub fn training(&self, panel: &[Trial; SAMPLE]) -> Result<Comparison, Error> {
        if !self.0.won_before {
            return Err(Error::TrainingLocked);
        }
        let mut defeats = BTreeMap::new();
        let mut wins = 0;
        let mut ticks = panel.map(|trial| {
            if let Some(code) = trial.defeat {
                *defeats.entry(code).or_insert(0) += 1;
            } else {
                wins += 1;
            }
            trial.ticks
        });
        ticks.sort_unstable();
        Ok(Comparison {
            wins,
            median_ticks: ticks[SAMPLE / 2 - 1].midpoint(ticks[SAMPLE / 2]),
            common_defeat: defeats
                .into_iter()
                .rev()
                .max_by_key(|&(_, count)| count)
                .map(|(code, _)| code),
        })
    }

    fn check_assignment(&self, assignment: NonZeroU64, setup: Setup) -> Result<(), Error> {
        if self.next().is_some() {
            return Err(Error::Running);
        }
        if assignment.get() <= self.0.last_assignment {
            return Err(Error::StaleAssignment);
        }
        if setup.boss != self.0.setup.boss || !setup.valid() {
            return Err(Error::InvalidSetup);
        }
        Ok(())
    }

    /// Одна реальная попытка. Кампания сохраняет награду за обе разновидности победы.
    pub fn single(
        &mut self,
        assignment: NonZeroU64,
        setup: Setup,
        outcome: Outcome,
    ) -> Result<(), Error> {
        self.check_assignment(assignment, setup)?;
        self.0.consecutive = match outcome {
            Outcome::AutonomousWin if self.0.setup == setup => {
                (self.0.consecutive + 1).min(REQUIRED_WINS)
            }
            Outcome::AutonomousWin => 1,
            _ => 0,
        };
        self.0.setup = setup;
        self.0.won_before |= outcome != Outcome::Defeat;
        self.0.last_assignment = assignment.get();
        Ok(())
    }

    /// Только явная команда игрока после резервирования места в черновике.
    pub fn start(
        &mut self,
        assignment: NonZeroU64,
        setup: Setup,
        goals: Goals,
    ) -> Result<(), Error> {
        self.check_assignment(assignment, setup)?;
        if self.0.consecutive != REQUIRED_WINS || self.0.setup != setup {
            return Err(Error::NotQualified);
        }
        self.0.last_assignment = assignment.get();
        self.0.series = Some(Series {
            assignment,
            setup,
            goals,
            wins: 0,
            stop: None,
        });
        Ok(())
    }

    pub fn next(&self) -> Option<Attempt> {
        self.0.series.as_ref()?.next()
    }

    fn current(&mut self, attempt: Attempt) -> Result<&mut Series, Error> {
        let series = self.0.series.as_mut().ok_or(Error::Inactive)?;
        if series.next().ok_or(Error::Inactive)? != attempt {
            return Err(Error::UnexpectedAttempt);
        }
        Ok(series)
    }

    pub fn stop(&mut self, attempt: Attempt) -> Result<(), Error> {
        self.current(attempt)?.stop = Some(Stop::Manual);
        Ok(())
    }

    /// None означает утрату доступа к маршруту, месту или участникам.
    pub fn recheck(
        &mut self,
        attempt: Attempt,
        available: Option<Setup>,
    ) -> Result<Option<Stop>, Error> {
        let series = self.current(attempt)?;
        match available {
            None => series.stop = Some(Stop::Unavailable),
            Some(setup) if setup != series.setup => {
                series.stop = Some(Stop::Incompatible);
                self.0.consecutive = 0;
                return Ok(Some(Stop::Incompatible));
            }
            Some(_) => {}
        }
        Ok(series.stop)
    }

    /// Только для завершённого боя. При совпадении целей предмет важнее лимита.
    /// Вмешательство всегда прерывает допуск и сохраняет защиту находок.
    pub fn confirm(
        &mut self,
        attempt: Attempt,
        available: Option<Setup>,
        outcome: Outcome,
        arrivals: &[Arrival],
    ) -> Result<Confirmation, Error> {
        if let Some(reason) = self.recheck(attempt, available)? {
            return Ok(Confirmation::Halted(reason));
        }
        let series = self.current(attempt)?;
        if outcome == Outcome::Defeat {
            if !arrivals.is_empty() {
                return Err(Error::InvalidArrivals);
            }
            series.stop = Some(Stop::Defeat);
            self.0.consecutive = 0;
            return Ok(Confirmation::Defeat);
        }
        let mut seen = BTreeSet::new();
        let mut protected = BTreeSet::new();
        let mut hit = None;
        for &arrival in arrivals {
            if !seen.insert(arrival.item) {
                return Err(Error::InvalidArrivals);
            }
            if arrival.part.is_some() && arrival.part == series.goals.part {
                protected.insert(arrival.item);
                hit.get_or_insert(arrival);
            }
        }
        series.wins = attempt.number.get();
        if outcome == Outcome::ManualWin {
            series.stop = Some(Stop::Intervention);
            self.0.consecutive = 0;
        } else {
            series.stop = hit.map(Stop::Target).or_else(|| series.limit());
        }
        Ok(Confirmation::Victory { protected })
    }
}

#[cfg(test)]
#[path = "repeat/tests.rs"]
mod tests;
