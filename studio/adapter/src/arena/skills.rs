//! За доступность выбранных ячеек отвечает кампания. При отправке их значения
//! фиксируются за героем на весь зал, включая перезаход в середине замаха.
use super::{Stats, Target, Uses, Value};
use guild_systems::{ids::HeroId, loadouts::skills as loadout};
use serde::{Deserialize, Serialize};

pub const BUILD_RULES: u8 = 3;
pub(super) const SECONDARY_TICKS: u64 = 90;

#[derive(Clone, Copy, Debug, Eq, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum Secondary {
    Sweep,
    BraceHit,
    Cover,
    Sunder,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum Passive {
    Momentum,
    Vigor,
    FormationGuard,
    Focus,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum Branch {
    Assault,
    Defense,
    Warden,
    Breaker,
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
        // Ячейки каталога идут в порядке ID 1–4. До регистрации второй пары
        // в домене доступны лишь первые два элемента каждой таблицы.
        const SECONDARY: [Secondary; 4] = [
            Secondary::Sweep,
            Secondary::BraceHit,
            Secondary::Cover,
            Secondary::Sunder,
        ];
        const PASSIVE: [Passive; 4] = [
            Passive::Momentum,
            Passive::Vigor,
            Passive::FormationGuard,
            Passive::Focus,
        ];
        const BRANCH: [Branch; 4] = [
            Branch::Assault,
            Branch::Defense,
            Branch::Warden,
            Branch::Breaker,
        ];
        const FIRST_ACTIVE: usize = loadout::Secondary::Sweep as usize;
        const FIRST_PASSIVE: usize = loadout::Passive::Momentum as usize;
        const FIRST_BRANCH: usize = loadout::Branch::Assault as usize;
        const {
            assert!(loadout::Secondary::BraceHit as usize == FIRST_ACTIVE + 1);
            assert!(loadout::Passive::Vigor as usize == FIRST_PASSIVE + 1);
            assert!(loadout::Branch::Defense as usize == FIRST_BRANCH + 1);
        }
        Self {
            hero_id,
            secondary: selection
                .secondary
                .map(|v| SECONDARY[v as usize - FIRST_ACTIVE]),
            passive: selection
                .passive
                .map(|v| PASSIVE[v as usize - FIRST_PASSIVE]),
            branch: selection.branch.map(|v| BRANCH[v as usize - FIRST_BRANCH]),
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
        let bonus = match self.passive {
            Some(Passive::Momentum) if alive >= 2 => 1,
            Some(Passive::Focus) if alive == 1 => 2,
            _ => 0,
        };
        stats.basic(alive, shielded).saturating_add(bonus)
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
        if !event.is_null() {
            event["brace_action_id"] = self.action_id.into();
            event["brace_blocked"] = blocked.into();
        }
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
