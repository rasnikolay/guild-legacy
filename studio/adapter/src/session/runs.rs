//! Один физический интервал для всех назначений. На потоке интерфейса только
//! расчёт, подтверждение границы и запись выполняет Worker.
use super::{Command, Page, Playback, STALE, Session, State, Value, explain, json, room, views};
use crate::arena::{
    BattleReport,
    scheduler::{
        batch::Row,
        fleet::{Fleet, Interval, Meta},
    },
};
use std::collections::BTreeMap;

#[derive(Default)]
pub(super) struct Live {
    fleet: Fleet,
    pending: Vec<Row>,
    observed: Option<u64>,
    crossing: bool,
}

fn ids(s: &State) -> Vec<u64> {
    s.active.iter().map(|p| p.attempt).collect()
}
fn focused(s: &State, id: u64) -> Result<State, String> {
    if s.active.is_none_or(|p| p.attempt != id) {
        return Err(STALE.into());
    }
    Ok(s.clone())
}
fn meta(s: &State) -> Result<BTreeMap<u64, Meta>, String> {
    let mut result = BTreeMap::new();
    for id in ids(s) {
        result.insert(
            id,
            Meta {
                cycle: 1,
                playback: s.playback().ok_or(STALE)?,
                clock: Default::default(),
                budget: None,
            },
        );
    }
    Ok(result)
}
pub(super) fn list(s: &State) -> Vec<Value> {
    ids(s)
        .into_iter()
        .filter_map(|id| views::run(&focused(s, id).ok()?))
        .collect()
}
pub(super) fn reports(s: &State) -> Vec<Value> {
    s.last.iter().map(|end|{
        let key=s.trails.last_key();
        let title=key.and_then(|k|guild_systems::drops::atlas_data::get(k.route,k.difficulty)).map_or("",|v|v.title);
        json!({"id":end.attempt.to_string(),"won":end.reward.is_some(),"steps":end.steps.to_string(),"title":title})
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
    if point.attempt != row.run_id
        || point.encounter != row.room
        || first.steps != row.tick
        || row.cycle != 1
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
    fn ensure(&mut self, s: &State) -> Result<(), String> {
        for id in ids(s) {
            if self.fleet.get(id).is_none() {
                let arena = room::open(&focused(s, id)?)?;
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
        view["run"] = views::run(s).ok_or(STALE)?;
        view["run"]["tick"] = arena.tick().into();
        view["events"] = json!([]);
        Ok(view)
    }
    pub(super) fn pulse(&mut self, s: &State, frames: u8) -> Result<Value, String> {
        if self.crossing {
            return Err(STALE.into());
        }
        self.ensure(s)?;
        if frames == 0 {
            return self.view(s);
        }
        if !matches!(frames, 1 | 2 | 4) {
            return Err(STALE.into());
        }
        if !self.pending.is_empty() {
            return Ok(json!({"settle":true}));
        }
        // Старый клиент передаёт здесь множитель. Темп уже входит в Playback.
        let mut rows = self
            .fleet
            .advance(Interval::Live(1), &meta(s)?, self.observed)?;
        let mut view = self.view(s)?;
        if let Some(row) = rows
            .iter_mut()
            .find(|row| Some(row.run_id) == self.observed)
        {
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
        for id in ids(s) {
            let Some(arena) = self.fleet.get(id) else {
                continue;
            };
            let cmd = Command::SaveRoom {
                point: s.active.ok_or(STALE)?,
                tick: arena.tick(),
                playback: s.playback().ok_or(STALE)?,
            };
            if let Some(mut updated) = draft.apply(s.revision, cmd).map_err(explain)? {
                updated.revision = s.revision;
                draft = updated;
            }
        }
        Ok(draft)
    }
    fn settle(&mut self, s: &State) -> Result<State, String> {
        let mut draft = s.clone();
        let mut rows = std::mem::take(&mut self.pending);
        // Живой кадр даёт не более четырёх шагов. Остаток этого же кадра
        // полностью закрываем до записи и до следующей команды темпа.
        for _ in 0..4 {
            rows.sort_by_key(|r| (r.at, r.run_id));
            for row in &rows {
                if row.member_reports.is_empty() {
                    continue;
                }
                let cmd = outcome(&draft, row)?;
                draft = draft
                    .apply(s.revision, cmd)
                    .map_err(explain)?
                    .ok_or(STALE)?;
                draft.revision = s.revision;
                self.fleet.remove(row.run_id);
                self.crossing |= self.observed == Some(row.run_id);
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
                saved.revision = s.revision.checked_add(1).ok_or(STALE)?;
                return Ok(saved);
            }
            rows = self.fleet.advance(Interval::Resume, &next, None)?;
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
        let mut draft = self.live.snapshot(&self.state)?;
        if draft != self.state {
            draft.revision = draft.revision.checked_add(1).ok_or(STALE)?;
            self.persist(draft)?;
        }
        Ok(())
    }
    pub(super) fn settle(&mut self) -> Result<Value, String> {
        if !self.live.pending.is_empty() {
            match self.live.settle(&self.state) {
                Ok(draft) => {
                    self.persist(draft)?;
                }
                Err(e) => {
                    self.live = Live::default();
                    self.open_page(Page::Home)?;
                    return Err(e);
                }
            }
        }
        Ok(self.reply("run_ack", Value::Null))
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
        if self.state.last.is_none_or(|end| end.attempt != id) {
            return Err(STALE.into());
        }
        self.receipt()
    }
    pub(super) fn tempo(&mut self, playback: Playback) -> Result<Value, String> {
        let id = self.live.observed.ok_or(STALE)?;
        let mut draft = self.live.snapshot(&self.state)?;
        if draft.active.is_none_or(|p| p.attempt != id) {
            return Err(STALE.into());
        }
        draft.trails.playback = Some(playback);
        if draft != self.state {
            draft.revision = draft.revision.checked_add(1).ok_or(STALE)?;
            self.persist(draft)?;
        }
        Ok(
            json!({"ok":true,"page":"tempo_ack","key":self.prefix,"view":{"run":views::run(&self.state)}}),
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
