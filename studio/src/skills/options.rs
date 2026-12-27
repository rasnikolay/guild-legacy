//! У текущего героя и каждого набора независимые значения. Ноль в старой
//! записи не означает согласие на автоматический выбор.
use super::{Loadouts, STALE, Secondary, Selection};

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
    Ok(())
}

impl Loadouts {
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
            if !compatible(selection.secondary, *target) {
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
}
