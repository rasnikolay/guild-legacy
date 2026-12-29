//! Занятость выводится из походов, повторов глав и караула при чтении и перед командой.
//! Список блокировок не сохраняется отдельно от назначений.
use super::{Busy, Error, JoinFact, Preview, Roster, Version};
use crate::{
    formation::{self, Formation, Slots},
    ids::{HeroId, ItemId},
    inventory::{Inventory, Item, Slot},
    lands::{Guards, Site},
    loadouts::{self, Context, Loadouts, Preset},
};

use super::MAX_MEMBERS;
/// Отображение меняется независимо от прежнего написания в файле.
#[derive(Clone, Copy)]
pub struct Guest {
    pub id: u64,
    pub name: &'static str,
    pub bio: &'static str,
    saved: &'static str,
}

pub const GUESTS: [Guest; 2] = [
    Guest {
        id: 2,
        saved: "Спутник 1",
        name: "Лея",
        bio: "С детства возила письма на отцовском пароме.",
    },
    Guest {
        id: 3,
        saved: "Спутник 2",
        name: "Бран",
        bio: "Пока чинил мельницу, вырезал из щепок целый флот.",
    },
];

pub fn guest(id: u64) -> Option<Guest> {
    GUESTS.iter().copied().find(|g| g.id == id)
}
pub fn display_name(id: HeroId, saved: &str) -> &str {
    guest(id.get()).map_or(saved, |guest| guest.name)
}

pub(crate) fn accepts_saved(id: HeroId, name: &str) -> bool {
    guest(id.get()).is_some_and(|g| g.saved == name)
}

#[test]
fn смена_подписи_не_должна_изменить_пару_из_файла() {
    let mut entry = GUESTS[0];
    entry.name = "Другая подпись";
    let id = HeroId::new(entry.id).unwrap();
    assert!(accepts_saved(id, entry.saved));
    assert!(!accepts_saved(id, entry.name));
    assert!(!accepts_saved(id, GUESTS[1].saved));
}
const INVALID: &str = "Состав гильдии не совпадает с имуществом.";
const BUSY: &str = "Герой уже в походе.";
const LOCKED: &str = "Вещь используется в походе.";

pub fn validate(
    roster: &Roster,
    inventory: &Inventory,
    sets: &[Loadouts],
) -> Result<(), &'static str> {
    if roster.heroes().len() > MAX_MEMBERS {
        return Err("В этой кампании доступно до трёх героев.");
    }
    roster.check_owners(inventory).map_err(|_| INVALID)?;
    loadouts::validate_all(sets, inventory)
}

#[derive(Default, Debug, Eq, PartialEq)]
pub struct Locks {
    guards: Guards,
    heroes: Vec<HeroId>,
    items: Vec<ItemId>,
    farming: Vec<HeroId>,
}

impl Locks {
    pub(crate) fn with_farms(
        mut self,
        roster: &Roster,
        inventory: &Inventory,
        farms: &[crate::chapters::Farm],
    ) -> Result<Self, &'static str> {
        for farm in farms {
            let (formation, items) = self.prepare(roster, inventory, farm.slots)?;
            self.heroes.extend(formation.participants());
            self.farming.extend(formation.participants());
            self.items.extend(items);
        }
        Ok(self)
    }

    // Караул занимает героя, но не резервирует вещи как добычу похода.
    pub(crate) fn with_guards(mut self, guards: Guards) -> Result<Self, &'static str> {
        for hero in guards.heroes() {
            if self.heroes.contains(&hero) {
                return Err("Спутник уже занят.");
            }
            self.heroes.push(hero);
        }
        self.guards = guards;
        Ok(self)
    }

    pub fn guard_site(&self, hero: HeroId) -> Option<Site> {
        self.guards.site(hero)
    }

    pub fn busy_reason(&self, hero: HeroId) -> Option<&'static str> {
        if self.farming.contains(&hero) {
            return Some("Герой занят повтором этапа главы.");
        }
        self.heroes
            .contains(&hero)
            .then(|| self.guard_site(hero).map_or(BUSY, |site| site.guard_reason))
    }

    /// Не учитываем камеру, паузу и лимит новых назначений. Для каждого
    /// сохранённого строя сверяем точный набор вещей, включая повторы ID.
    pub fn collect<'a>(
        roster: &Roster,
        inventory: &Inventory,
        runs: impl IntoIterator<Item = (&'a Formation, &'a [ItemId])>,
    ) -> Result<Self, &'static str> {
        roster.check_owners(inventory).map_err(|_| INVALID)?;
        let mut locks = Self::default();
        for (formation, claimed) in runs {
            let (_, mut actual) = locks.prepare(roster, inventory, formation.slots())?;
            if claimed.len() != actual.len() {
                return Err(INVALID);
            }
            let mut ids = claimed.to_vec();
            ids.sort_unstable();
            actual.sort_unstable();
            if ids != actual {
                return Err(INVALID);
            }
            locks.heroes.extend(formation.participants());
            locks.items.extend(ids);
        }
        Ok(locks)
    }

    pub fn busy(&self) -> Busy<'_> {
        Busy {
            heroes: &self.heroes,
            items: &self.items,
        }
    }

    pub fn guard(
        &self,
        inventory: &Inventory,
        hero: Option<HeroId>,
        ids: &[ItemId],
    ) -> Result<(), &'static str> {
        if let Some(hero) = hero {
            if let Some(reason) = self.busy_reason(hero) {
                return Err(reason);
            }
            let gear = inventory.equipped(hero).ok_or(INVALID)?;
            if gear.items().any(|item| self.items.contains(&item.id())) {
                return Err(LOCKED);
            }
        }
        // collect уже доказал, что в блокировке есть каждая надетая вещь.
        // Не ищем каждый ID массового разбора повторно во всём складе.
        if ids.iter().any(|id| self.items.contains(id)) {
            return Err(LOCKED);
        }
        Ok(())
    }

    pub fn prepare(
        &self,
        roster: &Roster,
        inventory: &Inventory,
        slots: Slots,
    ) -> Result<(Formation, Vec<ItemId>), &'static str> {
        if roster.heroes().len() > MAX_MEMBERS {
            return Err(INVALID);
        }
        let available = roster
            .available(inventory, self.busy())
            .map_err(|_| INVALID)?;
        let formation = Formation::restore(
            slots,
            formation::Roster {
                available: &available,
                limit: formation::MAX_PARTICIPANTS,
            },
        )
        .map_err(|error| match error {
            formation::FormationError::Duplicate(_) => "Герой выбран дважды.",
            formation::FormationError::Unavailable(id) => {
                self.busy_reason(id).unwrap_or("Герой недоступен.")
            }
            _ => "Выберите от одного до трёх героев.",
        })?;
        let mut ids = Vec::new();
        for hero in formation.participants() {
            ids.extend(
                inventory
                    .equipped(hero)
                    .ok_or(INVALID)?
                    .items()
                    .map(Item::id),
            );
        }
        Ok((formation, ids))
    }

    pub fn check_set(
        &self,
        sets: &Loadouts,
        inventory: &Inventory,
        preset: Preset,
    ) -> Result<(), &'static str> {
        let preview = sets
            .preview(preset, inventory, self.context(sets.owner()))
            .map_err(|error| match error {
                loadouts::LoadoutError::HeroAway(id) if let Some(site) = self.guard_site(id) => {
                    site.guard_reason
                }
                _ => loadouts::message(error),
            })?;
        if !preview.changed()
            && sets.get(preset).selection == sets.selection()
            && !sets.mode_change(preset)
        {
            return Err("Этот набор уже надет.");
        }
        Ok(())
    }

    fn context(&self, hero: HeroId) -> Context<'_> {
        // Проекция на текущем черновике, без переноса просмотра между командами.
        Context {
            hero,
            generation: 0,
            revision: 0,
            busy_heroes: &self.heroes,
            busy_items: &self.items,
        }
    }
}

fn explain(locks: &Locks, error: Error) -> &'static str {
    match error {
        Error::HeroBusy(id) => locks.busy_reason(id).unwrap_or(BUSY),
        Error::ItemBusy(_) => LOCKED,
        Error::DuplicateHero(_) => "Герой уже принят.",
        Error::UnknownHero(_) => "Герой не найден.",
        _ => "Состав или снаряжение изменились. Проверьте выбор.",
    }
}

#[derive(Clone, Debug, Eq, PartialEq)]
pub struct Exchange(Preview);

impl Exchange {
    pub fn new(
        roster: &Roster,
        inventory: &Inventory,
        locks: &Locks,
        revision: u64,
        to: HeroId,
        id: ItemId,
    ) -> Result<Self, &'static str> {
        let slot = inventory
            .item(id)
            .ok_or(INVALID)?
            .unambiguous_slot()
            .map_err(|_| "Укажите место для кольца.")?;
        Self::new_at(roster, inventory, locks, revision, to, id, slot)
    }

    pub fn new_at(
        roster: &Roster,
        inventory: &Inventory,
        locks: &Locks,
        revision: u64,
        to: HeroId,
        id: ItemId,
        slot: Slot,
    ) -> Result<Self, &'static str> {
        let preview = roster
            .preview_at(
                inventory,
                Version {
                    generation: revision,
                    revision,
                },
                locks.busy(),
                to,
                id,
                slot,
            )
            .map_err(|error| explain(locks, error))?;
        if preview.previous_owner().is_none() {
            return Err("Выберите вещь другого героя.");
        }
        Ok(Self(preview))
    }

    pub fn preview(&self) -> &Preview {
        &self.0
    }

    pub fn revision(&self) -> u64 {
        self.0.version.revision
    }
}

#[derive(Clone, Debug, Eq, PartialEq)]
pub enum Change {
    Join(HeroId),
    Equip(HeroId, ItemId),
    EquipAt(HeroId, ItemId, Slot),
    Unequip(HeroId, ItemId),
    Choose(HeroId, super::PersonalChoice),
    Apply(HeroId, Preset),
    Capture(HeroId, Preset),
    Exchange(Exchange),
}

impl Change {
    pub fn apply(
        self,
        roster: &mut Roster,
        inventory: &mut Inventory,
        sets: &mut Vec<Loadouts>,
        locks: &Locks,
    ) -> Result<(), &'static str> {
        validate(roster, inventory, sets)?;
        match self {
            Self::EquipAt(hero, item, slot) => {
                locks.guard(inventory, Some(hero), &[item])?;
                inventory
                    .equip_at(hero, item, slot)
                    .map_err(|_| "Выберите вещь и подходящее место.")?;
            }
            Self::Equip(hero, item) | Self::Unequip(hero, item) => {
                locks.guard(inventory, Some(hero), &[item])?;
                if matches!(self, Self::Equip(..)) {
                    inventory
                        .equip(hero, item)
                        .map_err(|_| "Выберите вещь со склада.")?;
                } else {
                    inventory
                        .unequip(hero, item)
                        .map_err(|_| "Герой не может снять эту вещь.")?;
                }
            }
            Self::Choose(hero, choice) => {
                // Основатель хранит личный прогресс отдельно через Command::Choose.
                if hero == roster.founder() {
                    return Err(INVALID);
                }
                locks.guard(inventory, Some(hero), &[])?;
                let changed = roster
                    .choose(hero, locks.busy(), super::ChoiceContext::Home, choice)
                    .map_err(|_| "Бонус доступен с пятого уровня героя.")?;
                if changed == super::ChoiceChange::Unchanged {
                    return Err("Этот бонус уже выбран.");
                }
            }
            Self::Join(id) => {
                let name = guest(id.get()).ok_or("Нет такого приглашения.")?.saved;
                if roster.heroes().len() >= MAX_MEMBERS {
                    return Err("Все герои уже приняты.");
                }
                let mut next = inventory.clone();
                let mut people = roster.clone();
                people
                    .join(
                        &mut next,
                        JoinFact::Confirmed {
                            id,
                            name: name.into(),
                        },
                    )
                    .map_err(|error| explain(locks, error))?;
                let pair = Loadouts::migrate(id, &next).map_err(loadouts::message)?;
                *roster = people;
                *inventory = next;
                sets.push(pair);
            }
            Self::Capture(id, preset) => {
                locks.guard(inventory, Some(id), &[])?;
                let pair = sets
                    .iter_mut()
                    .find(|pair| pair.owner() == id)
                    .ok_or(INVALID)?;
                let set = pair.capture_current(
                    &pair.get(preset).name,
                    inventory.equipped(id).ok_or(INVALID)?,
                );
                if &set == pair.get(preset) {
                    return Err("Состав набора не изменился.");
                }
                pair.save(preset, set, inventory)
                    .map_err(loadouts::message)?;
            }
            Self::Apply(id, preset) => {
                let pair = sets
                    .iter_mut()
                    .find(|pair| pair.owner() == id)
                    .ok_or(INVALID)?;
                locks.check_set(pair, inventory, preset)?;
                let context = locks.context(id);
                let preview = pair
                    .preview(preset, inventory, context)
                    .map_err(loadouts::message)?;
                pair.confirm(preview, inventory, context)
                    .map_err(loadouts::message)?;
                pair.activate(preset);
            }
            Self::Exchange(Exchange(preview)) => {
                roster
                    .confirm(inventory, preview.version, locks.busy(), preview)
                    .map_err(|error| explain(locks, error))?;
            }
        }
        Ok(())
    }
}

pub mod payout;
pub mod preset;
pub use payout::award_once;

#[cfg(test)]
use crate::{trails::Reward, treasury::Treasury};

#[cfg(test)]
#[path = "company_tests.rs"]
mod tests;
