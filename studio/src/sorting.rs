//! R08.2–4. Владелец передаёт факты и цену из кузницы для каждого ID.
//! Для нового прихода граница выдачи снимается после переноса и до выдачи партии.
//! В порядке склада резервируем последний пригодный клинок по порогу forge.
//! Порог и цена согласованы с кузницей через автоматический расчёт.
//!
//! Просмотр живёт в сеансе. Владелец повторяет расчёт на текущих данных, выполняет
//! Plan в черновике и вызывает finish до увеличения ревизии. Имущество, металл
//! и историю записывает вместе, при отказе отбрасывает черновик. На каждом
//! отправлении заменяет историю на History::new с новым номером попытки.
//! История хранит только снимки разбора до этой границы, включая погашенные.

pub mod automatic;

use crate::ids::ItemId;
use crate::inventory::{Inventory, Item, Location, Quality};
use std::collections::BTreeMap;
use std::num::NonZeroU64;

#[derive(Clone, Copy, Debug, Default, Eq, PartialEq)]
pub enum Rule {
    #[default]
    Keep,
    Salvage,
    SalvageUnlessSet,
}

#[derive(Clone, Copy, Debug, Default, Eq, PartialEq)]
pub struct Rules {
    pub automatic: bool,
    pub gray: Rule,
    pub green: Rule,
    pub blue: Rule,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Part {
    Ordinary,
    First,
    Repeat,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Permission {
    Forbidden,
    Allowed(NonZeroU64),
}

/// Только полностью определённые сведения. При неполных данных пропустить ID.
/// Первую находку определяет журнал выдачи по конкретной части, не порядок склада.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct Facts {
    pub permission: Permission,
    pub part: Part,
    pub unique: bool,
    pub target: bool,
    pub returning: bool,
    pub excluded: bool,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Scope {
    Arrivals {
        after: ItemId,
    },
    /// Полный просмотр, включая надетое. Подтверждается только отдельной командой.
    All,
}

#[derive(Clone, Copy)]
pub struct Stock<'a> {
    pub inventory: &'a Inventory,
    pub revision: u64,
    pub last_attempt: u64,
    pub metal: u64,
}

#[derive(Clone, Copy)]
pub struct Batch<'a> {
    pub scope: Scope,
    pub rules: Rules,
    pub facts: &'a BTreeMap<ItemId, Facts>,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Keep {
    Equipped,
    Pinned,
    Returning,
    LastUsableBlade,
    Unknown,
    Forbidden,
    Unique,
    Target,
    FirstPart,
    Disabled,
    Excluded,
    SetException,
    Quality,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Decision {
    Keep(Keep),
    ByQuality(NonZeroU64),
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct Row {
    pub item: Item,
    pub decision: Decision,
}

#[derive(Clone, Copy, Debug, Default, Eq, PartialEq)]
pub struct Summary {
    pub kept: usize,
    pub salvaged: usize,
    pub metal: u64,
}

#[derive(Clone, Debug, Eq, PartialEq)]
pub struct Preview {
    attempt: u64,
    revision: u64,
    balance: u64,
    last_item: ItemId,
    scope: Scope,
    rules: Rules,
    rows: Vec<Row>,
    summary: Summary,
}

impl Preview {
    pub fn rows(&self) -> &[Row] {
        &self.rows
    }

    pub fn summary(&self) -> Summary {
        self.summary
    }
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct Receipt {
    pub item: Item,
    pub metal: NonZeroU64,
}

#[derive(Clone, Debug, Eq, PartialEq)]
pub struct Offer {
    attempt: u64,
    revision: u64,
    balance: u64,
    receipt: Receipt,
}

impl Offer {
    pub fn receipt(&self) -> Receipt {
        self.receipt
    }
}

#[derive(Debug, Eq, PartialEq)]
pub enum Action {
    Salvage(Vec<Receipt>),
    Return(Receipt),
}

#[derive(Debug, Eq, PartialEq)]
#[must_use]
pub struct Plan {
    attempt: u64,
    revision: u64,
    last_item: ItemId,
    storage_after: usize,
    metal_after: u64,
    action: Action,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Error {
    Stale,
    Empty,
    MetalOverflow,
    Unavailable,
    AlreadyReturned,
    AlreadyOwned,
    InsufficientMetal { price: u64, available: u64 },
    WrongBalance,
    WrongOwnership,
}

#[derive(Clone, Debug, Default, Eq, PartialEq)]
pub struct History {
    attempt: u64,
    entries: BTreeMap<ItemId, Entry>,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct Entry {
    pub receipt: Receipt,
    pub returned: bool,
}

/// Доступность по исходной квитанции. Не является разрешением на списание.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum ReturnStatus {
    Available,
    Missing(u64),
    Returned,
    Expired,
    Unavailable,
}

#[derive(Clone, Debug, Eq, PartialEq)]
pub struct Snapshot {
    pub attempt: u64,
    pub entries: Vec<Entry>,
}

fn usable(item: &Item) -> bool {
    item.usable_blade()
}

impl History {
    pub fn new(last_attempt: u64) -> Self {
        Self {
            attempt: last_attempt,
            entries: BTreeMap::new(),
        }
    }

    /// Отчёт конкретного отряда ищет квитанцию по ID, даже если позже
    /// завершилась другая вылазка или такой же предмет вернули на склад.
    pub fn entry(&self, id: ItemId) -> Option<Entry> {
        self.entries.get(&id).copied()
    }

    pub fn snapshot(&self) -> Snapshot {
        Snapshot {
            attempt: self.attempt,
            entries: self.entries.values().copied().collect(),
        }
    }

    /// Номер берётся из кампании, записи — из её отчёта до следующей отправки.
    pub fn restore(
        last_attempt: u64,
        inventory: &Inventory,
        snapshot: Snapshot,
    ) -> Result<Self, Error> {
        if snapshot.attempt != last_attempt {
            return Err(Error::Stale);
        }
        let mut history = Self::new(last_attempt);
        for entry in snapshot.entries {
            let item = entry.receipt.item;
            let id = item.id();
            if item.pinned()
                || id > inventory.last_item_id()
                || history.entries.insert(id, entry).is_some()
            {
                return Err(Error::WrongOwnership);
            }
        }
        for item in inventory.items() {
            if let Some(entry) = history.entries.get(&item.id())
                && (!entry.returned || item.issued() != entry.receipt.item.issued())
            {
                return Err(Error::WrongOwnership);
            }
        }
        Ok(history)
    }

    fn decide(&self, item: &Item, batch: Batch<'_>, last_blade: bool) -> Decision {
        use Decision::Keep as Save;
        if item.pinned() {
            return Save(Keep::Pinned);
        }
        if self.entries.contains_key(&item.id()) {
            return Save(Keep::Returning);
        }
        if last_blade {
            return Save(Keep::LastUsableBlade);
        }
        let Some(facts) = batch.facts.get(&item.id()) else {
            return Save(Keep::Unknown);
        };
        let Permission::Allowed(metal) = facts.permission else {
            return Save(Keep::Forbidden);
        };
        if facts.unique {
            return Save(Keep::Unique);
        }
        if facts.target {
            return Save(Keep::Target);
        }
        if facts.returning {
            return Save(Keep::Returning);
        }
        if facts.part == Part::First {
            return Save(Keep::FirstPart);
        }
        if matches!(batch.scope, Scope::Arrivals { .. }) && !batch.rules.automatic {
            return Save(Keep::Disabled);
        }
        if facts.excluded || item.reforged() {
            return Save(Keep::Excluded);
        }
        let rule = match item.issued().spec.quality {
            Quality::Gray => batch.rules.gray,
            Quality::Green => batch.rules.green,
            Quality::Blue => batch.rules.blue,
        };
        match rule {
            Rule::Keep => Save(Keep::Quality),
            Rule::SalvageUnlessSet if facts.part != Part::Ordinary => Save(Keep::SetException),
            Rule::SalvageUnlessSet | Rule::Salvage => Decision::ByQuality(metal),
        }
    }

    pub fn preview(&self, stock: Stock<'_>, batch: Batch<'_>) -> Result<Preview, Error> {
        if stock.last_attempt != self.attempt {
            return Err(Error::Stale);
        }
        let inventory = stock.inventory;
        let mut blades = inventory.items().filter(|item| usable(item)).count();
        let mut rows = Vec::new();
        let mut summary = Summary::default();
        let equipped = inventory
            .heroes()
            .flat_map(|(_, gear)| gear.items().map(|item| (item, true)));
        let stored = inventory.storage().iter().map(|item| (item, false));
        for (&item, worn) in equipped.chain(stored) {
            if let Scope::Arrivals { after } = batch.scope
                && item.id() <= after
            {
                continue;
            }
            let decision = if worn {
                Decision::Keep(Keep::Equipped)
            } else {
                self.decide(&item, batch, blades == 1 && usable(&item))
            };
            match decision {
                Decision::Keep(_) => summary.kept += 1,
                Decision::ByQuality(metal) => {
                    blades -= usize::from(usable(&item));
                    summary.salvaged += 1;
                    summary.metal = summary
                        .metal
                        .checked_add(metal.get())
                        .ok_or(Error::MetalOverflow)?;
                }
            }
            rows.push(Row { item, decision });
        }
        Ok(Preview {
            attempt: self.attempt,
            revision: stock.revision,
            balance: stock.metal,
            last_item: inventory.last_item_id(),
            scope: batch.scope,
            rules: batch.rules,
            rows,
            summary,
        })
    }

    /// Область берётся из команды владельца независимо от просмотренной партии.
    pub fn prepare(
        &self,
        stock: Stock<'_>,
        batch: Batch<'_>,
        expected: &Preview,
    ) -> Result<Plan, Error> {
        let current = self.preview(stock, batch)?;
        if current != *expected {
            return Err(Error::Stale);
        }
        if current.summary.salvaged == 0 {
            return Err(Error::Empty);
        }
        let metal_after = stock
            .metal
            .checked_add(current.summary.metal)
            .ok_or(Error::MetalOverflow)?;
        let receipts = current
            .rows
            .into_iter()
            .filter_map(|row| match row.decision {
                Decision::ByQuality(metal) => Some(Receipt {
                    item: row.item,
                    metal,
                }),
                Decision::Keep(_) => None,
            })
            .collect();
        Ok(Plan {
            attempt: self.attempt,
            revision: stock.revision,
            last_item: current.last_item,
            storage_after: stock.inventory.storage().len() - current.summary.salvaged,
            metal_after,
            action: Action::Salvage(receipts),
        })
    }

    pub fn offer(&self, stock: Stock<'_>, id: ItemId) -> Result<Offer, Error> {
        if stock.last_attempt != self.attempt {
            return Err(Error::Stale);
        }
        let entry = self.entries.get(&id).ok_or(Error::Unavailable)?;
        if entry.returned {
            return Err(Error::AlreadyReturned);
        }
        if stock.inventory.item(id).is_some() {
            return Err(Error::AlreadyOwned);
        }
        if id > stock.inventory.last_item_id() {
            return Err(Error::WrongOwnership);
        }
        let price = entry.receipt.metal.get();
        if stock.metal < price {
            return Err(Error::InsufficientMetal {
                price,
                available: stock.metal,
            });
        }
        Ok(Offer {
            attempt: self.attempt,
            revision: stock.revision,
            balance: stock.metal,
            receipt: entry.receipt,
        })
    }

    pub fn return_status(&self, stock: Stock<'_>, entry: Entry) -> ReturnStatus {
        let id = entry.receipt.item.id();
        let Some(current) = self.entry(id) else {
            return ReturnStatus::Expired;
        };
        if current.receipt != entry.receipt {
            return ReturnStatus::Unavailable;
        }
        match self.offer(stock, id) {
            Ok(_) => ReturnStatus::Available,
            Err(Error::AlreadyReturned) => ReturnStatus::Returned,
            Err(Error::InsufficientMetal { price, available }) => {
                ReturnStatus::Missing(price - available)
            }
            Err(Error::Stale) => ReturnStatus::Expired,
            Err(_) => ReturnStatus::Unavailable,
        }
    }

    pub fn prepare_return(&self, stock: Stock<'_>, expected: &Offer) -> Result<Plan, Error> {
        let current = self.offer(stock, expected.receipt.item.id())?;
        if current != *expected {
            return Err(Error::Stale);
        }
        Ok(Plan {
            attempt: self.attempt,
            revision: stock.revision,
            last_item: stock.inventory.last_item_id(),
            storage_after: stock.inventory.storage().len() + 1,
            metal_after: stock.metal - current.receipt.metal.get(),
            action: Action::Return(current.receipt),
        })
    }
}

impl Plan {
    pub fn action(&self) -> &Action {
        &self.action
    }

    pub fn metal_after(&self) -> u64 {
        self.metal_after
    }

    /// Проверка результата действий владельца до общей записи. При отказе история неизменна.
    pub fn finish(self, history: &mut History, draft: Stock<'_>) -> Result<(), Error> {
        if self.attempt != history.attempt
            || self.attempt != draft.last_attempt
            || self.revision != draft.revision
            || self.last_item != draft.inventory.last_item_id()
        {
            return Err(Error::Stale);
        }
        if self.metal_after != draft.metal {
            return Err(Error::WrongBalance);
        }
        if self.storage_after != draft.inventory.storage().len() {
            return Err(Error::WrongOwnership);
        }
        match self.action {
            Action::Salvage(receipts) => {
                if receipts.iter().any(|receipt| usable(&receipt.item))
                    && !draft.inventory.items().any(usable)
                {
                    return Err(Error::WrongOwnership);
                }
                let pending: BTreeMap<_, _> = receipts
                    .into_iter()
                    .map(|receipt| {
                        (
                            receipt.item.id(),
                            Entry {
                                receipt,
                                returned: false,
                            },
                        )
                    })
                    .collect();
                if pending.keys().any(|id| history.entries.contains_key(id))
                    || draft
                        .inventory
                        .items()
                        .any(|item| pending.contains_key(&item.id()))
                {
                    return Err(Error::WrongOwnership);
                }
                history.entries.extend(pending);
            }
            Action::Return(receipt) => {
                let id = receipt.item.id();
                let entry = history.entries.get_mut(&id).ok_or(Error::Unavailable)?;
                if entry.returned {
                    return Err(Error::AlreadyReturned);
                }
                if entry.receipt != receipt
                    || draft.inventory.item(id) != Some(&receipt.item)
                    || draft.inventory.location(id) != Some(Location::Storage)
                {
                    return Err(Error::WrongOwnership);
                }
                entry.returned = true;
            }
        }
        Ok(())
    }
}

#[cfg(test)]
#[path = "sorting/tests.rs"]
mod tests;
