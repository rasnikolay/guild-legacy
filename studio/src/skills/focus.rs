//! Цена и условия общие для оплаты, отчёта и остановки серии.
//! Занятость героя ограничивает действие, но не пополнение казны.
use super::{Action, Amount, Book, Branch, Passive, Secondary, State, Study};

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Research {
    Training,
    GuildDrill,
    Watch,
    Breach,
    Infirmary,
    Rescue,
    Finish,
    Joint,
    PairStudy,
}

#[derive(Clone, Copy, Debug, Default, Eq, PartialEq)]
pub struct Requires {
    pub all_of: &'static [Research],
    pub any_of: &'static [Research],
    pub first_win: bool,
    pub wins_any: &'static [(u8, u8)],
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct Status {
    pub selected: bool,
    pub ready: bool,
    pub funded: bool,
    pub cost: Amount,
    pub have: Amount,
    pub missing: Amount,
}

impl Research {
    pub const ALL: [Self; 9] = [
        Self::Training,
        Self::GuildDrill,
        Self::Watch,
        Self::Breach,
        Self::Infirmary,
        Self::Rescue,
        Self::Finish,
        Self::Joint,
        Self::PairStudy,
    ];

    pub fn parse(id: &str) -> Option<Self> {
        Self::ALL.into_iter().find(|r| r.id() == id)
    }
    pub const fn id(self) -> &'static str {
        match self {
            Self::Training => "training",
            Self::GuildDrill => "guild_drill",
            Self::Watch => "watch",
            Self::Breach => "breach",
            Self::Infirmary => "infirmary",
            Self::Rescue => "rescue_study",
            Self::Finish => "finish_study",
            Self::Joint => "joint_study",
            Self::PairStudy => "pair_study",
        }
    }
    pub const fn action(self) -> Action {
        match self {
            Self::Training => Action::Training,
            Self::GuildDrill => Action::GuildDrill,
            Self::Watch => Action::Watch,
            Self::Breach => Action::Breach,
            Self::Infirmary => Action::Infirmary,
            Self::Rescue => Action::Study(Study::Rescue),
            Self::Finish => Action::Study(Study::Finish),
            Self::Joint => Action::Study(Study::Joint),
            Self::PairStudy => Action::PairStudy,
        }
    }
    pub fn selected(self, b: &Book) -> bool {
        match self {
            Self::Training => b.training,
            Self::GuildDrill => b.guild_drill,
            Self::Watch => b.schools.nodes[0],
            Self::Breach => b.schools.nodes[1],
            Self::Infirmary => b.support.infirmary,
            Self::Rescue => b.studies[Study::Rescue as usize],
            Self::Finish => b.studies[Study::Finish as usize],
            Self::Joint => b.studies[Study::Joint as usize],
            Self::PairStudy => b.pair_study,
        }
    }
    pub fn cost(self) -> Amount {
        let (gold, metal) = match self {
            Self::Training => (5, 2),
            Self::GuildDrill => (60, 6),
            Self::Watch => (18, 3),
            Self::Breach => (24, 2),
            Self::Infirmary => (18, 2),
            Self::Rescue | Self::Finish => (36, 4),
            Self::Joint => (90, 10),
            Self::PairStudy => (24, 3),
        };
        Amount { gold, metal }
    }
    pub fn status(self, s: &State) -> Status {
        self.assess(s, &s.skills)
    }
    pub(super) fn assess(self, s: &State, b: &Book) -> Status {
        let selected = self.selected(b);
        let ready = self.blocked(b, s).is_none();
        let cost = self.cost();
        let have = s.treasury.balance();
        let missing = if selected {
            Amount::default()
        } else {
            Amount {
                gold: cost.gold.saturating_sub(have.gold),
                metal: cost.metal.saturating_sub(have.metal),
            }
        };
        Status {
            selected,
            ready,
            funded: ready && !selected && missing == Amount::default(),
            cost,
            have,
            missing,
        }
    }
    pub(super) fn blocked(self, b: &Book, state: &State) -> Option<&'static str> {
        let req = self.action().requires();
        if self == Self::PairStudy && !super::study_open(state) {
            return Some("Победите у воды или у мастерских.");
        }
        if req.first_win && state.treasury.wins() == 0 {
            return Some("Нужна первая полная победа.");
        }
        self.blocked_by_nodes(b)
    }
    pub(super) fn blocked_by_nodes(self, b: &Book) -> Option<&'static str> {
        if self.action().requires().unmet(b).is_none()
            && (matches!(self, Self::Training | Self::PairStudy) || b.training)
        {
            return None;
        }
        Some(match self {
            Self::Rescue => "Нужна школа Стража.",
            Self::Finish => "Нужна школа Пробойника.",
            Self::Joint => "Нужны учения гильдии и хотя бы одно исследование специализации.",
            _ => "Сначала откройте тренировку.",
        })
    }
}

impl Requires {
    pub fn unmet(self, b: &Book) -> Option<Research> {
        self.all_of
            .iter()
            .copied()
            .find(|r| !r.selected(b))
            .or_else(|| {
                if self.any_of.iter().any(|r| r.selected(b)) {
                    return None;
                }
                self.any_of
                    .iter()
                    .copied()
                    .find(|r| r.action().requires().all_of.iter().all(|p| p.selected(b)))
                    .or_else(|| self.any_of.first().copied())
            })
    }
}

impl Action {
    pub fn research(self) -> Option<Research> {
        Research::ALL.into_iter().find(|r| r.action() == self)
    }
    pub fn requires(self) -> Requires {
        use Research::*;
        let all_of: &'static [Research] = match self {
            Self::Belt(_)
            | Self::Reaction(None)
            | Self::Reserve(None)
            | Self::Training
            | Self::PairStudy
            | Self::Specialize(..)
            | Self::ChoosePair(_, None) => &[],
            Self::ChoosePair(_, Some(_)) => &[PairStudy],
            Self::Study(Study::Rescue)
            | Self::Secondary(Secondary::Cover)
            | Self::Passive(Passive::FormationGuard) => &[Watch],
            Self::Study(Study::Finish)
            | Self::Secondary(Secondary::Sunder)
            | Self::Passive(Passive::Focus) => &[Breach],
            Self::Secondary(Secondary::Mend) => &[Infirmary],
            Self::Branch(Branch::Warden) => &[GuildDrill, Watch],
            Self::Branch(Branch::Breaker) => &[GuildDrill, Breach],
            Self::Branch(Branch::Medic) => &[GuildDrill, Infirmary],
            Self::Reaction(Some(_))
            | Self::Branch(Branch::Assault | Branch::Defense)
            | Self::Study(Study::Joint) => &[GuildDrill],
            Self::Reserve(Some(_))
            | Self::Watch
            | Self::Breach
            | Self::GuildDrill
            | Self::Infirmary
            | Self::Secondary(_)
            | Self::Passive(_) => &[Training],
        };
        Requires {
            all_of,
            any_of: if self == Self::Study(Study::Joint) {
                &[Rescue, Finish]
            } else {
                &[]
            },
            first_win: self == Self::Training,
            wins_any: if self == Self::PairStudy {
                &[(8, 0), (9, 0)]
            } else {
                &[]
            },
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{
        campaign::{Checkpoint, FOUNDER},
        skills::Plan,
        treasury::Treasury,
    };
    use Research::*;
    use std::num::NonZeroU128;

    fn state(gold: u64, metal: u64) -> State {
        let mut s = State::new(NonZeroU128::MIN, "test", "Г", "А").unwrap();
        s.treasury = Treasury::from_validated(Amount { gold, metal }, 1);
        s
    }
    fn plan(s: &State, node: Research) -> Plan {
        Plan::new(s, &s.skills, FOUNDER, node.action()).unwrap()
    }
    #[test]
    fn целью_должно_стать_только_платное_исследование() {
        for n in Research::ALL {
            assert_eq!(Research::parse(n.id()), Some(n));
            assert_eq!(n.action().research(), Some(n));
            assert!(n.cost().gold > 0);
        }
        for id in ["", "focus", "sweep", "training "] {
            assert_eq!(Research::parse(id), None);
        }
    }
    #[test]
    fn до_первой_победы_одного_остатка_не_должно_хватать() {
        let mut s = state(5, 2);
        s.treasury = Treasury::from_validated(Training.cost(), 0);
        assert!(plan(&s, Training).requires().first_win);
        assert!(!Training.status(&s).funded);
        assert!(plan(&s, Training).reason().is_some());
    }
    #[test]
    fn заточка_должна_изменить_расчёт_и_отменить_старый_просмотр() {
        let mut s = state(5, 2);
        let old = plan(&s, Training);
        assert!(old.funded());
        s.treasury = s.treasury.pay(Amount { gold: 3, metal: 2 }).unwrap();
        let now = Training.status(&s);
        assert_eq!(now.have, Amount { gold: 2, metal: 0 });
        assert_eq!(now.missing, Amount { gold: 3, metal: 2 });
        assert_eq!(plan(&s, Training).missing(), now.missing);
        assert!(old.apply(&mut s).is_err());
        assert_eq!(Training.status(&s), now);
    }
    #[test]
    fn совместное_исследование_должно_принимать_любую_одну_школу_после_учений() {
        let mut s = state(90, 10);
        s.skills.training = true;
        s.skills.schools.nodes = [true, true];
        let req = plan(&s, Joint).requires();
        assert_eq!(req.all_of, [GuildDrill]);
        assert_eq!(req.any_of, [Rescue, Finish]);
        for (drill, first, second, allowed) in [
            (false, true, true, false),
            (true, false, false, false),
            (true, true, false, true),
            (true, false, true, true),
        ] {
            s.skills.guild_drill = drill;
            s.skills.studies = [first, second, false];
            assert_eq!(Joint.status(&s).funded, allowed);
            assert_eq!(plan(&s, Joint).reason().is_none(), allowed);
        }
    }
    #[test]
    fn два_зачисления_должны_разрешать_только_одну_оплату() {
        let mut s = state(75, 8);
        s.skills.training = true;
        s.skills.guild_drill = true;
        s.skills.schools.nodes[0] = true;
        s.skills.studies[0] = true;
        s.treasury = s
            .treasury
            .after_victory(6)
            .unwrap()
            .after_salvage(1)
            .unwrap();
        assert!(!Joint.status(&s).funded);
        s.treasury = s.treasury.after_victory(9).unwrap();
        assert_eq!(Joint.status(&s).missing, Amount { gold: 0, metal: 1 });
        s.treasury = s.treasury.after_salvage(1).unwrap();
        let p = plan(&s, Joint);
        assert!(p.funded());
        p.apply(&mut s).unwrap();
        assert!(p.apply(&mut s).is_err());
        assert_eq!(s.treasury.balance(), Amount::default());
        assert!(Joint.status(&s).selected && !Joint.status(&s).funded);
    }
    #[test]
    fn занятость_не_должна_препятствовать_остановке_при_достаточном_остатке() {
        let mut s = state(5, 2);
        s.active = Some(Checkpoint {
            attempt: 2,
            encounter: 1,
            completed_steps: 0,
        });
        let p = plan(&s, Training);
        assert!(Training.status(&s).funded && p.funded());
        assert!(p.busy_reason().is_some());
        assert!(p.apply(&mut s).is_err());
    }
}
