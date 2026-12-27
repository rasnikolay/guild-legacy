//! Один таймер на участника. Порядок в массиве определяет порядок контактов
//! одного шага, но не право на удар: готовые контакты снимаются до урона.
use super::{Value, WINDUP_TICKS, json};

pub(super) const HERO: u32 = 0;

#[derive(Clone, Copy, PartialEq, Eq)]
pub(super) enum Move {
    Counter,
    Basic,
    Power,
    Sweep,
    BraceHit,
}

pub(super) struct Action {
    pub id: u64,
    pub actor: u32,
    pub skill: Move,
    pub victims: Vec<u32>,
    pub contact: u64,
}

impl Action {
    pub fn event(&self, kind: &str, victim: u32) -> Value {
        let attack = match self.skill {
            Move::Counter => "counter",
            Move::Basic => "basic",
            Move::Power => "power_strike",
            Move::Sweep => "sweep",
            Move::BraceHit => "brace_hit",
        };
        json!({
            "kind":kind, "attack":attack, "action_id":self.id,
            "actor_id":self.actor, "victim_id":victim,
            "target_id":if self.skill == Move::Counter { self.actor } else { victim },
            "contact_tick":self.contact,
        })
    }

    fn windup(&self, kind: &str) -> Value {
        let mut event = self.event(kind, self.victims[0]);
        event["victim_ids"] = json!(self.victims);
        event
    }
}

pub(super) struct Clock {
    pub actor: u32,
    recovery: u64,
    ready: u64,
    pending: Option<Action>,
}

impl Clock {
    pub fn new(actor: u32, recovery: u64) -> Self {
        Self {
            actor,
            recovery,
            ready: 0,
            pending: None,
        }
    }

    pub fn delayed(mut self, tick: u64) -> Self {
        self.ready = tick;
        self
    }

    pub fn delay_recovery(&mut self, ticks: u64) {
        self.ready += ticks;
    }

    pub fn ready(&self, tick: u64) -> bool {
        self.pending.is_none() && tick >= self.ready
    }

    pub fn start(&mut self, tick: u64, id: u64, skill: Move, victims: Vec<u32>) -> Value {
        let action = Action {
            id,
            actor: self.actor,
            skill,
            victims,
            contact: tick + WINDUP_TICKS,
        };
        let event = action.windup("started");
        self.pending = Some(action);
        event
    }

    pub fn pending(&self) -> Option<&Action> {
        self.pending.as_ref()
    }

    pub fn windup(&self) -> Option<Value> {
        let action = self.pending.as_ref()?;
        let mut event = action.windup("started");
        event["tick"] = (action.contact - WINDUP_TICKS).into();
        Some(event)
    }

    pub fn take_due(&mut self, tick: u64) -> Option<Action> {
        if self.pending.as_ref()?.contact != tick {
            return None;
        }
        self.ready = tick + self.recovery;
        self.pending.take()
    }

    pub fn interrupt(&mut self, tick: u64, reason: &str) -> Option<Value> {
        let action = self.pending.take()?;
        self.ready = tick + self.recovery;
        let mut event = action.windup("interrupted");
        event["reason"] = reason.into();
        Some(event)
    }
}
