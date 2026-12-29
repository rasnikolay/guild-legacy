//! Одно подтверждённое фоновое назначение и его последняя сводка.
//!
//! Владелец передаёт отметки времени из одной шкалы и неизменный для попытки
//! Evaluator. Перед выходом без автономного режима и перед вмешательством
//! подтверждает Stop. После паузы нужен явный Enable. Для разрешённого перерыва
//! загружает Continue и только на границе нового перерыва передаёт NextInterval.
//!
//! Снимок хранится целиком, включая данные D для начислений и расходов.
//! Проверка версии кампании, закрепление правил, состояние ручного боя и запись
//! снимка остаются у вызывающего кода. При отказе записи надо восстановить
//! последнюю подтверждённую версию, не публикуя результат черновика.

use crate::{
    assignments::{self, Assignment, Assignments, Group, Member},
    elapsed::Event,
    settlement::{self, Evaluator, OnLoad, Report, Settlement, StopReason},
};
use std::{convert::Infallible, sync::Arc};

#[derive(Clone, Debug, Eq, PartialEq)]
pub struct Snapshot<D, T> {
    pub groups: assignments::Snapshot,
    pub progress: settlement::Snapshot,
    pub data: D,
    /// Последнее завершение, остановка или превышение лимита. Пустой повтор
    /// и продвижение внутри встречи не стирают сводку.
    pub last: Option<Report<T>>,
}

#[derive(Debug, Eq, PartialEq)]
pub enum Error<E = Infallible> {
    Assignment(assignments::Error),
    Settlement(settlement::Error),
    InvalidSnapshot,
    StopRequired,
    Projection(E),
}

#[derive(Debug)]
pub struct Background<D, T> {
    groups: Assignments,
    progress: Settlement,
    data: D,
    last: Option<Report<T>>,
    // Даже при возврате к тем же часам и составу старые ответы недействительны.
    // Ключ живёт только в памяти и не восстанавливается из снимка.
    generation: Arc<()>,
}

#[derive(Debug)]
#[must_use]
pub struct Pending<T> {
    generation: Arc<()>,
    proposal: settlement::Proposal<T>,
}

impl<D, T> Background<D, T> {
    /// Создаёт новое назначение в копии составов. Занятый фон нельзя
    /// перезапустить с нулевым прогрессом.
    pub fn start(
        groups: &Assignments,
        members: Vec<Member>,
        now: u64,
        data: D,
    ) -> Result<Self, Error> {
        let mut groups =
            Assignments::restore(groups.snapshot().clone()).map_err(Error::Assignment)?;
        let attempt = groups
            .start(Group::Background, members)
            .map_err(Error::Assignment)?;
        let progress = Settlement::start(&groups, attempt, now).map_err(Error::Settlement)?;
        Ok(Self {
            groups,
            progress,
            data,
            last: None,
            generation: Arc::new(()),
        })
    }

    /// Проверяет связи между частями. Содержимое D и T проверяет их владелец.
    pub fn restore(saved: Snapshot<D, T>, on_load: OnLoad) -> Result<Self, Error> {
        let groups = Assignments::restore(saved.groups).map_err(Error::Assignment)?;
        let point = saved.progress;
        let progress = Settlement::restore(point, on_load).map_err(Error::Settlement)?;
        let background = groups.group(Group::Background);
        if point.defeated {
            if background.is_some()
                || point.attempt.get() > groups.snapshot().last_attempt
                || groups
                    .group(Group::Active)
                    .is_some_and(|a| a.attempt == point.attempt)
            {
                return Err(Error::InvalidSnapshot);
            }
        } else if background.map(|a| a.attempt) != Some(point.attempt)
            || (groups.snapshot().intervening && point.elapsed.interval_start().is_some())
        {
            return Err(Error::InvalidSnapshot);
        }
        match &saved.last {
            Some(report)
                if report.attempt == point.attempt
                    && report.completed_before.checked_add(report.completed)
                        == Some(point.completed)
                    && (report.stop == Some(StopReason::Defeat)) == point.defeated
                    && (!point.defeated || report.completed > 0) => {}
            None if point.completed == 0 => {}
            _ => return Err(Error::InvalidSnapshot),
        }
        Ok(Self {
            groups,
            progress,
            data: saved.data,
            last: saved.last,
            generation: Arc::new(()),
        })
    }

    pub fn snapshot(&self) -> Snapshot<D, T>
    where
        D: Clone,
        T: Clone,
    {
        Snapshot {
            groups: self.groups.snapshot().clone(),
            progress: self.progress.snapshot(),
            data: self.data.clone(),
            last: self.last.clone(),
        }
    }

    pub fn groups(&self) -> &Assignments {
        &self.groups
    }

    pub fn last_report(&self) -> Option<&Report<T>> {
        self.last.as_ref()
    }

    pub fn intervene(&mut self) -> Result<(), Error> {
        let point = self.progress.snapshot();
        if point.elapsed.interval_start().is_some() {
            return Err(Error::StopRequired);
        }
        self.groups
            .intervene(point.attempt)
            .map_err(Error::Assignment)?;
        self.generation = Arc::new(());
        Ok(())
    }

    /// Возврат управления сам по себе не включает учёт времени.
    pub fn return_control(&mut self) -> Result<(), Error> {
        self.groups
            .return_control(self.progress.snapshot().attempt)
            .map_err(Error::Assignment)
    }

    pub fn propose<C: Evaluator<Earnings = T>>(
        &self,
        now: u64,
        event: Event,
        evaluator: &C,
    ) -> Result<Pending<T>, settlement::Error<C::Error>> {
        let proposal = self.progress.propose(&self.groups, now, event, evaluator)?;
        Ok(Pending {
            generation: Arc::clone(&self.generation),
            proposal,
        })
    }

    /// project строит новые данные без внешних эффектов, только для завершённых
    /// встреч. Получает фактический состав до освобождения группы. При ошибке
    /// можно заново предложить тот же интервал. Отчёт служит только для показа.
    pub fn confirm<E>(
        &mut self,
        pending: Pending<T>,
        project: impl FnOnce(&D, &Assignment, &Report<T>) -> Result<D, E>,
    ) -> Result<Report<T>, Error<E>>
    where
        T: Clone,
    {
        if !Arc::ptr_eq(&self.generation, &pending.generation) {
            return Err(Error::Settlement(settlement::Error::StaleProposal));
        }
        let mut next = self.progress;
        let report = pending
            .proposal
            .apply(&self.groups, &mut next)
            .map_err(Error::Settlement)?;
        if next == self.progress {
            return Ok(report);
        }

        if report.completed > 0 {
            let party = self
                .groups
                .group(Group::Background)
                .ok_or(Error::InvalidSnapshot)?;
            let data = project(&self.data, party, &report).map_err(Error::Projection)?;
            if report.stop == Some(StopReason::Defeat) {
                self.groups
                    .finish(Group::Background, report.attempt)
                    .map_err(Error::Assignment)?;
            }
            self.data = data;
        }
        if report.completed > 0 || report.stop.is_some() || report.excess_secs > 0 {
            self.last = Some(report.clone());
        }
        self.progress = next;
        self.generation = Arc::new(());
        Ok(report)
    }
}

#[cfg(test)]
#[path = "background/tests.rs"]
mod tests;
