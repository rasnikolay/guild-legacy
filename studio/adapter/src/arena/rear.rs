//! Один подтверждённый ответ героя тыла на собственную угрозу.
//! Пропуск записи не означает, что герой не получал урон.
use super::*;
use guild_systems::ids::HeroId;
use guild_systems::stats::Contact;
use serde::{Deserialize, Serialize};

#[derive(Clone, Copy, Debug, Eq, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct RearReply {
    pub actor_id: u32,
    pub action_id: u64,
    pub contact_tick: u64,
    pub by_action_id: u64,
    pub tick: u64,
    pub damage: u32,
    pub hp: u32,
    pub rear_loss: u32,
}

impl RearReply {
    pub(super) fn valid(self, facts: &DecisionFacts) -> bool {
        (1..=5).contains(&self.actor_id)
            && self.action_id > 0
            && self.by_action_id > 0
            && self.action_id != self.by_action_id
            && self.tick >= WINDUP_TICKS
            && self.contact_tick > self.tick
            && self.contact_tick - self.tick < Intent::FLANK_TICKS
            && self.damage > 0
            && self.damage <= facts.hp_dealt
            && self.hp.checked_add(self.damage).is_some()
            && (self.hp == 0) == (self.rear_loss == 0)
            && self.rear_loss <= facts.rear_loss
    }
}

/// Срез уже подтверждённого факта. Не входит в контрольную точку.
#[derive(Clone, Copy, Debug, Eq, PartialEq, Serialize)]
pub struct RearWindow {
    pub room: u8,
    #[serde(serialize_with = "hero_string")]
    pub hero_id: HeroId,
    pub hero_actor_id: u32,
    pub reply: RearReply,
    pub reply_in_window: bool,
    pub resolved_tick: u64,
}

impl Arena {
    /// Владелец сверяет назначение и попытку. Обе границы — следующий
    /// необработанный шаг зала, независимо от скорости и личной паузы.
    pub fn rear_since(&self, room: u8, id: HeroId, from_tick: u64) -> Option<RearWindow> {
        if room != self.plan.room || !self.plan.tactical() {
            return None;
        }
        let hero = self
            .visible
            .heroes
            .iter()
            .find(|h| h.id() == id && h.slot >= 2)?;
        let reply = hero.facts.rear_reply?;
        // При гибели противника объявленный контакт уже не наступит.
        let resolved_tick = if reply.hp == 0 {
            reply.tick
        } else {
            reply.contact_tick
        };
        if !reply.valid(&hero.facts) || !(from_tick..self.tick()).contains(&resolved_tick) {
            return None;
        }
        Some(RearWindow {
            room,
            hero_id: id,
            hero_actor_id: hero.actor,
            reply,
            reply_in_window: reply.tick >= from_tick,
            resolved_tick,
        })
    }
}

impl Member {
    pub(super) fn note_reply(
        &mut self,
        clocks: &[Clock],
        action: &Action,
        victim: u32,
        hit: Contact,
    ) {
        if self.slot < 2 || self.facts.rear_reply.is_some() || hit.hp_loss == 0 {
            return;
        }
        let Some(threat) = clocks
            .iter()
            .find(|c| c.actor == victim)
            .and_then(Clock::pending)
        else {
            return;
        };
        if threat.intent.is_some_and(|i| i.threat == Threat::Flank)
            && threat.victims[0] == self.actor
        {
            self.pending_reply = Some(RearReply {
                actor_id: victim,
                action_id: threat.id,
                contact_tick: threat.contact,
                by_action_id: action.id,
                tick: action.contact,
                damage: hit.hp_loss,
                hp: hit.remaining.hp,
                rear_loss: 0,
            });
        }
    }

    pub(super) fn confirm_reply(&mut self, threat: &Action, loss: u32, killed: bool) {
        if let Some(mut reply) = self.pending_reply
            && reply.action_id == threat.id
        {
            self.pending_reply = None;
            // Чужое добивание, срыв и полное поглощение не приписываем этому удару.
            if (killed && reply.hp == 0) || (!killed && loss > 0) {
                reply.rear_loss = loss;
                self.facts.rear_reply = Some(reply);
            }
        }
    }
}
