//! Ручной разбор. Набор экземпляров фиксирован, новые поступления в него не входят.
mod surplus;
use crate::{
    campaign::State,
    forge::{ForgeError, salvage_yield},
    ids::ItemId,
    inventory::{InventoryError, Item, Source},
    loadouts::{SetRef, check_salvage, references_by_item},
    treasury::Treasury,
};
use std::{
    collections::{BTreeSet, HashSet},
    num::NonZeroU128,
};
pub use surplus::Summary;

/// Один проход для всех строк сумки. Итоговый набор проверяем отдельно.
pub fn prices(state: &State) -> impl Iterator<Item = (&Item, Result<u64, ForgeError>)> {
    let index = references_by_item(&state.loadouts);
    priced(state, move |id| index.contains_key(&id))
}

/// Цена и обе формы описания защиты относятся к одному состоянию.
pub struct Bag<'a> {
    state: &'a State,
    index: std::collections::BTreeMap<ItemId, Vec<SetRef<'a>>>,
}

impl<'a> Bag<'a> {
    pub fn new(state: &'a State) -> Self {
        Self {
            state,
            index: references_by_item(&state.loadouts),
        }
    }
    pub fn references(&self, id: ItemId) -> &[SetRef<'a>] {
        self.index.get(&id).map(Vec::as_slice).unwrap_or_default()
    }
    pub fn prices(&self) -> impl Iterator<Item = (&'a Item, Result<u64, ForgeError>)> {
        priced(self.state, |id| self.index.contains_key(&id))
    }
    pub fn release_candidates(&self) -> HashSet<ItemId> {
        releases(self.state, self.prices())
    }
}

fn priced(
    state: &State,
    protected: impl Fn(ItemId) -> bool,
) -> impl Iterator<Item = (&Item, Result<u64, ForgeError>)> {
    let inventory = &state.inventory;
    let locks = state.locks();
    let blades = inventory.items().filter(|item| item.usable_blade()).count();
    let worn = inventory
        .heroes()
        .flat_map(|(_, gear)| gear.items().map(|item| (item, false)));
    let stored = inventory.storage().iter().map(|item| (item, true));
    worn.chain(stored).map(move |(item, stored)| {
        let price = if protected(item.id())
            || (stored
                && locks.as_ref().map_or(true, |locks| {
                    locks.guard(inventory, None, &[item.id()]).is_err()
                })) {
            Err(ForgeError::StalePreview)
        } else {
            price_for(state, item, stored, blades)
        };
        (item, price)
    })
}

fn price_for(state: &State, item: &Item, stored: bool, blades: usize) -> Result<u64, ForgeError> {
    let metal = salvage_yield(item, stored, || blades > 1)?;
    state
        .treasury
        .after_salvage(metal)
        .map_err(ForgeError::Treasury)?;
    Ok(metal)
}

/// Только для разгрузки при отсутствии свободной строки. Происхождение
/// булавки не записывается: без исходного итога цель исключить нельзя.
pub fn release_candidates(state: &State) -> HashSet<ItemId> {
    releases(state, prices(state))
}

fn releases<'a>(
    state: &'a State,
    rows: impl Iterator<Item = (&'a Item, Result<u64, ForgeError>)>,
) -> HashSet<ItemId> {
    let company = &state.trails.company;
    let ordinary: Vec<_> = state
        .last
        .iter()
        .map(|end| (end, state.trails.last_selection))
        .chain(company.previous.iter().map(|row| (&row.end, row.selection)))
        .filter_map(|(end, selection)| {
            let reward = end.reward?;
            (selection.and_then(|d| d.goal) != Some(reward.spec)).then_some(reward)
        })
        .collect();
    let blades = state
        .inventory
        .items()
        .filter(|item| item.usable_blade())
        .count();
    let mut ids = HashSet::new();
    for (item, price) in rows {
        match price {
            Ok(_) => return HashSet::new(),
            // Склад, занятость и оба набора уже проверены в prices.
            Err(ForgeError::Inventory(InventoryError::Pinned)) => {}
            Err(_) => continue,
        }
        if (item.issued().source == Source::Route && !ordinary.contains(&item.issued()))
            || company
                .targets
                .values()
                .any(|target| target.found == Some(item.id()))
        {
            continue;
        }
        if let Ok(copy) =
            Item::restore_with_reforge(item.issued(), item.level(), false, item.reforged())
            && price_for(state, &copy, true, blades).is_ok()
        {
            ids.insert(item.id());
        }
    }
    ids
}

#[derive(Clone, Debug, Eq, PartialEq)]
pub struct Review {
    campaign: NonZeroU128,
    revision: u64,
    rows: Vec<(Item, u64)>,
    before: Treasury,
    after: Treasury,
    reserve: Option<surplus::Reserve>,
}

impl Review {
    pub fn new(state: &State, ids: &[ItemId]) -> Result<Self, ForgeError> {
        if ids.is_empty() || ids.len() > state.inventory.storage().len() {
            return Err(ForgeError::StalePreview);
        }
        state
            .locks()
            .and_then(|locks| locks.guard(&state.inventory, None, ids))
            .map_err(|_| ForgeError::StalePreview)?;
        let selected: BTreeSet<_> = ids.iter().copied().collect();
        if selected.len() != ids.len() {
            return Err(ForgeError::Inventory(InventoryError::DuplicateItem));
        }
        let mut rows = Vec::with_capacity(ids.len());
        let mut after = state.treasury;
        let mut blades = state
            .inventory
            .items()
            .filter(|item| item.usable_blade())
            .count();
        for item in state
            .inventory
            .storage()
            .iter()
            .filter(|item| selected.contains(&item.id()))
        {
            check_salvage(&state.loadouts, item.id()).map_err(|_| ForgeError::StalePreview)?;
            let metal = salvage_yield(item, true, || blades > 1)?;
            after = after.after_salvage(metal).map_err(ForgeError::Treasury)?;
            blades -= usize::from(item.usable_blade());
            rows.push((*item, metal));
        }
        if rows.len() != selected.len() {
            return Err(ForgeError::StalePreview);
        }
        Ok(Self {
            campaign: state.campaign,
            revision: state.revision,
            rows,
            before: state.treasury,
            after,
            reserve: None,
        })
    }

    fn check_subset(&self, state: &State, selected: &HashSet<ItemId>) -> Result<(), ForgeError> {
        if self.campaign != state.campaign
            || selected.is_empty()
            || self
                .rows
                .iter()
                .filter(|(item, _)| selected.contains(&item.id()))
                .count()
                != selected.len()
        {
            return Err(ForgeError::StalePreview);
        }
        Ok(())
    }

    /// Повторная ручная проверка не должна обходить запас излишков.
    /// При смене ревизии выдаём новый расчёт только по оставшимся номерам.
    pub fn narrow_manual(
        &self,
        state: &State,
        selected: &HashSet<ItemId>,
    ) -> Result<Self, ForgeError> {
        if self.reserve.is_some() {
            return Err(ForgeError::StalePreview);
        }
        self.check_subset(state, selected)?;
        Self::new(state, &selected.iter().copied().collect::<Vec<_>>())
    }

    pub fn ids(&self) -> Vec<ItemId> {
        self.rows.iter().map(|(item, _)| item.id()).collect()
    }

    pub fn metal(&self) -> u64 {
        self.after.balance().metal - self.before.balance().metal
    }

    /// Вызывается до повышения ревизии в общем черновике кампании.
    pub fn apply(&self, next: &mut State) -> Result<(), ForgeError> {
        let ids = self.ids();
        if self.refresh(next)?.as_ref() != Some(self) {
            return Err(ForgeError::StalePreview);
        }
        let selected: BTreeSet<_> = ids.into_iter().collect();
        let inventory = &next.inventory;
        let kept = inventory
            .storage()
            .iter()
            .filter(|item| !selected.contains(&item.id()))
            .copied()
            .collect();
        let updated = inventory
            .with_storage(kept)
            .map_err(ForgeError::Inventory)?;
        if let Some(last) = &mut next.last
            && last
                .reward
                .is_some_and(|reward| selected.contains(&reward.id))
        {
            last.salvaged = true;
        }
        next.inventory = updated;
        next.treasury = self.after;
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{
        campaign::{ENCOUNTERS, EXPERIENCE, FOUNDER, Outcome},
        growth::PersonalProgress,
        inventory::Inventory,
        treasury::Amount,
    };

    fn id(n: u128) -> ItemId {
        ItemId::new(n).unwrap()
    }

    fn pinned_stock() -> State {
        let mut s = stock();
        s.inventory = Inventory::migrate(FOUNDER, (1, 10), [(2, 9)]).unwrap();
        s.inventory.set_pinned(id(2), true).unwrap();
        s
    }

    #[test]
    fn разгрузка_не_должна_предлагать_булавку_при_свободной_строке() {
        assert!(release_candidates(&stock()).is_empty());
    }

    #[test]
    fn разгрузка_должна_учесть_защиту_второго_набора_под_булавкой() {
        use crate::loadouts::{Loadout, Preset};
        let mut s = pinned_stock();
        assert_eq!(release_candidates(&s), HashSet::from([id(2)]));
        let mut set = Loadout::empty("Запас");
        set.slots[0] = Some(id(2));
        s.loadouts[0]
            .save(Preset::Second, set, &s.inventory)
            .unwrap();
        assert!(release_candidates(&s).is_empty());
    }

    #[test]
    fn разгрузка_не_должна_предлагать_последний_пригодный_клинок() {
        let mut s = pinned_stock();
        s.inventory = Inventory::migrate(FOUNDER, (1, 1), [(2, 9)]).unwrap();
        s.inventory.set_pinned(id(2), true).unwrap();
        assert!(release_candidates(&s).is_empty());
    }

    #[test]
    fn разгрузка_не_должна_предлагать_переполнение_казны() {
        let mut s = pinned_stock();
        s.treasury = Treasury::from_validated(
            Amount {
                gold: 3,
                metal: u64::MAX,
            },
            1,
        );
        assert!(release_candidates(&s).is_empty());
    }

    #[test]
    fn разгрузка_не_должна_снимать_защиту_цели_или_неизвестной_выдачи() {
        use crate::{drops::atlas_data::Departure, grants::CURRENT};
        let mut s = stock();
        s.inventory = Inventory::migrate_with_reward(FOUNDER, (1, 10), [(14, 9)], 14).unwrap();
        s.inventory.set_pinned(id(14), true).unwrap();
        assert_eq!(release_candidates(&s), HashSet::from([id(14)]));
        s.trails.last_selection = Some(Departure {
            key: CURRENT.latest(0, 0).unwrap(),
            completed: 0,
            goal: Some(s.inventory.item(id(14)).unwrap().issued().spec),
        });
        assert!(release_candidates(&s).is_empty());
        s.last = None;
        s.trails.last_selection = None;
        assert!(release_candidates(&s).is_empty());
    }

    pub(super) fn stock() -> State {
        let mut state = State::new(NonZeroU128::MIN, "test", "Г", "А").unwrap();
        state.inventory =
            Inventory::migrate_with_reward(FOUNDER, (1, 10), (2..=14).map(|n| (n, 9)), 14).unwrap();
        state.last = Some(Outcome {
            attempt: 1,
            encounter: ENCOUNTERS,
            steps: 90,
            reward: Some(state.inventory.item(id(14)).unwrap().issued()),
            salvaged: false,
        });
        state.progress = PersonalProgress::restore(EXPERIENCE, None).unwrap();
        state.inventory.set_pinned(id(2), true).unwrap();
        state.treasury = Treasury::from_validated(Amount { gold: 3, metal: 5 }, 1);
        state.trails.history = state.legacy_history().unwrap();
        state.validate().unwrap();
        state
    }

    #[test]
    fn выбор_из_двенадцати_без_двух_должен_сохранить_закреплённый_двойник_и_обе_снятые_отметки() {
        let mut state = stock();
        let ids = prices(&state)
            .filter(|(_, price)| price.is_ok())
            .map(|(item, _)| item.id())
            .collect::<Vec<_>>();
        let before = state.clone();
        let initial = Review::new(&state, &ids).unwrap();
        assert_eq!(initial.ids(), (3..=14).map(id).collect::<Vec<_>>());
        let mut selected = ids.into_iter().collect::<HashSet<_>>();
        for excluded in [4, 12] {
            assert!(selected.remove(&id(excluded)));
        }
        let review = initial.narrow_manual(&state, &selected).unwrap();
        assert_eq!(state, before);
        assert_eq!(review.metal(), 10);
        review.apply(&mut state).unwrap();
        assert_eq!(
            state
                .inventory
                .storage()
                .iter()
                .map(Item::id)
                .collect::<Vec<_>>(),
            [id(2), id(4), id(12)]
        );
        assert_eq!(state.inventory.last_item_id(), id(14));
        assert_eq!(state.treasury.balance().metal, 15);
        state.validate().unwrap();
        let paid = state.clone();
        assert!(review.apply(&mut state).is_err());
        assert_eq!(state, paid);
    }

    #[test]
    fn ручной_пересмотр_не_должен_добавлять_снятый_или_новый_номер() {
        let mut s = stock();
        let initial = Review::new(&s, &(3..=14).map(id).collect::<Vec<_>>()).unwrap();
        let selected = (3..=14)
            .filter(|n| ![4, 12].contains(n))
            .map(id)
            .collect::<HashSet<_>>();
        let review = initial.narrow_manual(&s, &selected).unwrap();
        let target = s
            .inventory
            .issue(crate::drops::for_win(std::num::NonZeroU64::MIN))
            .unwrap();
        assert_eq!(target.id, id(15));
        s.trails.company.targets.insert(
            2,
            crate::loadouts::target::Target {
                hero: FOUNDER,
                preset: crate::loadouts::Preset::First,
                previous: None,
                key: crate::grants::CURRENT.latest(0, 0).unwrap(),
                spec: target.spec,
                stop: true,
                found: Some(target.id),
            },
        );
        s.revision += 1;
        for extra in [id(4), id(12), target.id] {
            let mut expanded = selected.clone();
            expanded.insert(extra);
            assert_eq!(
                review.narrow_manual(&s, &expanded),
                Err(ForgeError::StalePreview)
            );
        }
        let before = s.clone();
        assert_eq!(review.apply(&mut s), Err(ForgeError::StalePreview));
        assert_eq!(s, before);
        let fresh = review.narrow_manual(&s, &selected).unwrap();
        assert_eq!(fresh.ids(), review.ids());
        fresh.apply(&mut s).unwrap();
        assert_eq!(s.inventory.item(target.id).unwrap().issued(), target);
    }

    #[test]
    fn защита_оставшейся_строки_должна_отменить_пересмотр_без_подстановки() {
        let mut s = stock();
        let old = Review::new(&s, &[id(3), id(4), id(5)]).unwrap();
        s.inventory.set_pinned(id(4), true).unwrap();
        let before = s.clone();
        assert_eq!(
            old.narrow_manual(&s, &HashSet::from([id(3), id(4)])),
            Err(ForgeError::Inventory(InventoryError::Pinned))
        );
        assert_eq!(s, before);
    }

    #[test]
    fn новая_находка_не_должна_входить_в_прежние_отметки() {
        let mut state = stock();
        let selected = [id(3), id(4)];
        let old = Review::new(&state, &selected).unwrap();
        let spec = crate::drops::for_win(std::num::NonZeroU64::MIN);
        let arrival = state.inventory.issue(spec).unwrap();
        state.revision += 1;
        let before = state.clone();
        assert_eq!(old.apply(&mut state), Err(ForgeError::StalePreview));
        assert_eq!(state, before);
        let fresh = Review::new(&state, &old.ids()).unwrap();
        assert_eq!(fresh.metal(), 2);
        fresh.apply(&mut state).unwrap();
        assert_eq!(state.inventory.item(arrival.id).unwrap().issued(), arrival);
    }

    #[test]
    fn повтор_не_должен_начислить_металл_снова() {
        let mut state = stock();
        let review = Review::new(&state, &[id(3)]).unwrap();
        review.apply(&mut state).unwrap();
        let saved = state.clone();
        assert!(review.apply(&mut state).is_err());
        assert_eq!(state, saved);
    }

    #[test]
    fn изменение_цены_одной_строки_должно_отменить_всю_партию() {
        let mut state = stock();
        let mut review = Review::new(&state, &[id(3), id(4)]).unwrap();
        review.rows[1].1 += 1;
        let saved = state.clone();
        assert_eq!(review.apply(&mut state), Err(ForgeError::StalePreview));
        assert_eq!(state, saved);
    }

    #[test]
    fn дублирование_номера_не_должно_увеличить_сумму() {
        assert_eq!(
            Review::new(&stock(), &[id(3), id(3)]),
            Err(ForgeError::Inventory(InventoryError::DuplicateItem))
        );
    }

    #[test]
    fn партия_не_должна_оставить_без_пригодного_клинка() {
        let mut state = stock();
        state.inventory = Inventory::migrate(FOUNDER, (1, 1), [(2, 10), (3, 10)]).unwrap();
        assert_eq!(
            Review::new(&state, &[id(2), id(3)]),
            Err(ForgeError::LastUsableBlade)
        );
    }

    #[test]
    fn закрепление_после_просмотра_должно_сохранить_всю_партию() {
        let mut state = stock();
        let review = Review::new(&state, &[id(3), id(4)]).unwrap();
        state.inventory.set_pinned(id(4), true).unwrap();
        let saved = state.clone();
        assert_eq!(
            review.apply(&mut state),
            Err(ForgeError::Inventory(InventoryError::Pinned))
        );
        assert_eq!(state, saved);
    }

    #[test]
    fn новая_ревизия_должна_требовать_нового_подтверждения() {
        let mut state = stock();
        let review = Review::new(&state, &[id(3)]).unwrap();
        state.revision += 1;
        assert_eq!(review.apply(&mut state), Err(ForgeError::StalePreview));
    }

    #[test]
    fn одинаковые_номера_в_другой_кампании_не_должны_дать_право_на_разбор() {
        let mut state = stock();
        let review = Review::new(&state, &[id(3)]).unwrap();
        state.campaign = NonZeroU128::new(2).unwrap();
        assert_eq!(review.apply(&mut state), Err(ForgeError::StalePreview));
    }

    #[test]
    fn неактивный_набор_должен_защитить_экземпляр_при_повторном_расчёте() {
        use crate::loadouts::{Loadout, Preset};
        let mut state = stock();
        let review = Review::new(&state, &[id(3), id(4)]).unwrap();
        let mut set = Loadout::empty("Запас");
        set.slots[0] = Some(id(4));
        state.loadouts[0]
            .save(Preset::Second, set, &state.inventory)
            .unwrap();
        let before = state.clone();
        assert!(review.apply(&mut state).is_err());
        assert_eq!(state, before);
        assert!(Review::new(&state, &[id(3)]).is_ok());
    }

    #[test]
    fn кузница_не_должна_обходить_защиту_сохранённого_набора() {
        use crate::{
            campaign::Command,
            forge::{self, Action},
            loadouts::{Loadout, Preset},
        };
        let mut state = stock();
        let preview = forge::preview(
            &state.inventory,
            &state.treasury,
            state.revision,
            id(3),
            Action::Salvage,
        )
        .unwrap();
        let mut set = Loadout::empty("Запас");
        set.slots[0] = Some(id(3));
        state.loadouts[0]
            .save(Preset::Second, set, &state.inventory)
            .unwrap();
        state.validate().unwrap();
        assert!(
            state
                .apply(state.revision, Command::Forge(Box::new(preview)))
                .is_err()
        );
    }
}
