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
    Mend,
}

impl Secondary {
    const ALL: [Self; 5] = [
        Self::Sweep,
        Self::BraceHit,
        Self::Cover,
        Self::Sunder,
        Self::Mend,
    ];

    pub(super) fn code(self) -> u8 {
        self as u8 + 2
    }

    pub(super) fn available(self, group: bool, wounded: bool) -> bool {
        match self {
            Self::Sweep | Self::Cover => group,
            Self::BraceHit => true,
            Self::Sunder => !group,
            Self::Mend => wounded,
        }
    }
}

#[derive(Clone, Copy, PartialEq, Eq)]
pub(super) enum Active {
    Power,
    Skill(Secondary),
}

impl Active {
    pub(super) fn from_code(code: u8) -> Option<Self> {
        if code == 1 {
            return Some(Self::Power);
        }
        Secondary::ALL
            .get(usize::from(code.checked_sub(2)?))
            .copied()
            .map(Self::Skill)
    }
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
    Medic,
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
#[serde(try_from = "SavedBuild")]
pub struct Build {
    #[serde(with = "hero_id")]
    pub hero_id: HeroId,
    pub secondary: Option<Secondary>,
    pub passive: Option<Passive>,
    pub branch: Option<Branch>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub belt: Option<[u8; 5]>,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct SavedBuild {
    #[serde(with = "hero_id")]
    hero_id: HeroId,
    secondary: Option<Secondary>,
    passive: Option<Passive>,
    branch: Option<Branch>,
    #[serde(default, deserialize_with = "read_belt")]
    belt: Option<[u8; 5]>,
}

// Пропущенное поле — прежний формат. Явный null не должен возвращать усиление.
pub(super) fn read_belt<'de, D: serde::Deserializer<'de>>(
    d: D,
) -> Result<Option<[u8; 5]>, D::Error> {
    <[u8; 5]>::deserialize(d).map(Some)
}

impl TryFrom<SavedBuild> for Build {
    type Error = &'static str;

    fn try_from(saved: SavedBuild) -> Result<Self, Self::Error> {
        let build = Self {
            hero_id: saved.hero_id,
            secondary: saved.secondary,
            passive: saved.passive,
            branch: saved.branch,
            belt: saved.belt,
        };
        build.validate()?;
        Ok(build)
    }
}

impl Build {
    pub fn from_selection(hero_id: HeroId, selection: loadout::Selection) -> Self {
        Self {
            belt: selection.belt,
            ..Self::from_ids(hero_id, selection.ids())
        }
    }

    pub(super) fn from_slots(hero_id: HeroId, slots: [u8; 5]) -> Result<Self, &'static str> {
        let selected = loadout::Selection::default().with_slots(slots)?;
        if selected.belt.is_none() {
            return Err("Для прежнего набора не нужны дополнительные места.");
        }
        Ok(Self::from_selection(hero_id, selected))
    }

    // В точке и в новом плане проекции должны совпадать с порядком мест.
    // Доступность изученных навыков по-прежнему проверяет кампания.
    pub(super) fn validate(self) -> Result<(), &'static str> {
        if let Some(slots) = self.belt {
            let projected = Self::from_slots(self.hero_id, slots)?;
            if self.secondary != projected.secondary || self.passive != projected.passive {
                return Err("Места не соответствуют набору героя.");
            }
        }
        Ok(())
    }

    // Внешние числа проверяет Selection::from_ids при чтении кампании.
    // Арена получает только ID подтверждённых ячеек.
    pub(super) fn from_ids(hero_id: HeroId, [active, passive, branch]: [u8; 3]) -> Self {
        fn pick<T: Copy, const N: usize>(id: u8, options: [T; N]) -> Option<T> {
            options.get(usize::from(id.checked_sub(1)?)).copied()
        }
        Self {
            hero_id,
            belt: None,
            secondary: pick(active, Secondary::ALL),
            passive: pick(
                passive,
                [
                    Passive::Momentum,
                    Passive::Vigor,
                    Passive::FormationGuard,
                    Passive::Focus,
                ],
            ),
            branch: pick(
                branch,
                [
                    Branch::Assault,
                    Branch::Defense,
                    Branch::Warden,
                    Branch::Breaker,
                    Branch::Medic,
                ],
            ),
        }
    }

    pub fn has_secondary(self, skill: Secondary) -> bool {
        self.belt.map_or(self.secondary == Some(skill), |slots| {
            slots.contains(&skill.code())
        })
    }

    pub fn has_passive(self, skill: Passive) -> bool {
        self.belt.map_or(self.passive == Some(skill), |slots| {
            slots.contains(&(skill as u8 + 7))
        })
    }

    pub fn has_power(self) -> bool {
        self.belt.is_none_or(|slots| slots.contains(&1))
    }

    pub(super) fn actions(self) -> impl Iterator<Item = Active> {
        self.belt
            .unwrap_or([1, self.secondary.map_or(0, Secondary::code), 0, 0, 0])
            .into_iter()
            .filter_map(Active::from_code)
    }

    pub(super) fn opens_with_power(self, group: bool) -> bool {
        self.actions().find(|action| match action {
            Active::Power => true,
            Active::Skill(skill) => skill.available(group, false),
        }) == Some(Active::Power)
    }

    pub(super) fn health_bonus(self) -> u32 {
        if self.has_passive(Passive::Vigor) {
            5
        } else {
            0
        }
    }

    pub(super) fn damage(self, stats: &Stats, alive: usize, shielded: bool) -> u32 {
        let bonus = match alive {
            2.. if self.has_passive(Passive::Momentum) => 1,
            1 if self.has_passive(Passive::Focus) => 2,
            _ => 0,
        };
        stats.basic(alive, shielded).saturating_add(bonus)
    }
}

#[derive(Default, Clone, Copy)]
pub(super) struct Brace {
    pub tick: u64,
    pub(super) action_id: u64,
    pub remaining: u8,
    credited: bool,
}

impl Brace {
    pub fn start(&mut self, action_id: u64, defense: bool, credited: bool) {
        *self = Self {
            tick: 0,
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

pub(super) fn sweep_damage(primary: u32, build: Option<Build>) -> u32 {
    if build.is_some_and(|b| b.branch == Some(Branch::Assault)) {
        primary
    } else {
        primary / 2
    }
}
