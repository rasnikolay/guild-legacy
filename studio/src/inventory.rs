//! Имущество хранится только по месту. Линейный поиск по ID не требует синхронизировать
//! второй индекс при обменах и сохраняет порядок склада. При загрузке уникальность
//! проверяется отдельно за O(n log n), включая большие старые склады.
//! Пробные диапазоны относятся к конкретным описаниям. При смене баланса нужен
//! новый код описания, чтобы прежние экземпляры по-прежнему проходили проверку.
//! Здесь проверяется одна вещь. Характеристики героя, подтверждения сеанса,
//! доступ к кузнице, защита последнего пригодного оружия и расчёты казны снаружи.

use crate::ids::{HeroId, ItemId};
use std::collections::BTreeSet;

pub const MAX_LEVEL: u8 = 3;

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Slot {
    Blade,
    Chest,
    Gloves,
    Boots,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Location {
    Equipped(HeroId, Slot),
    Storage,
}

#[derive(Clone, Copy, Debug, Eq, Hash, PartialEq)]
pub enum ItemDef {
    StarterBlade,
    LegacyBlade,
    Blade,
    Chest,
    Gloves,
    Boots,
}

impl ItemDef {
    pub fn slot(self) -> Slot {
        match self {
            Self::StarterBlade | Self::LegacyBlade | Self::Blade => Slot::Blade,
            Self::Chest => Slot::Chest,
            Self::Gloves => Slot::Gloves,
            Self::Boots => Slot::Boots,
        }
    }
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Source {
    Starter,
    Legacy,
    Route,
}

#[derive(Clone, Copy, Debug, Eq, Hash, PartialEq)]
pub enum Quality {
    Gray,
    Green,
    Blue,
}

#[derive(Clone, Copy, Debug, Eq, Hash, PartialEq)]
pub enum Property {
    Group(u32),
    Shield(u32),
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct ItemSpec {
    pub def: ItemDef,
    pub base: u32,
    pub quality: Quality,
    pub property: Option<Property>,
}

impl ItemSpec {
    const STARTER: Self = Self {
        def: ItemDef::StarterBlade,
        base: 3,
        quality: Quality::Gray,
        property: None,
    };

    fn valid(self, source: Source) -> bool {
        use ItemDef::*;
        use Quality::*;

        match self.def {
            StarterBlade => source == Source::Starter && self == Self::STARTER,
            LegacyBlade => {
                matches!(source, Source::Legacy | Source::Route)
                    && self.base > 0
                    && self.quality == Gray
                    && self.property.is_none()
            }
            Blade => {
                let min = match self.quality {
                    Gray => 6,
                    Green => 7,
                    Blue => 8,
                };
                source == Source::Route
                    && (min..=9).contains(&self.base)
                    && matches!(
                        (self.quality, self.property),
                        (_, None)
                            | (Green | Blue, Some(Property::Group(3)))
                            | (Blue, Some(Property::Shield(4)))
                    )
            }
            // Пробные границы для брони. Условные свойства пока только у клинков.
            Chest | Gloves | Boots => {
                source == Source::Route && (1..=9).contains(&self.base) && self.property.is_none()
            }
        }
    }
}

/// Снимок выдачи сохраняется в результате даже после удаления самой вещи.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct IssuedItem {
    pub id: ItemId,
    pub spec: ItemSpec,
    pub source: Source,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct Item {
    issued: IssuedItem,
    level: u8,
    pinned: bool,
    reforged: bool,
}

impl Item {
    pub fn restore(issued: IssuedItem, level: u8, pinned: bool) -> Result<Self, InventoryError> {
        Self::restore_with_reforge(issued, level, pinned, false)
    }

    pub fn restore_with_reforge(
        issued: IssuedItem,
        level: u8,
        pinned: bool,
        reforged: bool,
    ) -> Result<Self, InventoryError> {
        if reforged
            && (issued.spec.def != ItemDef::Blade
                || issued.spec.quality != Quality::Blue
                || issued.spec.property.is_none())
        {
            return Err(InventoryError::InvalidItem);
        }
        if !issued.spec.valid(issued.source)
            || (issued.spec.def == ItemDef::LegacyBlade && issued.id.get() > u128::from(u64::MAX))
        {
            return Err(InventoryError::InvalidItem);
        }
        if level > MAX_LEVEL {
            return Err(InventoryError::LevelLimit);
        }
        if issued.spec.base.checked_add(u32::from(level)).is_none() {
            return Err(InventoryError::ValueOverflow);
        }
        Ok(Self {
            issued,
            level,
            pinned,
            reforged,
        })
    }

    fn starter(id: ItemId) -> Self {
        Self {
            issued: IssuedItem {
                id,
                spec: ItemSpec::STARTER,
                source: Source::Starter,
            },
            level: 0,
            pinned: false,
            reforged: false,
        }
    }

    fn legacy((id, damage): (u64, u32)) -> Result<Self, InventoryError> {
        let issued = IssuedItem {
            id: ItemId::new(id.into()).ok_or(InventoryError::InvalidItem)?,
            spec: ItemSpec {
                def: ItemDef::LegacyBlade,
                base: damage,
                quality: Quality::Gray,
                property: None,
            },
            source: Source::Legacy,
        };
        Self::restore(issued, 0, false)
    }

    pub fn id(&self) -> ItemId {
        self.issued.id
    }

    /// Штатный клинок должен позволять пройти маршрут без заточки и бонусов.
    pub fn usable_blade(&self) -> bool {
        self.slot() == Slot::Blade && self.value() >= ItemSpec::STARTER.base
    }

    pub fn issued(&self) -> IssuedItem {
        self.issued
    }

    pub fn slot(&self) -> Slot {
        self.issued.spec.def.slot()
    }

    pub fn level(&self) -> u8 {
        self.level
    }

    pub fn pinned(&self) -> bool {
        self.pinned
    }

    /// Прирост за ступень равен единице. Сумма проверена при создании экземпляра.
    pub fn value(&self) -> u32 {
        self.issued.spec.base + u32::from(self.level)
    }

    pub fn sharpened(&self) -> Result<Self, InventoryError> {
        Self::restore_with_reforge(self.issued, self.level + 1, self.pinned, self.reforged)
    }

    pub fn reforged(&self) -> bool {
        self.reforged
    }

    pub fn effective_property(&self) -> Option<Property> {
        match (self.reforged, self.issued.spec.property) {
            (true, Some(Property::Group(_))) => Some(Property::Shield(4)),
            (true, Some(Property::Shield(_))) => Some(Property::Group(3)),
            (_, original) => original,
        }
    }

    pub(crate) fn switched(&self) -> Result<Self, InventoryError> {
        Self::restore_with_reforge(self.issued, self.level, self.pinned, !self.reforged)
    }
}

#[derive(Clone, Debug, Eq, PartialEq)]
pub struct Equipment {
    slots: [Option<Item>; 4],
}

impl Equipment {
    fn with_blade(blade: Item) -> Self {
        Self {
            slots: [Some(blade), None, None, None],
        }
    }

    /// На входе только занятые позиции. Повтор строки нельзя затереть при чтении.
    pub fn restore(
        entries: impl IntoIterator<Item = (Slot, Item)>,
    ) -> Result<Self, InventoryError> {
        let mut slots = [None; 4];
        for (slot, item) in entries {
            if slot != item.slot() {
                return Err(InventoryError::WrongSlot);
            }
            if slots[slot as usize].replace(item).is_some() {
                return Err(InventoryError::DuplicateSlot);
            }
        }
        if slots[Slot::Blade as usize].is_none() {
            return Err(InventoryError::MissingBlade);
        }
        Ok(Self { slots })
    }

    pub fn get(&self, slot: Slot) -> Option<&Item> {
        self.slots[slot as usize].as_ref()
    }

    pub fn items(&self) -> impl Iterator<Item = &Item> {
        self.slots.iter().flatten()
    }

    fn worn(&self, id: ItemId) -> Result<&Item, InventoryError> {
        self.items()
            .find(|item| item.id() == id)
            .ok_or(InventoryError::NotEquipped)
    }
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum InventoryError {
    InvalidItem,
    DuplicateItem,
    IdAboveCounter,
    IdExhausted,
    WrongSlot,
    DuplicateSlot,
    MissingBlade,
    NoHeroes,
    DuplicateHero,
    UnknownHero,
    UnknownItem,
    NotInStorage,
    NotEquipped,
    StaleExchange,
    SameHero,
    BladeRequired,
    PinUnchanged,
    Pinned,
    LevelLimit,
    ValueOverflow,
}

#[derive(Clone, Debug, Eq, PartialEq)]
pub struct Inventory {
    heroes: Vec<(HeroId, Equipment)>,
    storage: Vec<Item>,
    last_item_id: ItemId,
}

impl Inventory {
    pub fn new(hero: HeroId) -> Self {
        let id = ItemId::new(1).expect("ненулевой первый номер");
        Self {
            heroes: vec![(hero, Equipment::with_blade(Item::starter(id)))],
            storage: Vec::new(),
            last_item_id: id,
        }
    }

    /// Счётчик может превышать все оставшиеся номера после разбора.
    pub fn restore(
        last_item_id: ItemId,
        heroes: impl IntoIterator<Item = (HeroId, Equipment)>,
        storage: Vec<Item>,
    ) -> Result<Self, InventoryError> {
        let inventory = Self {
            heroes: heroes.into_iter().collect(),
            storage,
            last_item_id,
        };
        if inventory.heroes.is_empty() {
            return Err(InventoryError::NoHeroes);
        }
        let mut owners = BTreeSet::new();
        for (hero, _) in &inventory.heroes {
            if !owners.insert(*hero) {
                return Err(InventoryError::DuplicateHero);
            }
        }
        let mut seen = BTreeSet::new();
        for item in inventory.items() {
            if item.id() > last_item_id {
                return Err(InventoryError::IdAboveCounter);
            }
            if !seen.insert(item.id()) {
                return Err(InventoryError::DuplicateItem);
            }
        }
        Ok(inventory)
    }

    /// Только при переносе R01 выводим последний номер из наличия.
    /// Пары содержат прежние (ID, урон) в исходном порядке.
    pub fn migrate(
        hero: HeroId,
        blade: (u64, u32),
        storage: impl IntoIterator<Item = (u64, u32)>,
    ) -> Result<Self, InventoryError> {
        let blade = Item::legacy(blade)?;
        let storage = storage
            .into_iter()
            .map(Item::legacy)
            .collect::<Result<Vec<_>, _>>()?;
        let last = storage.iter().map(Item::id).fold(blade.id(), ItemId::max);
        Self::restore(last, [(hero, Equipment::with_blade(blade))], storage)
    }

    /// После проверки прежнего профиля R01 у игрока может не быть пути
    /// к первой победе и открытию кузницы. Вызывать только в переносе R02.
    pub fn ensure_starter_blade(&mut self) -> Result<Option<ItemId>, InventoryError> {
        if self.items().any(Item::usable_blade) {
            return Ok(None);
        }
        let spare = Item::starter(self.next_id()?);
        self.storage.push(spare);
        self.last_item_id = spare.id();
        Ok(Some(spare.id()))
    }

    /// Для v3 вызывающий уже подтвердил происхождение последней награды.
    pub fn migrate_with_reward(
        hero: HeroId,
        blade: (u64, u32),
        storage: impl IntoIterator<Item = (u64, u32)>,
        reward: u64,
    ) -> Result<Self, InventoryError> {
        let mut inventory = Self::migrate(hero, blade, storage)?;
        let id = ItemId::new(reward.into()).ok_or(InventoryError::InvalidItem)?;
        inventory.item_mut(id)?.issued.source = Source::Route;
        Ok(inventory)
    }

    pub fn last_item_id(&self) -> ItemId {
        self.last_item_id
    }

    pub fn heroes(&self) -> impl Iterator<Item = (HeroId, &Equipment)> {
        self.heroes.iter().map(|(hero, gear)| (*hero, gear))
    }

    pub fn equipped(&self, hero: HeroId) -> Option<&Equipment> {
        self.heroes()
            .find(|(owner, _)| *owner == hero)
            .map(|(_, gear)| gear)
    }

    pub fn storage(&self) -> &[Item] {
        &self.storage
    }

    pub fn items(&self) -> impl Iterator<Item = &Item> {
        self.heroes()
            .flat_map(|(_, gear)| gear.items())
            .chain(&self.storage)
    }

    pub fn item(&self, id: ItemId) -> Option<&Item> {
        self.items().find(|item| item.id() == id)
    }

    pub fn location(&self, id: ItemId) -> Option<Location> {
        for (hero, gear) in self.heroes() {
            if let Ok(item) = gear.worn(id) {
                return Some(Location::Equipped(hero, item.slot()));
            }
        }
        self.storage
            .iter()
            .any(|item| item.id() == id)
            .then_some(Location::Storage)
    }

    fn item_mut(&mut self, id: ItemId) -> Result<&mut Item, InventoryError> {
        self.heroes
            .iter_mut()
            .flat_map(|(_, gear)| gear.slots.iter_mut().flatten())
            .chain(&mut self.storage)
            .find(|item| item.id() == id)
            .ok_or(InventoryError::UnknownItem)
    }

    fn hero_index(&self, hero: HeroId) -> Result<usize, InventoryError> {
        self.heroes
            .iter()
            .position(|(owner, _)| *owner == hero)
            .ok_or(InventoryError::UnknownHero)
    }

    fn storage_index(&self, id: ItemId) -> Result<usize, InventoryError> {
        self.storage
            .iter()
            .position(|item| item.id() == id)
            .ok_or(InventoryError::NotInStorage)
    }

    pub(crate) fn next_id(&self) -> Result<ItemId, InventoryError> {
        self.last_item_id
            .get()
            .checked_add(1)
            .and_then(ItemId::new)
            .ok_or(InventoryError::IdExhausted)
    }

    pub fn add_hero(&mut self, hero: HeroId) -> Result<IssuedItem, InventoryError> {
        if self.equipped(hero).is_some() {
            return Err(InventoryError::DuplicateHero);
        }
        let blade = Item::starter(self.next_id()?);
        self.heroes.push((hero, Equipment::with_blade(blade)));
        self.last_item_id = blade.id();
        Ok(blade.issued())
    }

    pub fn issue(&mut self, spec: ItemSpec) -> Result<IssuedItem, InventoryError> {
        if matches!(spec.def, ItemDef::StarterBlade | ItemDef::LegacyBlade) {
            return Err(InventoryError::InvalidItem);
        }
        let issued = IssuedItem {
            id: self.next_id()?,
            spec,
            source: Source::Route,
        };
        let item = Item::restore(issued, 0, false)?;
        self.storage.push(item);
        self.last_item_id = issued.id;
        Ok(issued)
    }

    /// Только со склада. Уже надетая вещь требует отдельного подтверждения обмена.
    pub fn equip(&mut self, hero: HeroId, id: ItemId) -> Result<(), InventoryError> {
        let owner = self.hero_index(hero)?;
        let row = self.storage_index(id)?;
        let item = self.storage[row];
        let slot = &mut self.heroes[owner].1.slots[item.slot() as usize];
        if let Some(previous) = slot.replace(item) {
            self.storage[row] = previous;
        } else {
            self.storage.remove(row);
        }
        Ok(())
    }

    pub fn unequip(&mut self, hero: HeroId, id: ItemId) -> Result<(), InventoryError> {
        let owner = self.hero_index(hero)?;
        let gear = &mut self.heroes[owner].1;
        let item = *gear.worn(id)?;
        if item.slot() == Slot::Blade {
            return Err(InventoryError::BladeRequired);
        }
        self.storage.push(item);
        gear.slots[item.slot() as usize] = None;
        Ok(())
    }

    /// Подтверждение фиксирует обоих владельцев и обе вещи, включая пустую цель.
    pub fn exchange(
        &mut self,
        from: HeroId,
        to: HeroId,
        id: ItemId,
        expected_target: Option<ItemId>,
    ) -> Result<(), InventoryError> {
        let indices = [self.hero_index(from)?, self.hero_index(to)?];
        let [source, target] = self
            .heroes
            .get_disjoint_mut(indices)
            .map_err(|_| InventoryError::SameHero)?;
        let slot = source.1.worn(id)?.slot();
        if target.1.get(slot).map(Item::id) != expected_target {
            return Err(InventoryError::StaleExchange);
        }
        std::mem::swap(
            &mut source.1.slots[slot as usize],
            &mut target.1.slots[slot as usize],
        );
        Ok(())
    }

    pub fn set_pinned(&mut self, id: ItemId, pinned: bool) -> Result<(), InventoryError> {
        let item = self.item_mut(id)?;
        if item.pinned == pinned {
            return Err(InventoryError::PinUnchanged);
        }
        item.pinned = pinned;
        Ok(())
    }

    pub(crate) fn reforge(&mut self, id: ItemId) -> Result<(), InventoryError> {
        let item = self.item_mut(id)?;
        *item = item.switched()?;
        Ok(())
    }

    pub fn sharpen(&mut self, id: ItemId) -> Result<(), InventoryError> {
        let item = self.item_mut(id)?;
        *item = item.sharpened()?;
        Ok(())
    }

    /// Низкоуровневый шаг после проверки условий разбора в кузнице.
    pub fn remove_from_storage(&mut self, id: ItemId) -> Result<Item, InventoryError> {
        let row = self.storage_index(id)?;
        if self.storage[row].pinned() {
            return Err(InventoryError::Pinned);
        }
        Ok(self.storage.remove(row))
    }
}

#[cfg(test)]
#[path = "inventory/tests.rs"]
mod tests;
