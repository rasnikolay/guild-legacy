//! Снимок всех походов одной ревизии. Арены остаются у вызывающего кода.
//! После ошибки записи их нужно отбросить и открыть подтверждённые точки заново.
use super::{
    BattleReport, BattleState, Budget, Elapsed, Event, HZ, Lane, Playback, Proposal, UNITS, Value,
    advance_window,
};
use crate::arena::{BattleCheckpoint, Build, Plan};
use guild_systems::{formation::Formation, room::ThreatReport, stats::Stats};

#[derive(Clone, Copy, PartialEq, Eq)]
enum Interval {
    Live(u64),
    Away(u64),
    Resume,
}

/// Одноразовый вход. При продолжении используйте сохранённый остаток,
/// включая нулевой, даже если игрок уже запросил новый темп.
pub struct Run<'a> {
    run_id: u64,
    cycle: u64,
    state: &'a mut BattleState,
    interval: Interval,
    budget: Budget,
    proposal: Option<Proposal>,
}

impl<'a> Run<'a> {
    pub fn live(
        run_id: u64,
        cycle: u64,
        state: &'a mut BattleState,
        frames: u64,
        playback: Playback,
    ) -> Result<Self, String> {
        Ok(Self {
            run_id,
            cycle,
            state,
            interval: Interval::Live(frames),
            budget: Budget::live(frames, playback)?,
            proposal: None,
        })
    }

    pub fn away(
        run_id: u64,
        cycle: u64,
        state: &'a mut BattleState,
        clock: Elapsed,
        now: u64,
        event: Event,
        playback: Playback,
    ) -> Self {
        let (proposal, budget) = Budget::away(clock, now, event, playback);
        Self {
            run_id,
            cycle,
            state,
            interval: Interval::Away(now),
            budget,
            proposal: Some(proposal),
        }
    }

    pub fn resume(run_id: u64, cycle: u64, state: &'a mut BattleState, budget: Budget) -> Self {
        Self {
            run_id,
            cycle,
            state,
            interval: Interval::Resume,
            budget,
            proposal: None,
        }
    }
}

#[must_use = "Сохраните точки и остатки всех походов вместе с исходами и границами часов"]
pub struct Row {
    pub run_id: u64,
    pub cycle: u64,
    pub room: u8,
    pub tick: u64,
    pub remaining_budget: Budget,
    pub checkpoint: BattleCheckpoint,
    pub at: u128,
    pub used: u64,
    // У нулевого темпа Budget не хранит длину интервала. Берём её
    // только при открытии окна, пока доступен исходный Run.
    pub pause_window_units: u128,
    pub events: Vec<Value>,
    /// Для нового перерыва или очередной порции времени. При resume граница уже учтена.
    pub proposal: Option<Proposal>,
    /// Пусто, пока зал продолжается или если его исход уже был возвращён.
    pub member_reports: Vec<BattleReport>,
    /// Только для нового исхода версии 6, в том же порядке, что member_reports.
    pub threats: Vec<ThreatReport>,
}

/// Вклад одной группы в общее окно, в единицах по 1/240 секунды.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct Activity {
    pub active_units: u128,
    pub paused_units: u128,
}

impl Activity {
    /// Только для полной суммы одной группы после обработки всех остатков.
    /// Время параллельных групп складывать нельзя.
    pub fn idle_units(self, elapsed_units: u128) -> Option<u128> {
        elapsed_units
            .checked_sub(self.active_units)?
            .checked_sub(self.paused_units)
    }
}

impl Row {
    /// explicit_pause — личный выбор на входе. Нулевой темп по технической
    /// причине не означает паузу игрока. При Resume действует прежний бюджет.
    pub fn activity(&self, explicit_pause: bool) -> Activity {
        let rate = self.remaining_budget.rate;
        Activity {
            active_units: u128::from(self.used) * UNITS / u128::from(rate.max(1)),
            paused_units: if explicit_pause {
                self.pause_window_units
            } else {
                0
            },
        }
    }
}

/// Единственный вызов расчёта до ближайшего исхода. Строки идут по run_id,
/// все новые исходы имеют одинаковую отметку at. Сначала применить все
/// исходы в черновике, затем заменить завершённые арены и передать остатки
/// в resume. При отказе записи отбросить весь черновик вместе с аренами.
pub fn advance(runs: Vec<Run<'_>>, observed: Option<u64>) -> Result<Vec<Row>, String> {
    window(runs, observed, None)
}

pub(super) fn window(
    mut runs: Vec<Run<'_>>,
    observed: Option<u64>,
    frames: Option<u16>,
) -> Result<Vec<Row>, String> {
    if runs
        .windows(2)
        .any(|pair| pair[0].interval != pair[1].interval)
    {
        return Err("Для всех походов нужен общий интервал времени.".into());
    }
    if runs.iter().any(|run| {
        run.state.plan.blueprint()
            && run
                .proposal
                .is_some_and(|p| p.next.interval_start().is_some())
    }) {
        return Err("Нельзя включить расчёт перерыва для заказа на чертёж.".into());
    }
    runs.sort_unstable_by_key(|run| run.run_id);
    let mut lanes: Vec<_> = runs
        .iter_mut()
        .map(|run| Lane {
            run_id: run.run_id,
            cycle: run.cycle,
            state: &mut *run.state,
            budget: &mut run.budget,
        })
        .collect();
    let progress = advance_window(&mut lanes, observed, frames)?;
    Ok(runs
        .into_iter()
        .zip(progress)
        .map(|(run, row)| {
            debug_assert_eq!(run.run_id, row.run_id);
            let pause_window_units = if run.budget.rate == 0 && run.state.result().is_none() {
                match run.interval {
                    Interval::Live(frames) => u128::from(frames) * UNITS,
                    Interval::Away(_) => run
                        .proposal
                        .map_or(0, |p| u128::from(p.credited_secs) * u128::from(HZ) * UNITS),
                    Interval::Resume => 0,
                }
            } else {
                0
            };
            Row {
                run_id: row.run_id,
                cycle: row.cycle,
                room: row.room,
                tick: run.state.tick(),
                remaining_budget: run.budget,
                checkpoint: run.state.checkpoint(),
                at: row.at,
                used: row.used,
                pause_window_units,
                events: row.events,
                proposal: run.proposal,
                threats: if row.result.is_some() {
                    run.state.threat_reports()
                } else {
                    Vec::new()
                },
                member_reports: if row.result.is_some() {
                    run.state.member_reports()
                } else {
                    Vec::new()
                },
            }
        })
        .collect())
}

/// Открытие проверенной кампанией точки отряда v4–6. Маршрут, зал, seed,
/// строй и экипировка берутся из назначения. Вариант карты закреплён в точке.
/// Не использовать при каждом обновлении кадра.
pub fn restore(
    saved: &BattleCheckpoint,
    route: u8,
    room: u8,
    seed: u64,
    formation: &Formation,
    members: Vec<(Stats, Build)>,
) -> Result<BattleState, String> {
    let plan = match saved.scenario() {
        Some(scenario) if scenario.key().route == route => {
            Plan::with_scenario(scenario.clone(), room, seed, formation, members)?
        }
        Some(_) => return Err("Маршрут назначения не совпадает с точкой боя.".into()),
        None => Plan::with_party(route, room, seed, formation, members)?,
    };
    plan.restore(saved)
}
