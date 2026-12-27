//! Выбор хранится отдельно от боевого снимка. Смена вещи не переносит эффект.
use super::{Book, Loadouts, Preset, STALE, State};
use crate::{
    ids::ItemId,
    inventory::{Inventory, Item, Location, Slot},
};

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
#[repr(u8)]
pub enum Pair {
    Guard = 1,
    Tempo = 2,
}

impl Pair {
    fn decode(code: u8) -> Result<Option<Self>, &'static str> {
        Ok(match code {
            0 => None,
            1 => Some(Self::Guard),
            2 => Some(Self::Tempo),
            _ => return Err(STALE),
        })
    }
    pub fn slots(self) -> [Slot; 2] {
        match self {
            Self::Guard => [Slot::Chest, Slot::Boots],
            Self::Tempo => [Slot::Blade, Slot::Gloves],
        }
    }
    pub fn parts(self, sets: &Loadouts, preset: Preset, inv: &Inventory) -> [Option<Item>; 2] {
        self.slots().map(|slot| {
            sets.get(preset).slots[slot as usize]
                .and_then(|id| inv.item(id))
                .filter(|item| item.slot() == slot)
                .copied()
        })
    }
    pub fn check(
        self,
        sets: &Loadouts,
        preset: Preset,
        inv: &Inventory,
        book: &Book,
    ) -> Result<[ItemId; 2], &'static str> {
        if !book.pair_study {
            return Err("Сначала изучите связки.");
        }
        let [Some(a), Some(b)] = self.parts(sets, preset, inv) else {
            return Err("Добавьте обе вещи в набор.");
        };
        if a.id() == b.id() {
            return Err(STALE);
        }
        for item in [a, b] {
            match inv.location(item.id()) {
                Some(Location::Storage) => {}
                Some(Location::Equipped(owner, _)) if owner == sets.owner() => {}
                _ => return Err("Проверьте владельца вещей набора."),
            }
            if item.level() == 0 {
                return Err("Нужна заточка обеих вещей от +1.");
            }
        }
        Ok([a.id(), b.id()])
    }
}

pub fn study_open(s: &State) -> bool {
    [8, 9]
        .into_iter()
        .any(|r| s.trails.completed(r, 0).is_some_and(|n| n > 0))
}

impl Loadouts {
    pub fn pair_ids(&self) -> [u8; 3] {
        let [a, b] = self.pairs.map(|v| v.map_or(0, |p| p as u8));
        [self.active_pair.map_or(0, |p| p as u8 + 1), a, b]
    }
    pub fn restore_pairs(&mut self, [active, a, b]: [u8; 3]) -> Result<(), &'static str> {
        let choices = [Pair::decode(a)?, Pair::decode(b)?];
        let preset = match active {
            0 => None,
            1 => Some(Preset::First),
            2 => Some(Preset::Second),
            _ => return Err(STALE),
        };
        if preset.is_some_and(|p| choices[p as usize].is_none()) {
            return Err(STALE);
        }
        self.active_pair = preset;
        self.pairs = choices;
        Ok(())
    }
    pub fn pair(&self, p: Preset) -> Option<Pair> {
        self.pairs[p as usize]
    }
    pub(super) fn set_pair(&mut self, p: Preset, choice: Option<Pair>) {
        self.pairs[p as usize] = choice;
        if self.active_pair == Some(p) {
            self.active_pair = None;
        }
    }
    pub fn effective_pair(&self, s: &State) -> Result<Option<Pair>, &'static str> {
        let Some(p) = self.active_pair else {
            return Ok(None);
        };
        let choice = self.pair(p).ok_or(STALE)?;
        if !s.skills.pair_study || !study_open(s) {
            return Err(STALE);
        }
        let Ok(ids) = choice.check(self, p, &s.inventory, &s.skills) else {
            return Ok(None);
        };
        let gear = s.inventory.equipped(self.owner()).ok_or(STALE)?;
        Ok(
            (choice.slots().map(|slot| gear.get(slot).map(Item::id)) == ids.map(Some))
                .then_some(choice),
        )
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{
        campaign::FOUNDER,
        grants::Key,
        inventory::{ItemDef, ItemSpec, Quality},
        loadouts::Loadout,
        skills::{Action, Plan},
        treasury::{Amount, Treasury},
    };
    use Preset::{First, Second};
    fn base(route: u8) -> State {
        let mut s = State::new(std::num::NonZeroU128::MIN, "test", "Г", "А").unwrap();
        s.trails.history.wins.insert(
            Key {
                route,
                difficulty: 0,
                version: 5,
            },
            1,
        );
        s.treasury = Treasury::from_validated(Amount { gold: 24, metal: 3 }, 1);
        s
    }
    fn plan(s: &State, a: Action) -> Plan {
        Plan::new(s, &s.skills, FOUNDER, a).unwrap()
    }
    fn ready() -> State {
        let mut s = base(8);
        plan(&s, Action::PairStudy).apply(&mut s).unwrap();
        for def in [ItemDef::Chest, ItemDef::Boots, ItemDef::Gloves] {
            let id = s
                .inventory
                .issue(ItemSpec {
                    def,
                    quality: Quality::Blue,
                    base: if def == ItemDef::Gloves { 4 } else { 5 },
                    property: None,
                })
                .unwrap()
                .id;
            s.inventory.equip(FOUNDER, id).unwrap();
        }
        let mut set = Loadout::capture("Один", s.inventory.equipped(FOUNDER).unwrap());
        for id in set.slots.into_iter().flatten() {
            s.inventory.sharpen(id).unwrap()
        }
        s.loadouts[0]
            .save(First, set.clone(), &s.inventory)
            .unwrap();
        set.name = "Два".into();
        s.loadouts[0].save(Second, set, &s.inventory).unwrap();
        s
    }
    #[test]
    fn исследование_должно_требовать_победу_и_оплачиваться_один_раз() {
        for route in [8, 9] {
            let mut s = base(route);
            let p = plan(&s, Action::PairStudy);
            s.trails.history.wins.clear();
            assert!(p.apply(&mut s).is_err());
            assert!(!plan(&s, Action::PairStudy).funded());
            let mut s = base(route);
            p.apply(&mut s).unwrap();
            assert_eq!(s.treasury.balance(), Amount::default());
            let before = s.clone();
            assert!(p.apply(&mut s).is_err());
            assert_eq!(s, before);
        }
    }
    #[test]
    fn одинаковые_наборы_должны_менять_эффект_без_копирования() {
        let mut s = ready();
        let before = s.inventory.clone();
        for (preset, c) in [(First, Pair::Guard), (Second, Pair::Tempo)] {
            plan(&s, Action::ChoosePair(preset, Some(c)))
                .apply(&mut s)
                .unwrap();
            assert!(s.loadouts[0].mode_change(preset));
            s.loadouts[0].activate(preset);
            assert_eq!(s.loadouts[0].effective_pair(&s), Ok(Some(c)));
        }
        assert_eq!(s.loadouts[0].pair_ids(), [2, 1, 2]);
        assert_eq!(s.inventory, before);
    }
    #[test]
    fn равная_замена_не_должна_получить_эффект_другого_экземпляра() {
        let mut s = ready();
        s.loadouts[0].restore_pairs([1, 1, 0]).unwrap();
        let original = Pair::Guard.parts(&s.loadouts[0], First, &s.inventory)[0].unwrap();
        let copy = s.inventory.issue(original.issued().spec).unwrap().id;
        s.inventory.sharpen(copy).unwrap();
        s.inventory.equip(FOUNDER, copy).unwrap();
        assert_eq!(s.loadouts[0].effective_pair(&s), Ok(None));
        assert_eq!(s.loadouts[0].pair_ids(), [1, 1, 0]);
    }
    #[test]
    fn смена_заточки_должна_отменить_старое_подтверждение() {
        let mut s = ready();
        let p = plan(&s, Action::ChoosePair(First, Some(Pair::Guard)));
        let id = Pair::Guard.parts(&s.loadouts[0], First, &s.inventory)[0]
            .unwrap()
            .id();
        s.inventory.sharpen(id).unwrap();
        let before = s.clone();
        assert!(p.apply(&mut s).is_err());
        assert_eq!(s, before);
    }
    #[test]
    fn прежняя_запись_должна_оставаться_пустой_при_ошибке_переноса() {
        let mut s = base(8);
        let sets = &mut s.loadouts[0];
        for bad in [[1, 0, 1], [0, 2, 3], [3, 1, 1]] {
            assert!(sets.restore_pairs(bad).is_err());
            assert_eq!(sets.pair_ids(), [0; 3]);
        }
        sets.restore_pairs([1, 1, 2]).unwrap();
        assert!(s.skills.validate(&s.loadouts, 1).is_err());
    }
}
