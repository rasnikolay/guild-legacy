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
        self.catch.as_ref().map(|c| c.at)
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
        legacy: bool,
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
                    if rotation::reserve(&mut draft, legacy)? {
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
    // До подтверждения записи сохраняем исходное время входа. На отказе
    // переносим только его: черновик и курсоры будут восстановлены с основы.
    #[cfg(test)]
    pub(super) fn stage_portion(
        &mut self,
        s: &State,
        flush: bool,
    ) -> Result<Option<State>, String> {
        self.stage_for_slot(s, flush, false)
    }

    fn stage_for_slot(
        &mut self,
        s: &State,
        flush: bool,
        legacy: bool,
    ) -> Result<Option<State>, String> {
        let Some(mut work) = self.catch.take() else {
            return Ok(None);
        };
        let saved = self.portion(s, &mut work, flush, legacy)?;
        self.catch = Some(work);
        Ok(saved)
    }
}
impl Session {
    pub(in crate::session) fn catch_up(&mut self, flush: bool) -> Result<Value, String> {
        if !(flush && self.prefix.is_empty()) {
            let opening = self.live.held_opening();
            match self
                .live
                .stage_for_slot(&self.state, flush, self.profiles.legacy_selected())
            {
                Ok(Some(saved)) => {
                    let more = more(&saved);
                    self.persist_checkpoint(saved)?;
                    if !more {
                        self.live.catch = None;
                    }
                }
                Ok(None) => {}
                Err(error) => {
                    self.live = Live::restore(&self.state)?;
                    return Err(self.storage_error(error, opening));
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
    fn перечитанное_возобновление_должно_сохранить_перерыв_и_предупреждение() {
        use crate::session::storage;
        let mut held = away_order();
        held.trails.company.storage_hold = true;
        let next = storage::resume(&held, &held).unwrap().unwrap();
        let bytes =
            crate::store::encode_commit(&held, &encode(&held).unwrap(), &next, true).unwrap();
        let saved = decode(&bytes).unwrap();
        let opening = Some(101);
        let mut live = Live::after_write_error(&saved, opening).unwrap();
        let mut reply = serde_json::json!({"page":"home","ok":true,"home":{"storage_hold":false}});
        live.progress(&mut reply["home"]);
        let error = "Не подтверждена синхронизация каталога".to_string();
        let result = |current: &State, at| {
            storage::recovered_resume(&next, current, at, &live, reply.clone(), error.clone())
        };
        assert!(result(&held, opening).is_err());
        assert!(result(&saved, Some(102)).is_err());
        let reply = result(&saved, opening).unwrap();
        assert_eq!(reply["code"], "resume_recovered");
        assert_eq!(reply["ok"], false);
        assert_eq!(reply["home"]["away_pending"], true);
        assert!(reply["error"].as_str().unwrap().contains(&error));
        let end = live.stage_portion(&saved, false).unwrap().unwrap();
        let order = &end.trails.company.series.orders[&held.sequence()];
        assert_eq!(order.clock.confirmed_through(), 101);
        assert_eq!(end.treasury.wins(), held.treasury.wins());
        assert!(!Live::recover(&end).unwrap().waiting());
    }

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
            // Одна выплата может потребовать нескольких порций расчёта.
            let end = (0..4)
                .find_map(|_| restored.stage_portion(&ready, false).unwrap())
                .expect("Завершение одной вылазки");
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

#[cfg(test)]
pub(in crate::session) mod first_portion {
    use super::super::groups::away_order;
    use super::*;
    use crate::{
        session::storage,
        store::{NO_SPACE, encode_commit, outcome_reserve},
        wire::{decode, encode},
    };
    use guild_systems::{
        ids::ItemId,
        inventory::{Inventory, IssuedItem, Item, ItemDef, ItemSpec, Quality, Source},
        salvage::Review,
    };

    #[test]
    fn первая_порция_после_отказа_должна_дойти_до_времени_входа_ровно_раз() {
        let mut base = away_order();
        base.trails.playback = Some(Playback {
            speed: guild_systems::tempo::Speed::Normal,
            paused: false,
        });
        let s = full(base);
        let bytes = encode(&s).unwrap();
        let mut live = Live::after_write_error(&s, Some(101)).unwrap();
        let draft = live.stage_portion(&s, false).unwrap().unwrap();
        assert_eq!(draft.active, s.active);
        assert!(draft.run().unwrap().tick > 0);
        let error = encode_commit(&s, &bytes, &draft, false).unwrap_err();
        assert_eq!(error, NO_SPACE);
        let saved = decode(&bytes).unwrap();
        assert!(storage::confirmed(&s, &saved, &error));
        let mut restored = Live::after_write_error(&saved, live.held_opening()).unwrap();
        restored.storage_hold = true;
        assert!(!restored.waiting());
        let ids = saved
            .inventory
            .storage()
            .iter()
            .rev()
            .take(32)
            .map(Item::id)
            .collect::<Vec<_>>();
        let review = Review::new(&saved, &ids).unwrap();
        let mut freed = saved
            .apply(saved.revision, Command::Salvage(Box::new(review)))
            .unwrap()
            .unwrap();
        storage::hold(&mut freed).unwrap();
        let compact = encode_commit(&saved, &bytes, &freed, true).unwrap();
        let ready = storage::resume(&freed, &decode(&compact).unwrap())
            .unwrap()
            .unwrap();
        let compact = encode_commit(&freed, &compact, &ready, true).unwrap();
        restored.storage_hold = false;
        assert!(restored.waiting());
        let end = restored.stage_portion(&ready, false).unwrap().unwrap();
        let end = decode(&encode_commit(&ready, &compact, &end, false).unwrap()).unwrap();
        assert_eq!(end.run(), draft.run());
        assert_eq!(end.treasury, ready.treasury);
        assert_eq!(end.trails.company.series, draft.trails.company.series);
        assert!(!Live::after_write_error(&end, Some(101)).unwrap().waiting());
    }
    fn full(base: State) -> State {
        let limit = guild_profiles::MAX_BYTES - outcome_reserve(&base);
        fill_to(base, limit)
    }

    fn fill_to(base: State, limit: usize) -> State {
        let fill = |count: usize, extra: usize| {
            let mut s = base.clone();
            let mut stock = s.inventory.storage().to_vec();
            for i in 0..count {
                let issued = IssuedItem {
                    id: ItemId::new(
                        if i < count - extra {
                            1_000_000
                        } else {
                            10_000_000
                        } + i as u128,
                    )
                    .unwrap(),
                    source: Source::Legacy,
                    spec: ItemSpec {
                        def: ItemDef::LegacyBlade,
                        base: 3,
                        quality: Quality::Gray,
                        property: None,
                    },
                };
                stock.push(Item::restore(issued, 0, false).unwrap());
            }
            s.inventory = Inventory::restore(
                ItemId::new(100_000_000).unwrap(),
                base.inventory.heroes().map(|(h, e)| (h, e.clone())),
                stock,
            )
            .unwrap();
            s
        };
        let two = encode(&fill(2, 0)).unwrap().len();
        let width = encode(&fill(3, 0)).unwrap().len() - two;
        let s = fill(2 + (limit - two) / width, (limit - two) % width);
        let bytes = encode(&s).unwrap();
        assert_eq!(bytes.len(), limit);
        s
    }
    fn check_slot_limit(pair: bool) {
        use crate::{book, session::atlas};
        let mut s = away_order();
        if pair {
            let v = guild_systems::drops::atlas_data::get(3, 0).unwrap();
            let key = atlas::offer(&s, "map", v).unwrap().key;
            let cmd = atlas::depart(
                &s,
                "map",
                &key,
                Some(["3", "", "", "", ""].map(str::to_owned)),
            )
            .unwrap();
            s = s.apply(s.revision, cmd).unwrap().unwrap();
            s.trails.playback = Some(Playback::BACKGROUND);
            s.enable_series(Some(100)).unwrap();
        }
        let mut live = Live::default();
        live.ensure(&s).unwrap();
        let initial = s.sequence();
        for _ in 0..100 {
            live.away_step(&mut s, 200, 60).unwrap();
            if s.sequence() != initial {
                break;
            }
        }
        assert!(s.sequence() > initial && book::requires_separate_copy(&s));
        let series = s.trails.company.series.clone();
        assert_eq!(
            series.pending.values().filter(|b| b.3 > 0).count(),
            if pair { 2 } else { 1 }
        );
        let journal = s.journal.clone();
        book::retain_legacy(&mut s);
        let limit = guild_profiles::MAX_BYTES - 64 * 1024;
        for extra in [0, 1] {
            let mut draft = fill_to(s.clone(), limit + extra);
            draft.journal = journal.clone();
            assert!(encode(&draft).unwrap().len() > limit);
            let mut separate = draft.clone();
            assert!(rotation::reserve(&mut separate, false).unwrap());
            assert!(separate.trails.company.series.pending.is_empty());
            assert_eq!(separate.journal, journal);
            assert_eq!(rotation::reserve(&mut draft, true).unwrap(), extra > 0);
            if extra == 0 {
                assert_eq!(draft.trails.company.series, series);
                assert_eq!(draft.journal, s.journal);
            } else {
                assert!(draft.trails.company.series.pending.is_empty());
            }
        }
    }

    #[test]
    fn порог_слота_должен_учитывать_записываемый_журнал() {
        check_slot_limit(false);
    }

    #[test]
    fn порог_слота_должен_сохранять_остатки_двух_групп() {
        check_slot_limit(true);
    }

    pub(in crate::session) fn check_repeat_limit(base: State) {
        let s = full(base);
        let bytes = encode(&s).unwrap();
        let saved = decode(&bytes).unwrap();
        assert!(!storage::required(&saved).unwrap());
        let at = 3700;
        let mut live = Live::after_write_error(&s, Some(at)).unwrap();
        let opening = live.held_opening();
        let error = loop {
            match live.stage_portion(&s, false) {
                Ok(None) => continue,
                Ok(Some(_)) => panic!("Ожидался отказ до записи"),
                Err(error) => break error,
            }
        };
        assert_eq!(error, crate::wire::TOO_LARGE);
        let mut foreign = saved.clone();
        foreign.revision += 1;
        assert!(storage::recover_limit(&s, &foreign, &error, opening).is_none());
        let mut restored = storage::recover_limit(&s, &saved, &error, opening).unwrap();
        assert!(restored.storage_hold);
        assert_eq!(restored.held_opening(), Some(at));
        assert_eq!(encode(&saved).unwrap(), bytes);
        let ids = saved
            .inventory
            .storage()
            .iter()
            .rev()
            .take(128)
            .map(Item::id)
            .collect::<Vec<_>>();
        let review = Review::new(&saved, &ids).unwrap();
        let mut freed = saved
            .apply(saved.revision, Command::Salvage(Box::new(review)))
            .unwrap()
            .unwrap();
        storage::hold(&mut freed).unwrap();
        let compact = encode_commit(&saved, &bytes, &freed, true).unwrap();
        let ready = storage::resume(&freed, &decode(&compact).unwrap())
            .unwrap()
            .unwrap();
        let compact = encode_commit(&freed, &compact, &ready, true).unwrap();
        restored.storage_hold = false;
        let end = loop {
            if let Some(next) = restored.stage_portion(&ready, false).unwrap() {
                break next;
            }
        };
        let end = decode(&encode_commit(&ready, &compact, &end, false).unwrap()).unwrap();
        assert_eq!(end.sequence(), s.sequence() + 1);
        assert_eq!(end.treasury.wins(), s.treasury.wins() + 1);
        assert_eq!(
            end.trails.company.series.orders[&end.sequence()]
                .clock
                .confirmed_through(),
            at
        );
        assert!(!Live::after_write_error(&end, Some(at)).unwrap().waiting());
    }
}
