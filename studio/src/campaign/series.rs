//! У назначения постоянный номер для камеры и сводки. Попытка меняется
//! перед каждым новым циклом, чтобы выдача и владение не повторялись.
use super::{Checkpoint, Error, State, company::BAD, mission::Mission};
use crate::{
    elapsed::{Elapsed, Event},
    room::Rules,
    roster::company::payout::{Cycle, income::Income},
    tempo::Playback,
};
use std::collections::{BTreeMap, BTreeSet};

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Halt {
    Manual,
    Defeat,
    Target,
    Limit,
    Unavailable,
    Capacity,
    Escort,
    Funded,
    Personal,
}
impl Halt {
    pub fn message(self) -> &'static str {
        match self {
            Self::Personal => "Личный рубеж достигнут.",
            Self::Funded => "На момент остановки условие по средствам было выполнено.",
            Self::Manual => "Повтор выключен.",
            Self::Defeat => "Поход завершился поражением.",
            Self::Target => "Нужная вещь найдена.",
            Self::Limit => "Достигнут предел перерыва в восемь часов.",
            Self::Unavailable => "Условия повтора изменились.",
            Self::Escort => "Защищаемый выбыл. Серия остановлена.",
            Self::Capacity => "Освободите место на складе.",
        }
    }
}

#[derive(Clone, Debug, Eq, PartialEq)]
pub struct Order {
    pub id: u64,
    pub income: Income,
    pub until_personal: Option<crate::skills::milestones::Goal>,
    pub until_focus: Option<crate::skills::focus::Research>,
    pub alloy: u64,
    pub clock: Elapsed,
    pub away_units: u64,
    pub last_away_units: u64,
    pub halt: Option<Halt>,
}
impl Order {
    pub fn stop(&mut self, reason: Halt) {
        self.halt = Some(reason);
        self.clock = self
            .clock
            .propose(self.clock.confirmed_through(), Event::Stop)
            .next;
    }
}

pub type Remaining = (Option<u64>, u8, u64, u64);
#[derive(Default, Clone, Debug, Eq, PartialEq)]
pub struct Series {
    pub manual: u64,
    pub repeats: u64,
    pub continuing: bool,
    pub orders: BTreeMap<u64, Order>,
    /// По постоянному номеру. Есть все строки, включая нулевые, либо ни одной.
    /// Перерывы, начавшиеся до окончания расчёта предыдущего.
    pub breaks: Vec<(u64, Option<u64>)>,
    pub pending: BTreeMap<u64, Remaining>,
}

impl State {
    // Закрываем только будущие старты. У незавершённой попытки остаётся
    // собственный темп и подтверждённый остаток перерыва.
    pub fn stop_funded(&mut self) {
        let reached: Vec<_> = self
            .trails
            .company
            .series
            .orders
            .iter()
            .filter_map(|(&n, o)| {
                let goal = o.until_focus?;
                if o.halt.is_some() {
                    return None;
                }
                let status = goal.status(self);
                (status.selected || status.funded).then_some(n)
            })
            .collect();
        for n in reached {
            if let Some(o) = self.trails.company.series.orders.get_mut(&n) {
                if self.trails.company.runs.contains_key(&n) {
                    o.halt = Some(Halt::Funded)
                } else {
                    o.stop(Halt::Funded)
                }
            }
        }
    }
    pub fn assignment(&self, attempt: u64) -> u64 {
        self.trails
            .company
            .series
            .orders
            .get(&attempt)
            .map_or(attempt, |o| o.id)
    }
    pub fn attempt_for(&self, id: u64) -> Option<u64> {
        self.run_ids()
            .into_iter()
            .find(|&n| self.assignment(n) == id)
    }
    pub fn cycle(&self, attempt: u64) -> u64 {
        self.trails
            .company
            .runs
            .get(&attempt)
            .map_or(1, |r| r.paid_cycle.saturating_add(1))
    }
    pub fn enable_series(&mut self, away: Option<u64>) -> Result<(), &'static str> {
        let id = self.active.ok_or(BAD)?.attempt;
        let run = self.run().ok_or(BAD)?;
        if run.room != 1
            || run.tick != 0
            || run.mission.is_none()
            || self.trails.company.series.orders.contains_key(&id)
        {
            return Err(BAD);
        }
        let income = Income::start(&run.formation, self)?;
        let clock = away.map_or_else(Elapsed::default, |now| {
            Elapsed::default().propose(now, Event::Enable).next
        });
        self.trails.company.serial = id;
        let series = &mut self.trails.company.series;
        series.manual = id;
        series.orders.insert(
            id,
            Order {
                id,
                income,
                until_personal: None,
                until_focus: None,
                alloy: 0,
                clock,
                away_units: 0,
                last_away_units: 0,
                halt: None,
            },
        );
        Ok(())
    }
    pub(super) fn record_cycle(
        &mut self,
        attempt: u64,
        cycle: &Cycle,
        formation: &crate::formation::Formation,
    ) -> Result<(), Error> {
        let Some(mut order) = self.trails.company.series.orders.remove(&attempt) else {
            return Ok(());
        };
        let number = order
            .income
            .cycles()
            .checked_add(1)
            .ok_or(Error::Overflow)?;
        if !order
            .income
            .record(number, cycle, formation, self)
            .map_err(Error::Invalid)?
        {
            return Err(Error::StaleResult);
        }
        if matches!(cycle, Cycle::Lost) {
            order.stop(Halt::Defeat)
        } else if order.income.snapshot().targets > 0
            && !self.trails.company.targets.contains_key(&attempt)
        {
            order.stop(Halt::Target)
        }
        if order.halt.is_none()
            && let Some(goal) = order.until_personal
            && goal.reached(self, formation).map_err(Error::Invalid)?
        {
            order.stop(Halt::Personal);
        }
        if order.halt == Some(Halt::Funded) {
            order.stop(Halt::Funded);
        }
        self.trails.company.series.orders.insert(attempt, order);
        Ok(())
    }
    /// Вызывать на черновике исключительно после подтверждённой победы и gate.
    pub fn repeat_cycle(
        &mut self,
        attempt: u64,
        mission: Mission,
        playback: Playback,
        rules: Rules,
    ) -> Result<(), Error> {
        let last = self.last.ok_or(Error::StaleResult)?;
        let order = self
            .trails
            .company
            .series
            .orders
            .get(&attempt)
            .ok_or(Error::StaleResult)?;
        if last.attempt != attempt
            || last.reward.is_none()
            || order.halt.is_some()
            || self.trails.company.series.continuing
            || self
                .trails
                .last_selection
                .is_none_or(|d| d.key != mission.departure.key || d.goal != mission.departure.goal)
        {
            return Err(Error::StaleResult);
        }
        let slots = order.income.snapshot().slots;
        let paid = order.income.cycles();
        let id = self.sequence().checked_add(1).ok_or(Error::Overflow)?;
        self.prepare_mission(&mission, slots)?;
        self.preview_victory(crate::grants::CURRENT)?;
        self.active = Some(Checkpoint {
            attempt: id,
            encounter: 1,
            completed_steps: 0,
        });
        self.trails.playback = Some(playback);
        self.trails.rules = rules;
        let c = &mut self.trails.company;
        c.serial = id;
        c.runs.get_mut(&id).ok_or(Error::StaleResult)?.paid_cycle = paid;
        let order = c.series.orders.remove(&attempt).ok_or(Error::StaleResult)?;
        if let Some(target) = c.targets.remove(&attempt) {
            c.targets.insert(id, target);
        }
        if let Some(origin) = c.retries.remove(&attempt) {
            c.retries.insert(id, origin);
        }
        c.series.orders.insert(id, order);
        c.series.continuing = true;
        c.series.repeats = c.series.repeats.checked_add(1).ok_or(Error::Overflow)?;
        // Начало повтора попадёт в одну запись с текущей победой.
        self.check_remaining_at(self.revision.checked_add(1).ok_or(Error::Overflow)?)
    }
    pub(super) fn validate_series(&self) -> Result<(), &'static str> {
        let c = &self.trails.company;
        let series = &c.series;
        if series == &Series::default() {
            return Ok(());
        }
        if c.serial == 0
            || series.manual == 0
            || series.manual > c.serial
            || series.repeats >= c.serial
            || series.continuing
                && (self.last.is_none_or(|e| e.reward.is_none()) || series.orders.is_empty())
            || series.orders.len() > super::runs::MAX_CONCURRENT + super::runs::HISTORY_DEPTH
        {
            return Err(BAD);
        }
        if !series.breaks.is_empty() {
            let mut through = series
                .orders
                .values()
                .filter(|o| o.clock.interval_start().is_some())
                .map(|o| o.clock.confirmed_through())
                .max()
                .ok_or(BAD)?;
            for (index, &(start, end)) in series.breaks.iter().enumerate() {
                if start < through
                    || end.is_some_and(|e| e < start)
                    || end.is_none() && index + 1 != series.breaks.len()
                {
                    return Err(BAD);
                }
                through = end.unwrap_or(start);
            }
        }
        let mut roots = BTreeSet::new();
        for (&attempt, o) in &series.orders {
            if o.alloy > o.income.snapshot().wins
                || o.last_away_units > o.away_units
                || o.last_away_units > crate::elapsed::LIMIT_SECS * 240
                || o.id == 0
                || o.id > attempt
                || o.id > series.manual
                || !roots.insert(o.id)
                || o.income.snapshot().campaign != Some(self.campaign)
                || o.halt == Some(Halt::Funded) && o.until_focus.is_none()
                || o.halt.is_some()
                    && o.clock.interval_start().is_some()
                    && !(o.halt == Some(Halt::Funded) && c.runs.contains_key(&attempt))
            {
                return Err(BAD);
            }
            let formation = if let Some(run) = c.runs.get(&attempt) {
                if run.mission.is_none()
                    || run.paid_cycle != o.income.cycles()
                    || o.income.snapshot().losses != 0
                    || o.income.snapshot().targets != 0
                        && !c
                            .targets
                            .get(&attempt)
                            .is_some_and(|t| !t.stop && t.found.is_some())
                    || o.id != attempt && run.paid_cycle == 0
                    || o.id == attempt && run.paid_cycle != 0
                {
                    return Err(BAD);
                }
                &run.formation
            } else if self.last.is_some_and(|e| e.attempt == attempt) {
                &c.last_team.as_ref().ok_or(BAD)?.0
            } else {
                &c.previous
                    .iter()
                    .find(|r| r.end.attempt == attempt)
                    .ok_or(BAD)?
                    .team
                    .0
            };
            if let Some(goal) = o.until_personal {
                let reached = goal.reached(self, formation)?;
                if o.halt == Some(Halt::Personal) && (!reached || c.runs.contains_key(&attempt)) {
                    return Err(BAD);
                }
                if o.halt.is_none() && !reached {
                    goal.admit(self, formation)?;
                }
            } else if o.halt == Some(Halt::Personal) {
                return Err(BAD);
            }
            o.income.validate(formation, self)?;
            if let Some(rows) = &o.income.snapshot().mastery {
                for (id, row) in formation.participants().zip(rows) {
                    if row.extra[1] > 0
                        && c.belts.get(&(attempt, id)).is_none_or(|slots| {
                            slots
                                .iter()
                                .copied()
                                .filter(|v| (2..=6).contains(v))
                                .count()
                                < 2
                        })
                    {
                        return Err(BAD);
                    }
                }
            }
        }
        Ok(())
    }
}
