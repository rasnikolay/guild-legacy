//! Один экземпляр на (назначение, цикл). После обычной выплаты хранится
//! вместе с точкой боя. Дополнительная встреча не принимает доступ к State.
use super::{ORDER_VERSION, Order, STALE, State, Workshop};
use guild_systems::roster::company::payout::Cycle;
use serde::{Deserialize, Serialize};

#[derive(Clone, Copy, Debug, Eq, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Settlement {
    pub secured: bool,
    pub alloy: u64,
    pub plan_escort: bool,
    pub plan_mining: bool,
    pub bonus_pending: bool,
    pub bonus_won: Option<bool>,
    pub escort_failed: bool,
}
impl Settlement {
    pub fn stop_reason(&self) -> &'static str {
        if self.escort_failed {
            "Защищаемый выбыл. Серия остановлена."
        } else {
            ""
        }
    }
}
#[derive(Clone, Copy, Debug, Eq, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Stage {
    version: u8,
    run_id: u64,
    cycle: u64,
    order: Order,
    result: Option<Settlement>,
}

impl Stage {
    pub fn start(run_id: u64, cycle: u64, order: Order) -> Result<Self, &'static str> {
        if run_id == 0
            || cycle == 0
            || matches!(order, Order::Escort { failed: true, .. })
            || order == Order::Blueprint && cycle != 1
        {
            return Err(STALE);
        }
        Ok(Self {
            version: ORDER_VERSION,
            run_id,
            cycle,
            order,
            result: None,
        })
    }

    pub fn result(&self) -> Option<Settlement> {
        self.result
    }

    pub fn validate(&self, run_id: u64, cycle: u64, order: Order) -> Result<(), &'static str> {
        let mut expected = Self::start(run_id, cycle, order)?;
        if let Some(r) = self.result {
            let escort = matches!(order, Order::Escort { .. });
            if r.alloy != u64::from(r.secured && !r.escort_failed)
                || r.escort_failed && !escort
                || r.plan_escort && (!escort || r.alloy != 1)
                || (r.bonus_pending || r.plan_mining) && (order != Order::Blueprint || !r.secured)
                || r.bonus_won.is_some()
                    != (order == Order::Blueprint && r.secured && !r.bonus_pending)
                || r.plan_mining && r.bonus_won != Some(true)
            {
                return Err(STALE);
            }
            expected.result = Some(r);
        }
        if *self != expected {
            return Err(STALE);
        }
        Ok(())
    }

    /// На черновике сразу после apply_cycle. При отказе откатывается весь цикл.
    pub fn secure(
        &mut self,
        w: &mut Workshop,
        s: &State,
        outcome: &Cycle,
        failed: Option<bool>,
    ) -> Result<Option<Settlement>, &'static str> {
        self.validate(self.run_id, self.cycle, self.order)?;
        if self.result.is_some() {
            return Ok(None);
        }
        let run = s.trails.company.runs.get(&self.run_id).ok_or(STALE)?;
        let key = run.mission.as_ref().ok_or(STALE)?.departure.key;
        if run.paid_cycle != self.cycle || run.route != key.route || key.difficulty != 0 {
            return Err(STALE);
        }
        let escort_failed = match (self.order, failed, key.route, key.version) {
            (Order::Escort { hero, .. }, Some(flag), 7, 4)
                if run.formation.participants().any(|h| h == hero) =>
            {
                flag
            }
            (Order::Mining | Order::Blueprint, None, 4, 2) => false,
            _ => return Err(STALE),
        };
        let secured = match outcome {
            Cycle::Lost => false,
            Cycle::Won(p) if p.matches_run(s, self.run_id, self.cycle) => true,
            _ => return Err(STALE),
        };
        let alloy = u64::from(secured && !escort_failed);
        let plan_escort =
            alloy == 1 && matches!(self.order, Order::Escort { .. }) && !w.plan_escort;
        let result = Settlement {
            secured,
            alloy,
            plan_escort,
            plan_mining: false,
            bonus_pending: secured && self.order == Order::Blueprint,
            bonus_won: None,
            escort_failed,
        };
        w.alloy = w.alloy.checked_add(alloy).ok_or("Нет места для сплава.")?;
        w.plan_escort |= plan_escort;
        self.result = Some(result);
        Ok(Some(result))
    }

    /// Итог накопительный. Сплав уже был записан на основном этапе.
    pub fn bonus(
        &mut self,
        run_id: u64,
        cycle: u64,
        won: bool,
        w: &mut Workshop,
    ) -> Result<Option<Settlement>, &'static str> {
        self.validate(run_id, cycle, Order::Blueprint)?;
        let r = self.result.as_mut().ok_or(STALE)?;
        if !r.bonus_pending {
            return Ok(None);
        }
        r.bonus_pending = false;
        r.bonus_won = Some(won);
        r.plan_mining = won && !w.plan_mining;
        w.plan_mining |= won;
        Ok(Some(*r))
    }
}
