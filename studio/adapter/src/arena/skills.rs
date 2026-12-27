//! За доступность выбранных ячеек отвечает кампания. При отправке их значения
//! фиксируются за героем на весь зал, включая перезаход в середине замаха.
use super::{Move, Snapshot, Stats, Target, Uses, Value};
use guild_systems::{ids::HeroId, loadouts::skills as loadout};
use serde::{Deserialize, Serialize};

pub const BUILD_RULES: u8 = 3;
pub(super) const SECONDARY_TICKS: u64 = 90;

#[derive(Clone, Copy, Debug, Eq, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum Secondary {
    Sweep,
    BraceHit,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum Passive {
    Momentum,
    Vigor,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum Branch {
    Assault,
    Defense,
}

pub(super) mod hero_id {
    use super::*;
    pub fn serialize<S: serde::Serializer>(hero: &HeroId, s: S) -> Result<S::Ok, S::Error> {
        s.serialize_u64(hero.get())
    }
    pub fn deserialize<'de, D: serde::Deserializer<'de>>(d: D) -> Result<HeroId, D::Error> {
        HeroId::new(u64::deserialize(d)?).ok_or_else(|| serde::de::Error::custom("Нет героя"))
    }
}

#[derive(Clone, Copy, Debug, Eq, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Build {
    #[serde(with = "hero_id")]
    pub hero_id: HeroId,
    pub secondary: Option<Secondary>,
    pub passive: Option<Passive>,
    pub branch: Option<Branch>,
}

impl Build {
    pub fn from_selection(hero_id: HeroId, selection: loadout::Selection) -> Self {
        Self {
            hero_id,
            secondary: selection.secondary.map(|skill| match skill {
                loadout::Secondary::Sweep => Secondary::Sweep,
                loadout::Secondary::BraceHit => Secondary::BraceHit,
            }),
            passive: selection.passive.map(|skill| match skill {
                loadout::Passive::Momentum => Passive::Momentum,
                loadout::Passive::Vigor => Passive::Vigor,
            }),
            branch: selection.branch.map(|branch| match branch {
                loadout::Branch::Assault => Branch::Assault,
                loadout::Branch::Defense => Branch::Defense,
            }),
        }
    }

    pub(super) fn health_bonus(self) -> u32 {
        if self.passive == Some(Passive::Vigor) {
            5
        } else {
            0
        }
    }

    pub(super) fn damage(self, stats: &Stats, alive: usize, shielded: bool) -> u32 {
        stats.basic(alive, shielded).saturating_add(u32::from(
            alive >= 2 && self.passive == Some(Passive::Momentum),
        ))
    }

    pub(super) fn secondary_attack(self, state: &Snapshot, tick: u64) -> Option<(Move, Vec<u32>)> {
        if tick < state.secondary_until {
            return None;
        }
        let primary = state.selected;
        match self.secondary? {
            Secondary::Sweep => {
                let other = state.alive().find(|f| f.base.id != primary)?;
                Some((Move::Sweep, vec![primary, other.base.id]))
            }
            Secondary::BraceHit => Some((Move::BraceHit, vec![primary])),
        }
    }
}

#[derive(Default, Clone, Copy)]
pub(super) struct Brace {
    action_id: u64,
    pub remaining: u8,
    credited: bool,
}

impl Brace {
    pub fn start(&mut self, action_id: u64, defense: bool, credited: bool) {
        *self = Self {
            action_id,
            remaining: if defense { 2 } else { 1 },
            credited,
        };
    }

    pub fn absorb(&mut self, incoming: u32, uses: &mut Uses, event: &mut Value) -> u32 {
        if self.remaining == 0 || incoming == 0 {
            return 0;
        }
        self.remaining -= 1;
        let blocked = incoming.min(2);
        event["brace_action_id"] = self.action_id.into();
        event["brace_blocked"] = blocked.into();
        if !self.credited {
            uses.brace_hit += 1;
            self.credited = true;
        }
        blocked
    }
}

// Для лечения учитывается восстановленное здоровье, а не номинальная сила.
pub(super) fn useful_change(before: Target, after: Target) -> bool {
    before.hp != after.hp || after.shield < before.shield
}
