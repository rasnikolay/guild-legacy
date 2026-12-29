//! Фактические контакты начального усиления и Размаха. Одни и те же строки
//! доступны наблюдателю и фону без сериализации событий или записи в точку.
use super::*;
use guild_systems::ids::HeroId;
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

impl VolleyHit {
    pub(super) fn contact(action: &Action, victim_id: u32, hit: Contact) -> Self {
        Self {
            tick: action.contact,
            action_id: action.id,
            actor_id: action.actor,
            victim_id,
            damage: hit.hp_loss,
            hp: hit.remaining.hp,
            shield_loss: hit.shield_loss,
            shield: hit.remaining.shield,
        }
    }
}

#[derive(Clone, Copy, Debug, Eq, PartialEq, Serialize)]
pub struct SweepPair {
    pub room: u8,
    #[serde(serialize_with = "hero_string")]
    pub hero_id: HeroId,
    pub hits: [VolleyHit; 2],
}

#[derive(Clone, Default)]
pub(super) struct Volley {
    hits: Arc<Vec<VolleyHit>>,
    remaining: Option<Arc<[Remaining]>>,
    plan_order: Option<Arc<[u32]>>,
}

impl Volley {
    /// Тактическая очередь сортируется по ID. В плане порядок целей
    /// может отличаться. Запоминаем его только в этом случае.
    pub fn remember_order(&mut self, targets: &[Foe]) {
        if !targets.is_sorted_by_key(|f| f.base.id) {
            self.plan_order = Some(targets.iter().map(|f| f.base.id).collect());
        }
    }

    pub fn record(&mut self, action: &Action, victim_id: u32, hit: Contact) {
        // Усиление после другого приёма уже не часть начального залпа.
        if action.skill == Move::Power
            && action.contact <= WINDUP_TICKS + party::start_delay(party::ACTORS.len() - 1)
        {
            Arc::make_mut(&mut self.hits).push(VolleyHit::contact(action, victim_id, hit));
        }
    }

    // Участники залпа начинают усиление до первого контакта. Отменённые
    // замахи уже сняты, а защита могла измениться после последнего попадания.
    pub fn finish_step(&mut self, tick: u64, clocks: &[Clock], targets: &[Foe]) {
        if self.remaining.is_some()
            || self.hits.last().is_none_or(|hit| hit.tick != tick)
            || clocks
                .iter()
                .filter_map(Clock::pending)
                .any(|a| a.skill == Move::Power)
        {
            return;
        }
        let after = |foe: &Foe| Remaining {
            id: foe.base.id,
            hp: foe.health.hp,
            shield: foe.health.shield,
        };
        self.remaining = match self.plan_order.take() {
            Some(ids) => ids
                .iter()
                .map(|id| targets.iter().find(|f| f.base.id == *id).map(after))
                .collect(),
            None => Some(targets.iter().map(after).collect()),
        };
    }
}

impl Arena {
    /// Первый Размах героя с потерями у обеих целей в этом зале.
    /// Снять до замены арены, привязав к попытке вызывающей стороны.
    pub fn sweep_pair(&self, id: HeroId) -> Option<SweepPair> {
        let hero = self.visible.heroes.iter().find(|h| h.id() == id)?;
        Some(SweepPair {
            room: self.plan.room,
            hero_id: id,
            hits: *hero.sweep.as_deref()?,
        })
    }

    /// До удаления арены из Fleet. Пока идёт залп, видны только дошедшие удары.
    pub fn volley_hits(&self) -> &[VolleyHit] {
        &self.visible.volley.hits
    }

    /// Итог начального залпа после эффектов шага в порядке целей плана,
    /// включая выбывших. До его завершения — None.
    pub fn volley_remaining(&self) -> Option<&[Remaining]> {
        self.visible.volley.remaining.as_deref()
    }
}
