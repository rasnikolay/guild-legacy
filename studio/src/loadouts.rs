//! Два варианта экипировки одного героя. Набор хранит только
//! ID и ничего не резервирует. Позиции колец запоминаются раздельно.
//! Пустой набор применить нельзя. В непустом наборе отсутствие ссылки
//! снимает броню, но сохраняет обязательное оружие. Потерянная ссылка остаётся до
//! явной правки. Обмен с другим героем требует отдельного действия вне модуля.
//!
//! Владелец кампании передаёт актуальные поколение, ревизию и занятость, сам
//! фиксирует изменения и повышает ревизию. Просмотр хранит только данные сравнения.
//! Перед заменой проверяем всю раскладку. Новых экземпляров и ID не выдаём.

#[path = "skills.rs"]
pub mod skills;
pub mod target;

use crate::campaign::State;
use crate::ids::{HeroId, ItemId};
use crate::inventory::{Equipment, Inventory, InventoryError, Item, Location, Slot};
use skills::Selection;

const SLOTS: [Slot; Slot::COUNT] = Slot::ALL;

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Preset {
    First,
    Second,
}

#[derive(Clone, Debug, Eq, PartialEq)]
pub struct Loadout {
    pub name: String,
    /// Индекс совпадает с `Slot as usize`, как в Equipment.
    pub slots: crate::inventory::Outfit,
    pub selection: Selection,
    pub reserve: Option<skills::Secondary>,
    pub reaction: Option<skills::Branch>,
}

impl Loadout {
    pub fn empty(name: impl Into<String>) -> Self {
        Self {
            name: name.into(),
            selection: Selection::default(),
            reserve: None,
            reaction: None,
            slots: [None; Slot::COUNT],
        }
    }

    pub fn capture(name: impl Into<String>, equipment: &Equipment) -> Self {
        Self {
            name: name.into(),
            selection: Selection::default(),
            reserve: None,
            reaction: None,
            slots: equipment.ids(),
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
        if self.name.trim().is_empty()
            || self.name.chars().count() > 40
            || self.name.chars().any(char::is_control)
        {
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
                && !item.fits(slot)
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
    current: Selection,
    reaction: Option<skills::Branch>,
    reserve: Option<skills::Secondary>,
    modes: [Option<skills::Mode>; 2],
    active_set: Option<Preset>,
    pairs: [Option<skills::Pair>; 2],
    active_pair: Option<Preset>,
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
    pub property: Option<crate::inventory::Property>,
}

impl From<&Item> for ItemView {
    fn from(item: &Item) -> Self {
        Self {
            id: item.id(),
            level: item.level(),
            value: item.value(),
            property: item.effective_property(),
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
    slots: [SlotPreview; Slot::COUNT],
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
            current: Selection::default(),
            reserve: None,
            reaction: None,
            modes: [None; 2],
            active_set: None,
            pairs: [None; 2],
            active_pair: None,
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
        Ok(Self {
            owner,
            sets,
            current: Selection::default(),
            reserve: None,
            reaction: None,
            modes: [None; 2],
            active_set: None,
            pairs: [None; 2],
            active_pair: None,
        })
    }

    pub fn selection(&self) -> Selection {
        self.current
    }

    pub fn set_selection(&mut self, selection: Selection) {
        if self.current != selection {
            self.active_set = None;
        }
        if self.current.secondary != selection.secondary
            || self
                .reserve
                .is_some_and(|skill| !selection.fits_reserve(skill))
        {
            self.reserve = None;
        }
        if self.current.secondary != selection.secondary || self.current.branch != selection.branch
        {
            self.reaction = None;
        }
        self.current = selection;
    }

    pub fn capture_current(&self, name: &str, gear: &Equipment) -> Loadout {
        let mut set = Loadout::capture(name, gear);
        set.selection = self.current;
        set.reserve = self.reserve;
        set.reaction = self.reaction;
        set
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
        self.sets = next.sets;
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
        if target.slots == [None; Slot::COUNT] {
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
        let ids = preview.slots.map(|slot| slot.after.map(|item| item.id));
        inventory
            .outfit(self.owner, ids)
            .map_err(LoadoutError::Inventory)
    }
}

/// По одной паре наборов на каждого владельца. Отсутствие самой вещи допустимо
/// для переноса, а ссылка на ещё не выданный номер недопустима.
pub fn validate_all(all: &[Loadouts], inventory: &Inventory) -> Result<(), &'static str> {
    if all.len() != inventory.heroes().count() {
        return Err("Не совпадает число владельцев наборов.");
    }
    for (i, sets) in all.iter().enumerate() {
        if all[..i].iter().any(|other| other.owner == sets.owner) {
            return Err("Повтор владельца наборов.");
        }
        Loadouts::restore(sets.owner, sets.sets.clone(), inventory).map_err(message)?;
    }
    Ok(())
}

/// Ссылки не переходят к новому владельцу при передаче предмета.
pub fn references(all: &[Loadouts], id: ItemId) -> impl Iterator<Item = (HeroId, Preset, &str)> {
    all.iter().flat_map(move |pair| {
        [Preset::First, Preset::Second]
            .into_iter()
            .filter_map(move |preset| {
                let set = pair.get(preset);
                set.slots
                    .contains(&Some(id))
                    .then_some((pair.owner(), preset, set.name.as_str()))
            })
    })
}

pub type SetRef<'a> = (HeroId, Preset, &'a str);

/// Индекс для одного чтения. Каждая ячейка проверенного набора
/// встречается один раз, порядок такой же, как у references.
pub fn references_by_item(all: &[Loadouts]) -> std::collections::BTreeMap<ItemId, Vec<SetRef<'_>>> {
    let mut index = std::collections::BTreeMap::new();
    for pair in all {
        for preset in [Preset::First, Preset::Second] {
            let set = pair.get(preset);
            for (_, id) in set.entries() {
                index.entry(id).or_insert_with(Vec::new).push((
                    pair.owner(),
                    preset,
                    set.name.as_str(),
                ));
            }
        }
    }
    index
}

pub fn protected_by(all: &[Loadouts], id: ItemId) -> Option<&str> {
    references(all, id).next().map(|(_, _, name)| name)
}

pub fn check_salvage(all: &[Loadouts], id: ItemId) -> Result<(), &'static str> {
    if protected_by(all, id).is_some() {
        return Err("Вещь нужна сохранённому набору. Сначала измените набор.");
    }
    Ok(())
}

pub fn message(error: LoadoutError) -> &'static str {
    match error {
        LoadoutError::InvalidName => "Введите имя от 1 до 40 символов без переносов строк.",
        LoadoutError::DuplicateName => "У другого набора уже есть такое имя.",
        LoadoutError::Missing { .. } => "Вещь утрачена. Сохраните новый состав.",
        LoadoutError::Occupied { .. } => "Вещь надета на другого героя.",
        LoadoutError::HeroAway(_) => "Герой в походе. Сначала завершите вылазку.",
        LoadoutError::ItemAway(_) => "Вещь используется в походе.",
        LoadoutError::Empty => "Сначала сохраните снаряжение.",
        LoadoutError::StalePreview => "Снаряжение изменилось. Проверьте набор ещё раз.",
        _ => "Проверьте владельца и состав набора.",
    }
}

/// Сохранение заменяет ссылки в наборе, применение меняет только экипировку.
/// Поколение экрана проверяет сеанс по одноразовому ключу. Кампания повторно
/// сверяет владельца, ревизию, обе стороны замены и текущую занятость.
#[derive(Clone, Debug, Eq, PartialEq)]
pub struct Plan {
    campaign: std::num::NonZeroU128,
    revision: u64,
    owner: HeroId,
    preset: Preset,
    save: bool,
    replacement: Option<ItemId>,
    before: Loadout,
    after: Loadout,
    values: [Option<ItemView>; Slot::COUNT],
}

impl Plan {
    pub fn new(
        state: &State,
        owner: HeroId,
        preset: Preset,
        name: Option<&str>,
    ) -> Result<Self, &'static str> {
        let locks = state.locks()?;
        locks.guard(&state.inventory, Some(owner), &[])?;
        let sets = state
            .loadouts
            .iter()
            .find(|sets| sets.owner == owner)
            .ok_or("Нет наборов героя.")?;
        let inventory = &state.inventory;
        let gear = inventory.equipped(owner).ok_or("Герой недоступен.")?;
        let saved = sets.get(preset);
        let (before, after) = if let Some(name) = name {
            let target = sets.capture_current(name.trim(), gear);
            sets.clone()
                .save(preset, target.clone(), inventory)
                .map_err(message)?;
            (saved.clone(), target)
        } else {
            let preview = sets
                .preview(
                    preset,
                    inventory,
                    Self::context(owner, state.revision, locks.busy()),
                )
                .map_err(message)?;
            if !preview.changed() && saved.selection == sets.current && !sets.mode_change(preset) {
                return Err("Этот набор уже надет.");
            }
            let mut target = saved.clone();
            target.slots = preview.slots.map(|slot| slot.after.map(|item| item.id));
            let before = sets.capture_current(&saved.name, gear);
            (before, target)
        };
        Ok(Self {
            campaign: state.campaign,
            revision: state.revision,
            owner,
            preset,
            save: name.is_some(),
            replacement: None,
            values: after
                .slots
                .map(|id| id.and_then(|id| inventory.item(id)).map(ItemView::from)),
            before,
            after,
        })
    }

    fn context(hero: HeroId, revision: u64, busy: crate::roster::Busy<'_>) -> Context<'_> {
        Context {
            hero,
            revision,
            generation: revision,
            busy_heroes: busy.heroes,
            busy_items: busy.items,
        }
    }

    pub fn destination(&self) -> (HeroId, Preset) {
        (self.owner, self.preset)
    }

    pub fn before(&self) -> &Loadout {
        &self.before
    }
    pub fn after(&self) -> &Loadout {
        &self.after
    }
    pub fn saving(&self) -> bool {
        self.save
    }

    pub fn apply(&self, next: &mut State) -> Result<bool, &'static str> {
        let name = self.save.then_some(self.after.name.as_str());
        let fresh = match self.replacement {
            Some(id) => Self::replacement(next, self.owner, self.preset, id)?,
            None => Self::new(next, self.owner, self.preset, name)?,
        };
        if fresh != *self {
            return Err(message(LoadoutError::StalePreview));
        }
        let locks = next.locks()?;
        let sets = next
            .loadouts
            .iter_mut()
            .find(|sets| sets.owner == self.owner)
            .ok_or("Нет наборов героя.")?;
        if self.save {
            if self.before == self.after {
                return Ok(false);
            }
            sets.save(self.preset, self.after.clone(), &next.inventory)
                .map_err(message)?;
            return Ok(true);
        }
        let context = Self::context(self.owner, next.revision, locks.busy());
        let preview = sets
            .preview(self.preset, &next.inventory, context)
            .map_err(message)?;
        let changed = sets
            .confirm(preview, &mut next.inventory, context)
            .map_err(message)?;
        let switched = sets.current != self.after.selection || sets.mode_change(self.preset);
        sets.activate(self.preset);
        Ok(changed || switched)
    }
}

#[cfg(test)]
#[path = "loadouts/tests.rs"]
mod tests;
