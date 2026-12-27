//! Только фактические контакты начального усиления. Одни и те же строки
//! доступны наблюдателю и фону без сериализации событий или записи в точку.
use super::*;
use guild_systems::stats::Contact;
use serde::{Serialize, Serializer};
use std::sync::Arc;

#[derive(Clone, Copy, Debug, Eq, PartialEq, Serialize)]
pub struct Remaining {
    pub id: u32,
    pub hp: u32,
    pub shield: u32,
}

pub(super) fn remaining<S: Serializer>(
    rows: &[Option<Remaining>; 5],
    s: S,
) -> Result<S::Ok, S::Error> {
    s.collect_seq(rows.iter().flatten())
}

#[derive(Clone, Copy, Debug, Eq, PartialEq, Serialize)]
pub struct VolleyHit {
    pub tick: u64,
    pub action_id: u64,
    pub actor_id: u32,
    pub victim_id: u32,
    pub damage: u32,
    pub hp: u32,
    pub shield_loss: u32,
    pub shield: u32,
}

#[derive(Clone, Default)]
pub(super) struct Volley(Arc<Vec<VolleyHit>>);

impl Volley {
    pub fn record(&mut self, action: &Action, victim_id: u32, hit: Contact) {
        if action.skill == Move::Power && action.contact < COOLDOWN_TICKS {
            Arc::make_mut(&mut self.0).push(VolleyHit {
                tick: action.contact,
                action_id: action.id,
                actor_id: action.actor,
                victim_id,
                damage: hit.hp_loss,
                hp: hit.remaining.hp,
                shield_loss: hit.shield_loss,
                shield: hit.remaining.shield,
            });
        }
    }
}

impl Arena {
    /// До удаления арены из Fleet. Пока идёт залп, видны только дошедшие удары.
    pub fn volley_hits(&self) -> &[VolleyHit] {
        &self.visible.volley.0
    }
}
