//! Условия нового старта берём из текущей карты. Выбор и итог — только
//! из одной завершённой серии, без переноса её дохода или номера попытки.
use super::{Command, STALE, State, Target, Value, atlas_data, json, number, offer};
use guild_systems::{
    campaign::{mission::Mission, series::Order},
    drops::atlas_data::{Departure, Offer},
    formation::Formation,
    skills::milestones::Goal,
};

struct Source<'a> {
    order: &'a Order,
    formation: &'a Formation,
    original: Departure,
    target: Option<Target>,
    current: Offer,
}

impl<'a> Source<'a> {
    fn read(s: &'a State, n: u64) -> Option<Self> {
        let c = &s.trails.company;
        let order = c.series.orders.get(&n)?;
        order.halt?;
        let original = s.target_departure(n)?;
        if original.goal.is_none() && order.until_focus.is_none() && order.until_personal.is_none()
        {
            return None;
        }
        let (key, formation) = if s.last.is_some_and(|end| end.attempt == n) {
            (s.trails.last_key()?, &c.last_team.as_ref()?.0)
        } else {
            let archive = c.previous.iter().find(|r| r.end.attempt == n)?;
            (archive.key, &archive.team.0)
        };
        let income = order.income.snapshot();
        if key != original.key
            || c.runs.contains_key(&n)
            || income.campaign != Some(s.campaign)
            || income.slots != formation.slots()
            || order.income.cycles() == 0
        {
            return None;
        }
        let target = c.targets.get(&n).copied();
        if target.is_some_and(|t| {
            t.key != key
                || Some(t.spec) != original.goal
                || t.found.is_some() != (income.targets > 0)
        }) {
            return None;
        }
        let current = offer(s, "continue", atlas_data::get(key.route, key.difficulty)?).ok()?;
        Some(Self {
            order,
            formation,
            original,
            target,
            current,
        })
    }

    fn ready(&self, s: &State) -> Result<(), &'static str> {
        if !self.current.repeat_reason.is_empty() {
            return Err(self.current.repeat_reason);
        }
        s.locks()?
            .prepare(&s.roster()?, &s.inventory, self.formation.slots())?;
        if !s.can_dispatch() {
            return Err("Нет свободного отряда для отправки.");
        }
        Ok(())
    }

    fn found(&self) -> bool {
        self.order.income.snapshot().targets > 0
    }

    fn loot(&self, s: &State) -> Result<Departure, &'static str> {
        if self.found() {
            return Err("Нужная вещь уже найдена.");
        }
        let spec = self.original.goal.ok_or(STALE)?;
        let d = self
            .current
            .loot
            .iter()
            .find(|r| r.spec == spec)
            .and_then(|r| self.current.select(&r.goal_key))
            .ok_or("Прежней цели нет среди текущих наград.")?;
        if let Some(t) = self.target {
            t.check(s, d)?;
        }
        Ok(d)
    }

    // Только подсказки для нового назначения. Ключ выдаёт свежая карта.
    fn alternatives(&self, s: &State) -> Vec<Value> {
        let v = self.current.variant;
        if self.original.key != self.current.grant || self.original.pool().is_err() {
            return Vec::new();
        }
        atlas_data::variants()
            .filter(|other| other.location_id == v.location_id && *other != v)
            .filter_map(|other| {
                let o = offer(s, "continue", other).ok()?;
                if !o.repeat_reason.is_empty() || o.key.is_empty() {
                    return None;
                }
                let index = o
                    .loot
                    .iter()
                    .position(|row| Some(row.spec) == self.original.goal)?;
                let d = o.select(&o.loot[index].goal_key)?;
                Mission::new(d).ok()?;
                Some(json!({"route_id":other.route,"difficulty":other.difficulty,"index":index}))
            })
            .collect()
    }

    fn keep_target(&self) -> bool {
        self.target.is_some() && !self.found()
    }
}

pub fn continuation(s: &State, n: u64) -> Value {
    let Some(source) = Source::read(s, n) else {
        return Value::Null;
    };
    let order = source.order;
    let key = source.original.key;
    let blocked = source.ready(s).err().unwrap_or("");
    let loot_reason = if blocked.is_empty() || source.found() {
        source.loot(s).err().unwrap_or("")
    } else {
        blocked
    };
    let personal = order.until_personal.and_then(|goal| {
        let keep = source.keep_target();
        let mut row = super::super::milestones::remaining(
            s,
            source.formation,
            goal,
            if keep { loot_reason } else { blocked },
        )?;
        row["keep_target"] = json!(keep);
        Some(row)
    });
    let focus = order
        .until_focus
        .map(|node| super::super::milestones::funding(s, node, blocked));
    let loot=source.original.goal.map(|spec|{
        let t=source.target;
        let mut row=json!({"hero_id":t.map(|t|t.hero.get().to_string()).unwrap_or_default(),
            "preset":t.map(|t|t.preset as usize),"previous_id":number(t.and_then(|t|t.previous)),
            "found_id":number(t.and_then(|t|t.found)),"stop":t.is_none_or(|t|t.stop),"reached":source.found(),
            "name":s.reward_preview(spec).map(|item|crate::gear::item_title(&item)).unwrap_or_default(),
            "reason":loot_reason,"available":loot_reason.is_empty()});
        if loot_reason.is_empty() {
            let alternatives = source.alternatives(s);
            if !alternatives.is_empty() {
                row["alternatives"]=Value::Array(alternatives);
            }
        }
        row
    });
    json!({"assignment_id":order.id.to_string(),"attempt_id":n.to_string(),
        "route_id":key.route,"difficulty":key.difficulty,"slots":source.formation.slots().map(|h|h.map(|id|id.get().to_string()).unwrap_or_default()),
        "stop_reason":order.halt.map_or("",|h|h.message()),"focus":focus,"personal":personal,"loot":loot})
}

/// Только явное продолжение. Обычная цель без набора всегда останавливает
/// серию на находке, поэтому для личного рубежа нужен маршрут без такой цели.
pub fn resume(
    s: &State,
    n: u64,
    assignment_id: u64,
    cmd: &Command,
    personal: Option<Goal>,
) -> Result<Option<Target>, String> {
    let source = Source::read(s, n).ok_or(STALE)?;
    let Command::Dispatch(mission, slots) = cmd else {
        return Err(STALE.into());
    };
    if source.order.id != assignment_id || *slots != source.formation.slots() {
        return Err(STALE.into());
    }
    source.ready(s)?;
    if let Some(goal) = personal {
        if source.order.until_personal != Some(goal) {
            return Err(STALE.into());
        }
        goal.admit(s, source.formation)?;
    }
    let keep = personal.is_none() || source.keep_target();
    let expected = if keep {
        source.loot(s)?
    } else {
        source.current.select(&source.current.key).ok_or(STALE)?
    };
    if Mission::new(expected)? != *mission {
        return Err(STALE.into());
    }
    Ok(source.target.filter(|_| keep).map(|t| Target {
        stop: personal.is_none(),
        ..t
    }))
}

#[cfg(test)]
mod tests;
