//! Что освободится при подтверждённом отзыве перед входом в главу.
use super::{
    FOUNDER, Outcome, State,
    company::{BAD, Company},
    series::Halt,
};
use crate::{formation::Slots, ids::HeroId, lands::Action};
use std::collections::BTreeSet;

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum ChapterRecall {
    Guard {
        index: usize,
    },
    Expedition {
        attempt: u64,
        assignment: u64,
        slots: Slots,
        bonus: bool,
    },
}

impl State {
    /// Участники одной вылазки возвращаются вместе. При повторе номер
    /// назначения сохраняется, а номер попытки меняется.
    pub fn chapter_recall(&self, hero: HeroId) -> Option<ChapterRecall> {
        if let Some(index) = self
            .trails
            .lands
            .holdings
            .iter()
            .position(|p| p.is_some_and(|p| p.guard == Some(hero)))
        {
            return Some(ChapterRecall::Guard { index });
        }
        let company = &self.trails.company;
        if hero == FOUNDER
            && company.runs.is_empty()
            && let Some(point) = self.active
        {
            // У прежнего одиночного похода нет отдельной записи строя.
            return Some(ChapterRecall::Expedition {
                attempt: point.attempt,
                assignment: point.attempt,
                slots: [Some(FOUNDER), None, None, None, None],
                bonus: false,
            });
        }
        company
            .runs
            .iter()
            .map(|(&n, run)| (n, &run.formation, false))
            .chain(
                company
                    .bonuses
                    .iter()
                    .map(|(&n, b)| (n, &b.formation, true)),
            )
            .find(|(_, team, _)| team.participants().any(|id| id == hero))
            .map(|(attempt, team, bonus)| ChapterRecall::Expedition {
                attempt,
                assignment: self.assignment(attempt),
                slots: team.slots(),
                bonus,
            })
    }

    /// Сеанс сверяет подтверждение с актуальным составом, завершает бонусы
    /// через владельца контрактов и сохраняет этот переход вместе со стартом.
    /// Свободные участники выбранного строя не требуют отдельного действия.
    pub fn recall_for_chapter(&mut self, heroes: &[HeroId], now: u64) -> Result<(), &'static str> {
        self.validate()?;
        let roster = self.roster()?;
        let locks = self.locks()?;
        let mut guards = Vec::new();
        let mut attempts = BTreeSet::new();
        for (i, &hero) in heroes.iter().enumerate() {
            if heroes[..i].contains(&hero) || roster.hero(hero).is_err() {
                return Err(BAD);
            }
            match self.chapter_recall(hero) {
                Some(ChapterRecall::Guard { index }) => guards.push(index),
                Some(ChapterRecall::Expedition { bonus: true, .. }) => {
                    return Err("Сначала завершите дополнительную встречу.");
                }
                Some(ChapterRecall::Expedition { attempt, .. }) => {
                    attempts.insert(attempt);
                }
                None if locks.busy_reason(hero).is_some() => return Err(BAD),
                None => {}
            }
        }
        if guards.is_empty() && attempts.is_empty() {
            return Ok(());
        }
        let series = &self.trails.company.series;
        if !series.pending.is_empty() || !series.breaks.is_empty() {
            return Err("Дождитесь расчёта походов за время перерыва.");
        }
        let mut draft = self.clone();
        for index in guards {
            // Обычный отзыв учитывает доли добычи, улучшения и границу
            // времени. Из перехода берём только земли, без второй ревизии.
            draft.trails.lands = draft
                .apply_land(draft.revision, now, Action::Recall(index))
                .map_err(|_| BAD)?
                .ok_or(BAD)?
                .trails
                .lands;
        }
        for attempt in attempts {
            draft.recall_expedition(attempt)?;
        }
        draft.validate()?;
        *self = draft;
        Ok(())
    }

    fn recall_expedition(&mut self, attempt: u64) -> Result<(), &'static str> {
        let ctx = self.context(attempt).ok_or(BAD)?;
        let assignment = self.assignment(attempt);
        let active = self.active == Some(ctx.point);
        let c = &mut self.trails.company;
        let run = c.runs.remove(&attempt);
        if !active && c.others.remove(&attempt) != Some(ctx) {
            return Err(BAD);
        }
        if self.last.is_none() {
            // Первая закрытая попытка требует итога. Один шаг — минимум
            // формата для зала без тиков. Не формируем боевой отчёт и не
            // вызываем ни оплату цикла, ни зачёт владения.
            let tick = run.as_ref().map_or_else(
                || self.trails.resume.as_ref().map_or(0, |r| r.tick),
                |r| r.tick,
            );
            self.last = Some(Outcome {
                attempt,
                encounter: ctx.point.encounter,
                steps: ctx
                    .point
                    .completed_steps
                    .checked_add(tick.max(1))
                    .ok_or(BAD)?,
                reward: None,
                salvaged: false,
            });
            self.trails.last = ctx.key.route;
            self.trails.loss = Some(ctx.key);
        } else if c.serial == 0 {
            // Старая одиночная точка хранила номер только в active.
            // Оставляем прошлый итог и не выдаём этот номер повторно.
            c.serial = attempt;
        }
        c.clear_attempt(attempt);
        c.stop_recalled_series(assignment, attempt, self.last)?;
        if active {
            self.active = None;
            self.trails.resume = None;
            self.trails.history.started = None;
            self.trails.playback = None;
            self.trails.current = self.trails.last;
            self.trails.rules = Default::default();
            if let Some(&next) = c.others.keys().next() {
                self.focus_run(next).map_err(|_| BAD)?;
            }
        }
        Ok(())
    }
}

impl Company {
    fn clear_attempt(&mut self, attempt: u64) {
        self.contracts.remove(&attempt);
        self.decisions.remove(&attempt);
        self.volleys.remove(&attempt);
        self.moments.remove(&attempt);
        self.healing.remove(&attempt);
        self.shield_bonus.remove(&attempt);
        self.pairs.remove(&attempt);
        self.specializations.remove(&attempt);
        self.reactions.retain(|(n, _), _| *n != attempt);
        self.reserves.retain(|(n, _), _| *n != attempt);
    }

    fn stop_recalled_series(
        &mut self,
        assignment: u64,
        attempt: u64,
        last: Option<Outcome>,
    ) -> Result<(), &'static str> {
        if let Some(sample) = self.samples.get_mut(&assignment) {
            // В сравнении остаются только полностью подтверждённые циклы.
            if sample.ticks == 0 {
                self.samples.remove(&assignment);
            } else {
                sample.rooms = 0;
                sample.pending_ticks = 0;
                for member in &mut sample.members {
                    member.pending = [0; 7];
                }
            }
        }
        let target = self.targets.remove(&attempt);
        let origin = self.retries.remove(&attempt);
        // repeat_cycle переносит сводку к следующей попытке. Если последний
        // оплаченный итог ещё хранится, возвращаем сводку именно к нему.
        if let Some(mut order) = self.series.orders.remove(&attempt)
            && self.series.continuing
            && let Some(last) = last
            && let Some(item) = last.reward
            && order.income.snapshot().recent_ids.last() == Some(&item.id)
        {
            order.stop(order.halt.unwrap_or(Halt::Manual));
            if self.series.orders.insert(last.attempt, order).is_some() {
                return Err(BAD);
            }
            if let Some(t) = target
                && self.targets.insert(last.attempt, t).is_some()
            {
                return Err(BAD);
            }
            if let Some(n) = origin
                && self.retries.insert(last.attempt, n).is_some()
            {
                return Err(BAD);
            }
            self.series.continuing = false;
        }
        Ok(())
    }
}
