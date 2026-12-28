//! Один контакт завершённого зала. В точке его нет: при восстановлении
//! кандидат получается заново из тех же шагов, в том числе без наблюдателя.
use super::*;
use guild_systems::stats::Contact;
use serde::{Deserialize, Serialize};

#[derive(Clone, Debug, Eq, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Moment {
    pub hero_id: String,
    pub tick: u64,
    pub action_id: u64,
    pub actor_id: u32,
    pub victim_id: u32,
    pub attack: String,
    pub threat: Option<String>,
    pub damage: u32,
    pub blocked: u32,
    pub hp: u32,
    pub shield_loss: u32,
    pub shield: u32,
}

impl Moment {
    /// Локальные ограничения. Состав и число шагов сверяет владелец итога.
    pub fn valid(&self) -> bool {
        if !self
            .hero_id
            .parse::<u64>()
            .is_ok_and(|id| id > 0 && id.to_string() == self.hero_id)
            || self.tick < WINDUP_TICKS
            || self.action_id == 0
            || self.damage.checked_add(self.hp).is_none()
            || self.shield_loss.checked_add(self.shield).is_none()
            || self.damage.checked_add(self.shield_loss).is_none()
            || self.damage.checked_add(self.blocked).is_none()
            || (self.damage > 0 && self.shield > 0)
        {
            return false;
        }
        if self.attack == Move::Counter.label() {
            (1..=5).contains(&self.actor_id)
                && party::ACTORS.contains(&self.victim_id)
                && matches!(
                    self.threat.as_deref(),
                    None | Some("pressure" | "flank" | "heavy")
                )
                && self.shield_loss == 0
                && self.shield == 0
                && (self.damage > 0 || (self.hp > 0 && self.blocked > 0))
        } else {
            party::ACTORS.contains(&self.actor_id)
                && (1..=5).contains(&self.victim_id)
                && [
                    Move::Basic,
                    Move::Power,
                    Move::Sweep,
                    Move::BraceHit,
                    Move::Cover,
                    Move::Sunder,
                ]
                .iter()
                .any(|m| m.label() == self.attack)
                && self.threat.is_none()
                && self.blocked == 0
                && (self.damage > 0 || (self.hp > 0 && self.shield_loss > 0))
        }
    }
}

#[derive(Clone, Copy)]
pub(super) struct Candidate {
    tick: u64,
    action_id: u64,
    actor: u32,
    victim: u32,
    skill: Move,
    threat: Option<Threat>,
    hit: Contact,
    blocked: u32,
}

impl Candidate {
    fn rank(&self) -> (u8, u32) {
        if self.skill != Move::Counter {
            (0, self.hit.hp_loss + self.hit.shield_loss)
        } else if self.hit.hp_loss == 0 {
            (1, self.blocked)
        } else {
            (
                if self.hit.remaining.hp == 0 { 3 } else { 2 },
                self.hit.hp_loss,
            )
        }
    }
}

pub(super) fn record(
    best: &mut Option<Candidate>,
    action: &Action,
    victim: u32,
    hit: Contact,
    blocked: u32,
) {
    if hit.hp_loss == 0 && hit.shield_loss == 0 && (blocked == 0 || hit.remaining.hp == 0) {
        return;
    }
    let next = Candidate {
        tick: action.contact,
        action_id: action.id,
        actor: action.actor,
        victim,
        skill: action.skill,
        threat: action.intent.map(|i| i.threat),
        hit,
        blocked,
    };
    // При равенстве сохраняется первый контакт в порядке расчёта.
    if best.is_none_or(|old| next.rank() > old.rank()) {
        *best = Some(next);
    }
}

impl Arena {
    pub fn moment(&self) -> Option<Moment> {
        self.visible.result?;
        let c = self.visible.moment?;
        let actor = if c.skill == Move::Counter {
            c.victim
        } else {
            c.actor
        };
        let hero = &self.visible.heroes[self.visible.hero_index(actor)?];
        Some(Moment {
            hero_id: hero.id().get().to_string(),
            tick: c.tick,
            action_id: c.action_id,
            actor_id: c.actor,
            victim_id: c.victim,
            attack: c.skill.label().into(),
            threat: c.threat.map(|t| <&str>::from(t).to_owned()),
            damage: c.hit.hp_loss,
            blocked: c.blocked,
            hp: c.hit.remaining.hp,
            shield_loss: c.hit.shield_loss,
            shield: c.hit.remaining.shield,
        })
    }
}
