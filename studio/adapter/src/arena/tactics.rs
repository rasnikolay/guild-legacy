//! Правила 6. Решение противника фиксируется в начале замаха. Потеря щита
//! меняет следующий выбор, но не силу или цель уже объявленного удара.
use super::*;
use guild_systems::room::{self, Impact, ThreatReport};
use std::cmp::Reverse;

pub const TACTICS_RULES: u8 = 6;

#[derive(Clone, Copy, PartialEq, Eq, serde::Serialize)]
#[serde(into = "&'static str")]
pub(super) enum Threat {
    Pressure,
    Flank,
    Heavy,
}

impl From<Threat> for &'static str {
    fn from(threat: Threat) -> Self {
        match threat {
            Threat::Pressure => "pressure",
            Threat::Flank => "flank",
            Threat::Heavy => "heavy",
        }
    }
}

#[derive(Clone, Copy)]
pub(super) struct Intent {
    pub threat: Threat,
    pub phase: &'static str,
    pub damage: u32,
}

impl Foe {
    pub(super) fn phase(&self) -> &'static str {
        let late = if self.max_shield > 0 {
            self.health.shield == 0
        } else {
            self.health.hp <= self.base.hp / 2
        };
        if late { "last_stand" } else { "opening" }
    }

    pub(super) fn intent(&self, solo: bool) -> Intent {
        let phase = self.phase();
        let threat = match (solo, self.base.id % 3, phase) {
            (true, _, "opening") | (false, 2, "opening") | (false, 1, "last_stand") => {
                Threat::Heavy
            }
            (false, 0, "opening") | (false, 2, "last_stand") => Threat::Flank,
            _ => Threat::Pressure,
        };
        self.attack_intent(threat)
    }

    pub(super) fn attack_intent(&self, threat: Threat) -> Intent {
        let phase = self.phase();
        let damage = self
            .base
            .damage
            .saturating_add(if threat == Threat::Heavy { 2 } else { 0 });
        Intent {
            threat,
            phase,
            damage,
        }
    }
}

impl Intent {
    pub(super) const HEAVY_TICKS: u64 = WINDUP_TICKS + 12;
    pub(super) const FLANK_TICKS: u64 = WINDUP_TICKS + 4;

    pub fn duration(self) -> u64 {
        match self.threat {
            Threat::Pressure => WINDUP_TICKS,
            Threat::Flank => Self::FLANK_TICKS,
            Threat::Heavy => Self::HEAVY_TICKS,
        }
    }

    pub fn victim(self, heroes: &[Member]) -> u32 {
        let living = heroes.iter().filter(|h| h.hero.hp != 0);
        let target = match self.threat {
            Threat::Pressure => living.min_by_key(|h| (h.slot, h.actor)),
            Threat::Heavy => living.min_by_key(|h| (Reverse(h.hero.hp), h.slot, h.actor)),
            Threat::Flank => living.min_by_key(|h| (h.slot < 2, h.hero.hp, h.slot, h.actor)),
        };
        target.expect("встреча продолжается").actor
    }
}

// Перехватываем только замах, который ещё можно сорвать собственным контактом.
// При равной силе выбираем ближайший контакт и затем устойчивый номер цели.
pub(super) fn intercept(clocks: &[Clock], tick: u64) -> Option<u32> {
    intercept_at(
        tick,
        clocks
            .iter()
            .filter_map(Clock::pending)
            .filter_map(|a| Some((a.actor, a.contact, a.intent?))),
    )
}

pub(super) fn intercept_at(
    tick: u64,
    pending: impl Iterator<Item = (u32, u64, Intent)>,
) -> Option<u32> {
    pending
        .filter_map(|(actor, contact, intent)| {
            (intent.threat == Threat::Heavy && contact > tick + WINDUP_TICKS).then_some((
                Reverse(intent.damage),
                contact,
                actor,
            ))
        })
        .min()
        .map(|(_, _, actor)| actor)
}

// Сводка принадлежит конкретной жертве. Прерванный удар не причисляется
// к блокам, а избыток смертельного урона не попадает в потерю HP.
#[derive(Clone, Copy, Default, serde::Serialize)]
struct Totals {
    contacts: u32,
    hp_loss: u32,
    blocked: u32,
    interrupted: u32,
}

#[derive(Clone, Copy, serde::Serialize)]
struct Fatal {
    actor_id: u32,
    action_id: u64,
    tick: u64,
    threat: Threat,
    phase: &'static str,
}

#[derive(Clone, Default, serde::Serialize)]
pub(super) struct Evidence {
    pressure: Totals,
    flank: Totals,
    heavy: Totals,
    fatal: Option<Fatal>,
}

impl Evidence {
    fn totals(&mut self, threat: Threat) -> &mut Totals {
        match threat {
            Threat::Pressure => &mut self.pressure,
            Threat::Flank => &mut self.flank,
            Threat::Heavy => &mut self.heavy,
        }
    }

    pub fn heavy_interrupted(&self) -> bool {
        self.heavy.interrupted > 0
    }

    pub fn interrupted(&mut self, intent: Intent) {
        self.totals(intent.threat).interrupted += 1;
    }

    pub fn contact(
        &mut self,
        action: &Action,
        intent: Intent,
        hit: &guild_systems::stats::Contact,
        blocked: u32,
    ) {
        let row = self.totals(intent.threat);
        row.contacts += 1;
        row.hp_loss += hit.hp_loss;
        row.blocked += blocked;
        if hit.hp_loss != 0 && hit.remaining.hp == 0 {
            self.fatal = Some(Fatal {
                actor_id: action.actor,
                action_id: action.id,
                tick: action.contact,
                threat: intent.threat,
                phase: intent.phase,
            });
        }
    }
}

impl From<Totals> for Impact {
    fn from(row: Totals) -> Self {
        Self {
            contacts: row.contacts,
            hp_loss: row.hp_loss,
            blocked: row.blocked,
            interrupted: row.interrupted,
        }
    }
}

impl Arena {
    /// Порядок совпадает с member_reports. Для прежних правил сводки нет.
    pub fn threat_reports(&self) -> Vec<ThreatReport> {
        if !self.plan.tactical() || self.result().is_none() {
            return Vec::new();
        }
        self.visible
            .heroes
            .iter()
            .map(|hero| {
                let e = &hero.evidence;
                ThreatReport {
                    pressure: e.pressure.into(),
                    flank: e.flank.into(),
                    heavy: e.heavy.into(),
                    fatal: e.fatal.map(|hit| room::Fatal {
                        actor_id: hit.actor_id,
                        action_id: hit.action_id,
                        tick: hit.tick,
                        threat: <&str>::from(hit.threat).to_owned(),
                        phase: hit.phase.to_owned(),
                    }),
                }
            })
            .collect()
    }
}
