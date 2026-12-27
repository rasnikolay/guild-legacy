//! Один подтверждённый перерыв для всех отрядов. До записи ни часы,
//! ни выдачи рабочего черновика не видны другим командам.
use super::*;
use crate::arena::scheduler::Budget;
use guild_systems::{campaign::series::Halt, elapsed::Event, repeat::Stop};
use std::time::{SystemTime, UNIX_EPOCH};

pub(in crate::session) fn now() -> Result<u64, String> {
    Ok(SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map_err(|_| "Проверьте системные часы.")?
        .as_secs())
}
fn enabled(s: &State) -> bool {
    s.trails
        .company
        .series
        .orders
        .values()
        .any(|o| o.clock.interval_start().is_some())
}
pub(in crate::session) fn mark(s: &mut State) -> Result<(), String> {
    if enabled(s) && s.trails.company.series.pending.is_empty() {
        let at = now()?;
        for order in s.trails.company.series.orders.values_mut() {
            order.clock = order.clock.propose(at, Event::NextInterval).next;
        }
    }
    Ok(())
}

pub(super) struct Catch {
    at: u64,
    draft: Option<State>,
    used: u64,
    percent: u64,
}
fn percent(s: &State) -> u64 {
    let (total, left) = s
        .trails
        .company
        .series
        .pending
        .values()
        .fold((0, 0), |(t, l), b| (t + b.2, l + b.3));
    if total == 0 {
        0
    } else {
        (total - left) * 100 / total
    }
}
impl Live {
    pub(super) fn resume(&mut self, s: &State) -> Result<(), String> {
        if enabled(s) {
            let at = now()?;
            if s.trails.company.series.pending.is_empty()
                && s.trails.company.series.orders.values().all(|o| {
                    o.clock.interval_start().is_none() || o.clock.confirmed_through() >= at
                })
            {
                return Ok(());
            }
            self.catch = Some(Catch {
                at,
                draft: None,
                used: 0,
                percent: percent(s),
            });
        }
        Ok(())
    }
    pub(in crate::session) fn waiting(&self) -> bool {
        self.catch.is_some()
    }
    pub(in crate::session) fn progress(&self, home: &mut Value) {
        home["away_pending"] = self.waiting().into();
        home["away_percent"] = self.catch.as_ref().map_or(100, |c| c.percent).into();
    }

    pub(super) fn away_step(&mut self, s: &mut State, at: u64, frames: u16) -> Result<u64, String> {
        let mut inputs = meta(s)?;
        let pending = &s.trails.company.series.pending;
        if !pending.is_empty() {
            for (id, m) in &mut inputs {
                let &(start, rate, total, left) = pending.get(id).ok_or(STALE)?;
                m.budget = Some(Budget::restore(start, rate, total, left)?);
            }
        }
        let mut rows = self.fleet.away_slice(at, &inputs, frames)?;
        rows.sort_by_key(|v| (v.row.at, v.row.run_id));
        let mut remaining = BTreeMap::new();
        let mut used = 0;
        for slice in rows {
            let row = &slice.row;
            let id = row.run_id;
            let n = s.attempt_for(id).ok_or(STALE)?;
            let parts = row.remaining_budget.parts();
            used += row.used;
            let limit = slice.stop == Some(Stop::Limit);
            if let Some(order) = s.trails.company.series.orders.get_mut(&n) {
                order.clock = slice.clock;
                if parts.1 > 0 {
                    order.away_units = order
                        .away_units
                        .checked_add(row.used * (4 / u64::from(parts.1)))
                        .ok_or(STALE)?;
                }
                if limit {
                    order.stop(Halt::Limit);
                }
            }
            if !row.member_reports.is_empty() {
                self.resolve(s, row)?;
            }
            if let Some(active) = s.attempt_for(id) {
                if limit {
                    s.focus_run(active).map_err(explain)?;
                    s.trails.playback.as_mut().ok_or(STALE)?.paused = true;
                }
                remaining.insert(id, parts);
            }
        }
        if !remaining.values().any(|b| b.3 > 0) {
            remaining.clear();
        }
        s.trails.company.series.pending = remaining;
        self.ensure(s)?;
        Ok(used)
    }
    fn portion(
        &mut self,
        s: &State,
        work: &mut Catch,
        flush: bool,
    ) -> Result<Option<State>, String> {
        if flush && work.draft.is_none() {
            return Ok(None);
        }
        let mut draft = work.draft.take().unwrap_or_else(|| s.clone());
        if !flush {
            for _ in 0..16 {
                let previous = draft.sequence();
                work.used += self.away_step(&mut draft, work.at, 60)?;
                // Проверяем размер после первого повтора порции записи и далее
                // через 32 цикла. На границе сразу могут выдать три вещи.
                if draft.sequence() != previous
                    && (previous == s.sequence() || previous / 32 != draft.sequence() / 32)
                {
                    rotation::reserve(&mut draft)?;
                }
                if draft.trails.company.series.pending.is_empty() || work.used >= 32768 {
                    break;
                }
            }
        }
        work.percent = work.percent.max(percent(&draft));
        if flush || work.used >= 32768 || draft.trails.company.series.pending.is_empty() {
            let mut saved = self.snapshot(&draft)?;
            saved.revision = s.revision.checked_add(1).ok_or(STALE)?;
            work.used = 0;
            return Ok(Some(saved));
        }
        work.draft = Some(draft);
        Ok(None)
    }
}
impl Session {
    pub(in crate::session) fn catch_up(&mut self, flush: bool) -> Result<Value, String> {
        if let Some(mut work) = self.live.catch.take() {
            match self.live.portion(&self.state, &mut work, flush) {
                Ok(Some(saved)) => {
                    let more = !saved.trails.company.series.pending.is_empty();
                    self.persist(saved)?;
                    if more {
                        self.live.catch = Some(work);
                    }
                }
                Ok(None) => self.live.catch = Some(work),
                Err(error) => {
                    self.live = Live::restore(&self.state)?;
                    return Err(error);
                }
            }
        }
        self.open_page(Page::Home)?;
        Ok(self.reply("home", Value::Null))
    }
}
