//! Текущая цена, без записи в профиль. Прежняя выдача и частота полезных
//! контактов не дают оснований обещать число походов до личного рубежа.
use super::{Amount, HeroId, Mode, Secondary, State, focus::Research};
use crate::{
    drops::atlas_data,
    forge,
    inventory::{Item, Slot},
};

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Milestone {
    Warden,
    Rally,
}
impl Milestone {
    pub const ALL: [Self; 2] = [Self::Warden, Self::Rally];
    pub const fn id(self) -> &'static str {
        match self {
            Self::Warden => "warden",
            Self::Rally => "rally",
        }
    }
    pub fn parse(id: &str) -> Option<Self> {
        Self::ALL.into_iter().find(|m| m.id() == id)
    }
    pub const fn level(self) -> u64 {
        match self {
            Self::Warden => super::LEVEL,
            Self::Rally => 7,
        }
    }
    pub const fn uses(self) -> u64 {
        match self {
            Self::Warden => super::REQUIRED,
            Self::Rally => 24,
        }
    }
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct Progress {
    pub level: u64,
    pub uses: u64,
    pub cover: bool,
}
impl Progress {
    pub fn read(s: &State, hero: HeroId) -> Result<Self, &'static str> {
        let level = s
            .roster()?
            .hero(hero)
            .map_err(|_| super::STALE)?
            .progress
            .level();
        let selection = s
            .loadouts
            .iter()
            .find(|set| set.owner() == hero)
            .ok_or(super::STALE)?
            .selection();
        Ok(Self {
            level,
            uses: s.skills.schools.uses(hero)[0],
            cover: selection.secondary == Some(Secondary::Cover),
        })
    }
    pub fn reached(self, m: Milestone) -> bool {
        self.level >= m.level() && self.uses >= m.uses()
    }
}

pub const STUDIES: [Research; 5] = [
    Research::Training,
    Research::Watch,
    Research::GuildDrill,
    Research::Rescue,
    Research::Joint,
];

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct Part {
    pub slot: Slot,
    pub item: Option<Item>,
    pub equipped: bool,
    pub guaranteed_win: Option<u64>,
}
impl Part {
    pub fn needs_sharpening(self) -> bool {
        self.item.is_none_or(|item| item.level() == 0)
    }
    fn find(s: &State, hero: HeroId, slot: Slot) -> Result<Self, &'static str> {
        let worn = s.inventory.equipped(hero).ok_or(super::STALE)?.get(slot);
        // Не снимаем чужое. При равной заточке оставляем надетое.
        let item = worn
            .into_iter()
            .chain(s.inventory.storage())
            .filter(|x| x.slot() == slot)
            .min_by_key(|x| (x.level() == 0, Some(x.id()) != worn.map(Item::id), x.id()))
            .copied();
        let equipped = item.is_some() && item.as_ref() == worn;
        let mut guaranteed_win = None;
        if item.is_none() {
            let done = s.trails.completed(0, 0).ok_or(super::STALE)?;
            let key = atlas_data::latest(0, 0).ok_or(super::STALE)?;
            for n in done..atlas_data::INTRO_WINS {
                let pool = atlas_data::table(key, n).ok_or(super::STALE)?;
                if matches!(pool.entries(),[(spec,100)] if spec.def.slot()==slot) {
                    guaranteed_win = Some(n + 1);
                    break;
                }
            }
        }
        Ok(Self {
            slot,
            item,
            equipped,
            guaranteed_win,
        })
    }
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct Path {
    pub progress: Progress,
    pub parts: [Part; 2],
    pub study_cost: Amount,
    pub gear_cost: Amount,
    pub cost: Amount,
    pub have: Amount,
    pub missing: Amount,
}
impl Path {
    pub fn read(s: &State, hero: HeroId) -> Result<Self, &'static str> {
        let progress = Progress::read(s, hero)?;
        let (_, [chest, boots], _) = Mode::Rally.requirements();
        let parts = [Part::find(s, hero, chest)?, Part::find(s, hero, boots)?];
        let mut study_cost = Amount::default();
        for node in STUDIES {
            if !node.selected(&s.skills) {
                let cost = node.cost();
                study_cost.gold += cost.gold;
                study_cost.metal += cost.metal;
            }
        }
        let count = parts.iter().filter(|part| part.needs_sharpening()).count() as u64;
        let base = forge::first_pair_cost();
        let gear_cost = Amount {
            gold: base.gold / 2 * count,
            metal: base.metal / 2 * count,
        };
        let cost = Amount {
            gold: study_cost.gold + gear_cost.gold,
            metal: study_cost.metal + gear_cost.metal,
        };
        let have = s.treasury.balance();
        let missing = Amount {
            gold: cost.gold.saturating_sub(have.gold),
            metal: cost.metal.saturating_sub(have.metal),
        };
        Ok(Self {
            progress,
            parts,
            study_cost,
            gear_cost,
            cost,
            have,
            missing,
        })
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{campaign::FOUNDER, drops, ids::ItemId, treasury::Treasury};
    fn state() -> State {
        State::new(std::num::NonZeroU128::MIN, "test", "Г", "А").unwrap()
    }
    fn part(s: &mut State, n: u64) -> ItemId {
        s.inventory
            .issue(drops::for_win(std::num::NonZeroU64::new(n).unwrap()))
            .unwrap()
            .id
    }
    #[test]
    fn расчёт_должен_показать_полный_путь_и_будущие_гарантии() {
        let s = state();
        let p = Path::read(&s, FOUNDER).unwrap();
        assert_eq!(
            p.study_cost,
            Amount {
                gold: 209,
                metal: 25
            }
        );
        assert_eq!(
            p.cost,
            Amount {
                gold: 215,
                metal: 29
            }
        );
        assert_eq!(p.parts.map(|v| v.guaranteed_win), [Some(3), Some(5)]);
        let gold = |r| {
            atlas_data::reward(atlas_data::latest(r, 0).unwrap())
                .unwrap()
                .gold
        };
        assert_eq!(6 * gold(0) + 31 * gold(6), 216);
        assert_eq!(p.cost.metal - crate::treasury::FIRST_WIN_METAL, 27);
    }
    #[test]
    fn частичная_оплата_и_заточка_должны_уменьшить_остаток_один_раз() {
        let mut s = state();
        s.skills.training = true;
        s.skills.schools.nodes[0] = true;
        let chest = part(&mut s, 3);
        s.inventory.sharpen(chest).unwrap();
        part(&mut s, 5);
        s.treasury = Treasury::from_validated(
            Amount {
                gold: 188,
                metal: 21,
            },
            8,
        );
        let before = s.clone();
        let p = Path::read(&s, FOUNDER).unwrap();
        assert_eq!(
            p.cost,
            Amount {
                gold: 189,
                metal: 22
            }
        );
        assert_eq!(p.missing, Amount { gold: 1, metal: 1 });
        assert_eq!(p, Path::read(&s, FOUNDER).unwrap());
        assert_eq!(s, before);
    }
    #[test]
    fn чужая_заточка_и_прошлая_гарантия_не_должны_уменьшать_цену() {
        use crate::{campaign::Command, roster::company::Change};
        let mut s = state();
        let other = HeroId::new(2).unwrap();
        s = s
            .apply(s.revision, Command::Company(Change::Join(other)))
            .unwrap()
            .unwrap();
        let chest = part(&mut s, 3);
        s.inventory.sharpen(chest).unwrap();
        s.inventory.equip(other, chest).unwrap();
        s.trails
            .history
            .wins
            .insert(atlas_data::latest(0, 0).unwrap(), 6);
        let p = Path::read(&s, FOUNDER).unwrap();
        assert_eq!(p.gear_cost, forge::first_pair_cost());
        assert_eq!(p.parts[0].guaranteed_win, None);
        assert_eq!(
            Path::read(&s, other).unwrap().gear_cost,
            Amount { gold: 3, metal: 2 }
        );
    }
}
