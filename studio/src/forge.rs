//! Кузница рассчитывает один переход выбранной вещи. Линейный поиск по имуществу
//! позволяет обойтись без копии склада и отдельного индекса. Владелец кампании
//! хранит просмотр в сеансе, передаёт текущую ревизию и записывает оба изменения
//! вместе. Проверка последнего клинка опирается на постоянный параметр вещи.

pub mod workshop;

use crate::ids::ItemId;
use crate::inventory::{Inventory, InventoryError, Item, Location, MAX_LEVEL};
use crate::treasury::{Amount, Cost, Treasury, TreasuryError};

/// Стоимость одного шага по текущей ступени. Оплату проверяет только confirm.
pub const PRICES: [Cost; MAX_LEVEL as usize] = [
    Cost { gold: 3, metal: 2 },
    Cost { gold: 4, metal: 2 },
    Cost { gold: 5, metal: 2 },
];
const SALVAGE_METAL: u64 = 1;

/// Сравнение для двух разных вещей без заточки. Не резервирует казну.
pub fn first_pair_cost() -> Cost {
    Cost {
        gold: 2 * PRICES[0].gold,
        metal: 2 * PRICES[0].metal,
    }
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Action {
    Sharpen,
    Salvage,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Change {
    Sharpen { after: Item, cost: Cost, limit: u8 },
    Salvage { metal_yield: u64 },
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct Preview {
    expected_revision: u64,
    item: Item,
    location: Location,
    balance_before: Amount,
    change: Change,
    treasury_after: Result<Treasury, TreasuryError>,
}

impl Preview {
    pub fn expected_revision(&self) -> u64 {
        self.expected_revision
    }

    pub fn item(&self) -> Item {
        self.item
    }

    pub fn location(&self) -> Location {
        self.location
    }

    pub fn balance_before(&self) -> Amount {
        self.balance_before
    }

    pub fn change(&self) -> Change {
        self.change
    }

    /// При дефиците или переполнении условия видны, но подтвердить их нельзя.
    pub fn balance_after(&self) -> Result<Amount, TreasuryError> {
        self.treasury_after.map(Treasury::balance)
    }

    fn action(&self) -> Action {
        match self.change {
            Change::Sharpen { .. } => Action::Sharpen,
            Change::Salvage { .. } => Action::Salvage,
        }
    }
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum ForgeError {
    Inventory(InventoryError),
    Treasury(TreasuryError),
    LastUsableBlade,
    StalePreview,
}

/// Одинаковые условия для строки кузницы и каждого шага ручного разбора.
pub(crate) fn salvage_yield(
    item: &Item,
    stored: bool,
    has_spare: impl FnOnce() -> bool,
) -> Result<u64, ForgeError> {
    if !stored {
        return Err(ForgeError::Inventory(InventoryError::NotInStorage));
    }
    if item.pinned() {
        return Err(ForgeError::Inventory(InventoryError::Pinned));
    }
    if item.usable_blade() && !has_spare() {
        return Err(ForgeError::LastUsableBlade);
    }
    Ok(SALVAGE_METAL)
}

/// Для доступной вещи возвращает условия даже при нехватке средств.
/// Перед показом подтверждения проверьте [Preview::balance_after].
pub fn preview(
    inventory: &Inventory,
    treasury: &Treasury,
    revision: u64,
    id: ItemId,
    action: Action,
) -> Result<Preview, ForgeError> {
    if !treasury.progress().forge_unlocked() {
        return Err(ForgeError::Treasury(TreasuryError::ForgeLocked));
    }
    let unknown = ForgeError::Inventory(InventoryError::UnknownItem);
    let item = *inventory.item(id).ok_or(unknown)?;
    let location = inventory.location(id).ok_or(unknown)?;
    let (change, treasury_after) = match action {
        Action::Sharpen => {
            let after = item.sharpened().map_err(ForgeError::Inventory)?;
            let cost = PRICES[usize::from(item.level())];
            (
                Change::Sharpen {
                    after,
                    cost,
                    limit: MAX_LEVEL,
                },
                treasury.pay(cost),
            )
        }
        Action::Salvage => {
            let metal_yield = salvage_yield(&item, location == Location::Storage, || {
                inventory
                    .items()
                    .any(|other| other.id() != id && other.usable_blade())
            })?;
            (
                Change::Salvage { metal_yield },
                treasury.after_salvage(metal_yield),
            )
        }
    };
    Ok(Preview {
        expected_revision: revision,
        item,
        location,
        balance_before: treasury.balance(),
        change,
        treasury_after,
    })
}

/// Ревизия берётся из текущего состояния кампании независимо от просмотра.
pub fn confirm(
    inventory: &mut Inventory,
    treasury: &mut Treasury,
    revision: u64,
    expected: &Preview,
) -> Result<(), ForgeError> {
    if revision != expected.expected_revision {
        return Err(ForgeError::StalePreview);
    }
    let id = expected.item.id();
    let current = preview(inventory, treasury, revision, id, expected.action())?;
    if current != *expected {
        return Err(ForgeError::StalePreview);
    }
    let updated = current.treasury_after.map_err(ForgeError::Treasury)?;
    // Склад проверяет все условия до изменения вещи. После него отказов уже нет.
    match current.change {
        Change::Sharpen { .. } => inventory.sharpen(id).map_err(ForgeError::Inventory)?,
        Change::Salvage { .. } => {
            inventory
                .remove_from_storage(id)
                .map_err(ForgeError::Inventory)?;
        }
    }
    *treasury = updated;
    Ok(())
}

#[cfg(test)]
#[path = "forge/tests.rs"]
mod tests;
