//! Один таймер на участника. Порядок в массиве определяет порядок контактов
//! одного шага, но не право на удар: готовые контакты снимаются до урона.
use super::{Foe, Intent, Threat, Value, WINDUP_TICKS, json};

pub(super) const HERO: u32 = 0;

#[derive(Clone, Copy, Debug, PartialEq, Eq, serde::Serialize, serde::Deserialize)]
#[serde(rename_all = "snake_case")]
pub(super) enum Move {
    Counter,
    Basic,
    #[serde(rename = "power_strike")]
    Power,
    Sweep,
    BraceHit,
    Cover,
    Sunder,
    Mend,
}

#[derive(Clone)]
pub(super) struct Action {
    pub id: u64,
    pub actor: u32,
    pub skill: Move,
    pub victims: Vec<u32>,
    pub contact: u64,
    pub intent: Option<Intent>,
    pub mark: super::options::Mark,
}

impl Move {
    pub fn label(self) -> &'static str {
        match self {
            Move::Counter => "counter",
            Move::Basic => "basic",
            Move::Power => "power_strike",
            Move::Sweep => "sweep",
            Move::BraceHit => "brace_hit",
            Move::Cover => "cover",
            Move::Sunder => "sunder",
            Move::Mend => "mend",
        }
    }
}

impl Action {
    pub fn event(&self, kind: &str, victim: u32) -> Value {
        let attack = self.skill.label();
        let mut event = json!({
            "kind":kind, "attack":attack, "action_id":self.id,
            "actor_id":self.actor, "victim_id":victim,
            "target_id":if self.skill == Move::Counter { self.actor } else { victim },
            "contact_tick":self.contact,
        });
        if self.mark.assault {
            event["reaction"] = "assault".into();
        }
        if self.mark.reserve {
            event["slot"] = "reserve".into();
        }
        // При смене камеры поле может получить контакт без начала замаха.
        if kind == "contact" || self.intent.is_some() {
            event["start_tick"] = self.start_tick().into();
        }
        if let Some(intent) = self.intent {
            event["threat"] = json!(intent.threat);
            event["raw_damage"] = intent.damage.into();
            event["phase"] = intent.phase.into();
        }
        event
    }

    fn start_tick(&self) -> u64 {
        self.contact - self.intent.map_or(WINDUP_TICKS, Intent::duration)
    }

    pub fn started(&self) -> Value {
        let mut event = self.windup("started");
        event["tick"] = self.start_tick().into();
        event
    }

    pub fn windup(&self, kind: &str) -> Value {
        let mut event = self.event(kind, self.victims[0]);
        event["victim_ids"] = json!(self.victims);
        event
    }
}

#[derive(Default)]
pub(super) enum Pattern {
    #[default]
    Normal,
    First(Threat),
    Shield {
        announced: bool,
    },
}

pub(super) struct Clock {
    pattern: Pattern,
    pub actor: u32,
    recovery: u64,
    pressure_delay: u64,
    ready: u64,
    pending: Option<Action>,
}

impl Clock {
    pub fn new(actor: u32, recovery: u64) -> Self {
        Self {
            actor,
            recovery,
            pattern: Pattern::Normal,
            pressure_delay: 0,
            ready: 0,
            pending: None,
        }
    }

    pub fn with_pattern(mut self, pattern: Pattern) -> Self {
        self.pattern = pattern;
        self
    }

    // Одноразовый замах расходуется при объявлении, даже если его сорвали.
    pub fn decide(&mut self, enemy: &Foe, solo: bool) -> Intent {
        let threat = match &mut self.pattern {
            Pattern::Normal => return enemy.intent(solo),
            Pattern::First(first) => {
                let threat = *first;
                self.pattern = Pattern::Normal;
                threat
            }
            Pattern::Shield { announced } if enemy.health.shield == 0 && !*announced => {
                *announced = true;
                Threat::Heavy
            }
            Pattern::Shield { .. } => Threat::Pressure,
        };
        enemy.attack_intent(threat)
    }

    pub fn with_pressure_delay(mut self, ticks: u64) -> Self {
        self.pressure_delay = ticks;
        self
    }

    pub fn delayed(mut self, tick: u64) -> Self {
        self.ready = tick;
        self
    }

    pub fn delay_recovery(&mut self, ticks: u64) {
        self.ready += ticks;
    }

    pub fn first_ready(&self) -> u64 {
        self.ready
    }

    pub fn ready(&self, tick: u64) -> bool {
        self.pending.is_none() && tick >= self.ready
    }

    pub fn start(
        &mut self,
        tick: u64,
        id: u64,
        skill: Move,
        victims: Vec<u32>,
        intent: Option<Intent>,
    ) -> &mut Action {
        let action = Action {
            id,
            actor: self.actor,
            skill,
            victims,
            contact: tick + intent.map_or(WINDUP_TICKS, Intent::duration),
            intent,
            mark: Default::default(),
        };
        self.pending.insert(action)
    }

    pub fn pending(&self) -> Option<&Action> {
        self.pending.as_ref()
    }

    pub fn take_due(&mut self, tick: u64) -> Option<Action> {
        if self.pending.as_ref()?.contact != tick {
            return None;
        }
        let action = self.pending.take()?;
        self.ready = tick + self.recovery;
        if action.intent.is_some_and(|i| i.threat == Threat::Pressure) {
            self.ready += self.pressure_delay;
        }
        Some(action)
    }

    pub fn interrupt(&mut self, tick: u64) -> Option<Action> {
        let action = self.pending.take()?;
        self.ready = tick + self.recovery;
        Some(action)
    }
}
