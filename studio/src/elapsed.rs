//! Учёт времени одного подтверждённого задания в целых секундах.
//!
//! Кампания передаёт абсолютные отметки одной шкалы и сама различает продолжение
//! и новый перерыв. По двум отметкам нельзя отличить сон от перевода часов.
//! Поэтому граница никогда не отступает, даже если придётся ждать, пока часы
//! её догонят. Храним начало перерыва и границу вместо отдельного счётчика лимита.
//!
//! Зачтённые секунды задают верхнюю границу для расчёта встреч. Кампания сохраняет
//! прогресс незавершённой встречи и исходы вместе с предложенным состоянием.
//! При первой неудаче она прекращает расчёт и применяет Stop к той же отметке.

pub const LIMIT_SECS: u64 = 8 * 60 * 60;

/// По умолчанию учёт выключен, в том числе у старого профиля.
#[derive(Clone, Copy, Debug, Default, Eq, PartialEq)]
pub struct Elapsed {
    confirmed_through: u64,
    interval_start: Option<u64>,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Event {
    /// Включить с текущей отметки. Повторное включение ничего не меняет.
    Enable,
    /// Учесть очередную часть того же перерыва, в том числе после загрузки.
    Continue,
    /// Закрыть текущий перерыв и начать новый с той же границы.
    NextInterval,
    /// Учесть время до команды и выключить задание до явного включения.
    Stop,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
#[must_use = "Сохраните next вместе с исходами либо отбросьте всё предложение"]
pub struct Proposal {
    pub next: Elapsed,
    /// Новые секунды работы задания с предыдущей подтверждённой границы.
    pub elapsed_secs: u64,
    pub credited_secs: u64,
    pub excess_secs: u64,
    pub clock_went_back: bool,
}

impl Elapsed {
    /// Восстановление не расходует время и не возобновляет остановленное задание.
    /// При ошибке отклоните запись, иначе можно потерять подтверждённую границу.
    pub fn restore(confirmed_through: u64, interval_start: Option<u64>) -> Option<Self> {
        if interval_start.is_some_and(|start| start > confirmed_through) {
            return None;
        }
        Some(Self {
            confirmed_through,
            interval_start,
        })
    }

    /// Включает и секунды сверх лимита. Они больше недоступны для зачёта.
    pub fn confirmed_through(self) -> u64 {
        self.confirmed_through
    }

    /// Отсутствует, пока учёт выключен.
    pub fn interval_start(self) -> Option<u64> {
        self.interval_start
    }

    /// Результат относится только к этому вызову. Повтор до записи даёт то же
    /// предложение, повтор после записи на той же отметке даёт ноль секунд.
    pub fn propose(self, now: u64, event: Event) -> Proposal {
        let mut proposal = Proposal {
            next: self,
            elapsed_secs: 0,
            credited_secs: 0,
            excess_secs: 0,
            clock_went_back: now < self.confirmed_through,
        };
        let through = now.max(self.confirmed_through);
        let Some(start) = self.interval_start else {
            if event == Event::Enable {
                proposal.next.confirmed_through = through;
                proposal.next.interval_start = Some(through);
            }
            return proposal;
        };
        if event == Event::Enable {
            return proposal;
        }

        // Разности упорядоченных отметок помещаются в u64 даже на конце шкалы.
        let remaining = LIMIT_SECS.saturating_sub(self.confirmed_through - start);
        proposal.elapsed_secs = through - self.confirmed_through;
        proposal.credited_secs = proposal.elapsed_secs.min(remaining);
        proposal.excess_secs = proposal.elapsed_secs - proposal.credited_secs;
        proposal.next.confirmed_through = through;
        match event {
            Event::Stop => proposal.next.interval_start = None,
            Event::NextInterval if !proposal.clock_went_back => {
                proposal.next.interval_start = Some(through);
            }
            _ => {}
        }
        proposal
    }
}

#[cfg(test)]
#[path = "elapsed/tests.rs"]
mod tests;
