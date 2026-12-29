//! В списке хранятся только герои и их развитие. Вещи остаются в общем Inventory,
//! места в Formation. Для небольшой группы сверяем владельцев перебором по ID.
//! Кампания передаёт подтверждённые факты, текущие ограничения и версию сеанса,
//! проверяет фазу, однократность итогов похода и записывает изменения общей ревизией.

use crate::{
    formation::{self, Formation},
    growth::{ChoiceChange, ChoiceContext, GrowthError, PersonalChoice, PersonalProgress},
    ids::{HeroId, ItemId},
    inventory::{Inventory, InventoryError, IssuedItem, Item, Location, Slot},
};

pub mod company;

pub const MAX_MEMBERS: usize = 3;

/// Совместимость с прототипом R03. Для новых походов действует formation::MAX_PARTICIPANTS.
pub const PARTY_LIMIT: usize = 2;

#[derive(Clone, Debug, Eq, PartialEq)]
pub struct Hero {
    pub id: HeroId,
    pub name: String,
    pub progress: PersonalProgress,
}

#[derive(Clone, Debug, Eq, PartialEq)]
pub struct Roster {
    founder: HeroId,
    heroes: Vec<Hero>,
}

/// ID задан фактом кампании и остаётся тем же при повторной доставке.
#[derive(Debug)]
pub enum JoinFact {
    Unconfirmed,
    Confirmed { id: HeroId, name: String },
}

/// Недоступные для данного действия назначения, включая занятые вещи.
#[derive(Clone, Copy, Debug, Default)]
pub struct Busy<'a> {
    pub heroes: &'a [HeroId],
    pub items: &'a [ItemId],
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct Version {
    pub generation: u64,
    pub revision: u64,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Error {
    InvalidName,
    UnknownHero(HeroId),
    DuplicateHero(HeroId),
    OwnerMismatch,
    Unconfirmed,
    HeroBusy(HeroId),
    ItemBusy(ItemId),
    StalePreview,
    Inventory(InventoryError),
    Growth(GrowthError),
    Formation(formation::FormationError),
}

/// Сеанс хранит просмотр до отмены или одного подтверждения.
/// Для обоих героев результатом будет содержимое противоположного слота.
#[derive(Clone, Debug, Eq, PartialEq)]
pub struct Preview {
    version: Version,
    previous_owner: Option<(HeroId, String)>,
    recipient: (HeroId, String),
    incoming: Item,
    slot: Slot,
    replaced: Option<Item>,
}

impl Preview {
    /// None означает склад.
    pub fn previous_owner(&self) -> Option<(HeroId, &str)> {
        self.previous_owner
            .as_ref()
            .map(|(id, name)| (*id, name.as_str()))
    }

    pub fn recipient(&self) -> (HeroId, &str) {
        (self.recipient.0, &self.recipient.1)
    }

    pub fn incoming(&self) -> Item {
        self.incoming
    }

    pub fn slot(&self) -> Slot {
        self.slot
    }

    pub fn replaced(&self) -> Option<Item> {
        self.replaced
    }
}

impl Roster {
    /// Только для прежнего профиля без расстановки. Имущество уже перенесено.
    pub fn migrate(founder: Hero, inventory: &Inventory) -> Result<(Self, Formation), Error> {
        let id = founder.id;
        let roster = Self::restore(id, vec![founder], inventory)?;
        let formation = Formation::restore(
            [Some(id), None, None, None, None],
            formation::Roster {
                available: &[id],
                limit: PARTY_LIMIT,
            },
        )
        .map_err(Error::Formation)?;
        Ok((roster, formation))
    }

    pub fn restore(
        founder: HeroId,
        heroes: Vec<Hero>,
        inventory: &Inventory,
    ) -> Result<Self, Error> {
        for (index, hero) in heroes.iter().enumerate() {
            if hero.name.trim().is_empty() {
                return Err(Error::InvalidName);
            }
            if heroes[..index].iter().any(|other| other.id == hero.id) {
                return Err(Error::DuplicateHero(hero.id));
            }
        }
        let roster = Self { founder, heroes };
        roster.hero(founder)?;
        roster.check_owners(inventory)?;
        Ok(roster)
    }

    pub fn founder(&self) -> HeroId {
        self.founder
    }

    pub fn heroes(&self) -> &[Hero] {
        &self.heroes
    }

    pub fn hero(&self, id: HeroId) -> Result<&Hero, Error> {
        self.heroes
            .iter()
            .find(|hero| hero.id == id)
            .ok_or(Error::UnknownHero(id))
    }

    fn check_owners(&self, inventory: &Inventory) -> Result<(), Error> {
        if self.heroes.len() != inventory.heroes().count()
            || self
                .heroes
                .iter()
                .any(|hero| inventory.equipped(hero.id).is_none())
        {
            return Err(Error::OwnerMismatch);
        }
        Ok(())
    }

    /// Присоединение никогда не меняет выбранные игроком места.
    pub fn join(&mut self, inventory: &mut Inventory, fact: JoinFact) -> Result<IssuedItem, Error> {
        let JoinFact::Confirmed { id, name } = fact else {
            return Err(Error::Unconfirmed);
        };
        if self.hero(id).is_ok() {
            return Err(Error::DuplicateHero(id));
        }
        if name.trim().is_empty() {
            return Err(Error::InvalidName);
        }
        self.check_owners(inventory)?;
        let blade = inventory.add_hero(id).map_err(Error::Inventory)?;
        self.heroes.push(Hero {
            id,
            name,
            progress: PersonalProgress::default(),
        });
        Ok(blade)
    }

    /// Передавать в formation::Roster с лимитом PARTY_LIMIT. Нынешних участников
    /// можно оставить доступными, исключая занятых другим назначением.
    pub fn available(&self, inventory: &Inventory, busy: Busy<'_>) -> Result<Vec<HeroId>, Error> {
        self.check_owners(inventory)?;
        Ok(inventory
            .heroes()
            .filter_map(|(id, gear)| {
                (!busy.heroes.contains(&id)
                    && gear.items().all(|item| !busy.items.contains(&item.id())))
                .then_some(id)
            })
            .collect())
    }

    pub fn choose(
        &mut self,
        id: HeroId,
        busy: Busy<'_>,
        context: ChoiceContext,
        choice: PersonalChoice,
    ) -> Result<ChoiceChange, Error> {
        if busy.heroes.contains(&id) {
            return Err(Error::HeroBusy(id));
        }
        let hero = self
            .heroes
            .iter_mut()
            .find(|hero| hero.id == id)
            .ok_or(Error::UnknownHero(id))?;
        hero.progress.choose(context, choice).map_err(Error::Growth)
    }

    /// Только для подтверждённого итога. Formation уже исключает повторы участников.
    pub fn gain_experience(&mut self, formation: &Formation, each: u64) -> Result<(), Error> {
        let mut updates = Vec::new();
        for id in formation.participants() {
            let index = self
                .heroes
                .iter()
                .position(|hero| hero.id == id)
                .ok_or(Error::UnknownHero(id))?;
            let mut progress = self.heroes[index].progress;
            progress.gain_experience(each).map_err(Error::Growth)?;
            updates.push((index, progress));
        }
        for (index, progress) in updates {
            self.heroes[index].progress = progress;
        }
        Ok(())
    }

    pub fn preview(
        &self,
        inventory: &Inventory,
        version: Version,
        busy: Busy<'_>,
        to: HeroId,
        item: ItemId,
    ) -> Result<Preview, Error> {
        let slot = inventory
            .item(item)
            .ok_or(Error::Inventory(InventoryError::UnknownItem))?
            .unambiguous_slot()
            .map_err(Error::Inventory)?;
        self.preview_at(inventory, version, busy, to, item, slot)
    }

    pub fn preview_at(
        &self,
        inventory: &Inventory,
        version: Version,
        busy: Busy<'_>,
        to: HeroId,
        item: ItemId,
        slot: Slot,
    ) -> Result<Preview, Error> {
        self.check_owners(inventory)?;
        let owner = |id| {
            let hero = self.hero(id)?;
            if busy.heroes.contains(&id) {
                return Err(Error::HeroBusy(id));
            }
            Ok((id, hero.name.clone()))
        };
        let recipient = owner(to)?;
        let previous_owner = match inventory.location(item) {
            Some(Location::Equipped(from, _)) if from == to => {
                return Err(Error::Inventory(InventoryError::SameHero));
            }
            Some(Location::Equipped(from, _)) => Some(owner(from)?),
            Some(Location::Storage) => None,
            None => return Err(Error::Inventory(InventoryError::UnknownItem)),
        };
        let incoming = *inventory
            .item(item)
            .ok_or(Error::Inventory(InventoryError::UnknownItem))?;
        if !incoming.fits(slot) {
            return Err(Error::Inventory(InventoryError::WrongSlot));
        }
        let replaced = inventory
            .equipped(to)
            .ok_or(Error::OwnerMismatch)?
            .get(slot)
            .copied();
        if incoming.slot() == Slot::Blade && replaced.is_none() {
            return Err(Error::Inventory(InventoryError::BladeRequired));
        }
        for id in [Some(item), replaced.map(|old| old.id())]
            .into_iter()
            .flatten()
        {
            if busy.items.contains(&id) {
                return Err(Error::ItemBusy(id));
            }
        }
        Ok(Preview {
            version,
            previous_owner,
            recipient,
            incoming,
            slot,
            replaced,
        })
    }

    /// При отмене достаточно отбросить Preview. Проверяем занятость заново
    /// даже при неизменной ревизии. Обмен слотов выполняет сам Inventory.
    pub fn confirm(
        &self,
        inventory: &mut Inventory,
        version: Version,
        busy: Busy<'_>,
        preview: Preview,
    ) -> Result<(), Error> {
        if version != preview.version {
            return Err(Error::StalePreview);
        }
        let to = preview.recipient.0;
        let item = preview.incoming.id();
        if self.preview_at(inventory, version, busy, to, item, preview.slot)? != preview {
            return Err(Error::StalePreview);
        }
        match preview.previous_owner {
            Some((from, _)) => inventory.exchange_at(
                from,
                to,
                item,
                preview.replaced.map(|old| old.id()),
                preview.slot,
            ),
            None => inventory.equip_at(to, item, preview.slot),
        }
        .map_err(Error::Inventory)
    }
}

#[cfg(test)]
#[path = "roster/tests.rs"]
mod tests;
