//! Два варианта экипировки одного героя на четырёх местах R02. Набор хранит только
//! ID и ничего не резервирует. При расширении числа мест потребуется перенос ссылок.
//! Пустой набор применить нельзя. В непустом наборе отсутствие ссылки
//! снимает броню, но сохраняет обязательное оружие. Потерянная ссылка остаётся до
//! явной правки. Обмен с другим героем требует отдельного действия вне модуля.
//!
//! Владелец кампании передаёт актуальные поколение, ревизию и занятость, сам
//! фиксирует изменения и повышает ревизию. Просмотр хранит только данные сравнения.
//! При подтверждении временно копируем Inventory, чтобы даже ошибка последнего
//! обмена не оставила частичный результат. Новых экземпляров и ID не выдаём.

use crate::ids::{HeroId, ItemId};
use crate::inventory::{Equipment, Inventory, InventoryError, Item, Location, Slot};

const SLOTS: [Slot; 4] = [Slot::Blade, Slot::Chest, Slot::Gloves, Slot::Boots];

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Preset {
    First,
    Second,
}

#[derive(Clone, Debug, Eq, PartialEq)]
pub struct Loadout {
    pub name: String,
    /// Индекс совпадает с `Slot as usize`, как в Equipment.
    pub slots: [Option<ItemId>; 4],
}

impl Loadout {
    pub fn empty(name: impl Into<String>) -> Self {
        Self {
            name: name.into(),
            slots: [None; 4],
        }
    }

    pub fn capture(name: impl Into<String>, equipment: &Equipment) -> Self {
        Self {
            name: name.into(),
            slots: SLOTS.map(|slot| equipment.get(slot).map(Item::id)),
        }
    }

    fn entries(&self) -> impl Iterator<Item = (Slot, ItemId)> {
        SLOTS
            .into_iter()
            .zip(self.slots)
            .filter_map(|(slot, id)| id.map(|id| (slot, id)))
    }

    /// Позволяет исправить сразу все потерянные ссылки, в том числе после загрузки.
    pub fn missing(&self, inventory: &Inventory) -> impl Iterator<Item = (Slot, ItemId)> {
        self.entries()
            .filter(move |&(_, id)| inventory.item(id).is_none())
    }

    fn validate(&self, inventory: &Inventory) -> Result<(), LoadoutError> {
        if self.name.trim().is_empty() || self.name.chars().any(char::is_control) {
            return Err(LoadoutError::InvalidName);
        }
        for (slot, id) in self.entries() {
            if self.slots[..slot as usize].contains(&Some(id)) {
                return Err(LoadoutError::DuplicateItem(id));
            }
            if id > inventory.last_item_id() {
                return Err(LoadoutError::Unissued(id));
            }
            if let Some(item) = inventory.item(id)
                && item.slot() != slot
            {
                return Err(LoadoutError::WrongSlot { slot, id });
            }
        }
        Ok(())
    }

    fn check_ownership(&self, owner: HeroId, inventory: &Inventory) -> Result<(), LoadoutError> {
        for (slot, id) in self.entries() {
            match inventory.location(id) {
                None => return Err(LoadoutError::Missing { slot, id }),
                Some(Location::Equipped(hero, _)) if hero != owner => {
                    return Err(LoadoutError::Occupied { id, hero });
                }
                _ => {}
            }
        }
        Ok(())
    }
}

#[derive(Clone, Debug, Eq, PartialEq)]
pub struct Loadouts {
    owner: HeroId,
    sets: [Loadout; 2],
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum LoadoutError {
    UnknownHero(HeroId),
    WrongOwner,
    InvalidName,
    DuplicateName,
    DuplicateItem(ItemId),
    Unissued(ItemId),
    WrongSlot { slot: Slot, id: ItemId },
    Missing { slot: Slot, id: ItemId },
    Occupied { id: ItemId, hero: HeroId },
    HeroAway(HeroId),
    ItemAway(ItemId),
    Empty,
    StalePreview,
    Inventory(InventoryError),
}

/// Актуальные ограничения кампании для выбранного героя. Занятость включает
/// зарезервированные вещи, даже если на складе они ещё видны.
#[derive(Clone, Copy, Debug)]
pub struct Context<'a> {
    pub hero: HeroId,
    pub generation: u64,
    pub revision: u64,
    pub busy_heroes: &'a [HeroId],
    pub busy_items: &'a [ItemId],
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct ItemView {
    pub id: ItemId,
    pub level: u8,
    pub value: u32,
}

impl From<&Item> for ItemView {
    fn from(item: &Item) -> Self {
        Self {
            id: item.id(),
            level: item.level(),
            value: item.value(),
        }
    }
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct SlotPreview {
    pub before: Option<ItemView>,
    pub after: Option<ItemView>,
}

/// Одноразовое подтверждение. Отмена просто отбрасывает просмотр.
#[derive(Debug, Eq, PartialEq)]
pub struct Preview {
    owner: HeroId,
    generation: u64,
    revision: u64,
    preset: Preset,
    target: Loadout,
    slots: [SlotPreview; 4],
}

impl Preview {
    pub fn slot(&self, slot: Slot) -> SlotPreview {
        self.slots[slot as usize]
    }

    pub fn changed(&self) -> bool {
        self.slots.iter().any(|slot| slot.before != slot.after)
    }
}

impl Loadouts {
    /// Только при переносе профиля без сохранённых вариантов.
    pub fn migrate(owner: HeroId, inventory: &Inventory) -> Result<Self, LoadoutError> {
        let equipment = inventory
            .equipped(owner)
            .ok_or(LoadoutError::UnknownHero(owner))?;
        Ok(Self {
            owner,
            sets: [
                Loadout::capture("Первый", equipment),
                Loadout::empty("Второй"),
            ],
        })
    }

    /// Допускаем утраченные и занятые ссылки, но исключаем подмену будущей выдачей.
    pub fn restore(
        owner: HeroId,
        sets: [Loadout; 2],
        inventory: &Inventory,
    ) -> Result<Self, LoadoutError> {
        if inventory.equipped(owner).is_none() {
            return Err(LoadoutError::UnknownHero(owner));
        }
        for set in &sets {
            set.validate(inventory)?;
        }
        if sets[0].name.trim() == sets[1].name.trim() {
            return Err(LoadoutError::DuplicateName);
        }
        Ok(Self { owner, sets })
    }

    pub fn owner(&self) -> HeroId {
        self.owner
    }

    pub fn get(&self, preset: Preset) -> &Loadout {
        &self.sets[preset as usize]
    }

    /// Меняет только ссылки. Занятость в походе проверяется при смене экипировки.
    pub fn save(
        &mut self,
        preset: Preset,
        set: Loadout,
        inventory: &Inventory,
    ) -> Result<(), LoadoutError> {
        let mut sets = self.sets.clone();
        sets[preset as usize] = set;
        let next = Self::restore(self.owner, sets, inventory)?;
        next.get(preset).check_ownership(self.owner, inventory)?;
        *self = next;
        Ok(())
    }

    pub fn preview(
        &self,
        preset: Preset,
        inventory: &Inventory,
        context: Context<'_>,
    ) -> Result<Preview, LoadoutError> {
        if context.hero != self.owner {
            return Err(LoadoutError::WrongOwner);
        }
        let gear = inventory
            .equipped(self.owner)
            .ok_or(LoadoutError::UnknownHero(self.owner))?;
        if context.busy_heroes.contains(&self.owner) {
            return Err(LoadoutError::HeroAway(self.owner));
        }
        let target = self.get(preset);
        if target.slots == [None; 4] {
            return Err(LoadoutError::Empty);
        }
        target.validate(inventory)?;
        target.check_ownership(self.owner, inventory)?;
        for id in gear
            .items()
            .map(Item::id)
            .chain(target.slots.into_iter().flatten())
        {
            if context.busy_items.contains(&id) {
                return Err(LoadoutError::ItemAway(id));
            }
        }
        let slots = SLOTS.map(|slot| {
            let before = gear.get(slot).map(ItemView::from);
            let after = match target.slots[slot as usize] {
                Some(id) => inventory.item(id).map(ItemView::from),
                None if slot == Slot::Blade => before,
                None => None,
            };
            SlotPreview { before, after }
        });
        Ok(Preview {
            owner: self.owner,
            generation: context.generation,
            revision: context.revision,
            preset,
            target: target.clone(),
            slots,
        })
    }

    /// Возвращает true только при фактической смене экипировки.
    pub fn confirm(
        &self,
        preview: Preview,
        inventory: &mut Inventory,
        context: Context<'_>,
    ) -> Result<bool, LoadoutError> {
        if preview.generation != context.generation
            || preview.revision != context.revision
            || preview.owner != self.owner
        {
            return Err(LoadoutError::StalePreview);
        }
        if self.preview(preview.preset, inventory, context)? != preview {
            return Err(LoadoutError::StalePreview);
        }
        if !preview.changed() {
            return Ok(false);
        }
        let mut next = inventory.clone();
        for change in preview.slots {
            if change.before == change.after {
                continue;
            }
            if let Some(item) = change.after {
                next.equip(self.owner, item.id)
                    .map_err(LoadoutError::Inventory)?;
            } else if let Some(item) = change.before {
                next.unequip(self.owner, item.id)
                    .map_err(LoadoutError::Inventory)?;
            }
        }
        *inventory = next;
        Ok(true)
    }
}

#[cfg(test)]
#[path = "loadouts/tests.rs"]
mod tests;
