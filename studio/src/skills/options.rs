//! У текущего героя и каждого набора независимые значения. Ноль в старой
//! записи не означает согласие на автоматический выбор.
use super::{Branch, Loadouts, STALE, Secondary, Selection};

pub(super) fn compatible(main: Option<Secondary>, reserve: Option<Secondary>) -> bool {
    use Secondary::{BraceHit, Sweep};
    matches!(
        (main, reserve),
        (_, None) | (Some(Sweep), Some(BraceHit)) | (Some(BraceHit), Some(Sweep))
    )
}

pub(super) fn check_reserve(
    training: bool,
    level: u64,
    selection: Selection,
    reserve: Option<Secondary>,
) -> Result<(), &'static str> {
    if reserve.is_none() {
        return Ok(());
    }
    if !training {
        return Err("Сначала откройте тренировку.");
    }
    if level < 2 {
        return Err("Для резерва нужен второй уровень героя.");
    }
    if !compatible(selection.secondary, reserve) {
        return Err("Поставьте другой приём из пары «Размах» и «Защитный удар» в основную ячейку.");
    }
    if reserve.is_some_and(|skill| !selection.fits_reserve(skill)) {
        return Err("Резерву нужно свободное место и приём, которого ещё нет в наборе.");
    }
    Ok(())
}

pub(super) fn check_reaction(selection: Selection, r: Option<Branch>) -> Result<(), &'static str> {
    match (selection.secondary, selection.branch, r) {
        (_, _, None)
        | (Some(Secondary::Sweep), Some(Branch::Assault), Some(Branch::Assault))
        | (Some(Secondary::BraceHit), Some(Branch::Defense), Some(Branch::Defense)) => Ok(()),
        (_, _, Some(Branch::Assault)) => Err("Выберите Размах и ветвь «Натиск»."),
        (_, _, Some(Branch::Defense)) => Err("Выберите Защитный удар и ветвь «Оборона»."),
        _ => Err(STALE),
    }
}

impl Loadouts {
    pub fn reaction(&self) -> Option<Branch> {
        self.reaction
    }
    pub fn reaction_ids(&self) -> [u8; 3] {
        [self.reaction, self.sets[0].reaction, self.sets[1].reaction]
            .map(|v| v.map_or(0, |x| x as u8 + 1))
    }
    pub fn restore_reactions(&mut self, ids: [u8; 3]) -> Result<(), &'static str> {
        let mut slots = [None; 3];
        for ((target, id), selection) in slots.iter_mut().zip(ids).zip([
            self.current,
            self.sets[0].selection,
            self.sets[1].selection,
        ]) {
            *target = match id {
                0 => None,
                1 => Some(Branch::Assault),
                2 => Some(Branch::Defense),
                _ => return Err(STALE),
            };
            check_reaction(selection, *target)?;
        }
        [self.reaction, self.sets[0].reaction, self.sets[1].reaction] = slots;
        Ok(())
    }

    pub fn reserve(&self) -> Option<Secondary> {
        self.reserve
    }
    pub fn reserve_ids(&self) -> [u8; 3] {
        [self.reserve, self.sets[0].reserve, self.sets[1].reserve]
            .map(|v| v.map_or(0, |x| x as u8 + 1))
    }
    pub fn restore_reserves(&mut self, ids: [u8; 3]) -> Result<(), &'static str> {
        let mut slots = [None; 3];
        for ((target, id), selection) in slots.iter_mut().zip(ids).zip([
            self.current,
            self.sets[0].selection,
            self.sets[1].selection,
        ]) {
            *target = match id {
                0 => None,
                1 => Some(Secondary::Sweep),
                2 => Some(Secondary::BraceHit),
                _ => return Err(STALE),
            };
            if !compatible(selection.secondary, *target)
                || target.is_some_and(|skill| !selection.fits_reserve(skill))
            {
                return Err(STALE);
            }
        }
        [self.reserve, self.sets[0].reserve, self.sets[1].reserve] = slots;
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{
        campaign::{FOUNDER, State},
        ids::HeroId,
        loadouts::{self, Preset},
        skills::{Action, Book, Plan},
    };
    use Secondary::{BraceHit, Sweep};
    fn state(xp: u64) -> State {
        let mut s = State::new(std::num::NonZeroU128::MIN, "test", "Г", "А").unwrap();
        s.skills.training = true;
        s.progress.gain_experience(xp).unwrap();
        s.loadouts[0].set_selection(main(Sweep));
        s
    }
    fn main(c: Secondary) -> Selection {
        Selection {
            secondary: Some(c),
            ..Default::default()
        }
    }
    fn plan(s: &State, a: Action) -> Plan {
        Plan::new(s, &s.skills, FOUNDER, a).unwrap()
    }

    #[test]
    fn резерв_должен_требовать_второй_уровень_и_другой_приём() {
        let mut s = state(99);
        let a = Action::Reserve(Some(BraceHit));
        assert!(plan(&s, a).reason().is_some());
        s.progress.gain_experience(1).unwrap();
        assert!(plan(&s, Action::Reserve(Some(Sweep))).reason().is_some());
        let before = s.treasury;
        let p = plan(&s, a);
        p.apply(&mut s).unwrap();
        assert!(p.apply(&mut s).is_err());
        assert_eq!(s.treasury, before);
    }
    #[test]
    fn наборы_должны_сохранить_свои_резервы_на_одном_клинке() {
        let mut s = state(100);
        let inv = s.inventory.clone();
        for (preset, a, r, name) in [
            (Preset::First, Sweep, BraceHit, "А"),
            (Preset::Second, BraceHit, Sweep, "Б"),
        ] {
            if s.loadouts[0].selection() != main(a) {
                plan(&s, Action::Secondary(a)).apply(&mut s).unwrap();
            }
            assert_eq!(s.loadouts[0].reserve(), None);
            plan(&s, Action::Reserve(Some(r))).apply(&mut s).unwrap();
            loadouts::Plan::new(&s, FOUNDER, preset, Some(name))
                .unwrap()
                .apply(&mut s)
                .unwrap();
        }
        assert_eq!(s.loadouts[0].reserve_ids(), [1, 2, 1]);
        loadouts::Plan::new(&s, FOUNDER, Preset::First, None)
            .unwrap()
            .apply(&mut s)
            .unwrap();
        assert_eq!(s.loadouts[0].reserve_ids(), [2, 2, 1]);
        assert_eq!(s.inventory, inv);
        let mut restored = s.loadouts[0].clone();
        restored.restore_reserves([0; 3]).unwrap();
        assert!(restored.restore_reserves([2, 2, 2]).is_err());
        assert_eq!(restored.reserve_ids(), [0; 3]);
        restored.restore_reserves([2, 2, 1]).unwrap();
        assert_eq!(restored, s.loadouts[0]);
    }
    fn credit(b: &mut Book, hero: HeroId, n: u32) -> Result<bool, &'static str> {
        b.credit_with_reserve(
            hero,
            1,
            1,
            [0, 0, 6, n],
            [0; 2],
            [0; 4],
            main(Sweep),
            Some(BraceHit),
        )
    }
    #[test]
    fn резерв_должен_делить_отметку_зала_только_со_своим_героем() {
        let mut s = state(100);
        let b = &mut s.skills;
        assert!(credit(b, FOUNDER, 1).unwrap());
        assert!(!credit(b, FOUNDER, 1).unwrap());
        b.validate(&s.loadouts, 2).unwrap();
        let other = HeroId::new(2).unwrap();
        assert!(credit(b, other, 0).unwrap());
        assert_eq!(b.record(FOUNDER).mastery, [0, 0, 3, 1]);
        assert_eq!(b.record(other).mastery, [0, 0, 3, 0]);
    }
    #[test]
    fn лишний_зачёт_или_невыбранный_резерв_должен_отклонить_весь_отчёт() {
        let mut b = state(100).skills;
        let before = b.clone();
        assert!(credit(&mut b, FOUNDER, 2).is_err());
        assert!(b.credit(FOUNDER, 1, 1, [0, 0, 2, 1], main(Sweep)).is_err());
        assert_eq!(b, before);
    }

    fn train(s: &mut State, hero: HeroId, skill: Secondary, first: u64) {
        let uses = if skill == Sweep {
            [0, 0, 3, 0]
        } else {
            [0, 0, 0, 3]
        };
        for attempt in first..first + 4 {
            s.skills
                .credit(hero, attempt, 1, uses, main(skill))
                .unwrap();
        }
    }

    #[test]
    fn реакция_должна_требовать_личное_владение_уровень_учения_и_ветвь() {
        let mut s = state(399);
        let a = Action::Reaction(Some(Branch::Assault));
        let other = HeroId::new(2).unwrap();
        train(&mut s, other, Sweep, 1);
        s.skills.guild_drill = true;
        assert!(plan(&s, a).reason().is_some());
        s.progress.gain_experience(1).unwrap();
        assert!(plan(&s, a).reason().is_some());
        train(&mut s, FOUNDER, Sweep, 1);
        assert!(plan(&s, a).reason().is_some());
        plan(&s, Action::Branch(Branch::Assault))
            .apply(&mut s)
            .unwrap();
        let p = plan(&s, a);
        assert_eq!(p.reason(), None);
        s.skills.guild_drill = false;
        let before = s.clone();
        assert!(p.apply(&mut s).is_err());
        assert_eq!(s, before);
    }
    #[test]
    fn смена_реакции_не_должна_тратить_казну_или_занимать_пассивную_ячейку() {
        use crate::skills::Passive;
        let mut s = state(415);
        s.skills.guild_drill = true;
        train(&mut s, FOUNDER, Sweep, 1);
        train(&mut s, FOUNDER, BraceHit, 5);
        let before = s.skills.clone();
        let wallet = s.treasury;
        plan(&s, Action::Passive(Passive::Vigor))
            .apply(&mut s)
            .unwrap();
        for (slot, active, branch, name) in [
            (Preset::First, Sweep, Branch::Assault, "А"),
            (Preset::Second, BraceHit, Branch::Defense, "Б"),
        ] {
            if active != Sweep {
                plan(&s, Action::Secondary(active)).apply(&mut s).unwrap();
                assert_eq!(s.loadouts[0].reaction(), None);
            }
            plan(&s, Action::Branch(branch)).apply(&mut s).unwrap();
            let p = plan(&s, Action::Reaction(Some(branch)));
            p.apply(&mut s).unwrap();
            assert!(p.apply(&mut s).is_err());
            assert_eq!(s.loadouts[0].selection().passive, Some(Passive::Vigor));
            loadouts::Plan::new(&s, FOUNDER, slot, Some(name))
                .unwrap()
                .apply(&mut s)
                .unwrap();
        }
        let sets = &mut s.loadouts[0];
        assert_eq!(sets.reaction_ids(), [2, 1, 2]);
        assert!(sets.restore_reactions([2, 1, 1]).is_err());
        assert_eq!(sets.reaction_ids(), [2, 1, 2]);
        sets.restore_reactions([0; 3]).unwrap();
        sets.restore_reactions([2, 1, 2]).unwrap();
        sets.activate(Preset::First);
        assert_eq!(sets.reaction(), Some(Branch::Assault));
        assert_eq!(s.skills, before);
        assert_eq!(s.treasury, wallet);
    }
}
