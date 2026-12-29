//! Исследования принадлежат гильдии, режим — одному из двух наборов.
//! Разрешение на новый бой вычисляется заново. Начатый зал читает свой снимок.
use super::{Book, HeroId, Loadouts, Preset, STALE, Secondary, State};
use crate::inventory::{Inventory, Location, Slot};

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Study {
    Rescue,
    Finish,
    Joint,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
#[repr(u8)]
pub enum Mode {
    Rescue = 1,
    Finish,
    Rally,
    Relay,
}

impl Mode {
    fn decode(id: u8) -> Result<Option<Self>, &'static str> {
        Ok(match id {
            0 => None,
            1 => Some(Self::Rescue),
            2 => Some(Self::Finish),
            3 => Some(Self::Rally),
            4 => Some(Self::Relay),
            _ => return Err(STALE),
        })
    }
    fn school(self) -> usize {
        usize::from(matches!(self, Self::Finish | Self::Relay))
    }
    fn unlock(self, book: &Book, hero: HeroId, level: u64) -> Result<(), &'static str> {
        let index = self.school();
        if !book.training || !book.schools.nodes[index] || !book.studies[index] {
            return Err([
                "Нужно исследование Стража.",
                "Нужно исследование Пробойника.",
            ][index]);
        }
        if matches!(self, Self::Rally | Self::Relay) {
            if !book.guild_drill || !book.studies[2] {
                return Err("Нужно совместное исследование.");
            }
            if level < super::milestones::Milestone::Rally.level() {
                return Err("Нужен 7-й уровень героя.");
            }
            if book.schools.uses(hero)[index] < super::milestones::Milestone::Rally.uses() {
                return Err("Нужно 24 личных зачёта выбранного приёма.");
            }
        }
        Ok(())
    }

    pub(super) fn requirements(self) -> (Secondary, [Slot; 2], &'static str) {
        if self.school() == 0 {
            (
                Secondary::Cover,
                [Slot::Chest, Slot::Boots],
                "Нужны «Прикрытие», нагрудник и обувь от +1.",
            )
        } else {
            (
                Secondary::Sunder,
                [Slot::Blade, Slot::Gloves],
                "Нужны «Пробой», клинок и перчатки от +1.",
            )
        }
    }

    pub fn fits(self, gear: &crate::inventory::Equipment, selection: super::Selection) -> bool {
        let (skill, slots, _) = self.requirements();
        selection.has_secondary(skill)
            && slots
                .into_iter()
                .all(|slot| gear.get(slot).is_some_and(|item| item.level() >= 1))
    }

    fn equipment(
        self,
        pair: &Loadouts,
        preset: Preset,
        inv: &Inventory,
    ) -> Result<(), &'static str> {
        let set = pair.get(preset);
        let (skill, slots, reason) = self.requirements();
        if !set.selection.has_secondary(skill) {
            return Err(reason);
        }
        for slot in slots {
            let item = set.slots[slot as usize]
                .and_then(|id| inv.item(id))
                .ok_or(reason)?;
            if item.slot() != slot || item.level() == 0 {
                return Err(reason);
            }
        }
        for id in set.slots.into_iter().flatten() {
            match inv.location(id) {
                Some(Location::Equipped(owner, _)) if owner != pair.owner() => {
                    return Err("Вещь надета на другого героя.");
                }
                None => return Err("Вещь из набора утрачена."),
                _ => {}
            }
        }
        Ok(())
    }
}

impl Study {
    pub fn requires(self, book: &Book) -> Result<(), &'static str> {
        let node = super::Action::Study(self).research().ok_or(STALE)?;
        node.blocked_by_nodes(book).map_or(Ok(()), Err)
    }
}

impl Loadouts {
    pub fn specialization_ids(&self) -> [u8; 3] {
        let [a, b] = self.modes.map(|m| m.map_or(0, |mode| mode as u8));
        [self.active_set.map_or(0, |p| p as u8 + 1), a, b]
    }
    pub fn restore_specializations(&mut self, [active, a, b]: [u8; 3]) -> Result<(), &'static str> {
        let modes = [Mode::decode(a)?, Mode::decode(b)?];
        let preset = match active {
            0 => None,
            1 => Some(Preset::First),
            2 => Some(Preset::Second),
            _ => return Err(STALE),
        };
        if preset.is_some_and(|p| modes[p as usize].is_none()) {
            return Err(STALE);
        }
        self.active_set = preset;
        self.modes = modes;
        Ok(())
    }
    pub fn mode(&self, preset: Preset) -> Option<Mode> {
        self.modes[preset as usize]
    }
    pub fn mode_change(&self, preset: Preset) -> bool {
        self.reaction != self.get(preset).reaction
            || self.reserve != self.get(preset).reserve
            || self.active_set != self.mode(preset).map(|_| preset)
            || self.active_pair != self.pair(preset).map(|_| preset)
    }
    pub fn activate(&mut self, preset: Preset) {
        self.current = self.get(preset).selection;
        self.reserve = self.get(preset).reserve;
        self.reaction = self.get(preset).reaction;
        self.active_pair = self.pair(preset).map(|_| preset);
        self.active_set = self.mode(preset).map(|_| preset);
    }
    pub(super) fn set_mode(&mut self, preset: Preset, mode: Option<Mode>) {
        self.modes[preset as usize] = mode;
        if self.active_set == Some(preset) && mode.is_none() {
            self.active_set = None;
        }
    }
    pub(super) fn validate_modes(&self, book: &Book, level: u64) -> Result<(), &'static str> {
        for mode in self.modes.into_iter().flatten() {
            mode.unlock(book, self.owner(), level)?;
        }
        Ok(())
    }
    pub fn allowed(
        &self,
        book: &Book,
        level: u64,
        inv: &Inventory,
        preset: Preset,
        mode: Mode,
    ) -> Result<(), &'static str> {
        mode.unlock(book, self.owner(), level)?;
        mode.equipment(self, preset, inv)
    }
    /// Смена вещей или навыков не переносит режим на произвольное снаряжение.
    pub fn effective(&self, state: &State) -> Result<Option<Mode>, &'static str> {
        let Some(preset) = self.active_set else {
            return Ok(None);
        };
        let mode = self.mode(preset).ok_or(STALE)?;
        let level = state
            .roster()?
            .hero(self.owner())
            .map_err(|_| STALE)?
            .progress
            .level();
        mode.unlock(&state.skills, self.owner(), level)?;
        let gear = state.inventory.equipped(self.owner()).ok_or(STALE)?;
        let saved = self.get(preset);
        if self.selection() != saved.selection
            || mode.equipment(self, preset, &state.inventory).is_err()
        {
            return Ok(None);
        }
        for slot in super::super::SLOTS {
            let expected = saved.slots[slot as usize];
            if slot == Slot::Blade && expected.is_none() {
                continue;
            }
            if gear.get(slot).map(|i| i.id()) != expected {
                return Ok(None);
            }
        }
        Ok(Some(mode))
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{
        campaign::FOUNDER,
        inventory::{ItemDef, ItemSpec, Quality},
        loadouts::Loadout,
        skills::{Action, Plan},
        treasury::{Amount, Treasury},
    };
    use Preset::{First, Second};

    fn base() -> State {
        let mut s = State::new(std::num::NonZeroU128::MIN, "test", "Г", "А").unwrap();
        s.skills.training = true;
        s.skills.guild_drill = true;
        s.skills.schools.nodes = [true, true];
        s.treasury = Treasury::from_validated(
            Amount {
                gold: 126,
                metal: 14,
            },
            5,
        );
        s
    }
    fn plan(s: &State, a: Action) -> Plan {
        Plan::new(s, &s.skills, FOUNDER, a).unwrap()
    }
    fn equip(s: &mut State, skill: Secondary) {
        for def in [ItemDef::Chest, ItemDef::Boots, ItemDef::Gloves] {
            let id = s
                .inventory
                .issue(ItemSpec {
                    def,
                    base: 2,
                    quality: Quality::Gray,
                    property: None,
                })
                .unwrap()
                .id;
            s.inventory.equip(FOUNDER, id).unwrap();
        }
        let gear = s.inventory.equipped(FOUNDER).unwrap();
        let mut set = Loadout::capture("Один", gear);
        set.selection.secondary = Some(skill);
        for id in set.slots.into_iter().flatten() {
            s.inventory.sharpen(id).unwrap();
        }
        let pair = &mut s.loadouts[0];
        pair.set_selection(set.selection);
        pair.save(First, set.clone(), &s.inventory).unwrap();
        set.name = "Два".into();
        pair.save(Second, set, &s.inventory).unwrap();
        s.skills.studies = [true; 3];
    }

    #[test]
    fn добивание_должно_помочь_без_щита_и_уступить_против_щита() {
        use crate::skills::{Branch, Passive, Selection};
        let selection = Selection {
            belt: None,
            secondary: Some(Secondary::Sunder),
            passive: Some(Passive::Focus),
            branch: Some(Branch::Breaker),
        };
        assert_eq!(
            selection.sunder_with_mode(8, 0, Some(Mode::Finish)),
            (0, 12)
        );
        assert_eq!(selection.sunder_preview(8, 0), (0, 10));
        assert_eq!(
            selection.sunder_with_mode(8, 20, Some(Mode::Finish)),
            (18, 0)
        );
        assert_eq!(selection.sunder_preview(8, 20), (20, 0));
        assert_eq!(
            selection.sunder_with_mode(8, 1, Some(Mode::Finish)),
            (1, 10)
        );
    }

    #[test]
    fn две_покупки_должны_списать_ровно_126_и_14_без_повтора() {
        let mut s = base();
        let p = plan(&s, Action::Study(Study::Finish));
        p.apply(&mut s).unwrap();
        let before = s.clone();
        assert!(p.apply(&mut s).is_err());
        assert_eq!(s, before);
        assert_eq!(
            s.treasury.balance(),
            Amount {
                gold: 90,
                metal: 10
            }
        );
        plan(&s, Action::Study(Study::Joint)).apply(&mut s).unwrap();
        assert_eq!(s.treasury.balance(), Amount::default());
        assert_eq!(s.skills.studies, [false, true, true]);
        assert_eq!(
            plan(&s, Action::Study(Study::Rescue)).missing(),
            Amount { gold: 36, metal: 4 }
        );
    }
    #[test]
    fn общему_узлу_не_должно_хватать_только_учений() {
        let mut s = base();
        let before = s.clone();
        assert!(plan(&s, Action::Study(Study::Joint)).apply(&mut s).is_err());
        assert_eq!(s, before);
    }

    #[test]
    fn одинаковые_комплекты_должны_переключать_режим_без_обмена() {
        let mut s = base();
        equip(&mut s, Secondary::Sunder);
        let inventory = s.inventory.clone();
        plan(&s, Action::Specialize(First, Some(Mode::Finish)))
            .apply(&mut s)
            .unwrap();
        let apply = |s: &mut State, p| {
            crate::loadouts::Plan::new(s, FOUNDER, p, None)
                .unwrap()
                .apply(s)
                .unwrap()
        };
        assert!(apply(&mut s, First));
        assert_eq!(s.loadouts[0].effective(&s), Ok(Some(Mode::Finish)));
        assert_eq!(s.loadouts[0].specialization_ids(), [1, 2, 0]);
        assert!(apply(&mut s, Second));
        assert_eq!(s.loadouts[0].effective(&s), Ok(None));
        assert_eq!(s.inventory, inventory);
    }

    #[test]
    fn ралли_должно_требовать_уровень_и_личные_зачёты_прикрытия() {
        let mut s = base();
        equip(&mut s, Secondary::Cover);
        let a = Action::Specialize(Second, Some(Mode::Rally));
        s.skills.schools.uses_by_hero.insert(FOUNDER, [24, 0]);
        s.progress = crate::growth::PersonalProgress::restore(599, None).unwrap();
        assert!(plan(&s, a).reason().is_some());
        s.progress.gain_experience(1).unwrap();
        s.skills.schools.uses_by_hero.insert(FOUNDER, [23, 24]);
        assert!(plan(&s, a).reason().is_some());
        s.skills.schools.uses_by_hero.insert(FOUNDER, [24, 0]);
        plan(&s, a).apply(&mut s).unwrap();
        assert_eq!(s.loadouts[0].specialization_ids(), [0, 0, 3]);
    }

    #[test]
    fn незаточенный_предмет_должен_отключать_режим_без_потери_выбора() {
        let mut s = base();
        equip(&mut s, Secondary::Cover);
        let a = Action::Specialize(First, Some(Mode::Rescue));
        plan(&s, a).apply(&mut s).unwrap();
        s.loadouts[0].activate(First);
        let id = s
            .inventory
            .issue(ItemSpec {
                def: ItemDef::Boots,
                base: 3,
                quality: Quality::Gray,
                property: None,
            })
            .unwrap()
            .id;
        s.inventory.equip(FOUNDER, id).unwrap();
        let mut set = s.loadouts[0].get(First).clone();
        set.slots[Slot::Boots as usize] = Some(id);
        s.loadouts[0].save(First, set, &s.inventory).unwrap();
        assert_eq!(s.loadouts[0].effective(&s), Ok(None));
        assert_eq!(s.loadouts[0].mode(First), Some(Mode::Rescue));
        plan(&s, Action::Specialize(First, None))
            .apply(&mut s)
            .unwrap();
        assert_eq!(s.loadouts[0].specialization_ids(), [0; 3]);
    }
    #[test]
    fn неизвестный_код_не_должен_частично_восстановить_набор() {
        let mut s = base();
        let pair = &mut s.loadouts[0];
        pair.restore_specializations([2, 1, 4]).unwrap();
        assert!(pair.restore_specializations([1, 2, 5]).is_err());
        assert!(pair.restore_specializations([1, 0, 4]).is_err());
        assert_eq!(pair.specialization_ids(), [2, 1, 4]);
    }
}
