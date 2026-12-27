//! Один вызов клиента обрабатывает часть уже подтверждённого перерыва.
//! Доступ к повтору, цель и выплаты проверяет кампания. Здесь нет выдачи
//! и автоматического запуска нового зала.
use super::{
    Elapsed, Event, HZ, LIMIT_SECS, batch,
    fleet::{Fleet, Interval, Meta},
};
use guild_systems::repeat::Stop;
use std::collections::BTreeMap;

#[must_use = "Сохраните clock и строку вместе со всеми походами этой порции"]
pub struct Slice {
    pub row: batch::Row,
    pub clock: Elapsed,
    pub stop: Option<Stop>,
}

impl Slice {
    /// При отказе в повторе или достижении цели остановить назначение в той же
    /// ревизии. После решения в черновике убрать арену из рабочего Fleet.
    pub fn stop(&mut self, reason: Stop) {
        if self.stop.is_some() {
            return;
        }
        self.stop = Some(reason);
        self.clock = self
            .clock
            .propose(self.clock.confirmed_through(), Event::Stop)
            .next;
        if let Some(p) = &mut self.row.proposal {
            p.next = self.clock;
        }
        self.row.remaining_budget.remaining = 0;
    }

    pub fn pending(&self) -> bool {
        self.row.remaining_budget.remaining() != 0
    }
}

impl Fleet {
    /// frames — от 1 до 60 шагов реального времени. За вызов максимум один
    /// момент завершения залов, без событий показа. Рабочий поток может
    /// объединять вызовы до записи, применяя каждый исход в черновике.
    /// На потоке интерфейса не вызывать в цикле до исчерпания.
    /// На первом вызове now фиксирует конец перерыва. Пока есть остаток,
    /// передавать сохранённые бюджеты всех строк и не открывать новый интервал.
    pub fn away_slice(
        &mut self,
        now: u64,
        meta: &BTreeMap<u64, Meta>,
        frames: u16,
    ) -> Result<Vec<Slice>, String> {
        if frames == 0 || u64::from(frames) > HZ {
            return Err("Недопустимый размер порции перерыва.".into());
        }
        let mut interval = Interval::Away {
            now,
            event: Event::Continue,
        };
        for (&id, m) in meta {
            if self.get(id).is_some_and(|a| a.result().is_some()) {
                return Err("Сначала подтвердите завершение зала.".into());
            }
            if let Some(b) = m.budget
                && b.remaining() > 0
            {
                let Some(start) = m.clock.interval_start() else {
                    return Err("Нет подтверждённого назначения на перерыв.".into());
                };
                b.validate()?;
                let before = b
                    .start
                    .and_then(|t| Elapsed::restore(t, Some(start)))
                    .ok_or("Остаток относится к другому интервалу.")?;
                let credited = before
                    .propose(m.clock.confirmed_through(), Event::Continue)
                    .credited_secs;
                if b.total != credited * HZ * u64::from(b.rate) {
                    return Err("Остаток не соответствует подтверждённому перерыву.".into());
                }
                interval = Interval::Resume;
            }
        }
        let rows = self.window(interval, meta, None, Some(frames))?;
        Ok(rows
            .into_iter()
            .map(|row| {
                let clock = row.proposal.map_or(meta[&row.run_id].clock, |p| p.next);
                let mut slice = Slice {
                    row,
                    clock,
                    stop: None,
                };
                if slice.row.member_reports.first().is_some_and(|r| !r.won) {
                    slice.stop(Stop::Defeat);
                } else if !slice.pending()
                    && clock
                        .interval_start()
                        .is_some_and(|start| clock.confirmed_through() - start >= LIMIT_SECS)
                {
                    slice.stop(Stop::Limit);
                }
                slice
            })
            .collect())
    }
}
