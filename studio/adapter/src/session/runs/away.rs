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
fn more(s: &State) -> bool {
    let series = &s.trails.company.series;
    !series.pending.is_empty() || !series.breaks.is_empty()
}
// Закрытие во время расчёта не меняет часы и темп уже сохранённого остатка.
fn close(s: &mut State, at: u64) {
    let series = &mut s.trails.company.series;
    let previous = series.breaks.last().and_then(|b| b.1).unwrap_or_else(|| {
        series
            .orders
            .values()
            .filter(|o| o.clock.interval_start().is_some())
            .map(|o| o.clock.confirmed_through())
            .max()
            .unwrap_or_default()
    });
    series.breaks.push((at.max(previous), None));
}
fn returned(s: &mut State, at: u64) {
    if let Some((start, end)) = s.trails.company.series.breaks.last_mut() {
        end.get_or_insert(at.max(*start));
    }
}
pub(in crate::session) fn mark(s: &mut State) -> Result<(), String> {
    if enabled(s) && !more(s) {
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
    // Отказ в текущем сеансе не означает, что игрок закрывал игру.
    pub(in crate::session) fn recover(s: &State) -> Result<Self, String> {
        let mut live = Self::default();
        live.ensure(s)?;
        if more(s) {
            live.resume(s)?;
        }
        Ok(live)
    }
    pub(in crate::session) fn held_opening(&self) -> Option<u64> {
        self.catch
            .as_ref()
            .filter(|_| self.storage_hold)
            .map(|c| c.at)
    }

    // Перечитанная разгрузка могла пройти до потери ответа. В обоих случаях
    // считаем от сохранённых часов до прежнего входа, без черновика и ожидания.
    pub(in crate::session) fn after_write_error(
        s: &State,
        opening: Option<u64>,
    ) -> Result<Self, String> {
        let Some(at) = opening else {
            return Self::recover(s);
        };
        let mut live = Self::default();
        live.ensure(s)?;
        live.resume_at(s, at)?;
        Ok(live)
    }

    pub(super) fn resume(&mut self, s: &State) -> Result<(), String> {
        if enabled(s) {
            self.resume_at(s, now()?)?;
        }
        Ok(())
    }
    fn resume_at(&mut self, s: &State, at: u64) -> Result<(), String> {
        if enabled(s) {
            if !more(s)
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
        !self.storage_hold && self.catch.is_some()
    }
    pub(in crate::session) fn progress(&self, home: &mut Value) {
        home["away_pending"] = self.waiting().into();
        home["away_percent"] = self.catch.as_ref().map_or(100, |c| c.percent).into();
    }

    pub(super) fn away_step(&mut self, s: &mut State, at: u64, frames: u16) -> Result<u64, String> {
        returned(s, at);
        let series = &mut s.trails.company.series;
        let at = if series.pending.is_empty() && !series.breaks.is_empty() {
            let (start, end) = series.breaks.remove(0);
            for o in series.orders.values_mut() {
                o.clock = o.clock.propose(start, Event::NextInterval).next;
            }
            end.ok_or(STALE)?
        } else {
            at
        };
        if series.pending.is_empty() {
            for o in series.orders.values_mut() {
                if o.clock.interval_start().is_some() && at > o.clock.confirmed_through() {
                    o.last_away_units = 0;
                }
            }
        }
        let queued = std::mem::take(&mut series.breaks);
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
        if !s.trails.company.samples.is_empty() {
            // Единая граница часов уже записана при выдаче бюджета. Resume
            // расходует только боевые шаги из него.
            let common = rows
                .iter()
                .filter_map(|v| v.row.proposal.map(|p| p.credited_secs))
                .max()
                .unwrap_or(0);
            let mut delta = cycles::Time::default();
            delta.add(s, common * 240, rows.iter().map(|v| &v.row));
            delta.apply(s);
        }
        self.anticipate(s, rows.iter().map(|v| &v.row))?;
        let mut remaining = BTreeMap::new();
        let mut used = 0;
        for slice in rows {
            let row = &slice.row;
            let id = row.run_id;
            let parts = row.remaining_budget.parts();
            if s.trails.company.bonuses.contains_key(&id) {
                if row.used != 0 || !row.member_reports.is_empty() || parts.3 != 0 {
                    return Err(STALE.into());
                }
                remaining.insert(id, parts);
                continue;
            }
            let n = s.attempt_for(id).ok_or(STALE)?;
            used += row.used;
            let limit = slice.stop == Some(Stop::Limit);
            if let Some(order) = s.trails.company.series.orders.get_mut(&n) {
                order.clock = slice.clock;
                if parts.1 > 0 {
                    let units = row.used * (4 / u64::from(parts.1));
                    order.last_away_units =
                        order.last_away_units.checked_add(units).ok_or(STALE)?;
                    order.away_units = order.away_units.checked_add(units).ok_or(STALE)?;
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
        if enabled(s) {
            s.trails.company.series.breaks = queued;
        }
        self.ensure(s)?;
        Ok(used)
    }
    // Сохраняем текущий шаг каждой арены, снимаем только привязку к
    // отброшенному при остановке остатку перерыва.
    pub(super) fn reset_cursors(&mut self, s: &State) -> Result<(), String> {
        for id in ids(s) {
            let state = self.fleet.remove(id).ok_or(STALE)?;
            self.fleet.insert(id, state)?;
        }
        Ok(())
    }
    fn portion(
        &mut self,
        s: &State,
        work: &mut Catch,
        flush: bool,
    ) -> Result<Option<State>, String> {
        if flush && work.draft.is_none() && !more(s) {
            return Ok(None);
        }
        let mut draft = work.draft.take().unwrap_or_else(|| s.clone());
        if flush {
            returned(&mut draft, work.at);
            close(&mut draft, now()?);
        } else {
            for _ in 0..16 {
                let previous = draft.sequence();
                work.used += self.away_step(&mut draft, work.at, 60)?;
                // Проверяем размер после первого повтора порции записи и далее
                // через 32 цикла. На границе сразу могут выдать три вещи.
                if draft.sequence() != previous
                    && (previous == s.sequence() || previous / 32 != draft.sequence() / 32)
                {
                    if rotation::reserve(&mut draft)? {
                        self.reset_cursors(&draft)?;
                    }
                }
                if !more(&draft) || work.used >= 32768 {
                    break;
                }
            }
        }
        work.percent = work.percent.max(percent(&draft));
        if flush || work.used >= 32768 || !more(&draft) {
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
        if !(flush && self.prefix.is_empty())
            && let Some(mut work) = self.live.catch.take()
        {
            match self.live.portion(&self.state, &mut work, flush) {
                Ok(Some(saved)) => {
                    let more = more(&saved);
                    self.persist(saved)?;
                    if more {
                        self.live.catch = Some(work);
                    }
                }
                Ok(None) => self.live.catch = Some(work),
                Err(error) => {
                    self.live = Live::restore(&self.state)?;
                    return Err(self.storage_error(error));
                }
            }
        }
        self.open_page(Page::Home)?;
        Ok(self.reply("home", Value::Null))
    }
}

#[cfg(test)]
mod tests {
    use super::super::groups::{away_order, part};
    use super::*;
    use crate::wire::{decode, encode};

    #[test]
    fn разгрузка_должна_сохранить_час_до_входа_при_отказе_и_потере_ответа() {
        use crate::session::storage;
        use guild_systems::salvage::Review;
        let mut before = away_order();
        let n = before.sequence();
        use guild_systems::skills::focus::Research;
        before.skills.training = true;
        before.trails.company.focus = Some(Research::Watch);
        before
            .trails
            .company
            .series
            .orders
            .get_mut(&n)
            .unwrap()
            .until_focus = Some(Research::Watch);
        before.stop_funded();
        assert_eq!(
            before.trails.company.series.orders[&n].halt,
            Some(Halt::Funded)
        );
        before.trails.company.storage_hold = true;
        let id = before
            .inventory
            .issue(before.last.unwrap().reward.unwrap().spec)
            .unwrap()
            .id;
        let mut live = Live::restore(&before).unwrap();
        live.resume_at(&before, 3700).unwrap();
        assert!(!live.waiting());
        let review = Review::new(&before, &[id]).unwrap();
        let next = before
            .apply(before.revision, Command::Salvage(Box::new(review)))
            .unwrap()
            .unwrap();
        for saved in [&before, &next] {
            let saved = decode(&encode(saved).unwrap()).unwrap();
            let mut restored = Live::after_write_error(&saved, live.held_opening()).unwrap();
            restored.storage_hold = true;
            assert_eq!(restored.held_opening(), Some(3700));
            assert!(!restored.waiting());
            let freed = if saved == before {
                let review = Review::new(&saved, &[id]).unwrap();
                saved
                    .apply(saved.revision, Command::Salvage(Box::new(review)))
                    .unwrap()
                    .unwrap()
            } else {
                saved
            };
            assert_eq!(freed, next);
            let ready = storage::resume(&freed, &freed).unwrap().unwrap();
            restored.storage_hold = false;
            assert!(restored.waiting());
            let mut work = restored.catch.take().unwrap();
            let end = restored.portion(&ready, &mut work, false).unwrap().unwrap();
            let end = decode(&encode(&end).unwrap()).unwrap();
            assert_eq!(end.treasury.wins(), before.treasury.wins() + 1);
            assert!(!Live::restore(&end).unwrap().waiting());
        }
    }

    #[test]
    fn повторное_закрытие_должно_сначала_дорасходовать_остаток_а_затем_новый_перерыв() {
        let mut s = part(&away_order(), 102);
        let id = s.sequence();
        s.trails.company.series.pending.get_mut(&id).unwrap().3 = 1;
        close(&mut s, 105);
        let copy = decode(&encode(&s).unwrap()).unwrap();
        let first = part(&copy, 107);
        assert_eq!(first.run().unwrap().tick, 3);
        assert_eq!(first.trails.company.series.breaks, [(105, Some(107))]);
        let next = part(&first, 999);
        assert_eq!(
            next.trails.company.series.pending[&id],
            (Some(105), 2, 240, 238)
        );
        assert_eq!(next.run().unwrap().tick, 5);
        assert_eq!(next.trails.company.series.orders[&id].away_units, 10);
        assert_eq!(list(&next)[0]["last_away_units"], "4");
        assert_eq!(part(&next, 1200).trails.company.series.pending[&id].3, 236);
    }
    #[test]
    fn откат_между_двумя_закрытиями_не_должен_повторить_остаток() {
        let mut s = part(&away_order(), 102);
        let id = s.sequence();
        s.trails.company.series.pending.get_mut(&id).unwrap().3 = 1;
        close(&mut s, 95);
        let next = part(&part(&s, 99), 104);
        assert_eq!(next.run().unwrap().tick, 3);
        assert!(!more(&next));
        assert_eq!(
            next.trails.company.series.orders[&id]
                .clock
                .confirmed_through(),
            102
        );
    }
}
