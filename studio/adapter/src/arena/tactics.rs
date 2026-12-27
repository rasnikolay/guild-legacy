//! Правила 6. Решение противника фиксируется в начале замаха. Потеря щита
//! меняет следующий выбор, но не силу или цель уже объявленного удара.
use super::*;
use std::cmp::Reverse;

pub const TACTICS_RULES: u8 = 6;

#[derive(Clone, Copy, PartialEq, Eq, serde::Serialize)]
#[serde(rename_all = "snake_case")]
pub(super) enum Threat {
    Pressure,
    Flank,
    Heavy,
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
    pub fn duration(self) -> u64 {
        match self.threat {
            Threat::Pressure => WINDUP_TICKS,
            Threat::Flank => WINDUP_TICKS + 4,
            Threat::Heavy => WINDUP_TICKS + 12,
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
    clocks
        .iter()
        .filter_map(Clock::pending)
        .filter_map(|a| {
            let intent = a.intent?;
            (intent.threat == Threat::Heavy && a.contact > tick + WINDUP_TICKS).then_some((
                Reverse(intent.damage),
                a.contact,
                a.actor,
            ))
        })
        .min()
        .map(|(_, _, actor)| actor)
}
