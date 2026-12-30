//! Один физический интервал для всех назначений. На потоке интерфейса только
//! расчёт, подтверждение границы и запись выполняет Worker.
pub(super) mod away;
pub(super) mod cycles;
pub(super) mod observation;
pub(super) mod rotation;
use super::{Command, Page, Playback, STALE, Session, State, Value, explain, json, room, views};
use crate::arena::{
    BattleReport,
    scheduler::{
        batch::Row,
        fleet::{Fleet, Interval, Meta},
    },
};
use std::collections::BTreeMap;

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
enum PulseMode {
    Read,
    Live,
    BackgroundOnly,
}

impl PulseMode {
    fn decode(frames: u8, observed: bool) -> Option<Self> {
        match frames {
            0 => Some(Self::Read),
            1 | 2 | 4 => Some(Self::Live),
            3 if observed => Some(Self::BackgroundOnly),
            _ => None,
        }
    }
}

#[test]
fn такт_должен_сохранить_смысл_прежних_множителей_и_контекст_перехода() {
    for old in [1, 2, 4] {
        assert_eq!(PulseMode::decode(old, false), Some(PulseMode::Live));
    }
    assert_eq!(PulseMode::decode(0, true), Some(PulseMode::Read));
    assert_eq!(PulseMode::decode(3, true), Some(PulseMode::BackgroundOnly));
    assert_eq!(PulseMode::decode(3, false), None);
    assert_eq!(PulseMode::decode(5, true), None);
}

#[derive(Default)]
pub(super) struct Live {
    pub(super) storage_hold: bool,
    // Только до следующего изменения кампании. Расписание остаётся в записи.
    pub(super) farm_hold: Option<super::chapters::farms::Hold>,
    pub(super) resumed_attempt: Option<u64>,
    fleet: Fleet,
    pub(super) memory: observation::Memory,
    pub(super) time: cycles::Time,
    catch: Option<away::Catch>,
    pending: Vec<Row>,
    observed: Option<u64>,
    crossing: bool,
    tail: Option<Value>,
}

pub(super) fn ids(s: &State) -> Vec<u64> {
    s.run_ids()
        .into_iter()
        .map(|n| s.assignment(n))
        .chain(s.trails.company.bonuses.keys().copied())
        .collect()
}
fn focused(s: &State, id: u64) -> Result<State, String> {
    let mut copy = s.clone();
    if s.trails.company.bonuses.contains_key(&id) {
        return Ok(copy);
    }
    copy.focus_run(s.attempt_for(id).ok_or(STALE)?)
        .map_err(explain)?;
    Ok(copy)
}
fn meta(s: &State) -> Result<BTreeMap<u64, Meta>, String> {
    let mut result = BTreeMap::new();
    for id in ids(s) {
        if let Some(b) = s.trails.company.bonuses.get(&id) {
            result.insert(
                id,
                Meta {
                    cycle: 1,
                    playback: b.playback,
                    clock: Default::default(),
                    budget: None,
                },
            );
            continue;
        }
        let n = s.attempt_for(id).ok_or(STALE)?;
        result.insert(
            id,
            Meta {
                cycle: s.cycle(n),
                playback: s.context(n).ok_or(STALE)?.playback,
                clock: s
                    .trails
                    .company
                    .series
                    .orders
                    .get(&n)
                    .map(|o| o.clock)
                    .unwrap_or_default(),
                budget: None,
            },
        );
    }
    Ok(result)
}
pub(super) fn list(s: &State) -> Vec<Value> {
    s.run_ids()
        .into_iter()
        .chain(s.trails.company.bonuses.keys().copied())
        .filter_map(|id| views::run_by_id(s, id))
        .collect()
}
pub(super) fn bag_groups(s: &State) -> Value {
    let rows=s.trails.company.series.orders.iter().rev().filter_map(|(&n,o)|{
        let income=o.income.snapshot();
        if income.recent_ids.is_empty(){return None}
        let key=s.target_departure(n)?.key;
        let title=guild_systems::drops::atlas_data::get(key.route,key.difficulty)?.title;
        let recent=income.recent_ids.iter().map(|id|id.get().to_string()).collect::<Vec<_>>();
        Some(json!({"assignment_id":o.id.to_string(),"attempt_id":n.to_string(),"cycles":o.income.cycles().to_string(),"slots":income.slots.map(|h|h.map_or_else(String::new,|id|id.get().to_string())),"title":title,"recent_ids":recent,"total":income.wins.to_string()}))
    }).collect();
    Value::Array(rows)
}
pub(super) fn reports(s: &State) -> Vec<Value> {
    let last = s
        .last
        .iter()
        .filter(|_| !s.trails.company.series.continuing)
        .map(|end| {
            (
                end,
                s.trails.last_key(),
                s.trails.company.last_team.as_ref().map(|team| &team.0),
            )
        });
    let previous = s
        .trails
        .company
        .previous
        .iter()
        .map(|r| (&r.end, Some(r.key), Some(&r.team.0)));
    let note = crate::book::shift::report_note(s);
    last.chain(previous).map(|(end,key,formation)|{
        let variant=key.and_then(|k|guild_systems::drops::atlas_data::get(k.route,k.difficulty));
        let slots=formation.map_or([Some(guild_systems::campaign::FOUNDER),None,None,None,None],|f|f.slots());
        let mut view=json!({"id":end.attempt.to_string(),"room":end.encounter,"won":end.reward.is_some(),"steps":end.steps.to_string(),"title":variant.map_or("",|v|v.title),
            "scene_id":variant.map_or(0,|v|v.scene_id),"slots":slots.map(|id|id.map_or_else(String::new,|id|id.get().to_string()))}); rotation::describe(&mut view,s,end.attempt);
        view["cycles"]=view["income"]["cycles"].as_str().unwrap_or("1").into();
        view["find_id"]=end.reward.filter(|issue|s.inventory.item(issue.id).is_some_and(|item|item.issued()==*issue)).map_or_else(String::new,|issue|issue.id.get().to_string()).into();
        if let Some((_,shift))=note.as_ref().filter(|(n,_)|*n==end.attempt) {
            view["shift"]=shift.clone();
        }
        view
    }).collect()
}
fn summary(r: &BattleReport) -> guild_systems::room::Summary {
    guild_systems::room::Summary {
        hero_hp: r.hero_hp,
        damage_taken: r.damage_taken,
        blocked: r.blocked,
        brace_blocked: r.brace_blocked,
        interrupted: r.interrupted,
        useful: r.useful.counts(),
    }
}
fn outcome(s: &State, row: &Row) -> Result<Command, String> {
    let point = s.active.ok_or(STALE)?;
    let first = row.member_reports.first().ok_or(STALE)?;
    if s.assignment(point.attempt) != row.run_id
        || point.encounter != row.room
        || first.steps != row.tick
        || row.cycle != s.cycle(point.attempt)
    {
        return Err(STALE.into());
    }
    let won = first.won;
    let steps = first.steps;
    Ok(if s.run().is_some() {
        Command::TeamReport {
            point,
            won,
            steps,
            threats: row.threats.clone(),
            healing: row
                .member_reports
                .iter()
                .map(|r| {
                    let h = r.healing;
                    [h.given, h.received, h.uses, h.mastery]
                })
                .collect(),
            school_uses: row.member_reports.iter().map(|r| r.school_uses).collect(),
            reports: row
                .member_reports
                .iter()
                .map(|r| (r.hero_id, summary(r)))
                .collect(),
        }
    } else {
        Command::Report {
            point,
            won,
            steps,
            summary: summary(first),
        }
    })
}

impl Live {
    pub(super) fn restore(s: &State) -> Result<Self, String> {
        let mut live = Self::default();
        live.ensure(s)?;
        live.resume(s)?;
        live.storage_hold = super::storage::required(s)?;
        Ok(live)
    }
    /// После подтверждённого отзыва остальные арены не перезапускаются.
    pub(super) fn forget_departed(&mut self, before: &[u64], s: &State) {
        let kept = ids(s);
        for id in before {
            if !kept.contains(id) {
                self.fleet.remove(*id);
            }
        }
    }

    fn ensure(&mut self, s: &State) -> Result<(), String> {
        for id in ids(s) {
            if self.fleet.get(id).is_none() {
                let arena = if s.trails.company.bonuses.contains_key(&id) {
                    super::bonus::open(s, id)?
                } else {
                    room::open(&focused(s, id)?)?
                };
                if arena.report().is_some() {
                    return Err("Точка сохранения уже прошла границу зала.".into());
                }
                self.fleet.insert(id, arena)?;
            }
        }
        Ok(())
    }
    fn view(&self, s: &State) -> Result<Value, String> {
        let Some(id) = self.observed else {
            return Ok(json!({}));
        };
        let arena = self.fleet.get(id).ok_or(STALE)?;
        let mut view = arena.view();
        view["run"] = views::run_by_id(s, s.attempt_for(id).unwrap_or(id)).ok_or(STALE)?;
        view["run"]["tick"] = arena.tick().into();
        view["events"] = json!([]);
        Ok(view)
    }
    pub(super) fn pulse(&mut self, s: &State, frames: u8) -> Result<Value, String> {
        if self.storage_hold {
            return Ok(json!({"storage_hold":true}));
        }
        // Во время перехода клиент продолжает посылать физические такты.
        // Экран ещё показывает прежний зал, поэтому не отдаём кадр новой арены.
        let mode = PulseMode::decode(frames, self.observed.is_some());
        let transition = mode == Some(PulseMode::BackgroundOnly);
        if self.crossing && !transition {
            return Err(STALE.into());
        }
        self.ensure(s)?;
        if mode.ok_or(STALE)? == PulseMode::Read {
            return self.view(s);
        }
        if !self.pending.is_empty() {
            return Ok(json!({"settle":true}));
        }
        // Старый клиент передаёт здесь множитель. Темп уже входит в Playback.
        let mut input = meta(s)?;
        let observer = if transition {
            if let Some(m) = self.observed.and_then(|id| input.get_mut(&id)) {
                m.playback.paused = true;
            }
            None
        } else {
            self.observed
        };
        let mut rows = self.fleet.advance(Interval::Live(1), &input, observer)?;
        if !s.trails.company.samples.is_empty() {
            self.time.add(s, 4, rows.iter());
        }
        let mut view = if transition { json!({}) } else { self.view(s)? };
        if let Some(row) = rows.iter_mut().find(|row| Some(row.run_id) == observer) {
            view["events"] = Value::Array(std::mem::take(&mut row.events));
        }
        if rows.iter().any(|r| !r.member_reports.is_empty()) {
            self.pending = rows;
            view["settle"] = true.into();
        }
        Ok(view)
    }
    pub(super) fn snapshot(&self, s: &State) -> Result<State, String> {
        if !self.pending.is_empty() {
            return Err(STALE.into());
        }
        let mut draft = s.clone();
        self.time.apply(&mut draft);
        for id in ids(s) {
            let Some(arena) = self.fleet.get(id) else {
                continue;
            };
            if let Some(b) = draft.trails.company.bonuses.get_mut(&id) {
                b.tick = arena.tick();
                continue;
            }
            let n = s.attempt_for(id).ok_or(STALE)?;
            draft.focus_run(n).map_err(explain)?;
            let cmd = Command::SaveRoom {
                point: draft.active.ok_or(STALE)?,
                tick: arena.tick(),
                playback: s.context(n).ok_or(STALE)?.playback,
            };
            if let Some(updated) = draft.stage_room(cmd, |_, _| Ok(())).map_err(explain)? {
                draft = updated;
            }
        }
        if let Some(p) = s.active {
            draft.focus_run(p.attempt).map_err(explain)?;
        }
        Ok(draft)
    }
    #[cfg(test)]
    fn settle(&mut self, s: &State) -> Result<State, String> {
        self.settle_for_slot(s, false)
    }

    fn settle_for_slot(&mut self, s: &State, legacy: bool) -> Result<State, String> {
        let mut draft = s.clone();
        std::mem::take(&mut self.time).apply(&mut draft);
        let mut rows = std::mem::take(&mut self.pending);
        // Живой кадр даёт не более четырёх шагов. Остаток этого же кадра
        // полностью закрываем до записи и до следующей команды темпа.
        for _ in 0..4 {
            rows.sort_by_key(|r| (r.at, r.run_id));
            self.anticipate(&mut draft, rows.iter())?;
            for row in &rows {
                if row.member_reports.is_empty() {
                    continue;
                }
                self.resolve(&mut draft, row)?;
            }
            let mut next = meta(&draft)?;
            for (&id, m) in &mut next {
                m.budget = Some(
                    rows.iter()
                        .find(|r| r.run_id == id)
                        .ok_or(STALE)?
                        .remaining_budget,
                );
            }
            self.ensure(&draft)?;
            if !next
                .values()
                .any(|m| m.budget.is_some_and(|b| b.remaining() > 0))
            {
                let mut saved = self.snapshot(&draft)?;
                saved.align_guild_level();
                saved.finish_batch().map_err(explain)?;
                if saved.sequence() != s.sequence() {
                    rotation::reserve(&mut saved, legacy)?;
                }
                return Ok(saved);
            }
            let observed = self.observed.filter(|_| !self.crossing);
            rows = self.fleet.advance(Interval::Resume, &next, observed)?;
            let mut time = cycles::Time::default();
            time.add(&draft, 0, rows.iter());
            time.apply(&mut draft);
            if let Some(row) = rows
                .iter_mut()
                .find(|r| Some(r.run_id) == observed && r.used > 0)
            {
                let mut view = self.view(&draft)?;
                let mut events = self
                    .tail
                    .take()
                    .and_then(|mut v| v["events"].take().as_array().cloned())
                    .unwrap_or_default();
                events.append(&mut row.events);
                view["events"] = Value::Array(events);
                self.tail = Some(view);
            }
        }
        Err(STALE.into())
    }
    pub(super) fn leave(&mut self) {
        self.observed = None;
        self.crossing = false;
    }
}

impl Session {
    pub(super) fn checkpoint(&mut self) -> Result<(), String> {
        if self.live.storage_hold {
            return Ok(());
        }
        let mut draft = self.live.snapshot(&self.state)?;
        away::mark(&mut draft)?;
        if draft != self.state {
            draft.finish_batch().map_err(explain)?;
            self.persist_checkpoint(draft)?;
        }
        Ok(())
    }
    pub(super) fn settle(&mut self) -> Result<Value, String> {
        if !self.live.pending.is_empty() {
            match self
                .live
                .settle_for_slot(&self.state, self.profiles.legacy_selected())
            {
                Ok(draft) => {
                    self.persist(draft)?;
                }
                Err(e) => {
                    self.live = Live::default();
                    self.open_page(Page::Home)?;
                    return Err(self.storage_error(e, None));
                }
            }
        }
        if !self.state.trails.chapters.farms.is_empty() {
            self.settle_farms(super::chapters::farms::clock_ms()?)?;
        }
        let tail = self.live.tail.take().unwrap_or(Value::Null);
        if self.page == Page::Chapters {
            let mut answer = self.chapters(Value::Null)?;
            answer["page"] = "run_ack".into();
            return Ok(answer);
        }
        Ok(self.reply("run_ack", tail))
    }
    pub(super) fn observe(&mut self, id: u64) -> Result<Value, String> {
        let current = focused(&self.state, id)?;
        self.live.ensure(&self.state)?;
        self.open_page(Page::Fight)?;
        self.live.observed = Some(id);
        let mut response = self.reply("fight", self.live.view(&current)?);
        response["key"] = self.prefix.clone().into();
        Ok(response)
    }
    pub(super) fn finish_view(&mut self) -> Result<Value, String> {
        let id = self.live.observed.ok_or(STALE)?;
        if !self.live.crossing {
            return Err(STALE.into());
        }
        if ids(&self.state).contains(&id) {
            self.observe(id)
        } else {
            self.report(id)
        }
    }
    pub(super) fn report(&mut self, id: u64) -> Result<Value, String> {
        let n = views::report_for(&self.state, id).ok_or(STALE)?.attempt;
        let mut view = views::archived(&self.state, n)?;
        rotation::describe(&mut view, &self.state, n);
        cycles::attach_timing(&mut view, &self.state, n);
        if let Some(peer) = super::teams::peer_find(&self.state, id) {
            view["peer_find"] = peer;
        }
        self.live.memory.attach(id, n, &mut view);
        view["continuation"] = crate::company::targets::continuation(&self.state, n);
        view["compare_enabled"] = true.into();
        view["run_id"] = id.to_string().into();
        self.open_page(Page::Receipt)?;
        self.retry = super::atlas::Retry::capture(&self.state, n);
        self.find_retry = self.retry.as_ref().and_then(|r| {
            super::atlas::FindRetry::capture(&self.state, r, id, self.selected_hero, &view)
        });
        view["find_retry_enabled"] = self.find_retry.is_some().into();
        self.target = self.state.trails.company.targets.get(&n).copied();
        if let Some(t) = self.target {
            view["set_target"] =
                crate::company::targets::receipt_for(&self.state, &self.prefix, &t, n);
        }
        self.gear_focus = view["find_id"]
            .as_str()
            .and_then(|id| id.parse().ok())
            .and_then(guild_systems::ids::ItemId::new);
        crate::smith::workshop::attach_find(
            &mut view,
            &self.state,
            self.selected_hero,
            views::report_for(&self.state, id),
        );
        super::focus::attach(&self.state, self.selected_hero, "", &mut view)?;
        super::atlas::attach_salvage(&self.state, n, &mut view);
        super::teams::attach_bag_find(&self.state, id, &mut view);
        Ok(self.reply("receipt", view))
    }
    pub(super) fn tempo(&mut self, playback: Playback) -> Result<Value, String> {
        let id = self.live.observed.ok_or(STALE)?;
        let mut draft = self.live.snapshot(&self.state)?;
        if let Some(b) = draft.trails.company.bonuses.get_mut(&id) {
            b.playback = playback;
        } else {
            draft
                .focus_run(draft.attempt_for(id).ok_or(STALE)?)
                .map_err(explain)?;
            draft.trails.playback = Some(playback);
        }
        if draft != self.state {
            draft.finish_batch().map_err(explain)?;
            if self
                .state
                .playback()
                .is_some_and(|p| p.paused && !playback.paused && p.speed == playback.speed)
            {
                self.persist_checkpoint(draft)?;
            } else {
                self.persist(draft)?;
            }
        }
        Ok(
            json!({"ok":true,"page":"tempo_ack","key":self.prefix,"view":{"run":views::run_by_id(&self.state,self.state.attempt_for(id).unwrap_or(id))}}),
        )
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::wire::{decode, encode};
    use std::num::NonZeroU128;
    fn start() -> State {
        let s = State::new(NonZeroU128::MIN, "test", "А", "Б").unwrap();
        let cmd = super::super::atlas::begin(&s, "p").unwrap();
        let mut s = s.apply(s.revision, cmd).unwrap().unwrap();
        s.trails.playback = Some(Playback::BACKGROUND);
        s
    }
    #[test]
    fn наблюдение_не_должно_сбрасывать_фоновый_темп() {
        let s = start();
        let mut live = Live::default();
        live.pulse(&s, 1).unwrap();
        live.observed = Some(1);
        assert_eq!(live.pulse(&s, 0).unwrap()["tick"], 2);
        assert_eq!(live.pulse(&s, 1).unwrap()["tick"], 4);
        live.leave();
        let saved = decode(&encode(&live.snapshot(&s).unwrap()).unwrap()).unwrap();
        assert_eq!(saved.run().unwrap().tick, 4);
        assert_eq!(saved.playback(), Some(Playback::BACKGROUND));
    }
    #[test]
    fn пауза_не_должна_продвигать_фон() {
        let mut s = start();
        s.trails.playback.as_mut().unwrap().paused = true;
        let mut live = Live::default();
        live.pulse(&s, 1).unwrap();
        assert_eq!(live.snapshot(&s).unwrap(), s);
    }
}

#[cfg(test)]
mod groups {
    use super::*;
    use crate::{
        arena::{Uses, scheduler::Budget},
        wire::{decode, encode},
    };
    use guild_systems::{
        campaign::FOUNDER,
        ids::HeroId,
        room::ThreatReport,
        roster::company::Change,
        sorting::{Rule, Rules},
        tempo::Speed,
    };
    use std::num::NonZeroU128;
    fn assign(s: State, n: u64) -> State {
        s.apply(s.revision, assignment(&s, n)).unwrap().unwrap()
    }
    fn assignment(s: &State, n: u64) -> Command {
        let map = super::super::atlas::view(s, "map").unwrap();
        let row = map["routes"]
            .as_array()
            .unwrap()
            .iter()
            .find(|r| r["id"] == 3 && r["difficulty"] == 0)
            .unwrap();
        let slots = [n, 0, 0, 0, 0].map(|n| if n == 0 { String::new() } else { n.to_string() });
        super::super::atlas::depart(s, "map", row["key"].as_str().unwrap(), Some(slots)).unwrap()
    }

    #[test]
    fn второе_назначение_не_должно_забирать_ревизии_первого() {
        let mut s = assign(recruited(), 1);
        s.revision = u64::MAX - 4;
        let s = decode(&encode(&s).unwrap()).unwrap();
        assert!(s.apply(s.revision, assignment(&s, 2)).is_err());
        let mut single = s;
        single.revision = u64::MAX - 3;
        for _ in 0..3 {
            single = results(&single).settle(&single).unwrap();
        }
        assert_eq!(single.revision, u64::MAX);
        assert!(single.active.is_none());
    }

    #[test]
    fn запас_должен_хватать_при_обоих_порядках_и_совместной_фиксации() {
        let mut s = assign(recruited(), 1);
        s.revision = u64::MAX - 7;
        let s = assign(s, 2);
        for separate in [None, Some(0), Some(1)] {
            let s = finish_pair(&s, separate);
            assert_eq!(
                s.revision,
                if separate.is_none() {
                    u64::MAX - 3
                } else {
                    u64::MAX
                }
            );
        }
    }

    fn finish_pair(s: &State, separate: Option<usize>) -> State {
        let mut s = decode(&encode(s).unwrap()).unwrap();
        let ids = s.run_ids();
        for id in separate
            .into_iter()
            .flat_map(|i| [ids[i], ids[1 - i]])
            .map(Some)
            .chain(separate.is_none().then_some(None))
        {
            for _ in 0..3 {
                let mut live = results(&s);
                for row in &mut live.pending {
                    if id.is_some_and(|n| row.run_id != n) {
                        row.member_reports.clear();
                    }
                }
                s = live.settle(&s).unwrap();
            }
        }
        assert!(s.active.is_none());

        s
    }

    fn item_limit(free: u128) -> State {
        with_free_ids(recruited(), free)
    }

    fn with_free_ids(mut s: State, free: u128) -> State {
        use guild_systems::{ids::ItemId, inventory::Inventory};
        s.inventory = Inventory::restore(
            ItemId::new(u128::MAX - free).unwrap(),
            s.inventory.heroes().map(|(h, e)| (h, e.clone())),
            s.inventory.storage().to_vec(),
        )
        .unwrap();
        s
    }

    #[test]
    fn вторая_группа_не_должна_занять_единственный_номер_вещи() {
        let mut s = assign(item_limit(1), 1);
        assert!(s.apply(s.revision, assignment(&s, 2)).is_err());
        for _ in 0..3 {
            s = results(&s).settle(&s).unwrap();
        }
        assert_eq!(s.last.unwrap().reward.unwrap().id.get(), u128::MAX);
    }

    #[test]
    fn двух_номеров_должно_хватить_на_общую_или_раздельную_выдачу() {
        let s = assign(assign(item_limit(2), 1), 2);
        for separate in [None, Some(0), Some(1)] {
            let end = finish_pair(&s, separate);
            assert_eq!(end.treasury.wins(), s.treasury.wins() + 2);
            assert_eq!(end.inventory.last_item_id().get(), u128::MAX);
            assert_eq!(decode(&encode(&end).unwrap()).unwrap(), end);
        }
    }

    #[test]
    fn нехватка_ревизий_для_повтора_не_должна_отменять_победу() {
        let mut s = assign(recruited(), 2);
        s.enable_series(None).unwrap();
        for _ in 0..2 {
            s = results(&s).settle(&s).unwrap();
        }
        s.revision = u64::MAX - 3;
        let before = decode(&encode(&s).unwrap()).unwrap();
        let end = results(&before).settle(&before).unwrap();
        assert!(end.active.is_none());
        assert_eq!(end.treasury.wins(), before.treasury.wins() + 1);
        assert_eq!(end.revision, u64::MAX - 2);
        assert_eq!(decode(&encode(&end).unwrap()).unwrap(), end);
    }

    mod contracts;
    mod item_limits;
    mod journal;
    mod observation;
    mod research;
    mod samples;
    fn recruited() -> State {
        recruited_in(NonZeroU128::MIN)
    }
    fn recruited_in(campaign: NonZeroU128) -> State {
        let mut s = State::new(campaign, "test", "А", "Б").unwrap();
        s = s.apply(s.revision, Command::Begin).unwrap().unwrap();
        for _ in 0..3 {
            s = s
                .apply(
                    s.revision,
                    Command::Finish {
                        point: s.active.unwrap(),
                        won: true,
                        steps: 30,
                    },
                )
                .unwrap()
                .unwrap();
        }
        for n in 2..=3 {
            s = s
                .apply(
                    s.revision,
                    Command::Company(Change::Join(HeroId::new(n).unwrap())),
                )
                .unwrap()
                .unwrap();
        }
        s
    }
    fn three() -> State {
        let mut s = recruited();
        for (i, speed) in [Speed::Normal, Speed::Quad, Speed::Double]
            .into_iter()
            .enumerate()
        {
            s = assign(s, i as u64 + 1);
            s.trails.playback = Some(Playback {
                speed,
                paused: i == 0,
            });
        }
        s
    }
    #[test]
    fn предел_одновременных_назначений_должен_сохраниться_после_открытия() {
        let s = three();
        let ids = s.run_ids();
        assert_eq!(ids.len(), 3);
        assert!(!s.can_dispatch());
        let dir = tempfile::tempdir().unwrap();
        let library = crate::library::Library::open(dir.path()).unwrap();
        library.insert_next("next-1", &s).unwrap();
        library.select("next-1").unwrap();
        drop(library);
        let reopened = Session::open(dir.path()).unwrap();
        let restored = &reopened.state;
        assert_eq!(restored.run_ids(), ids);
        assert!(!restored.can_dispatch());
        for id in ids {
            assert_eq!(restored.context(id), s.context(id));
            assert_eq!(
                restored.trails.company.runs[&id].formation,
                s.trails.company.runs[&id].formation
            );
        }
        assert_eq!(encode(restored).unwrap(), encode(&s).unwrap());
    }

    #[test]
    fn камера_не_должна_переносить_темп_между_назначениями() {
        let s = three();
        let mut live = Live::restore(&s).unwrap();
        for id in [3, 2, 4] {
            live.observed = Some(id);
            let view = live.pulse(&s, 1).unwrap();
            assert_eq!(view["run"]["id"], id.to_string());
        }
        let copy = decode(&encode(&live.snapshot(&s).unwrap()).unwrap()).unwrap();
        assert_eq!(
            copy.trails
                .company
                .runs
                .values()
                .map(|r| r.tick)
                .collect::<Vec<_>>(),
            [0, 12, 6]
        );
        let mut reopened = Live::restore(&copy).unwrap();
        reopened.observed = Some(3);
        assert_eq!(reopened.pulse(&copy, 0).unwrap()["tick"], 12);
    }

    // Синтетические строки границы. Фактический бой не разыгрываем.
    fn results(s: &State) -> Live {
        let mut live = Live::restore(s).unwrap();
        for id in s.run_ids().into_iter().rev() {
            let run = &s.trails.company.runs[&id];
            let useful = Uses {
                basic: 1,
                ..Default::default()
            };
            live.pending.push(Row {
                pause_window_units: 0,
                run_id: s.assignment(id),
                room: run.room,
                cycle: s.cycle(id),
                used: 1,
                tick: 15,
                at: 4,
                events: vec![],
                proposal: None,
                checkpoint: live.fleet.get(s.assignment(id)).unwrap().checkpoint(),
                remaining_budget: Budget::live(0, s.context(id).unwrap().playback).unwrap(),
                member_reports: vec![BattleReport {
                    hero_id: run.formation.participants().next().unwrap(),
                    won: true,
                    steps: 15,
                    hero_hp: 25,
                    damage_taken: 0,
                    blocked: 0,
                    brace_blocked: 0,
                    shield_bonus: 0,
                    healing: Default::default(),
                    interrupted: 0,
                    useful,
                    mastery: useful,
                    school_uses: [0; 2],
                    school_mastery: [0; 2],
                }],
                threats: vec![ThreatReport {
                    pressure: Default::default(),
                    flank: Default::default(),
                    heavy: Default::default(),
                    fatal: None,
                }],
            });
        }
        live
    }
    fn finish_measured(mut s: State) -> State {
        for _ in 0..3 {
            let mut live = results(&s);
            for row in &mut live.pending {
                row.used = row.tick;
            }
            live.time.add(&s, 60, live.pending.iter());
            s = live.settle(&s).unwrap();
        }
        s
    }

    fn crossed() -> State {
        use crate::{company::teams::Review, session::atlas};
        use guild_systems::drops::atlas_data;
        let mut s = finish_measured(assign(recruited_in(NonZeroU128::new(17).unwrap()), 1));
        let o = atlas::offer(&s, "map", atlas_data::get(3, 0).unwrap()).unwrap();
        let slots = [1, 2].map(|n| [n, 0, 0, 0, 0].map(HeroId::new));
        let review = Review::with_goals(&s, [&o, &o], slots, [Some(1), Some(0)]).unwrap();
        for cmd in review.commands(&s).unwrap() {
            let mut next = s.apply(s.revision, cmd).unwrap().unwrap();
            next.trails.playback = Some(Playback::BACKGROUND);
            cycles::start(&s, &mut next).unwrap();
            s = next;
        }
        finish_measured(s)
    }

    mod bag_find;

    #[test]
    fn встречные_находки_должны_ссылаться_на_другой_итог_без_личного_зачёта() {
        let s = crossed();
        let before = s.clone();
        let restored = decode(&encode(&s).unwrap()).unwrap();
        for (a, b) in [(3, 4), (4, 3)] {
            let report = views::archived(&s, a).unwrap();
            let other = views::archived(&s, b).unwrap();
            assert_eq!(report["goal_met"], false);
            assert_eq!(other["has_find"], true);
            assert_ne!(report["find_id"], other["find_id"]);
            let expected = json!({"run_id":b.to_string(),"attempt_id":b.to_string(),"find_id":other["find_id"]});
            for state in [&s, &restored] {
                assert_eq!(
                    crate::session::teams::peer_find(state, a).as_ref(),
                    Some(&expected)
                );
            }
        }
        assert_eq!(s, before);
    }

    #[test]
    fn ссылка_должна_исчезнуть_после_закрепления_или_разбора_точной_вещи() {
        use crate::session::teams::peer_find;
        let mut s = crossed();
        let id = views::report_for(&s, 4).unwrap().reward.unwrap().id;
        let same = s.inventory.item(id).unwrap().issued().spec;
        s.inventory.set_pinned(id, true).unwrap();
        assert!(peer_find(&s, 3).is_none());
        s.inventory.set_pinned(id, false).unwrap();
        assert!(peer_find(&s, 3).is_some());
        guild_systems::salvage::Review::new(&s, &[id])
            .unwrap()
            .apply(&mut s)
            .unwrap();
        assert!(peer_find(&s, 3).is_none());
        assert_ne!(s.inventory.issue(same).unwrap().id, id);
        assert!(peer_find(&s, 3).is_none());
        assert_eq!(views::archived(&s, 3).unwrap()["goal_met"], false);
    }

    #[test]
    fn чужая_попытка_или_неполное_окно_не_должны_давать_ссылку() {
        use crate::session::teams::peer_find;
        let s = crossed();
        assert!(peer_find(&s, 2).is_none());
        let mut changed = s.clone();
        changed.trails.company.samples.get_mut(&4).unwrap().window = 4;
        assert!(peer_find(&changed, 3).is_none());
        let mut changed = s.clone();
        changed
            .trails
            .company
            .samples
            .get_mut(&4)
            .unwrap()
            .slots
            .swap(0, 1);
        assert!(peer_find(&changed, 3).is_none());
        let mut changed = s.clone();
        changed.trails.company.samples.get_mut(&4).unwrap().grant.2 += 1;
        assert!(peer_find(&changed, 3).is_none());
        let mut changed = s.clone();
        changed.trails.company.previous[0].end.attempt = 1;
        assert!(peer_find(&changed, 4).is_none());
    }

    fn boundary() -> State {
        let mut s = three();
        s.trails.company.others.get_mut(&2).unwrap().playback.paused = false;
        s.sort_rules = Rules {
            automatic: true,
            gray: Rule::Salvage,
            green: Rule::Salvage,
            blue: Rule::Salvage,
        };
        for _ in 0..2 {
            s = results(&s).settle(&s).unwrap();
        }
        s
    }
    #[test]
    fn порядок_входных_итогов_не_должен_менять_записанные_байты() {
        let before = boundary();
        let expected = results(&before).settle(&before).unwrap();
        let mut live = results(&before);
        live.pending.reverse();
        let actual = live.settle(&before).unwrap();
        assert_eq!(encode(&expected).unwrap(), encode(&actual).unwrap());
    }
    #[test]
    fn ошибка_второго_итога_не_должна_сохранить_первый() {
        let before = boundary();
        let dir = tempfile::tempdir().unwrap();
        let library = crate::library::Library::open(dir.path()).unwrap();
        library.insert_next("next-1", &before).unwrap();
        library.select("next-1").unwrap();
        let mut game = Session::open(dir.path()).unwrap();
        game.live = results(&before);
        game.live.pending[1].run_id = u64::MAX;
        assert!(game.settle().is_err());
        assert_eq!(game.store.read().unwrap(), Some(before));
    }

    #[test]
    fn одновременные_выдачи_должны_сохраниться_одной_ревизией_по_номеру() {
        let before = boundary();
        let next = results(&before).settle(&before).unwrap();
        let saved = decode(&encode(&next).unwrap()).unwrap();
        assert_eq!(saved.revision, before.revision + 1);
        assert_eq!(saved.treasury.wins(), before.treasury.wins() + 3);
        assert_eq!(saved.skills.record(FOUNDER).mastery[0], 3);
        assert_eq!(
            reports(&saved)
                .iter()
                .map(|r| r["id"].as_str().unwrap())
                .collect::<Vec<_>>(),
            ["4", "3", "2"]
        );
        let first = views::archived(&saved, 2).unwrap();
        assert_eq!(first["auto_available"], true);
        assert_eq!(
            first["find_id"],
            (before.inventory.last_item_id().get() + 1).to_string()
        );
        assert_eq!(views::archived(&saved, 2).unwrap(), first);
        assert_eq!(next, saved);
    }
    #[test]
    fn квитанция_должна_вернуть_только_свою_вещь_при_активной_другой_группе() {
        use guild_systems::sorting::automatic::Change as Return;
        let before = boundary();
        let mut live = results(&before);
        live.pending[0].member_reports.clear();
        let s = live.settle(&before).unwrap();
        assert_eq!(s.run_ids(), vec![4]);
        let bytes = encode(&s).unwrap();
        let read = |s: &State, n| views::archived(s, n).unwrap()["return_info"].clone();
        let info = read(&s, 2);
        let id = s
            .trails
            .company
            .previous
            .iter()
            .find(|r| r.end.attempt == 2)
            .unwrap()
            .end
            .reward
            .unwrap()
            .id;
        assert_eq!(info["id"], id.get().to_string());
        assert_eq!(info["status"], "available");
        assert_eq!(info["by_quality"], true);
        assert_ne!(info["id"], read(&s, 3)["id"]);
        assert_eq!(bytes, encode(&s).unwrap());
        let change = Return::restore(&s, &s.sort_history, id).unwrap();
        let returned = s
            .apply(s.revision, Command::Sorting(Box::new(change)))
            .unwrap()
            .unwrap();
        let copy = decode(&encode(&returned).unwrap()).unwrap();
        assert_eq!(read(&copy, 2)["status"], "returned");
        assert_eq!(read(&copy, 3)["status"], "available");
        assert_eq!(
            copy.treasury.balance().metal + info["metal"].as_u64().unwrap(),
            s.treasury.balance().metal
        );
        assert!(Return::restore(&copy, &copy.sort_history, id).is_err());
        assert_eq!(copy.run_ids(), s.run_ids());
    }
    #[test]
    fn отказ_до_записи_должен_вернуть_все_три_точки() {
        let before = boundary();
        let next = results(&before).settle(&before).unwrap();
        let mut current = before.clone();
        super::super::recover_write(
            &mut current,
            &next,
            decode(&encode(&before).unwrap()).unwrap(),
        );
        assert_eq!(current, before);
        assert_eq!(results(&current).settle(&current).unwrap(), next);
    }
    #[test]
    fn потеря_ответа_после_записи_не_должна_повторить_выдачи() {
        let mut current = boundary();
        let mut stale = results(&current);
        let next = results(&current).settle(&current).unwrap();
        super::super::recover_write(
            &mut current,
            &next,
            decode(&encode(&next).unwrap()).unwrap(),
        );
        assert!(stale.settle(&current).is_err());
        assert_eq!(current, next);
    }

    #[test]
    fn разрешённый_повтор_должен_сохранить_состав_и_личный_темп() {
        let before = boundary();
        let s = results(&before).settle(&before).unwrap();
        let mut s = assign(s, 2);
        let id = s.sequence();
        s.trails.playback = Some(Playback::BACKGROUND);
        s.enable_series(None).unwrap();
        for _ in 0..3 {
            s = results(&s).settle(&s).unwrap();
        }
        let mut s = decode(&encode(&s).unwrap()).unwrap();
        assert_eq!(s.attempt_for(id), Some(id + 1));
        assert_eq!(s.playback(), Some(Playback::BACKGROUND));
        assert_eq!(list(&s)[0]["cycle"], 2);
        assert_eq!(list(&s)[0]["income"]["wins"], "1");
        assert_eq!(s.run().unwrap().formation.slots()[0], HeroId::new(2));
        s.trails
            .company
            .series
            .orders
            .get_mut(&(id + 1))
            .unwrap()
            .stop(guild_systems::campaign::series::Halt::Manual);
        for _ in 0..3 {
            s = results(&s).settle(&s).unwrap();
        }
        let saved = decode(&encode(&s).unwrap()).unwrap();
        assert!(saved.active.is_none());
        assert_eq!(reports(&saved)[0]["id"], id.to_string());
        assert_eq!(reports(&saved)[0]["income"]["wins"], "2");
        assert_eq!(saved.sort_history.snapshot().entries.len(), 2);
    }

    pub(super) fn away_order() -> State {
        let before = boundary();
        let mut s = assign(results(&before).settle(&before).unwrap(), 2);
        s.trails.playback = Some(Playback::BACKGROUND);
        s.enable_series(Some(100)).unwrap();
        s
    }
    pub(super) fn part(s: &State, at: u64) -> State {
        let mut live = Live::default();
        live.ensure(s).unwrap();
        let mut draft = s.clone();
        live.away_step(&mut draft, at, 1).unwrap();
        let mut saved = live.snapshot(&draft).unwrap();
        saved.revision += 1;
        decode(&encode(&saved).unwrap()).unwrap()
    }
    #[test]
    fn перерыв_должен_продолжить_только_разрешённый_отряд_с_прежним_темпом() {
        let s = away_order();
        let n = s.sequence();
        let mut s = part(&assign(s, 3), 102);
        assert_eq!(s.trails.company.series.pending[&n].3, 238);
        assert_eq!(s.trails.company.series.pending[&(n + 1)].3, 0);
        s.focus_run(n).unwrap();
        s.trails.playback.as_mut().unwrap().speed = Speed::Quad;
        let s = part(&s, 9999);
        assert_eq!(s.trails.company.series.pending[&n].3, 236);
        assert_eq!(
            s.trails.company.series.orders[&n].clock.confirmed_through(),
            102
        );
        assert_eq!(s.trails.company.runs[&n].tick, 4);
        assert_eq!(s.trails.company.runs[&(n + 1)].tick, 0);
    }
    #[test]
    fn откат_не_должен_открывать_уже_подтверждённое_время() {
        let s = part(&away_order(), 99);
        assert_eq!(
            s.trails.company.series.orders[&s.sequence()]
                .clock
                .confirmed_through(),
            100
        );
        assert_eq!(part(&s, 100).run().unwrap().tick, 0);
    }
    #[test]
    fn пауза_должна_подтвердить_границу_без_шагов() {
        let mut s = away_order();
        s.trails.playback.as_mut().unwrap().paused = true;
        let mut s = part(&s, 120);
        s.trails.playback.as_mut().unwrap().paused = false;
        assert_eq!(part(&s, 120).run().unwrap().tick, 0);
    }
    #[test]
    fn предел_должен_оставить_незаконченный_зал_на_паузе() {
        let mut s = away_order();
        let id = s.sequence();
        let series = &mut s.trails.company.series;
        series.orders.get_mut(&id).unwrap().clock =
            guild_systems::elapsed::Elapsed::restore(28900, Some(100)).unwrap();
        series.pending.insert(id, (Some(100), 2, 28800 * 120, 1));
        let next = part(&s, 30000);
        assert_eq!(
            next.playback().unwrap(),
            Playback {
                speed: Speed::Double,
                paused: true
            }
        );
        assert_eq!(next.run().unwrap().tick, 1);
        assert_eq!(next.treasury, s.treasury);
        assert_eq!(
            next.trails.company.series.orders[&id].halt,
            Some(guild_systems::campaign::series::Halt::Limit)
        );
    }
    #[test]
    fn отказ_записи_порции_должен_вернуть_границу_и_шаг_вместе() {
        let before = away_order();
        let next = part(&before, 102);
        let mut current = before.clone();
        super::super::recover_write(&mut current, &next, before);
        assert_eq!(part(&current, 102), next);
    }
    #[test]
    fn потеря_ответа_на_порцию_не_должна_вновь_открыть_интервал() {
        let mut s = away_order();
        let next = part(&s, 102);
        super::super::recover_write(&mut s, &next, next.clone());
        assert_eq!(part(&s, 555), part(&next, 102));
    }

    #[test]
    fn два_повтора_должны_разделять_склад_и_сохранять_личные_номера() {
        let mut s = away_order();
        let first = s.sequence();
        s = assign(s, 3);
        s.enable_series(None).unwrap();
        s = assign(s, 1);
        for _ in 0..3 {
            s = results(&s).settle(&s).unwrap();
        }
        let s = decode(&encode(&s).unwrap()).unwrap();
        assert_eq!(s.latest_attempt(), first + 2);
        assert_eq!(s.attempt_for(first), Some(first + 3));
        assert_eq!(s.attempt_for(first + 1), Some(first + 4));
        assert_eq!(s.sort_history.snapshot().entries.len(), 3);
        assert_eq!(reports(&s)[0]["id"], (first + 2).to_string());
    }

    #[test]
    fn нехватка_места_должна_остановить_повтор_без_потери_выдач_и_чужого_темпа() {
        let mut s = part(&assign(away_order(), 3), 102);
        let other = s.sequence();
        let speed = s.context(other).unwrap().playback;
        let before = s.treasury.clone();
        rotation::suspend(&mut s).unwrap();
        let saved = decode(&encode(&s).unwrap()).unwrap();
        assert_eq!(saved.treasury, before);
        assert!(saved.trails.company.series.pending.is_empty());
        assert_eq!(saved.context(other).unwrap().playback, speed);
        assert!(saved.context(other - 1).unwrap().playback.paused);
    }

    #[test]
    fn переход_должен_оставить_такты_других_отрядов_при_паузе_и_ускорении() {
        let s = three();
        let mut live = Live::restore(&s).unwrap();
        live.observed = Some(2);
        live.crossing = true;
        assert_eq!(live.pulse(&s, 3).unwrap(), json!({}));
        live.crossing = false;
        live.observed = Some(3);
        assert_eq!(live.pulse(&s, 3).unwrap(), json!({}));
        let copy = live.snapshot(&s).unwrap();
        assert_eq!(copy.trails.company.runs[&2].tick, 0);
        assert_eq!(copy.trails.company.runs[&3].tick, 4);
        assert_eq!(copy.trails.company.runs[&4].tick, 4);
        assert_eq!(
            copy.context(3).unwrap().playback,
            s.context(3).unwrap().playback
        );
    }

    #[test]
    fn обычный_отказ_не_должен_запустить_расчёт_перерыва() {
        let s = away_order();
        let mut live = Live::recover(&s).unwrap();
        assert!(!live.waiting());
        live.pulse(&s, 1).unwrap();
        assert_eq!(live.snapshot(&s).unwrap().run().unwrap().tick, 2);
    }
    #[test]
    fn остановка_при_нехватке_места_должна_разрешать_следующий_живой_такт() {
        let mut s = assign(away_order(), 3);
        s.enable_series(Some(100)).unwrap();
        let mut live = Live::default();
        live.ensure(&s).unwrap();
        live.away_step(&mut s, 102, 1).unwrap();
        assert!(s.trails.company.series.pending.values().all(|b| b.3 > 0));
        rotation::suspend(&mut s).unwrap();
        live.reset_cursors(&s).unwrap();
        let mut saved = live.snapshot(&s).unwrap();
        let n = saved.run().unwrap().tick;
        saved.trails.playback.as_mut().unwrap().paused = false;
        live.pulse(&saved, 1).unwrap();
        assert_eq!(live.snapshot(&saved).unwrap().run().unwrap().tick, n + 2);
    }

    #[test]
    fn щит_должен_суммироваться_по_залам_только_своего_отряда() {
        let mut s = three();
        for bonus in [1, 0, 3] {
            let mut live = results(&s);
            let row = live.pending.iter_mut().find(|r| r.run_id == 2).unwrap();
            row.member_reports[0].shield_bonus = bonus;
            let next = live.settle(&s).unwrap();
            s = decode(&encode(&next).unwrap()).unwrap();
        }
        for id in [2, 3, 4] {
            let view = views::archived(&s, id).unwrap();
            assert_eq!(
                view["members"][0]["shield_bonus"],
                if id == 2 { 4 } else { 0 }
            );
        }
    }

    #[test]
    fn продолжение_должно_проверять_номер_исходного_назначения_и_места() {
        use crate::session::atlas::{self, Retry};
        let mut s = away_order();
        let n = s.sequence();
        let mut d = s.run().unwrap().mission.as_ref().unwrap().departure;
        let got = d.draw(s.campaign, n).unwrap();
        let route = guild_systems::drops::atlas_data::get(d.key.route, d.key.difficulty).unwrap();
        let offer = atlas::offer(&s, "x", route).unwrap();
        d.goal = Some(offer.loot.iter().find(|r| r.spec != got).unwrap().spec);
        s.trails
            .company
            .runs
            .get_mut(&n)
            .unwrap()
            .mission
            .as_mut()
            .unwrap()
            .departure = d;
        rotation::stop(&mut s, n).unwrap();
        for _ in 0..3 {
            s = results(&s).settle(&s).unwrap();
        }
        let s = decode(&encode(&s).unwrap()).unwrap();
        let retry = Retry::capture(&s, n).unwrap();
        let v = retry.view(&s, "again").unwrap();
        let id = n.to_string();
        assert_eq!(v["continuation"]["assignment_id"], id);
        let mut slots: [String; 5] = serde_json::from_value(v["slots"].clone()).unwrap();
        let cmd = |slots| {
            atlas::depart(&s, "again", v["goal_key"].as_str().unwrap(), Some(slots)).unwrap()
        };
        assert!(
            retry
                .resume(&s, &id, &cmd(slots.clone()), None)
                .unwrap()
                .is_none()
        );
        assert!(
            retry
                .resume(&s, &(n + 1).to_string(), &cmd(slots.clone()), None)
                .is_err()
        );
        slots.swap(0, 1);
        assert!(retry.resume(&s, &id, &cmd(slots), None).is_err());
        assert!(s.run_ids().is_empty());
    }

    fn guaranteed(stop: bool) -> State {
        use guild_systems::loadouts::{Preset, target::Target};
        let mut s = away_order();
        let n = s.sequence();
        let mut d = s.run().unwrap().mission.as_ref().unwrap().departure;
        let spec = d.draw(s.campaign, n).unwrap();
        d.goal = Some(spec);
        let t = Target::new(&s, FOUNDER, Preset::Second, d, stop).unwrap();
        s.trails
            .company
            .runs
            .get_mut(&n)
            .unwrap()
            .mission
            .as_mut()
            .unwrap()
            .departure = d;
        s.trails.company.targets.insert(n, t);
        for _ in 0..3 {
            s = results(&s).settle(&s).unwrap();
        }
        decode(&encode(&s).unwrap()).unwrap()
    }
    #[test]
    fn источник_находки_должен_совпасть_в_итогах_и_сумке() {
        let s = guaranteed(true);
        let id = s.last.unwrap().reward.unwrap().id.get().to_string();
        let reports = reports(&s);
        let groups = bag_groups(&s);
        let report = reports.iter().find(|r| r["find_id"] == id).unwrap();
        let group = groups
            .as_array()
            .unwrap()
            .iter()
            .find(|g| g["assignment_id"] == report["assignment_id"])
            .unwrap();
        for field in ["attempt_id", "slots", "cycles"] {
            assert_eq!(report[field], group[field]);
        }
        assert_eq!(report["income"]["recent_ids"], group["recent_ids"]);
        assert_eq!(group["recent_ids"], json!([id]));
    }
    #[test]
    fn цель_с_остановкой_должна_завершать_серию_после_первой_находки() {
        let s = guaranteed(true);
        assert!(s.active.is_none());
        let t = s.trails.company.targets[&s.sequence()];
        assert_eq!(t.found, s.last.unwrap().reward.map(|r| r.id));
        assert!(s.inventory.item(t.found.unwrap()).unwrap().pinned());
    }
    #[test]
    fn цель_без_остановки_должна_сохранить_первую_находку_на_следующем_цикле() {
        let s = guaranteed(false);
        assert_eq!(s.cycle(s.active.unwrap().attempt), 2);
        let t = s.trails.company.targets[&s.sequence()];
        assert_eq!(t.found, s.last.unwrap().reward.map(|r| r.id));
        assert!(s.inventory.item(t.found.unwrap()).unwrap().pinned());
    }
}

impl Session {
    pub(super) fn decline_bonus(&mut self, id: u64) -> Result<Value, String> {
        let mut next = self.live.snapshot(&self.state)?;
        super::orders::finish_bonus(&mut next, id, false)?;
        next.finish_batch().map_err(explain)?;
        self.persist(next)?;
        self.live.fleet.remove(id);
        self.report(id)
    }
}

#[cfg(test)]
mod capacity {
    use super::*;
    use crate::{
        session::storage,
        wire::{decode, encode},
    };
    use guild_systems::{campaign::FOUNDER, inventory::Inventory, salvage::Review};
    fn point() -> State {
        let mut s = State::new(std::num::NonZeroU128::MIN, "test", "А", "Б").unwrap();
        s = s.apply(s.revision, Command::Begin).unwrap().unwrap();
        for _ in 0..3 {
            s = s
                .apply(
                    s.revision,
                    Command::Finish {
                        point: s.active.unwrap(),
                        won: true,
                        steps: 30,
                    },
                )
                .unwrap()
                .unwrap();
        }
        let blade = s.last.unwrap().reward.unwrap().id;
        s = s.apply(s.revision, Command::Equip(blade)).unwrap().unwrap();
        use crate::session::atlas;
        let key = atlas::view(&s, "m").unwrap()["routes"][0]["key"]
            .as_str()
            .unwrap()
            .to_string();
        let cmd = atlas::depart(&s, "m", &key, None).unwrap();
        s = s.apply(s.revision, cmd).unwrap().unwrap();
        for _ in 0..2 {
            let mut live = Live::recover(&s).unwrap();
            for _ in 0..2048 {
                if live.pulse(&s, 1).unwrap()["settle"] == true {
                    break;
                }
            }
            s = live.settle(&s).unwrap();
        }
        let mut arena = room::open(&s).unwrap();
        for _ in 0..2048 {
            if arena.result().is_some() {
                break;
            }
            arena.pulse(4).unwrap();
        }
        assert!(arena.result().unwrap().0);
        let id = s.active.unwrap().attempt;
        s.trails.company.runs.get_mut(&id).unwrap().tick = arena.tick() - 1;
        s.trails.playback = Some(Playback {
            speed: guild_systems::tempo::Speed::Normal,
            paused: false,
        });
        assert_eq!(arena.tick() - 1, 196);
        s
    }

    #[test]
    fn первая_булавка_должна_сниматься_при_неявной_остановке_до_разбора() {
        release_at(99, None, None);
    }

    #[test]
    fn первая_разгрузка_должна_вместить_булавку_и_метку_на_границе_резерва() {
        for revision in [98, 99] {
            for gap in [0, 1] {
                release_at(revision, Some(gap), None);
            }
        }
    }

    #[test]
    fn последний_разбор_должен_освободить_место_с_учётом_снятия_метки() {
        release_at(99, None, Some(5));
    }

    #[test]
    fn последний_разбор_должен_дать_первую_запись_при_росте_разряда() {
        // 97 → 98 при снятии защиты, 99 после разбора, 100 при продолжении.
        release_at(97, None, Some(0));
    }

    #[test]
    fn последний_разбор_должен_дать_первую_запись_перерыва_на_границе() {
        release_at(99, None, Some(0));
    }

    fn release_at(revision: u64, gap: Option<usize>, freed_gap: Option<usize>) {
        release_case(revision, gap, freed_gap, false);
    }

    #[test]
    fn пауза_после_разгрузки_должна_сниматься_с_первым_тактом() {
        release_case(97, None, Some(0), true);
    }
    #[test]
    fn пауза_после_разгрузки_должна_сохранить_только_часы_перерыва() {
        release_case(99, None, Some(0), true);
    }
    fn release_case(revision: u64, gap: Option<usize>, freed_gap: Option<usize>, paused: bool) {
        use crate::store::{encode_commit, outcome_reserve};
        use guild_systems::{
            ids::ItemId,
            inventory::{IssuedItem, Item, Source},
            salvage::release_candidates,
        };
        let before = point();
        let mut live = Live::restore(&before).unwrap();
        assert_eq!(live.pulse(&before, 1).unwrap()["settle"], true);
        let mut s = live.settle(&before).unwrap();
        let reward = s.last.unwrap().reward.unwrap();
        assert_eq!(reward.source, Source::Route);
        s = s
            .apply(s.revision, Command::Pin(reward.id, true))
            .unwrap()
            .unwrap();
        use crate::session::atlas;
        let paths = atlas::view(&s, "map").unwrap();
        let cmd =
            atlas::depart(&s, "map", paths["routes"][0]["key"].as_str().unwrap(), None).unwrap();
        s = s.apply(s.revision, cmd).unwrap().unwrap();
        s.revision = revision;
        let away = gap.is_some() || (revision == 99 && freed_gap == Some(0));
        if away {
            s.enable_series(Some(100)).unwrap();
        }
        if paused {
            s.trails.playback.as_mut().unwrap().paused = true;
        }
        let fill = |count: usize, extra: usize| {
            let mut stock = s.inventory.storage().to_vec();
            for n in 0..count {
                let first = if n + extra >= count {
                    10_000_000
                } else {
                    1_000_000
                };
                let id = ItemId::new(first + n as u128).unwrap();
                stock.push(Item::restore(IssuedItem { id, ..reward }, 0, true).unwrap());
            }
            let mut draft = s.clone();
            draft.inventory = Inventory::restore(
                ItemId::new(100_000_000).unwrap(),
                s.inventory.heroes().map(|(h, e)| (h, e.clone())),
                stock,
            )
            .unwrap();
            draft
        };
        let limit = guild_profiles::MAX_BYTES - outcome_reserve(&s);
        let one = encode(&fill(1, 0)).unwrap().len();
        let width = encode(&fill(2, 0)).unwrap().len() - one;
        // Измеряем экономию без метки на том же предмете и номере ревизии.
        let size = if let Some(after) = freed_gap {
            let sample = fill(1, 0);
            let free = sample
                .apply(revision, Command::Pin(reward.id, false))
                .unwrap()
                .unwrap();
            let review = Review::new(&free, &[reward.id]).unwrap();
            let smaller = free
                .apply(free.revision, Command::Salvage(Box::new(review)))
                .unwrap()
                .unwrap();
            limit - after + (one - encode(&smaller).unwrap().len())
        } else {
            limit - gap.unwrap_or(0)
        };
        let count = 1 + (size - one) / width;
        let bytes = if gap.is_some() || freed_gap.is_some() {
            encode(&fill(count, (size - one) % width)).unwrap()
        } else {
            encode(&fill(count + 1, 0)).unwrap()
        };
        let s = decode(&bytes).unwrap();
        assert!(!s.trails.company.storage_hold);
        if gap.is_some() {
            assert_eq!(bytes.len(), size);
            let mut live = Live::after_write_error(&s, Some(101)).unwrap();
            let mut draft = s.clone();
            live.away_step(&mut draft, 101, 60).unwrap();
            let mut draft = live.snapshot(&draft).unwrap();
            draft.revision += 1;
            assert_eq!(draft.active, s.active);
            let e = encode_commit(&s, &bytes, &draft, false).unwrap_err();
            assert!(storage::confirmed(&s, &s, &e));
            assert!(storage::resume(&s, &s).is_err());
        } else {
            assert!(Live::restore(&s).unwrap().storage_hold);
        }
        assert_eq!(
            release_candidates(&s),
            std::collections::HashSet::from([reward.id])
        );
        let mut next = s
            .apply(s.revision, Command::Pin(reward.id, false))
            .unwrap()
            .unwrap();
        storage::hold(&mut next).unwrap();
        let unpinned = encode_commit(&s, &bytes, &next, true).unwrap();
        assert!(unpinned.len() > limit);
        if unpinned.len() > bytes.len() {
            assert_eq!(
                encode_commit(&s, &bytes, &next, false).err().unwrap(),
                crate::store::NO_SPACE
            );
            let mut unrelated = next.clone();
            unrelated
                .trails
                .company
                .runs
                .values_mut()
                .next()
                .unwrap()
                .tick = 1;
            assert_eq!(
                encode_commit(&s, &bytes, &unrelated, true).err().unwrap(),
                crate::store::NO_SPACE
            );
        }
        let saved = decode(&unpinned).unwrap();
        assert!(Live::restore(&saved).unwrap().storage_hold);
        assert_eq!(saved.treasury, s.treasury);
        let review = Review::new(&saved, &[reward.id]).unwrap();
        let mut freed = saved
            .apply(saved.revision, Command::Salvage(Box::new(review)))
            .unwrap()
            .unwrap();
        if let Some(after) = freed_gap {
            assert!(bytes.len() > limit);
            assert_eq!(encode(&freed).unwrap().len(), limit - after);
            assert!(release_candidates(&freed).is_empty());
            assert!(guild_systems::salvage::prices(&freed).all(|(_, p)| p.is_err()));
        }
        storage::hold(&mut freed).unwrap();
        let bytes = encode_commit(&saved, &unpinned, &freed, true).unwrap();
        let saved = decode(&bytes).unwrap();
        assert!(saved.trails.company.storage_hold);
        assert_eq!(
            saved.treasury.balance().metal,
            s.treasury.balance().metal + 1
        );
        assert!(Review::new(&saved, &[reward.id]).is_err());
        if let Some(after) = freed_gap {
            assert!(bytes.len() > limit);
            let mut expected = saved.clone();
            expected.trails.company.storage_hold = false;
            expected.revision += 1;
            assert_eq!(
                encode(&expected).unwrap().len(),
                limit - after + usize::from(revision == 97)
            );
        }
        let next = storage::resume(&saved, &saved).unwrap().unwrap();
        let ready = decode(&encode_commit(&saved, &bytes, &next, true).unwrap()).unwrap();
        let mut live = Live::after_write_error(&ready, Some(101)).unwrap();
        assert_eq!(ready.active, s.active);
        assert_eq!(ready.treasury, saved.treasury);
        assert_eq!(saved.inventory, ready.inventory);
        let id = ready.active.unwrap().attempt;
        if Live::restore(&ready).unwrap().storage_hold {
            assert!(storage::resume(&ready, &ready).unwrap().is_none());
        }
        if paused {
            let mut draft = if away {
                live.stage_portion(&ready, false).unwrap().unwrap()
            } else {
                let mut draft = live.snapshot(&ready).unwrap();
                draft.trails.playback.as_mut().unwrap().paused = false;
                draft.revision += 1;
                draft
            };
            crate::session::prepare_progress(&ready, &mut draft).unwrap();
            let bytes = encode(&ready).unwrap();
            let write = |v: &State, n| crate::store::encode_checkpoint(&ready, &bytes, v, false, n);
            assert_eq!(
                write(&draft, None).err().as_deref(),
                Some(crate::store::NO_SPACE)
            );
            assert!(write(&draft, Some(id + 1)).is_err());
            let mut foreign = draft.clone();
            foreign.sort_rules.automatic = !foreign.sort_rules.automatic;
            assert!(write(&foreign, Some(id)).is_err());
            let saved = decode(&write(&draft, Some(id)).unwrap()).unwrap();
            assert_eq!(saved.run().unwrap().tick, 0);
            assert_eq!(saved.playback().unwrap().paused, away);
            assert_eq!(saved.inventory, ready.inventory);
            assert!(Live::restore(&saved).unwrap().storage_hold);
            assert!(storage::resume(&saved, &saved).unwrap().is_none());
            if away {
                let o = &saved.trails.company.series.orders[&id];
                assert!(o.clock.confirmed_through() >= 101);
                assert_eq!(o.away_units, 0);
                assert!(
                    !Live::after_write_error(&saved, Some(101))
                        .unwrap()
                        .waiting()
                );
                return;
            }
            let mut opened = Live::after_write_error(&saved, Some(101)).unwrap();
            opened.pulse(&saved, 1).unwrap();
            let mut tick = opened.snapshot(&saved).unwrap();
            tick.revision += 1;
            crate::session::prepare_progress(&saved, &mut tick).unwrap();
            let written = crate::store::encode_checkpoint(
                &saved,
                &encode(&saved).unwrap(),
                &tick,
                false,
                Some(id),
            )
            .unwrap();
            assert!(decode(&written).unwrap().run().unwrap().tick > 0);
            return;
        }
        let mut moved = if away {
            live.stage_portion(&ready, false).unwrap().unwrap()
        } else {
            for _ in 0..10 {
                live.pulse(&ready, 1).unwrap();
            }
            let mut moved = live.snapshot(&ready).unwrap();
            moved.revision += 1;
            moved
        };
        crate::session::prepare_progress(&ready, &mut moved).unwrap();
        let bytes = encode(&ready).unwrap();
        if freed_gap == Some(0) {
            assert_eq!(
                encode_commit(&ready, &bytes, &moved, false).err().unwrap(),
                crate::store::NO_SPACE
            );
            assert_eq!(
                crate::store::encode_checkpoint(&ready, &bytes, &moved, false, Some(id + 1))
                    .err()
                    .unwrap(),
                crate::store::NO_SPACE
            );
        }
        let stored =
            crate::store::encode_checkpoint(&ready, &bytes, &moved, false, Some(id)).unwrap();
        let committed = decode(&stored).unwrap();
        assert!(committed.run().unwrap().tick > 0);
        assert_eq!(committed.inventory, ready.inventory);
        assert_eq!(committed.treasury, ready.treasury);
        if away {
            assert!(
                !Live::after_write_error(&committed, Some(101))
                    .unwrap()
                    .waiting()
            );
        }
        if freed_gap == Some(0) {
            let reopened = Live::restore(&committed).unwrap();
            assert!(reopened.storage_hold);
            assert!(storage::resume(&committed, &committed).unwrap().is_none());
            assert!(storage::resume(&committed, &ready).is_err());
        }
    }

    #[test]
    fn полная_защита_должна_оставить_точку_и_закрепление_без_изменений() {
        let mut s = point();
        let id = s
            .inventory
            .issue(s.last.unwrap().reward.unwrap().spec)
            .unwrap()
            .id;
        s.inventory.set_pinned(id, true).unwrap();
        s.trails.company.storage_hold = true;
        let bytes = encode(&s).unwrap();
        let mut live = Live::restore(&s).unwrap();
        assert!(guild_systems::salvage::prices(&s).all(|(_, p)| p.is_err()));
        assert!(Review::new(&s, &[id]).is_err());
        assert_eq!(live.pulse(&s, 1).unwrap()["storage_hold"], true);
        assert!(encode(&live.snapshot(&s).unwrap()).unwrap() == bytes);
    }

    #[test]
    fn переполнение_должно_остановить_последний_такт_до_разгрузки_и_ручного_возобновления() {
        let mut s = point();
        let count = (guild_profiles::MAX_BYTES - encode(&s).unwrap().len() - 128) / 32;
        let old = Inventory::migrate(
            FOUNDER,
            (1, 3),
            (0..count as u64).map(|i| (u64::MAX - i, u32::MAX)),
        )
        .unwrap();
        let mut stock = s.inventory.storage().to_vec();
        stock.extend_from_slice(old.storage());
        s.inventory = Inventory::restore(
            old.last_item_id(),
            s.inventory.heroes().map(|(h, e)| (h, e.clone())),
            stock,
        )
        .unwrap();
        let bytes = encode(&s).unwrap();
        let saved = decode(&bytes).unwrap();
        // Имитируем уже работающую сессию перед отказом записи.
        let mut running = Live::recover(&s).unwrap();
        assert_eq!(running.pulse(&s, 1).unwrap()["settle"], true);
        let failed = running.settle(&s).unwrap();
        let error = encode(&failed).unwrap_err();
        assert!(storage::confirmed(&s, &saved, &error));
        assert!(!storage::confirmed(&s, &failed, &error));
        assert!(!storage::confirmed(&s, &saved, "Нет доступа"));
        let mut blocked = Live::restore(&saved).unwrap();
        assert_eq!(blocked.pulse(&saved, 1).unwrap()["storage_hold"], true);
        assert!(blocked.pending.is_empty());
        assert_eq!(blocked.snapshot(&saved).unwrap(), s);
        assert!(storage::resume(&s, &saved).is_err());
        let ids = old.storage()[..128]
            .iter()
            .map(|i| i.id())
            .collect::<Vec<_>>();
        let review = Review::new(&s, &ids).unwrap();
        let mut freed = s
            .apply(s.revision, Command::Salvage(Box::new(review)))
            .unwrap()
            .unwrap();
        freed.trails.company.storage_hold = true;
        let reopened = decode(&encode(&freed).unwrap()).unwrap();
        assert!(Live::restore(&reopened).unwrap().storage_hold);
        assert!(storage::resume(&freed, &s).is_err());
        let ready = storage::resume(&freed, &reopened).unwrap().unwrap();
        let mut live = Live::restore(&ready).unwrap();
        assert_eq!(live.pulse(&ready, 1).unwrap()["settle"], true);
        let end = decode(&encode(&live.settle(&ready).unwrap()).unwrap()).unwrap();
        assert_eq!(end.last, failed.last);
        assert_eq!(end.treasury.wins(), s.treasury.wins() + 1);
        assert!(end.run_ids().is_empty());
    }
}
