//! Поля active и trails остаются представлением одной точки старого профиля.
//! Остальные точки хранятся по номеру отправки. Переключение представления
//! не расходует ревизию, не выдаёт приз и не меняет ни одну арену.
use super::{Checkpoint, Error, State, company::BAD};
use crate::{
    drops::atlas_data::INTRO_WINS,
    grants::Key,
    room::{MAX_TICK, Rules},
    tempo::Playback,
};

pub const MAX_CONCURRENT: usize = 3;
/// Последний результат хранится отдельно от предыдущих.
pub const HISTORY_DEPTH: usize = 3;

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct Context {
    pub point: Checkpoint,
    pub rules: Rules,
    pub playback: Playback,
    pub key: Key,
}

impl State {
    pub fn context(&self, id: u64) -> Option<Context> {
        if self.active.is_some_and(|p| p.attempt == id) {
            Some(Context {
                point: self.active?,
                rules: self.trails.rules,
                playback: self.playback()?,
                key: self.trails.history.started?,
            })
        } else {
            self.trails.company.others.get(&id).copied()
        }
    }
    pub fn run_ids(&self) -> Vec<u64> {
        if self.trails.company.runs.is_empty() {
            self.active.iter().map(|p| p.attempt).collect()
        } else {
            self.trails.company.runs.keys().copied().collect()
        }
    }
    pub fn training_busy(&self) -> bool {
        self.run_ids()
            .into_iter()
            .filter_map(|id| self.context(id))
            .any(|c| (c.key.route, c.key.difficulty) == (0, 0))
    }
    pub fn can_dispatch(&self) -> bool {
        let c = &self.trails.company;
        (self.active.is_none() || self.run().is_some())
            && c.runs.len() + c.bonuses.len() < MAX_CONCURRENT
            && c.runs
                .values()
                .map(|r| &r.formation)
                .chain(c.bonuses.values().map(|b| &b.formation))
                .map(|f| f.participants().count())
                .sum::<usize>()
                < 1 + c.companions.len()
    }
    pub(super) fn park(&mut self) -> Result<(), Error> {
        if let Some(p) = self.active {
            let ctx = self.context(p.attempt).ok_or(Error::StaleResult)?;
            if self.run().is_none() || self.trails.company.others.insert(p.attempt, ctx).is_some() {
                return Err(Error::StaleResult);
            }
            self.active = None;
        }
        Ok(())
    }
    pub fn focus_run(&mut self, id: u64) -> Result<(), Error> {
        if self.active.is_some_and(|p| p.attempt == id) {
            return Ok(());
        }
        let ctx = self
            .trails
            .company
            .others
            .remove(&id)
            .ok_or(Error::StaleResult)?;
        self.park()?;
        self.active = Some(ctx.point);
        self.trails.history.started = Some(ctx.key);
        self.trails.rules = ctx.rules;
        self.trails.current = ctx.key.route;
        self.trails.playback = Some(ctx.playback);
        Ok(())
    }
    pub(super) fn validate_parallel(&self) -> Result<(), &'static str> {
        let c = &self.trails.company;
        if c.serial == 0 {
            if !c.others.is_empty() || c.runs.len() > 1 {
                return Err(BAD);
            }
            return Ok(());
        }
        if c.serial
            .checked_sub(c.series.repeats)
            .is_none_or(|n| n >= self.revision)
            || c.runs.len() > MAX_CONCURRENT
            || c.runs.len() != c.others.len() + usize::from(self.active.is_some())
            || self
                .active
                .is_some_and(|p| c.others.contains_key(&p.attempt))
            || self.active.is_none() && !c.others.is_empty()
            || self.last.is_some_and(|e| {
                e.attempt == 0 || e.attempt > c.serial || c.runs.contains_key(&e.attempt)
            })
            || self.last.is_some() != (c.serial > c.runs.len() as u64)
        {
            return Err(BAD);
        }
        let mut training = false;
        for (&id, run) in &c.runs {
            let ctx = self.context(id).ok_or(BAD)?;
            let key = ctx.key;
            let completed = self
                .trails
                .completed(key.route, key.difficulty)
                .ok_or(BAD)?;
            if id == 0
                || id > c.serial
                || ctx.point.attempt != id
                || ctx.point.remaining_writes().is_none()
                || ctx.point.encounter != run.room
                || ctx.point.completed_steps > MAX_TICK * u64::from(run.room - 1)
                || run.route != key.route
                || run.focused_power && ctx.rules != Rules::Tactics
                || key.version > 6 && !run.focused_power
                || matches!((key.route, key.difficulty), (2, 1) | (7.., _))
                    && ctx.rules != Rules::Tactics
                || key.route == 6 && (!self.skills.training || ctx.rules != Rules::Tactics)
                || run.tick > MAX_TICK
                || run.paid_cycle != c.series.orders.get(&id).map_or(0, |o| o.income.cycles())
                || !self.trails.unlocked(key.route, key.difficulty)
                || crate::grants::CURRENT.reward(key).is_none()
            {
                return Err(BAD);
            }
            if (key.route, key.difficulty) == (0, 0) && completed < INTRO_WINS {
                if training {
                    return Err(BAD);
                }
                training = true;
            }
            match (&run.mission, ctx.rules) {
                (Some(m), Rules::Scenario | Rules::Tactics)
                    if m.departure.key == key
                        && super::mission::Mission::new(m.departure)? == *m
                        && valid_position(key, m.departure.completed, completed) => {}
                (None, Rules::Party) if key.route <= 2 && key.difficulty == 0 => {}
                _ => return Err(BAD),
            }
        }
        Ok(())
    }
}
pub(super) fn valid_position(key: Key, position: u64, current: u64) -> bool {
    position == current
        || position < current && ((key.route, key.difficulty) != (0, 0) || position >= INTRO_WINS)
}

use super::Outcome;
use crate::{
    drops::atlas_data::Departure,
    formation::Formation,
    grants::Grant,
    room::{Summary, ThreatReport},
};

/// Две предыдущие квитанции плюс основной итог покрывают три одновременных
/// возвращения. Наличие вещи при чтении проверяется по общему складу.
#[derive(Clone, Debug, Eq, PartialEq)]
pub struct Archive {
    pub end: Outcome,
    pub key: Key,
    pub grant: Option<Grant>,
    pub selection: Option<Departure>,
    pub team: (Formation, Vec<Summary>),
    pub threats: Vec<ThreatReport>,
    pub schools: Vec<[u32; 2]>,
}
impl State {
    pub fn target_departure(&self, n: u64) -> Option<Departure> {
        let c = &self.trails.company;
        if let Some(run) = c.runs.get(&n) {
            return Some(run.mission.as_ref()?.departure);
        }
        if self.last.is_some_and(|e| e.attempt == n) {
            return self.trails.last_selection;
        }
        c.previous.iter().find(|r| r.end.attempt == n)?.selection
    }
    pub(super) fn archive_last(&mut self) -> Result<(), Error> {
        if std::mem::take(&mut self.trails.company.series.continuing)
            || self.trails.company.serial == 0
        {
            if let Some(last) = self.last {
                self.trails.company.contracts.remove(&last.attempt);
                self.trails.company.decisions.remove(&last.attempt);
                self.trails.company.volleys.remove(&last.attempt);
                self.trails.company.moments.remove(&last.attempt);
                self.trails.company.retries.remove(&last.attempt);
                self.trails.company.clear_options(last.attempt);
                self.trails
                    .company
                    .pair_results
                    .retain(|(n, _), _| *n != last.attempt);
                self.trails.company.healing.remove(&last.attempt);
                self.trails.company.shield_bonus.remove(&last.attempt);
            }
            return Ok(());
        }
        let Some(team) = self.trails.company.last_team.clone() else {
            return Ok(());
        };
        let row = Archive {
            end: self.last.ok_or(Error::StaleResult)?,
            key: self.trails.last_key().ok_or(Error::StaleResult)?,
            grant: self.trails.history.last_grant,
            selection: self.trails.last_selection,
            team,
            threats: self.trails.company.threats.clone(),
            schools: self.trails.company.school_uses.clone(),
        };
        let rows = &mut self.trails.company.previous;
        rows.insert(0, row);
        if rows.len() >= HISTORY_DEPTH {
            let index = rows
                .iter()
                .rposition(|r| !self.trails.company.bonuses.contains_key(&r.end.attempt))
                .ok_or(Error::StaleResult)?;
            let expired = rows.remove(index);
            self.trails.company.contracts.remove(&expired.end.attempt);
            self.trails.company.decisions.remove(&expired.end.attempt);
            self.trails.company.volleys.remove(&expired.end.attempt);
            self.trails.company.moments.remove(&expired.end.attempt);
            self.trails.company.retries.remove(&expired.end.attempt);
            self.trails.company.clear_options(expired.end.attempt);
            self.trails
                .company
                .pair_results
                .retain(|(n, _), _| *n != expired.end.attempt);
            self.trails.company.healing.remove(&expired.end.attempt);
            self.trails.company.targets.remove(&expired.end.attempt);
            self.trails
                .company
                .shield_bonus
                .remove(&expired.end.attempt);
            self.trails
                .company
                .series
                .orders
                .remove(&expired.end.attempt);
        }
        Ok(())
    }
    pub(super) fn validate_archive(&self) -> Result<(), &'static str> {
        let c = &self.trails.company;
        for (&attempt, &origin) in &c.retries {
            let d = self.target_departure(attempt).ok_or(BAD)?;
            if origin == 0
                || origin >= attempt
                || c.runs.contains_key(&origin)
                || self.target_departure(origin).is_some_and(|o| {
                    (o.key.route, o.key.difficulty) != (d.key.route, d.key.difficulty)
                })
            {
                return Err(BAD);
            }
        }
        if c.previous.len() >= HISTORY_DEPTH
            || !c.previous.is_empty() && (c.serial == 0 || self.last.is_none())
        {
            return Err(BAD);
        }
        let mut ids = std::collections::BTreeSet::new();
        let mut item = self.last.and_then(|e| e.reward).map(|i| i.id);
        for row in &c.previous {
            let end = row.end;
            let (formation, reports) = &row.team;
            let reward = crate::grants::CURRENT.reward(row.key).ok_or(BAD)?;
            if !ids.insert(end.attempt)
                || end.attempt == 0
                || end.attempt > c.serial
                || c.runs.contains_key(&end.attempt)
                || self.last.is_some_and(|e| e.attempt == end.attempt)
                || !(1..=super::ENCOUNTERS).contains(&end.encounter)
                || end.steps < u64::from(end.encounter)
                || end.steps > MAX_TICK * u64::from(end.encounter)
                || formation.participants().count() != reports.len()
                || reports.iter().any(|r| r.hero_hp > 0) != end.reward.is_some()
                || !row.threats.is_empty() && row.threats.len() != reports.len()
                || !row.schools.is_empty() && row.schools.len() != reports.len()
            {
                return Err(BAD);
            }
            for r in reports {
                r.validate(r.hero_hp > 0, end.steps)?;
            }
            for (r, t) in reports.iter().zip(&row.threats) {
                t.validate(r, end.steps)?;
            }
            for (hero, &counts) in formation.participants().zip(&row.schools) {
                if c.belts.contains_key(&(end.attempt, hero)) {
                    if row.threats.is_empty() {
                        return Err(BAD);
                    }
                    self.validate_school_uses(hero, counts, end.steps)?;
                }
            }
            if let Some(d) = row.selection {
                if d.key != row.key
                    || d.completed
                        > self
                            .trails
                            .completed(row.key.route, row.key.difficulty)
                            .ok_or(BAD)?
                {
                    return Err(BAD);
                }
                d.pool()?;
            }
            match (row.grant, end.reward) {
                (None, None) if !end.salvaged => {}
                (Some(g), Some(i))
                    if end.encounter == super::ENCOUNTERS
                        && i.id <= self.inventory.last_item_id()
                        && item.is_none_or(|id| i.id < id)
                        && self.trails.history.wins.contains_key(&row.key)
                        && g == Grant::new(
                            row.key,
                            reward,
                            if g.metal > 0 { 1 } else { 2 },
                            i.id,
                        )
                        && self
                            .inventory
                            .item(i.id)
                            .is_none_or(|owned| owned.issued() == i) =>
                {
                    item = Some(i.id);
                }
                _ => return Err(BAD),
            }
        }
        Ok(())
    }
}
