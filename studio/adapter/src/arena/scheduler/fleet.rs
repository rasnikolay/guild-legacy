//! Живые арены одного сеанса. Камера получает только неизменяемую ссылку.
//! После ошибки записи владелец очищает весь набор и восстанавливает его
//! из одной подтверждённой ревизии до следующего вызова advance.
use super::{BattleState, Budget, Elapsed, Event, Playback, batch};
use std::collections::{BTreeMap, btree_map::Entry};

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Interval {
    Live(u64),
    Away { now: u64, event: Event },
    Resume,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct Meta {
    pub cycle: u64,
    pub playback: Playback,
    pub clock: Elapsed,
    pub budget: Option<Budget>,
}

// Не начисляет время. Отсекает повторно переданный остаток и устаревшие
// границы до изменения первой арены. После загрузки исходные данные задаёт кампания.
struct Cursor {
    cycle: u64,
    budget: Budget,
    through: u64,
}

#[derive(Default)]
pub struct Fleet {
    states: BTreeMap<u64, BattleState>,
    cursors: BTreeMap<u64, Cursor>,
}

impl Fleet {
    pub fn insert(&mut self, id: u64, state: BattleState) -> Result<(), String> {
        match self.states.entry(id) {
            Entry::Occupied(_) => Err("Поход уже есть в расчёте.".into()),
            Entry::Vacant(slot) => {
                slot.insert(state);
                Ok(())
            }
        }
    }

    pub fn get(&self, id: u64) -> Option<&BattleState> {
        self.states.get(&id)
    }

    pub fn remove(&mut self, id: u64) -> Option<BattleState> {
        self.cursors.remove(&id);
        self.states.remove(&id)
    }

    pub fn clear(&mut self) {
        self.states.clear();
        self.cursors.clear();
    }

    /// Для Resume нужны остатки всех походов, в том числе нулевые. После
    /// замены зала новый экземпляр продолжает остаток предшественника.
    pub fn advance(
        &mut self,
        interval: Interval,
        meta: &BTreeMap<u64, Meta>,
        observed: Option<u64>,
    ) -> Result<Vec<batch::Row>, String> {
        self.window(interval, meta, observed, None)
    }

    pub(super) fn window(
        &mut self,
        interval: Interval,
        meta: &BTreeMap<u64, Meta>,
        observed: Option<u64>,
        frames: Option<u16>,
    ) -> Result<Vec<batch::Row>, String> {
        if !self.states.keys().eq(meta.keys()) || observed.is_some_and(|id| !meta.contains_key(&id))
        {
            return Err("Состав походов изменился.".into());
        }
        let mut runs = Vec::with_capacity(meta.len());
        for (&id, state) in &mut self.states {
            let m = meta[&id];
            if let Some(b) = m.budget {
                b.validate()?;
                if let Some(start) = b.start {
                    // После загрузки остаток не может покрывать секунды,
                    // которые ещё не учтены в той же ревизии часов.
                    let seconds = b.total / (super::HZ * u64::from(b.rate.max(1)));
                    if start + seconds > m.clock.confirmed_through() {
                        return Err("Остаток перерыва опережает отметку похода.".into());
                    }
                }
            }
            if let Some(last) = self.cursors.get(&id) {
                if m.cycle != last.cycle
                    || m.clock.confirmed_through() < last.through
                    || (interval == Interval::Resume && m.budget != Some(last.budget))
                    || (interval != Interval::Resume && last.budget.remaining() != 0)
                {
                    return Err("Не совпадают цикл, отметка или остаток похода.".into());
                }
            }
            if interval != Interval::Resume && m.budget.is_some_and(|b| b.remaining() != 0) {
                return Err("Сначала завершите прежний интервал.".into());
            }
            runs.push(match interval {
                Interval::Live(frames) => batch::Run::live(id, m.cycle, state, frames, m.playback)?,
                Interval::Away { now, event } => {
                    batch::Run::away(id, m.cycle, state, m.clock, now, event, m.playback)
                }
                Interval::Resume => {
                    batch::Run::resume(id, m.cycle, state, m.budget.ok_or("Нет остатка похода.")?)
                }
            });
        }
        let rows = batch::window(runs, observed, frames)?;
        for row in &rows {
            let clock = row.proposal.map_or(meta[&row.run_id].clock, |p| p.next);
            self.cursors.insert(
                row.run_id,
                Cursor {
                    cycle: row.cycle,
                    budget: row.remaining_budget,
                    through: clock.confirmed_through(),
                },
            );
        }
        Ok(rows)
    }
}
