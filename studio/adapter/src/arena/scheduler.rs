//! Один интервал для всех назначений. После границы кампания фиксирует
//! остатки и исходы вместе, затем меняет залы и продолжает тот же интервал.
pub mod away;
pub mod batch;
pub mod fleet;

use super::{BattleReport, BattleState, Value, WINDUP_TICKS};
use guild_systems::{
    elapsed::{Elapsed, Event, LIMIT_SECS, Proposal},
    tempo::Playback,
};
use serde::{Deserialize, Serialize};

const HZ: u64 = 60;
const UNITS: u128 = 4;

#[derive(Clone, Copy, Debug, Eq, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Budget {
    // None — относительное время общего вызова игры. Some — абсолютные
    // секунды, так что задания с разным началом перерыва сравнимы.
    start: Option<u64>,
    rate: u8,
    total: u64,
    remaining: u64,
}

impl Budget {
    /// Исходная отметка, темп, полный объём и остаток в шагах боя.
    pub fn parts(self) -> (Option<u64>, u8, u64, u64) {
        (self.start, self.rate, self.total, self.remaining)
    }

    pub fn restore(
        start: Option<u64>,
        rate: u8,
        total: u64,
        remaining: u64,
    ) -> Result<Self, String> {
        let budget = Self {
            start,
            rate,
            total,
            remaining,
        };
        budget.validate()?;
        Ok(budget)
    }

    /// frames — шаги реального времени 60 Гц, не число кадров отрисовки.
    pub fn live(frames: u64, playback: Playback) -> Result<Self, String> {
        let rate = playback.rate();
        let total = frames
            .checked_mul(u64::from(rate))
            .ok_or("Слишком большой интервал.")?;
        Ok(Self {
            start: None,
            rate,
            total,
            remaining: total,
        })
    }

    /// Отметку next сохраняют и на паузе. Предел и откат учитывает только Elapsed.
    pub fn away(clock: Elapsed, now: u64, event: Event, playback: Playback) -> (Proposal, Self) {
        let proposal = clock.propose(now, event);
        let rate = playback.rate();
        let total = proposal.credited_secs * HZ * u64::from(rate);
        (
            proposal,
            Self {
                start: Some(clock.confirmed_through()),
                rate,
                total,
                remaining: total,
            },
        )
    }

    pub fn remaining(self) -> u64 {
        self.remaining
    }

    pub fn validate(self) -> Result<(), String> {
        let rate = u64::from(self.rate);
        let valid = match rate {
            0 => self.total == 0,
            1 | 2 | 4 => match self.start {
                None => self.total.is_multiple_of(rate),
                Some(start) => {
                    let seconds = self.total / (HZ * rate);
                    seconds <= LIMIT_SECS
                        && self.total.is_multiple_of(HZ * rate)
                        && start.checked_add(seconds).is_some()
                }
            },
            _ => false,
        };
        if !valid || self.remaining > self.total {
            return Err("Повреждён остаток времени похода.".into());
        }
        Ok(())
    }

    fn at(self, steps: u64) -> u128 {
        let start = u128::from(self.start.unwrap_or_default()) * u128::from(HZ) * UNITS;
        start
            + u128::from(self.total - self.remaining + steps) * UNITS / u128::from(self.rate.max(1))
    }

    fn through(self, limit: u128) -> u64 {
        let units = limit.saturating_sub(self.at(0));
        (units * u128::from(self.rate) / UNITS).min(u128::from(self.remaining)) as u64
    }
}

pub struct Lane<'a> {
    pub run_id: u64,
    pub cycle: u64,
    pub state: &'a mut BattleState,
    pub budget: &'a mut Budget,
}

pub struct Progress {
    pub run_id: u64,
    pub cycle: u64,
    pub room: u8,
    pub used: u64,
    pub events: Vec<Value>,
    pub result: Option<BattleReport>,
    /// Момент последнего учтённого шага в 1/240 секунды данного интервала.
    pub at: u128,
}

impl Lane<'_> {
    // До ближайшего контакта исход невозможен. Новый замах начинается
    // не раньше следующего шага и также требует WINDUP_TICKS шагов.
    fn horizon(&self) -> Option<u128> {
        if self.budget.remaining == 0 || self.state.result().is_some() {
            return None;
        }
        let tick = self.state.tick();
        let distance = self
            .state
            .windups
            .iter()
            .map(|a| a.contact - tick)
            .min()
            .unwrap_or(WINDUP_TICKS)
            .min(WINDUP_TICKS);
        Some(self.budget.at(self.budget.remaining.min(distance + 1)))
    }
}

/// За один вызов — максимум одна временная граница с исходами.
/// Возвращает строки по run_id, не меняет порядок входных ссылок.
/// Перед заменой темпа исчерпайте остатки по прежнему темпу.
/// Завершённый зал не публикует результат повторно и не тратит остаток.
pub fn advance_until_boundary(
    lanes: &mut [Lane<'_>],
    observed: Option<u64>,
) -> Result<Vec<Progress>, String> {
    advance_window(lanes, observed, None)
}

fn advance_window(
    lanes: &mut [Lane<'_>],
    observed: Option<u64>,
    frames: Option<u16>,
) -> Result<Vec<Progress>, String> {
    let mut order: Vec<_> = (0..lanes.len()).collect();
    order.sort_unstable_by_key(|&i| lanes[i].run_id);
    let mut previous = None;
    for &i in &order {
        let lane = &lanes[i];
        lane.budget.validate()?;
        if lane.state.plan.blueprint() && lane.budget.start.is_some() && lane.budget.remaining > 0 {
            return Err("Заказ на чертёж не выполняется за перерыв.".into());
        }
        if previous == Some(lane.run_id)
            || lane.budget.start.is_some() != lanes[0].budget.start.is_some()
        {
            return Err("Повтор похода или разные шкалы времени.".into());
        }
        previous = Some(lane.run_id);
    }
    let mut rows: Vec<_> = order
        .iter()
        .map(|&i| {
            let lane = &lanes[i];
            Progress {
                run_id: lane.run_id,
                cycle: lane.cycle,
                room: lane.state.plan.room,
                used: 0,
                events: Vec::new(),
                result: None,
                at: lane.budget.at(0),
            }
        })
        .collect();
    // Общая граница даже при разном темпе и разном начале перерыва.
    // После завершения посреди кадра учитываем только оставшуюся его часть.
    let deadline = frames
        .and_then(|count| {
            lanes
                .iter()
                .filter(|lane| lane.budget.remaining > 0 && lane.state.result().is_none())
                .map(|lane| lane.budget.at(1))
                .min()
                .map(|next| ((next - 1) / UNITS + u128::from(count)) * UNITS)
        })
        .unwrap_or(u128::MAX);
    while let Some(horizon) = lanes.iter().filter_map(Lane::horizon).min() {
        let limit = horizon.min(deadline);
        let mut finished = false;
        for (&i, row) in order.iter().zip(&mut rows) {
            let lane = &mut lanes[i];
            let steps = lane.budget.through(limit);
            if steps == 0 || lane.state.result().is_some() {
                continue;
            }
            let events = (observed == Some(lane.run_id)).then_some(&mut row.events);
            let used = lane.state.run(steps, events);
            debug_assert_eq!(used, steps);
            lane.budget.remaining -= used;
            row.at = lane.budget.at(0);
            row.used += used;
            row.result = lane.state.report();
            finished |= row.result.is_some();
        }
        if finished || limit == deadline {
            break;
        }
    }
    Ok(rows)
}
