//! Имущество хранится только по месту. Линейный поиск по ID не требует синхронизировать
//! второй индекс при обменах и сохраняет порядок склада. При загрузке уникальность
//! проверяется отдельно за O(n log n), включая большие старые склады.
//! Пробные диапазоны относятся к конкретным описаниям. При смене баланса нужен
//! новый код описания, чтобы прежние экземпляры по-прежнему проходили проверку.
//! Здесь проверяется одна вещь. Характеристики героя, подтверждения сеанса,
//! доступ к кузнице, защита последнего пригодного оружия и расчёты казны снаружи.

use crate::collections::Part;
use crate::ids::{HeroId, ItemId};
use std::collections::BTreeSet;

pub const MAX_LEVEL: u8 = 3;

#[derive(Clone, Copy, Debug, Eq, Hash, Ord, PartialEq, PartialOrd)]
#[repr(u8)]
pub enum Slot {
    Blade = 0,
    Chest = 1,
    Gloves = 2,
    Boots = 3,
    Helm = 4,
    Belt = 5,
    Cloak = 6,
    Amulet = 7,
    Offhand = 8,
    Bracers = 9,
    Shoulders = 10,
    Brooch = 11,
    Ring1 = 12,
    Ring2 = 13,
    Seal = 14,
    Relic = 15,
}

impl Slot {
    pub const COUNT: usize = 16;
    pub const ALL: [Self; Self::COUNT] = [
        Self::Blade,
        Self::Chest,
        Self::Gloves,
        Self::Boots,
        Self::Helm,
        Self::Belt,
        Self::Cloak,
        Self::Amulet,
        Self::Offhand,
        Self::Bracers,
        Self::Shoulders,
        Self::Brooch,
        Self::Ring1,
        Self::Ring2,
        Self::Seal,
        Self::Relic,
    ];

    pub const fn is_ring(self) -> bool {
        matches!(self, Self::Ring1 | Self::Ring2)
    }

    pub const fn is_attack(self) -> bool {
        matches!(
            self,
            Self::Blade
                | Self::Gloves
                | Self::Amulet
                | Self::Offhand
                | Self::Bracers
                | Self::Ring1
                | Self::Ring2
                | Self::Relic
        )
    }
}

pub type Outfit = [Option<ItemId>; Slot::COUNT];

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
    Helm,
    Belt,
    Cloak,
    Amulet,
    Offhand,
    Bracers,
    Shoulders,
    Brooch,
    Ring,
    Seal,
    Relic,
}

impl ItemDef {
    pub fn slot(self) -> Slot {
        match self {
            Self::StarterBlade | Self::LegacyBlade | Self::Blade => Slot::Blade,
            Self::Chest => Slot::Chest,
            Self::Gloves => Slot::Gloves,
            Self::Boots => Slot::Boots,
            Self::Helm => Slot::Helm,
            Self::Belt => Slot::Belt,
            Self::Cloak => Slot::Cloak,
            Self::Amulet => Slot::Amulet,
            Self::Offhand => Slot::Offhand,
            Self::Bracers => Slot::Bracers,
            Self::Shoulders => Slot::Shoulders,
            Self::Brooch => Slot::Brooch,
            Self::Ring => Slot::Ring1,
            Self::Seal => Slot::Seal,
            Self::Relic => Slot::Relic,
        }
    }
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Source {
    Starter,
    Legacy,
    Route,
    /// Постоянный код части, сохранённый вместе с экземпляром.
    Collection(u8),
}

impl Source {
    pub fn part(self) -> Option<Part> {
        match self {
            Self::Collection(code) => Part::new(code),
            _ => None,
        }
    }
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

        if let Source::Collection(code) = source {
            return Part::new(code).is_some_and(|part| part.accepts(self));
        }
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
            Chest | Gloves | Boots | Helm | Belt | Cloak | Amulet | Offhand | Bracers
            | Shoulders | Brooch | Ring | Seal | Relic => {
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
    slot: Slot,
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
            slot: issued.spec.def.slot(),
            level,
            pinned,
            reforged,
        })
    }

    fn starter(id: ItemId) -> Self {
        Self {
            slot: Slot::Blade,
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

    pub fn part(&self) -> Option<Part> {
        self.issued.source.part()
    }

    pub fn slot(&self) -> Slot {
        self.slot
    }

    pub fn fits(&self, slot: Slot) -> bool {
        self.slot == slot || (self.slot.is_ring() && slot.is_ring())
    }

    /// Расположение не меняет ни исходный вид вещи, ни её номер.
    pub fn at_slot(mut self, slot: Slot) -> Result<Self, InventoryError> {
        if !self.fits(slot) {
            return Err(InventoryError::WrongSlot);
        }
        self.slot = slot;
        Ok(self)
    }

    fn stored(mut self) -> Self {
        self.slot = self.issued.spec.def.slot();
        self
    }

    pub(crate) fn unambiguous_slot(&self) -> Result<Slot, InventoryError> {
        if self.slot.is_ring() {
            return Err(InventoryError::WrongSlot);
        }
        Ok(self.slot)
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
        Self::restore_with_reforge(self.issued, self.level + 1, self.pinned, self.reforged)?
            .at_slot(self.slot)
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
    slots: [Option<Item>; Slot::COUNT],
}

impl Equipment {
    fn with_blade(blade: Item) -> Self {
        let mut slots = [None; Slot::COUNT];
        slots[Slot::Blade as usize] = Some(blade);
        Self { slots }
    }

    /// На входе только занятые позиции. Повтор строки нельзя затереть при чтении.
    pub fn restore(
        entries: impl IntoIterator<Item = (Slot, Item)>,
    ) -> Result<Self, InventoryError> {
        let mut slots = [None; Slot::COUNT];
        for (slot, item) in entries {
            let item = item.at_slot(slot)?;
            if slots[slot as usize].is_some() {
                return Err(InventoryError::DuplicateSlot);
            }
            if slots
                .iter()
                .flatten()
                .any(|worn: &Item| worn.id() == item.id())
            {
                return Err(InventoryError::DuplicateItem);
            }
            slots[slot as usize] = Some(item);
        }
        if slots[Slot::Blade as usize].is_none() {
            return Err(InventoryError::MissingBlade);
        }
        Ok(Self { slots })
    }

    pub fn get(&self, slot: Slot) -> Option<&Item> {
        self.slots[slot as usize].as_ref()
    }

    pub fn ids(&self) -> Outfit {
        Slot::ALL.map(|slot| self.get(slot).map(Item::id))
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
    extended: bool,
    first_part: Option<ItemId>,
    found_parts: u64,
}

impl Inventory {
    pub fn new(hero: HeroId) -> Self {
        let id = ItemId::new(1).expect("ненулевой первый номер");
        Self {
            heroes: vec![(hero, Equipment::with_blade(Item::starter(id)))],
            storage: Vec::new(),
            last_item_id: id,
            extended: false,
            first_part: None,
            found_parts: 0,
        }
    }

    /// Счётчик может превышать все оставшиеся номера после разбора.
    pub fn restore(
        last_item_id: ItemId,
        heroes: impl IntoIterator<Item = (HeroId, Equipment)>,
        storage: Vec<Item>,
    ) -> Result<Self, InventoryError> {
        let mut inventory = Self {
            heroes: heroes.into_iter().collect(),
            storage,
            last_item_id,
            extended: false,
            first_part: None,
            found_parts: 0,
        };
        if inventory
            .storage
            .iter()
            .any(|item| item.slot() != item.issued.spec.def.slot())
        {
            return Err(InventoryError::WrongSlot);
        }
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
        let mut first: Option<ItemId> = None;
        let mut found = 0;
        for item in inventory.items() {
            if let Some(part) = item.part() {
                if item.id().get() == 1 {
                    return Err(InventoryError::InvalidItem);
                }
                first = Some(first.map_or(item.id(), |id| id.min(item.id())));
                found |= part.bit();
            }
            if item.id() > last_item_id {
                return Err(InventoryError::IdAboveCounter);
            }
            if !seen.insert(item.id()) {
                return Err(InventoryError::DuplicateItem);
            }
        }
        // Метка требует v8 даже при одном клинке и четырёх исходных местах.
        let extended = first.is_some() || inventory.items().any(|item| item.slot() > Slot::Boots);
        inventory.extended = extended;
        inventory.first_part = first;
        inventory.found_parts = found;
        Ok(inventory)
    }

    /// При разборе и возврате меняется наличие, история открытий остаётся.
    pub(crate) fn with_storage(&self, storage: Vec<Item>) -> Result<Self, InventoryError> {
        let mut next = Self::restore(
            self.last_item_id,
            self.heroes().map(|(hero, gear)| (hero, gear.clone())),
            storage,
        )?;
        next.extended |= self.extended;
        if let Some(first) = self.first_part {
            next.restore_first_part(first, self.found_parts)?;
        }
        Ok(next)
    }

    pub fn first_part(&self) -> Option<ItemId> {
        self.first_part
    }

    /// Разные найденные части, в том числе разобранные. Не даёт боевых бонусов.
    pub fn found_parts(&self) -> u64 {
        self.found_parts
    }

    /// Вызывать только при чтении после проверки формата и списка экземпляров.
    pub fn restore_first_part(&mut self, first: ItemId, found: u64) -> Result<(), InventoryError> {
        if first.get() < 2
            || first > self.last_item_id
            || self.first_part.is_some_and(|id| id < first)
            || self.item(first).is_some_and(|item| item.part().is_none())
            || found == 0
            || found & !crate::collections::active_mask() != 0
            || found & self.found_parts != self.found_parts
            || u128::from(found.count_ones()) > self.last_item_id.get() - first.get() + 1
        {
            return Err(InventoryError::InvalidItem);
        }
        self.first_part = Some(first);
        self.found_parts = found;
        self.extended = true;
        Ok(())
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

    /// Сохраняется и после разбора последней вещи из дополнительных мест.
    pub fn extended(&self) -> bool {
        self.extended
    }

    pub fn retain_extension(&mut self) {
        self.extended = true;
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
        self.id_after(1)
    }

    pub(crate) fn id_after(&self, count: usize) -> Result<ItemId, InventoryError> {
        self.last_item_id
            .get()
            .checked_add(count as u128)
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
        self.issue_from(spec, Source::Route)
    }

    pub(crate) fn issue_from(
        &mut self,
        spec: ItemSpec,
        source: Source,
    ) -> Result<IssuedItem, InventoryError> {
        if matches!(spec.def, ItemDef::StarterBlade | ItemDef::LegacyBlade) {
            return Err(InventoryError::InvalidItem);
        }
        let issued = IssuedItem {
            id: self.next_id()?,
            spec,
            source,
        };
        let item = Item::restore(issued, 0, false)?;
        if let Some(part) = item.part() {
            self.first_part.get_or_insert(item.id());
            self.found_parts |= part.bit();
        }
        self.extended |= self.first_part.is_some() || item.slot() > Slot::Boots;
        self.storage.push(item);
        self.last_item_id = issued.id;
        Ok(issued)
    }

    /// Только со склада. Уже надетая вещь требует отдельного подтверждения обмена.
    pub fn equip(&mut self, hero: HeroId, id: ItemId) -> Result<(), InventoryError> {
        let slot = self.storage[self.storage_index(id)?].unambiguous_slot()?;
        self.equip_at(hero, id, slot)
    }

    pub fn equip_at(
        &mut self,
        hero: HeroId,
        id: ItemId,
        target: Slot,
    ) -> Result<(), InventoryError> {
        let owner = self.hero_index(hero)?;
        let row = self.storage_index(id)?;
        let item = self.storage[row].at_slot(target)?;
        let slot = &mut self.heroes[owner].1.slots[target as usize];
        if let Some(previous) = slot.replace(item) {
            self.storage[row] = previous.stored();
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
        self.storage.push(item.stored());
        gear.slots[item.slot() as usize] = None;
        Ok(())
    }

    /// Проверяем всю раскладку до замены. Кольца могут одновременно поменяться местами.
    pub(crate) fn outfit(&mut self, hero: HeroId, ids: Outfit) -> Result<bool, InventoryError> {
        let owner = self.hero_index(hero)?;
        let before = &self.heroes[owner].1;
        if before.ids() == ids {
            return Ok(false);
        }
        let mut entries = Vec::new();
        for (slot, id) in Slot::ALL.into_iter().zip(ids) {
            if let Some(id) = id {
                let item = before
                    .items()
                    .chain(&self.storage)
                    .find(|i| i.id() == id)
                    .ok_or(InventoryError::NotInStorage)?;
                entries.push((slot, *item));
            }
        }
        let after = Equipment::restore(entries)?;
        self.storage.retain(|i| !ids.contains(&Some(i.id())));
        self.storage.extend(
            before
                .items()
                .filter(|i| !ids.contains(&Some(i.id())))
                .map(|i| i.stored()),
        );
        self.heroes[owner].1 = after;
        Ok(true)
    }

    /// Подтверждение фиксирует обоих владельцев и обе вещи, включая пустую цель.
    pub fn exchange(
        &mut self,
        from: HeroId,
        to: HeroId,
        id: ItemId,
        expected_target: Option<ItemId>,
    ) -> Result<(), InventoryError> {
        let slot = self
            .item(id)
            .ok_or(InventoryError::UnknownItem)?
            .unambiguous_slot()?;
        self.exchange_at(from, to, id, expected_target, slot)
    }

    pub fn exchange_at(
        &mut self,
        from: HeroId,
        to: HeroId,
        id: ItemId,
        expected_target: Option<ItemId>,
        target_slot: Slot,
    ) -> Result<(), InventoryError> {
        let indices = [self.hero_index(from)?, self.hero_index(to)?];
        let [source, target] = self
            .heroes
            .get_disjoint_mut(indices)
            .map_err(|_| InventoryError::SameHero)?;
        let incoming = *source.1.worn(id)?;
        let old = target.1.get(target_slot).copied();
        if old.as_ref().map(Item::id) != expected_target {
            return Err(InventoryError::StaleExchange);
        }
        let moved = incoming.at_slot(target_slot)?;
        source.1.slots[incoming.slot() as usize] =
            old.map(|item| item.at_slot(incoming.slot())).transpose()?;
        target.1.slots[target_slot as usize] = Some(moved);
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
