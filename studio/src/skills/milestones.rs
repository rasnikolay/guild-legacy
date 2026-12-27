//! Текущая цена, без записи в профиль. Прежняя выдача и частота полезных
//! контактов не дают оснований обещать число походов до личного рубежа.
use super::{Amount, HeroId, Mode, Secondary, State, focus::Research};
use crate::{
    drops::atlas_data,
    forge,
    formation::Formation,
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

/// Передаётся только для отмеченной серии. На границе цикла у неё уже
/// может не быть активного похода, поэтому состав передаёт владелец серии.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct Goal {
    pub hero: HeroId,
    pub milestone: Milestone,
}

impl Progress {
    pub fn admission_reason(self, m: Milestone) -> Option<&'static str> {
        if self.reached(m) {
            Some("Личный рубеж уже достигнут.")
        } else if !self.cover && self.uses < m.uses() {
            Some("Выберите «Прикрытие» для личного зачёта.")
        } else {
            None
        }
    }
}
impl Goal {
    fn progress(self, s: &State, formation: &Formation) -> Result<Progress, &'static str> {
        if !formation.participants().any(|id| id == self.hero) {
            return Err("Выбранного героя нет в этом отряде.");
        }
        Progress::read(s, self.hero)
    }
    /// Проверка нового выбора. Занятость и допуск самой серии проверяет отправка.
    pub fn admit(self, s: &State, formation: &Formation) -> Result<(), &'static str> {
        let progress = self.progress(s, formation)?;
        if let Some(reason) = progress.admission_reason(self.milestone) {
            return Err(reason);
        }
        if progress.uses < self.milestone.uses()
            && (!s.skills.training || !s.skills.schools.nodes[0])
        {
            return Err("Сначала откройте школу Стража.");
        }
        Ok(())
    }
    /// Проверка после расчёта. Не вызываем admit повторно для достигнутой цели.
    pub fn reached(self, s: &State, formation: &Formation) -> Result<bool, &'static str> {
        Ok(self.progress(s, formation)?.reached(self.milestone))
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

#[cfg(test)]
mod goal {
    use super::*;
    use crate::{
        campaign::{Command, FOUNDER},
        formation::Roster,
        roster::company::Change,
        skills::Selection,
        treasury::Treasury,
    };
    fn solo(hero: HeroId) -> Formation {
        Formation::restore(
            [Some(hero), None, None, None, None],
            Roster {
                available: &[hero],
                limit: 1,
            },
        )
        .unwrap()
    }
    fn state() -> State {
        let mut s = State::new(std::num::NonZeroU128::MIN, "test", "Г", "А").unwrap();
        s.skills.training = true;
        s.skills.schools.nodes[0] = true;
        s.loadouts[0].set_selection(Selection::from_ids([3, 0, 0]).unwrap());
        s
    }
    fn goal(milestone: Milestone) -> Goal {
        Goal {
            hero: FOUNDER,
            milestone,
        }
    }
    #[test]
    fn рубеж_должен_требовать_оба_личных_условия_даже_при_полной_казне() {
        let f = solo(FOUNDER);
        for m in Milestone::ALL {
            let g = goal(m);
            let mut s = state();
            s.progress
                .gain_experience((m.level() - 1) * 100 - 1)
                .unwrap();
            s.skills.schools.uses_by_hero.insert(FOUNDER, [m.uses(), 0]);
            s.loadouts[0].set_selection(Selection::default());
            s.treasury = Treasury::from_validated(
                Amount {
                    gold: 215,
                    metal: 29,
                },
                40,
            );
            g.admit(&s, &f).unwrap();
            assert!(!g.reached(&s, &f).unwrap());
            s.progress.gain_experience(1).unwrap();
            s.treasury = Treasury::from_validated(Amount::default(), 40);
            let before = s.clone();
            assert!(g.reached(&s, &f).unwrap());
            assert!(g.admit(&s, &f).is_err());
            assert_eq!(s, before);
        }
    }
    #[test]
    fn нулевой_контакт_и_повтор_не_должны_закрывать_рубеж() {
        let g = goal(Milestone::Rally);
        let f = solo(FOUNDER);
        let mut s = state();
        s.progress.gain_experience(600).unwrap();
        s.skills.schools.uses_by_hero.insert(FOUNDER, [23, 0]);
        let selected = s.loadouts[0].selection();
        g.admit(&s, &f).unwrap();
        for (room, n, accepted) in [(1, 0, true), (1, 1, false), (2, 1, true)] {
            assert_eq!(
                s.skills
                    .credit_with_schools(FOUNDER, 10, room, [0; 4], [n, 0], selected)
                    .unwrap(),
                accepted
            );
            assert_eq!(g.reached(&s, &f).unwrap(), room == 2);
        }
        assert_eq!(s.skills.schools.uses(FOUNDER), [24, 0]);
    }
    #[test]
    fn чужой_отряд_не_должен_получить_отметку_или_чужой_результат() {
        let other = HeroId::new(2).unwrap();
        let s = State::new(std::num::NonZeroU128::MIN, "test", "Г", "А").unwrap();
        let mut s = s
            .apply(s.revision, Command::Company(Change::Join(other)))
            .unwrap()
            .unwrap();
        s.skills.training = true;
        s.skills.schools.nodes[0] = true;
        let selected = Selection::from_ids([3, 0, 0]).unwrap();
        for sets in &mut s.loadouts {
            sets.set_selection(selected)
        }
        let first = goal(Milestone::Warden);
        let second = Goal {
            hero: other,
            ..first
        };
        assert!(first.admit(&s, &solo(other)).is_err());
        second.admit(&s, &solo(other)).unwrap();
        s.progress.gain_experience(400).unwrap();
        s.skills.schools.uses_by_hero.insert(FOUNDER, [12, 0]);
        assert!(first.reached(&s, &solo(FOUNDER)).unwrap());
        assert!(first.reached(&s, &solo(other)).is_err());
        assert!(!second.reached(&s, &solo(other)).unwrap());
    }
    #[test]
    fn невыбранный_приём_не_должен_обещать_рост_владения() {
        let mut s = state();
        s.loadouts[0].set_selection(Selection::default());
        assert!(goal(Milestone::Warden).admit(&s, &solo(FOUNDER)).is_err());
        for m in Milestone::ALL {
            assert_eq!(Milestone::parse(m.id()), Some(m))
        }
        assert_eq!(Milestone::parse("cover"), None);
    }
}
