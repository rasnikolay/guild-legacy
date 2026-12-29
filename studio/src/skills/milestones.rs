//! Текущая цена, без записи в профиль. Прежняя выдача и частота полезных
//! контактов не дают оснований обещать число походов до личного рубежа.
use super::{Action, Amount, Branch, HeroId, Mode, Secondary, State, focus::Research};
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
    Breaker,
    Relay,
    Medic,
    Assault,
    Defense,
}
impl Milestone {
    pub const ALL: [Self; 7] = [
        Self::Warden,
        Self::Rally,
        Self::Breaker,
        Self::Relay,
        Self::Medic,
        Self::Assault,
        Self::Defense,
    ];
    pub fn branch(self) -> Branch {
        match self {
            Self::Warden | Self::Rally => Branch::Warden,
            Self::Breaker | Self::Relay => Branch::Breaker,
            Self::Medic => Branch::Medic,
            Self::Assault => Branch::Assault,
            Self::Defense => Branch::Defense,
        }
    }
    pub fn secondary(self) -> Secondary {
        match self.branch() {
            Branch::Warden => Secondary::Cover,
            Branch::Breaker => Secondary::Sunder,
            Branch::Medic => Secondary::Mend,
            Branch::Assault => Secondary::Sweep,
            Branch::Defense => Secondary::BraceHit,
        }
    }
    pub fn mode(self) -> Option<Mode> {
        match self {
            Self::Relay => Some(Mode::Relay),
            Self::Rally => Some(Mode::Rally),
            _ => None,
        }
    }
    pub fn studies(self) -> &'static [Research] {
        use Research::*;
        match self {
            Self::Rally => &STUDIES,
            Self::Relay => &[Training, Breach, GuildDrill, Finish, Joint],
            Self::Warden => &[Training, Watch, GuildDrill],
            Self::Breaker => &[Training, Breach, GuildDrill],
            Self::Medic => &[Training, Infirmary, GuildDrill],
            Self::Assault | Self::Defense => &[Training, GuildDrill],
        }
    }
    pub const fn id(self) -> &'static str {
        match self {
            Self::Warden => "warden",
            Self::Rally => "rally",
            Self::Breaker => "breaker",
            Self::Relay => "relay",
            Self::Medic => "medic",
            Self::Assault => "assault",
            Self::Defense => "defense",
        }
    }
    pub fn parse(id: &str) -> Option<Self> {
        Self::ALL.into_iter().find(|m| m.id() == id)
    }
    pub const fn level(self) -> u64 {
        match self {
            Self::Rally | Self::Relay => 7,
            _ => super::LEVEL,
        }
    }
    pub const fn uses(self) -> u64 {
        match self {
            Self::Rally | Self::Relay => 24,
            _ => super::REQUIRED,
        }
    }
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct Progress {
    pub level: u64,
    pub uses: u64,
    pub cover: bool,
    pub selected: bool,
    pub in_reserve: bool,
    skill: Secondary,
    experience: u64,
}
impl Progress {
    pub fn read(s: &State, hero: HeroId) -> Result<Self, &'static str> {
        Self::for_goal(s, hero, Milestone::Rally)
    }
    pub fn for_goal(s: &State, hero: HeroId, m: Milestone) -> Result<Self, &'static str> {
        let progress = s.roster()?.hero(hero).map_err(|_| super::STALE)?.progress;
        let sets = s
            .loadouts
            .iter()
            .find(|set| set.owner() == hero)
            .ok_or(super::STALE)?;
        let selection = sets.selection();
        Ok(Self {
            level: progress.level(),
            experience: progress.total_experience(),
            skill: m.secondary(),
            uses: s.skills.branch_mastery(hero, m.branch()),
            selected: selection.has_secondary(m.secondary()),
            in_reserve: sets.reserve() == Some(m.secondary()),
            cover: selection.has_secondary(Secondary::Cover),
        })
    }
    /// Остаток по текущему герою, независимо от начислений конкретного похода.
    pub fn missing_xp(self, m: Milestone) -> Option<u64> {
        m.level()
            .checked_sub(1)?
            .checked_mul(crate::growth::EXPERIENCE_PER_LEVEL)
            .map(|threshold| threshold.saturating_sub(self.experience))
    }
    pub fn reached(self, m: Milestone) -> bool {
        self.skill == m.secondary() && self.level >= m.level() && self.uses >= m.uses()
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
        if self.skill != m.secondary() {
            Some(super::STALE)
        } else if self.reached(m) {
            Some("Личный рубеж уже достигнут.")
        } else if !self.selected && !self.in_reserve && self.uses < m.uses() {
            Some(match m.secondary() {
                Secondary::Cover => "Выберите «Прикрытие» для личного зачёта.",
                Secondary::Sunder => "Выберите «Пробой» для личного зачёта.",
                Secondary::Mend => "Выберите «Лечение» для личного зачёта.",
                Secondary::Sweep => "Выберите «Размах» для личного зачёта.",
                Secondary::BraceHit => "Выберите «Защитный удар» для личного зачёта.",
            })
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
        Progress::for_goal(s, self.hero, self.milestone)
    }
    /// Проверка нового выбора. Занятость и допуск самой серии проверяет отправка.
    pub fn admit(self, s: &State, formation: &Formation) -> Result<(), &'static str> {
        let progress = self.progress(s, formation)?;
        if let Some(reason) = progress.admission_reason(self.milestone) {
            return Err(reason);
        }
        if progress.uses < self.milestone.uses() && !s.skills.training {
            return Err("Сначала откройте тренировку.");
        }
        if progress.uses < self.milestone.uses()
            && let Some(reason) = Action::Secondary(self.milestone.secondary())
                .requires()
                .unmet(&s.skills)
        {
            return Err(match reason {
                Research::Watch => "Сначала откройте школу Стража.",
                Research::Breach => "Сначала откройте школу Пробойника.",
                Research::Infirmary => "Сначала откройте лазарет.",
                _ => "Сначала откройте тренировку.",
            });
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
pub struct Path<const N: usize = 2> {
    pub progress: Progress,
    pub parts: [Part; N],
    pub study_cost: Amount,
    pub gear_cost: Amount,
    pub cost: Amount,
    pub have: Amount,
    pub missing: Amount,
}
impl Path {
    pub fn read(s: &State, hero: HeroId) -> Result<Self, &'static str> {
        Self::specialization(s, hero, Milestone::Rally)
    }
    pub fn specialization(s: &State, hero: HeroId, m: Milestone) -> Result<Self, &'static str> {
        let (_, [first, second], _) = m.mode().ok_or(super::STALE)?.requirements();
        Self::calculate(
            s,
            hero,
            m,
            [Part::find(s, hero, first)?, Part::find(s, hero, second)?],
        )
    }
}
impl Path<0> {
    pub fn branch(s: &State, hero: HeroId, m: Milestone) -> Result<Self, &'static str> {
        if m.mode().is_some() {
            return Err(super::STALE);
        }
        Self::calculate(s, hero, m, [])
    }
}
impl<const N: usize> Path<N> {
    fn calculate(
        s: &State,
        hero: HeroId,
        m: Milestone,
        parts: [Part; N],
    ) -> Result<Self, &'static str> {
        let progress = Progress::for_goal(s, hero, m)?;
        let mut study_cost = Amount::default();
        for &node in m.studies() {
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
        for m in [Milestone::Warden, Milestone::Rally] {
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

    #[test]
    fn лечение_должно_считать_личное_владение_при_общей_нехватке() {
        use crate::skills::Healing;
        let other = HeroId::new(2).unwrap();
        let s = State::new(std::num::NonZeroU128::MIN, "test", "Г", "А").unwrap();
        let mut s = s
            .apply(s.revision, Command::Company(Change::Join(other)))
            .unwrap()
            .unwrap();
        s.skills.training = true;
        s.skills.support.infirmary = true;
        s.progress.gain_experience(400).unwrap();
        s.trails.company.companions[0]
            .progress
            .gain_experience(400)
            .unwrap();
        s.treasury = Treasury::from_validated(Amount { gold: 60, metal: 5 }, 5);
        for (hero, n) in [(FOUNDER, 11), (other, 12)] {
            s.skills
                .support
                .by_hero
                .insert(hero, Healing::from_counts([3 * n, 100, n, n]));
            s.loadouts
                .iter_mut()
                .find(|x| x.owner() == hero)
                .unwrap()
                .set_selection(Selection::from_ids([5, 0, 0]).unwrap());
        }
        let before = s.clone();
        for hero in [FOUNDER, other] {
            let g = Goal {
                hero,
                milestone: Milestone::Medic,
            };
            let p = Path::branch(&s, hero, g.milestone).unwrap();
            assert_eq!(p.cost, Research::GuildDrill.cost());
            assert_eq!(p.missing, Amount { gold: 0, metal: 1 });
            assert_eq!(g.reached(&s, &solo(hero)).unwrap(), hero == other);
            assert_eq!(g.admit(&s, &solo(hero)).is_ok(), hero == FOUNDER);
        }
        assert_eq!(s, before);
    }

    #[test]
    fn эстафета_должна_учесть_только_пробой_и_свои_части() {
        let mut s = state();
        s.skills.training = false;
        s.skills.schools.nodes = [false, false];
        s.loadouts[0].set_selection(Selection::default());
        let g = goal(Milestone::Relay);
        let path = || Path::specialization(&s, FOUNDER, g.milestone).unwrap();
        assert_eq!(
            path().cost,
            Amount {
                gold: 221,
                metal: 28
            }
        );
        assert_eq!(path().parts.map(|p| p.slot), [Slot::Blade, Slot::Gloves]);
        s.skills.training = true;
        s.skills.guild_drill = true;
        s.skills.schools.nodes = [true, true];
        s.skills.studies = [true, false, true];
        s.skills.schools.uses_by_hero.insert(FOUNDER, [24, 23]);
        s.progress.gain_experience(600).unwrap();
        let f = solo(FOUNDER);
        assert!(g.admit(&s, &f).is_err());
        s.loadouts[0].set_selection(Selection::from_ids([4, 0, 0]).unwrap());
        g.admit(&s, &f).unwrap();
        assert!(!g.reached(&s, &f).unwrap());
        assert_eq!(
            Path::specialization(&s, FOUNDER, g.milestone)
                .unwrap()
                .study_cost,
            Research::Finish.cost()
        );
        s.skills.schools.uses_by_hero.insert(FOUNDER, [24, 24]);
        assert!(g.reached(&s, &f).unwrap());
    }

    #[test]
    fn прикрытие_на_втором_месте_должно_учитываться_в_предупреждении() {
        let mut s = state();
        let selection = Selection::default().with_slots([1, 2, 4, 0, 0]).unwrap();
        s.loadouts[0].set_selection(selection);
        let progress = Progress::read(&s, FOUNDER).unwrap();
        assert!(progress.cover && progress.selected);
        assert!(!progress.in_reserve);
        assert_eq!(s.loadouts[0].selection().secondary, Some(Secondary::Sweep));
    }

    #[test]
    fn резерв_должен_давать_допуск_только_к_своему_приёму() {
        let mut s = state();
        s.progress.gain_experience(400).unwrap();
        s.loadouts[0].set_selection(Selection::from_ids([1, 0, 0]).unwrap());
        let f = solo(FOUNDER);
        let defense = goal(Milestone::Defense);
        assert!(defense.admit(&s, &f).is_err());
        s.loadouts[0].restore_reserves([2, 0, 0]).unwrap();
        defense.admit(&s, &f).unwrap();
        s.skills.heroes.entry(FOUNDER).or_default().mastery = [0, 0, 12, 11];
        assert!(goal(Milestone::Assault).reached(&s, &f).unwrap());
        assert!(!defense.reached(&s, &f).unwrap());
        assert!(goal(Milestone::Breaker).admit(&s, &f).is_err());
    }
}
