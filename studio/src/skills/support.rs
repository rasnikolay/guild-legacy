//! Один зачёт за действие, независимо от числа получателей. Храним отдельно
//! от старых массивов, вместе с общей отметкой подтверждённого зала.
use super::{BTreeMap, Book, HeroId, STALE};

#[derive(Clone, Copy, Debug, Default, Eq, PartialEq)]
pub struct Healing {
    pub given: u64,
    pub received: u64,
    pub uses: u64,
    pub mastery: u64,
}
impl Healing {
    pub fn counts(self) -> [u64; 4] {
        [self.given, self.received, self.uses, self.mastery]
    }
    pub fn from_counts([given, received, uses, mastery]: [u64; 4]) -> Self {
        Self {
            given,
            received,
            uses,
            mastery,
        }
    }
    pub fn valid(self) -> bool {
        self.uses <= self.given
            && self.given <= self.uses.saturating_mul(5)
            && self.mastery <= self.uses
            && self.mastery >= self.uses.min(3)
    }
    pub(super) fn credit(self, h: [u32; 4]) -> Result<Self, &'static str> {
        let row = Self::from_counts(h.map(u64::from));
        if !row.valid()
            || row.mastery != row.uses.min(3)
            || row.uses > crate::room::MAX_TICK
            || row.received > crate::room::MAX_TICK * 5 * 3
        {
            return Err(STALE);
        }
        let mut next = self.counts();
        for (total, n) in next.iter_mut().zip(row.counts()) {
            *total = total.checked_add(n).ok_or(STALE)?;
        }
        Ok(Self::from_counts(next))
    }
}

#[derive(Clone, Debug, Default, Eq, PartialEq)]
pub struct Support {
    pub infirmary: bool,
    pub by_hero: BTreeMap<HeroId, Healing>,
}

impl Support {
    pub fn healing(&self, hero: HeroId) -> Healing {
        self.by_hero.get(&hero).copied().unwrap_or_default()
    }
    pub fn validate(&self, book: &Book) -> Result<(), &'static str> {
        if self.infirmary && !book.training || !self.infirmary && !self.by_hero.is_empty() {
            return Err(STALE);
        }
        let mut given = 0u128;
        let mut received = 0u128;
        for (&hero, &h) in &self.by_hero {
            let record = book.heroes.get(&hero).ok_or(STALE)?;
            let (attempt, room) = record.last.ok_or(STALE)?;
            let rooms = u128::from(attempt.saturating_sub(1)) * u128::from(super::ENCOUNTERS)
                + u128::from(room);
            if h == Healing::default()
                || !h.valid()
                || u128::from(h.uses) > rooms * u128::from(crate::room::MAX_TICK)
            {
                return Err(STALE);
            }
            given += u128::from(h.given);
            received += u128::from(h.received);
        }
        if given != received {
            return Err(STALE);
        }
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{
        campaign::{FOUNDER, State},
        skills::{Action, Branch, Plan, Secondary, Selection},
        treasury::{Amount, Treasury},
    };
    fn sample() -> State {
        let mut s = State::new(std::num::NonZeroU128::MIN, "test", "Г", "А").unwrap();
        s.skills.training = true;
        s.treasury = Treasury::from_validated(Amount { gold: 18, metal: 2 }, 3);
        s
    }
    fn mend() -> Selection {
        Selection {
            secondary: Some(Secondary::Mend),
            ..Default::default()
        }
    }
    fn credit(b: &mut Book, n: u64, h: [u32; 4]) -> Result<bool, &'static str> {
        b.credit_with_healing(FOUNDER, n, 1, [0; 4], [0; 2], h, mend())
    }
    #[test]
    fn лазарет_должен_списать_цену_один_раз() {
        let mut s = sample();
        let p = Plan::new(&s, &s.skills, FOUNDER, Action::Infirmary).unwrap();
        assert_eq!(p.cost(), Amount { gold: 18, metal: 2 });
        p.apply(&mut s).unwrap();
        assert!(s.skills.support.infirmary);
        assert_eq!(s.treasury.balance(), Amount::default());
        let before = s.clone();
        assert!(p.apply(&mut s).is_err());
        assert_eq!(s, before);
    }
    #[test]
    fn тренировка_должна_предшествовать_покупке_и_выбору() {
        let mut s = sample();
        s.skills.training = false;
        assert!(
            Plan::new(&s, &s.skills, FOUNDER, Action::Infirmary)
                .unwrap()
                .reason()
                .is_some()
        );
        s.skills.training = true;
        assert!(
            Plan::new(&s, &s.skills, FOUNDER, Action::Secondary(Secondary::Mend))
                .unwrap()
                .reason()
                .is_some()
        );
    }
    #[test]
    fn пятый_код_должен_добавляться_только_в_активную_ячейку_и_ветвь() {
        let a = Selection::from_ids([5, 2, 5]).unwrap();
        assert_eq!(a.ids(), [5, 2, 5]);
        assert_eq!(a.secondary, Some(Secondary::Mend));
        assert_eq!(a.branch, Some(Branch::Medic));
        assert!(Selection::from_ids([0, 5, 0]).is_err());
        assert!(Selection::from_ids([6, 0, 0]).is_err());
    }
    #[test]
    fn лечение_двух_должно_дать_один_зачёт_автору_при_повторе() {
        let mut b = sample().skills;
        b.support.infirmary = true;
        assert!(credit(&mut b, 1, [5, 3, 1, 1]).unwrap());
        let other = HeroId::new(2).unwrap();
        b.credit_with_healing(
            other,
            1,
            1,
            [0; 4],
            [0; 2],
            [0, 2, 0, 0],
            Selection::default(),
        )
        .unwrap();
        let before = b.clone();
        assert!(!credit(&mut b, 1, [5, 3, 1, 1]).unwrap());
        assert_eq!(b, before);
        assert_eq!(b.support.healing(FOUNDER).mastery, 1);
        assert_eq!(b.support.healing(other).mastery, 0);
        b.support.validate(&b).unwrap();
    }
    #[test]
    fn лишний_зачёт_не_должен_оставить_отметку_зала() {
        let mut b = sample().skills;
        b.support.infirmary = true;
        let before = b.clone();
        assert!(credit(&mut b, 1, [5, 5, 1, 2]).is_err());
        assert!(credit(&mut b, 1, [0, 0, 1, 1]).is_err());
        assert!(credit(&mut b, 1, [20, 20, 4, 4]).is_err());
        assert_eq!(b, before);
        assert!(credit(&mut b, 1, [20, 20, 4, 3]).unwrap());
        assert_eq!(b.support.healing(FOUNDER).mastery, 3);
    }
    #[test]
    fn медик_должен_требовать_пятый_уровень_учения_и_двенадцать_зачётов() {
        let mut s = sample();
        s.skills.support.infirmary = true;
        let allowed = |s: &State| {
            Plan::new(s, &s.skills, FOUNDER, Action::Branch(Branch::Medic))
                .unwrap()
                .reason()
                .is_none()
        };
        for n in 1..=4 {
            credit(&mut s.skills, n, [5, 5, 3, 3]).unwrap();
        }
        assert!(!allowed(&s));
        s.progress.gain_experience(400).unwrap();
        assert!(!allowed(&s));
        s.skills.guild_drill = true;
        assert!(allowed(&s));
        let mut insufficient = s.clone();
        insufficient
            .skills
            .support
            .by_hero
            .get_mut(&FOUNDER)
            .unwrap()
            .mastery = 11;
        assert!(!allowed(&insufficient));
    }
}
