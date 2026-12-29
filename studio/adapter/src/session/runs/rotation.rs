use super::*;
use crate::session::orders;
use guild_systems::campaign::{mission::Mission, series::Halt};

pub(in crate::session) fn describe(view: &mut Value, s: &State, n: u64) {
    orders::describe(view, s, n);
    let order = s.trails.company.series.orders.get(&n);
    view["id"] = s.assignment(n).to_string().into();
    view["assignment_id"] = view["id"].clone();
    view["attempt_id"] = n.to_string().into();
    view["until_personal"] = order.and_then(|o| o.until_personal).map_or(
        Value::Null,
        |g| json!({"hero_id":g.hero.get().to_string(),"id":g.milestone.id()}),
    );
    let goal = order.and_then(|o| o.until_focus);
    view["until_focus"] = goal.map(|g| g.id()).into();
    // Отметка дерева может смениться, а условие назначения остаётся прежним.
    view["series_focus"] = goal.map_or(Value::Null, |node| {
        let status = node.status(s);
        json!({"id":node.id(),"title":super::super::skills::research_title(node),
            "selected":status.selected,"funded":status.funded,
            "missing":{"gold":status.missing.gold,"metal":status.missing.metal}})
    });
    view["repeat"] = order.is_some_and(|o| o.halt.is_none()).into();
    view["away"] = order
        .is_some_and(|o| o.clock.interval_start().is_some())
        .into();
    let last = order.map_or(0, |o| o.last_away_units);
    view["last_away_units"] = last.to_string().into();
    view["last_away_seconds"] = (last / 240).to_string().into();
    view["away_seconds"] = (order.map_or(0, |o| o.away_units) / 240).to_string().into();
    view["stop_reason"] = order.and_then(|o| o.halt).map_or("", Halt::message).into();
    view["income"] = order.map_or(Value::Null, |o| {
        let mut v = crate::company::income::view(&o.income, s);
        let extra = s.circle.series_income(o.id);
        if extra != 0 {
            v["metal"] = (o.income.snapshot().metal + extra).to_string().into();
            v["circle_metal"] = extra.to_string().into();
        }
        v["alloy"] = o.alloy.to_string().into();
        v
    });
}

pub(super) fn stop(next: &mut State, id: u64) -> Result<(), String> {
    let attempt = next.attempt_for(id).ok_or(STALE)?;
    let order = next
        .trails
        .company
        .series
        .orders
        .get_mut(&attempt)
        .ok_or(STALE)?;
    if order.halt.is_some() && order.clock.interval_start().is_none() {
        return Err(STALE.into());
    }
    // После достижения цели остаётся только разрешение на перерыв.
    order.stop(order.halt.unwrap_or(Halt::Manual));
    next.revision = next.revision.checked_add(1).ok_or(STALE)?;
    Ok(())
}

impl Session {
    pub(in crate::session) fn stop_repeat(&mut self, id: u64) -> Result<Value, String> {
        let mut next = self.live.snapshot(&self.state)?;
        stop(&mut next, id)?;
        self.persist(next)?;
        self.open_page(Page::Home)?;
        Ok(self.reply("home", Value::Null))
    }
}

use guild_systems::{
    campaign::pairs::{Choice, Effect},
    ids::HeroId,
};

fn effects(choices: &[Choice], view: &Value) -> Result<Vec<(HeroId, Effect)>, String> {
    let heroes = view["heroes"].as_array().ok_or(STALE)?;
    choices
        .iter()
        .map(|c| {
            let id = c.hero.get().to_string();
            let row = heroes.iter().find(|r| r["hero_id"] == id).ok_or(STALE)?;
            if row["pair"] != crate::company::pairs::id(Some(c.pair)) {
                return Err(STALE.into());
            }
            Ok((
                c.hero,
                Effect {
                    pair: c.pair,
                    spent: row["pair_spent"].as_bool().ok_or(STALE)?,
                    blocked: row["pair_blocked"]
                        .as_u64()
                        .unwrap_or(0)
                        .try_into()
                        .map_err(|_| STALE)?,
                    ticks: row["pair_ticks"].as_u64().unwrap_or(0),
                },
            ))
        })
        .collect()
}

impl Live {
    // При совпадении выплат первая группа не должна успеть уйти повторно
    // до разбора последней вещи. Считаем только такие границы на копии,
    // переносим решение об остановке, а не предметы или деньги.
    pub(super) fn anticipate<'a>(
        &self,
        s: &mut State,
        rows: impl Iterator<Item = &'a Row>,
    ) -> Result<(), String> {
        if !s
            .trails
            .company
            .series
            .orders
            .values()
            .any(|o| o.until_focus.is_some() && o.halt.is_none())
        {
            return Ok(());
        }
        let wins: Vec<_> = rows
            .filter(|r| r.room == 3 && r.member_reports.first().is_some_and(|m| m.won))
            .collect();
        if wins.len() < 2 {
            return Ok(());
        }
        let mut preview = s.clone();
        for row in wins {
            let n = preview.attempt_for(row.run_id).ok_or(STALE)?;
            preview.focus_run(n).map_err(explain)?;
            let cmd = outcome(&preview, row)?;
            let failed = row.escort_failed()?;
            let rev = preview.revision;
            preview = preview
                .apply_with_cycle(rev, cmd, guild_systems::grants::CURRENT, |state, cycle| {
                    orders::secure(state, n, cycle, failed)
                })
                .map_err(explain)?
                .ok_or(STALE)?;
            preview.revision = rev;
        }
        for o in s.trails.company.series.orders.values_mut() {
            if let Some(goal) = o.until_focus
                && o.halt.is_none()
                && goal.status(&preview).funded
            {
                o.halt = Some(Halt::Funded);
            }
        }
        Ok(())
    }
    /// Закрываем только эту строку. Чужие назначения в том же кадре
    /// обрабатываются по времени и постоянному номеру, не по номеру цикла.
    pub(super) fn resolve(&mut self, draft: &mut State, row: &Row) -> Result<(), String> {
        if row.checkpoint.is_bonus() {
            let b = draft.trails.company.bonuses.get(&row.run_id).ok_or(STALE)?;
            let report = row.member_reports.first().ok_or(STALE)?;
            if row.room != 4
                || row.cycle != 1
                || row.tick < b.tick
                || !b
                    .formation
                    .participants()
                    .eq(row.member_reports.iter().map(|r| r.hero_id))
                || row
                    .member_reports
                    .iter()
                    .any(|r| r.won != report.won || r.steps != row.tick)
            {
                return Err(STALE.into());
            }
            orders::finish_bonus(draft, row.run_id, report.won)?;
            self.fleet.remove(row.run_id);
            self.crossing |= self.observed == Some(row.run_id);
            return Ok(());
        }
        let n = draft.attempt_for(row.run_id).ok_or(STALE)?;
        draft.focus_run(n).map_err(explain)?;
        let ctx = draft.context(n).ok_or(STALE)?;
        let focused_power = draft.run().is_some_and(|run| run.focused_power);
        let cmd = outcome(draft, row)?;
        let revision = draft.revision;
        let chosen = orders::choice(draft, n)?;
        if chosen != row.checkpoint.order() {
            return Err(STALE.into());
        }
        let failed = row.escort_failed()?;
        let bonus = if chosen == Some(crate::arena::Order::Blueprint)
            && row.room == 3
            && row.member_reports[0].won
        {
            let arena = self.fleet.get(row.run_id).ok_or(STALE)?;
            let plan = arena.report().map(|_| arena.bonus_plan()).transpose()?;
            Some((draft.run().ok_or(STALE)?.item_ids.clone(), plan))
        } else {
            None
        };
        // Дополнительная встреча и промежуточные залы не заменяют итог попытки.
        let pair_effects = if (row.room == 3 || !row.member_reports[0].won)
            && let Some(choices) = draft.trails.company.pairs.get(&n)
        {
            let view = self.fleet.get(row.run_id).ok_or(STALE)?.view();
            effects(choices, &view)?
        } else {
            Vec::new()
        };
        let volley = if row.room == 3 || !row.member_reports[0].won {
            crate::wire::volley::snapshot(
                draft,
                self.fleet.get(row.run_id).ok_or(STALE)?,
                row.room,
            )?
        } else {
            None
        };
        if let Some(arena) = self.fleet.get(row.run_id) {
            self.memory.stage(draft, n, row, arena);
        }
        let sample = cycles::Room::take(draft, row, self);
        *draft = draft
            .apply_with_cycle(
                revision,
                cmd,
                guild_systems::grants::CURRENT,
                |state, cycle| orders::secure(state, n, cycle, failed),
            )
            .map_err(explain)?
            .ok_or(STALE)?;
        if let Some(mut tracked) = draft.trails.company.samples.remove(&row.run_id)
            && sample
                .and_then(|sample| sample.record(draft, row, &mut tracked))
                .is_some()
        {
            draft.trails.company.samples.insert(row.run_id, tracked);
        }
        orders::update(draft, n, failed)?;
        for (hero, effect) in pair_effects {
            if draft
                .trails
                .company
                .pair_results
                .insert((n, hero), effect)
                .is_some()
            {
                return Err(STALE.into());
            }
        }
        if let Some((items, plan)) = bonus {
            crate::session::bonus::begin(draft, n, ctx.playback, items, plan)?;
        }
        draft.revision = revision;
        if row.member_reports.iter().any(|r| r.shield_bonus > 0)
            && draft.target_departure(n).is_some()
        {
            let values = draft
                .trails
                .company
                .shield_bonus
                .entry(n)
                .or_insert_with(|| vec![0; row.member_reports.len()]);
            if values.len() != row.member_reports.len() {
                return Err(STALE.into());
            }
            for (value, report) in values.iter_mut().zip(&row.member_reports) {
                *value = value.checked_add(report.shield_bonus).ok_or(STALE)?;
            }
        }
        if !draft.trails.company.runs.contains_key(&n) {
            if let Some(v) = volley {
                crate::wire::volley::record(draft, n, v)?;
            }
            let arena = self.fleet.get(row.run_id).ok_or(STALE)?;
            crate::wire::moments::finish(draft, n, arena, row.tick)?;
            let facts = arena.decision_facts();
            if !facts.is_empty() {
                crate::wire::decisions::record(draft, n, &facts)?;
            }
        }
        self.fleet.remove(row.run_id);
        self.crossing |= self.observed == Some(row.run_id);
        if draft.trails.company.runs.contains_key(&n)
            || !draft
                .trails
                .company
                .series
                .orders
                .get(&n)
                .is_some_and(|o| o.halt.is_none())
        {
            return Ok(());
        }
        crate::book::stage_cycle(draft, n);
        let mut d = draft.trails.last_selection.ok_or(STALE)?;
        d.completed = draft
            .trails
            .completed(d.key.route, d.key.difficulty)
            .ok_or(STALE)?;
        let mission = Mission::new(d);
        let reason = if crate::company::income::gate(draft, d).is_err() || mission.is_err() {
            Some(Halt::Unavailable)
        } else {
            // Не оставляем наполовину изменённый строй, если нельзя зарезервировать следующую выдачу.
            let mut next = draft.clone();
            if next
                .repeat_cycle(n, mission?, ctx.playback, ctx.rules)
                .is_err()
            {
                Some(Halt::Capacity)
            } else {
                // У повтора новый номер попытки, но версия прежнего назначения.
                let id = next.active.ok_or(STALE)?.attempt;
                next.trails
                    .company
                    .runs
                    .get_mut(&id)
                    .ok_or(STALE)?
                    .focused_power = focused_power;
                if let Some(choice) = chosen {
                    next.trails.company.contracts.remove(&n);
                    if orders::begin(&mut next, choice).is_err() {
                        draft
                            .trails
                            .company
                            .series
                            .orders
                            .get_mut(&n)
                            .ok_or(STALE)?
                            .stop(Halt::Capacity);
                        return Ok(());
                    }
                }
                next.validate()?;
                room::check_start(&next)?;
                *draft = next;
                None
            }
        };
        if let Some(reason) = reason {
            draft
                .trails
                .company
                .series
                .orders
                .get_mut(&n)
                .ok_or(STALE)?
                .stop(reason);
        }
        Ok(())
    }
}

// Пока место ещё есть, оставляем запас на ближайшие выдачи, журнал
// и итог трёх уже отправленных отрядов. Ручные походы не прерываем.
pub(super) fn reserve(s: &mut State, legacy: bool) -> Result<bool, String> {
    // До решения об остановке исключаем только то, что не попадёт в этот слот.
    if legacy {
        crate::book::retain_legacy(s);
    }
    if crate::wire::encode(s)?.len() > guild_profiles::MAX_BYTES - 64 * 1024 {
        suspend(s)?;
        return Ok(true);
    }
    Ok(false)
}

pub(super) fn suspend(s: &mut State) -> Result<(), String> {
    let focus = s.active.map(|p| p.attempt);
    for n in s.run_ids() {
        if let Some(order) = s.trails.company.series.orders.get_mut(&n)
            && order.halt.is_none()
        {
            order.stop(Halt::Capacity);
            s.focus_run(n).map_err(explain)?;
            s.trails.playback.as_mut().ok_or(STALE)?.paused = true;
        }
    }
    s.trails.company.series.pending.clear();
    s.trails.company.series.breaks.clear();
    if let Some(n) = focus {
        s.focus_run(n).map_err(explain)?;
    }
    Ok(())
}
