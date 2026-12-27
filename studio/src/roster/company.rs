//! Ограничения кампании. Занятость выводится из всех открытых походов при
//! чтении и перед командой. Этот список не сохраняется отдельно от походов.
use super::{Busy, Error, JoinFact, Preview, Roster, Version};
use crate::{
    formation::{self, Formation, Slots},
    ids::{HeroId, ItemId},
    inventory::{Inventory, IssuedItem, Item, ItemSpec},
    loadouts::{self, Context, Loadout, Loadouts, Preset},
    trails::Reward,
    treasury::Treasury,
};

pub const LIMIT: usize = 3;
pub const RECRUITS: [(u64, &str); 2] = [(2, "Спутник 1"), (3, "Спутник 2")];
const INVALID: &str = "Состав гильдии не совпадает с имуществом.";
const BUSY: &str = "Герой уже в походе.";
const LOCKED: &str = "Вещь используется в походе.";

pub fn validate(
    roster: &Roster,
    inventory: &Inventory,
    sets: &[Loadouts],
) -> Result<(), &'static str> {
    if roster.heroes().len() > LIMIT {
        return Err("В этой кампании доступно до трёх героев.");
    }
    roster.check_owners(inventory).map_err(|_| INVALID)?;
    loadouts::validate_all(sets, inventory)
}

#[derive(Default, Debug, Eq, PartialEq)]
pub struct Locks {
    heroes: Vec<HeroId>,
    items: Vec<ItemId>,
}

impl Locks {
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
            if self.heroes.contains(&hero) {
                return Err(BUSY);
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
        if roster.heroes().len() > LIMIT {
            return Err(INVALID);
        }
        let available = roster
            .available(inventory, self.busy())
            .map_err(|_| INVALID)?;
        let formation = Formation::restore(
            slots,
            formation::Roster {
                available: &available,
                limit: LIMIT,
            },
        )
        .map_err(|error| match error {
            formation::FormationError::Duplicate(_) => "Герой выбран дважды.",
            formation::FormationError::Unavailable(id) if self.heroes.contains(&id) => BUSY,
            formation::FormationError::Unavailable(_) => "Герой недоступен.",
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
            .map_err(loadouts::message)?;
        if !preview.changed() && sets.get(preset).selection == sets.selection() {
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

fn explain(error: Error) -> &'static str {
    match error {
        Error::HeroBusy(_) => BUSY,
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
        let preview = roster
            .preview(
                inventory,
                Version {
                    generation: revision,
                    revision,
                },
                locks.busy(),
                to,
                id,
            )
            .map_err(explain)?;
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
                let (_, name) = RECRUITS
                    .iter()
                    .find(|(n, _)| *n == id.get())
                    .ok_or("Нет такого приглашения.")?;
                if roster.heroes().len() >= LIMIT {
                    return Err("Все герои уже приняты.");
                }
                let mut next = inventory.clone();
                let mut people = roster.clone();
                people
                    .join(
                        &mut next,
                        JoinFact::Confirmed {
                            id,
                            name: (*name).into(),
                        },
                    )
                    .map_err(explain)?;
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
                let mut set = Loadout::capture(
                    &pair.get(preset).name,
                    inventory.equipped(id).ok_or(INVALID)?,
                );
                set.selection = pair.selection();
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
                pair.set_selection(pair.get(preset).selection);
            }
            Self::Exchange(Exchange(preview)) => {
                roster
                    .confirm(inventory, preview.version, locks.busy(), preview)
                    .map_err(explain)?;
            }
        }
        Ok(())
    }
}

/// Счётчик принадлежит одному походу. Вызывающий записывает его, результат,
/// историю выдачи и поступившую вещь в одной ревизии. Первый цикл имеет номер 1.
#[allow(clippy::too_many_arguments)]
pub fn award_once(
    paid_cycle: &mut u64,
    cycle: u64,
    roster: &mut Roster,
    inventory: &mut Inventory,
    treasury: &mut Treasury,
    formation: &Formation,
    reward: Reward,
    spec: ItemSpec,
) -> Result<Option<IssuedItem>, &'static str> {
    if cycle == 0 {
        return Err("Неверный номер цикла.");
    }
    if cycle <= *paid_cycle {
        return Ok(None);
    }
    if paid_cycle.checked_add(1) != Some(cycle) {
        return Err("Пропущен итог похода.");
    }
    Locks::default().prepare(roster, inventory, formation.slots())?;
    let mut people = roster.clone();
    people
        .gain_experience(formation, reward.experience)
        .map_err(|_| "Не удалось начислить личный опыт.")?;
    let funds = treasury
        .after_victory(reward.gold)
        .map_err(|_| "Нет места для награды.")?;
    // issue проверяет номер и свойства до вставки. Дальше отказов нет.
    let item = inventory
        .issue(spec)
        .map_err(|_| "Не удалось выдать вещь.")?;
    *roster = people;
    *treasury = funds;
    *paid_cycle = cycle;
    Ok(Some(item))
}

#[cfg(test)]
#[path = "company_tests.rs"]
mod tests;
