//! Резерв считаем только среди свободных экземпляров исходного показа.
//! Пересмотр может уменьшить список, но не отмечает другие номера.
use super::{ForgeError, Item, ItemId, Review, State, prices};
use crate::collections::Part;
use crate::inventory::{ItemDef, Property, Quality};
use std::collections::{BTreeSet, HashMap, HashSet};

#[derive(Clone, Debug, Eq, PartialEq)]
pub(super) struct Reserve {
    keep: u32,
    scope: BTreeSet<ItemId>,
    summary: Summary,
}

#[derive(Clone, Copy, Debug, Default, Eq, PartialEq)]
pub struct Summary {
    pub filtered: bool,
    pub scope_count: usize,
    pub free_count: usize,
    pub reserved_count: usize,
    pub removed_count: usize,
}

fn group(item: &Item) -> (ItemDef, u32, Quality, Option<Property>, u8, Option<Part>) {
    let spec = item.issued().spec;
    (
        spec.def,
        spec.base,
        spec.quality,
        item.effective_property(),
        item.level(),
        item.part(),
    )
}

impl Review {
    pub fn surplus(
        s: &State,
        keep: u32,
        visible: &HashSet<ItemId>,
    ) -> Result<Option<Self>, ForgeError> {
        Self::start(s, keep, visible, false)
    }

    pub fn filtered_surplus(
        s: &State,
        keep: u32,
        ids: &HashSet<ItemId>,
    ) -> Result<Option<Self>, ForgeError> {
        if ids.is_empty()
            || s.inventory
                .items()
                .filter(|item| ids.contains(&item.id()))
                .count()
                != ids.len()
        {
            return Err(ForgeError::StalePreview);
        }
        Self::start(s, keep, ids, true)
    }

    fn start(
        s: &State,
        keep: u32,
        visible: &HashSet<ItemId>,
        filtered: bool,
    ) -> Result<Option<Self>, ForgeError> {
        if keep > 99 {
            return Err(ForgeError::StalePreview);
        }
        Self::collect(
            s,
            keep,
            |id| visible.contains(id),
            None,
            Summary {
                filtered,
                scope_count: visible.len(),
                ..Summary::default()
            },
        )
    }

    pub fn summary(&self) -> Option<Summary> {
        self.reserve.as_ref().map(|r| r.summary)
    }

    /// Только подсказка к выданной партии. Для разбора нужен новый narrow и подтверждение.
    pub fn sharpening_sources(&self, state: &State) -> HashMap<ItemId, Vec<ItemId>> {
        let mut result = HashMap::new();
        if self.campaign != state.campaign
            || self.revision != state.revision
            || self.before != state.treasury
            || !self.before.progress().forge_unlocked()
            || !self
                .summary()
                .is_some_and(|s| s.filtered && s.removed_count == 0)
        {
            return result;
        }
        let mut groups = HashMap::<_, Vec<_>>::new();
        for (item, metal) in &self.rows {
            groups
                .entry(group(item))
                .or_default()
                .push((item.id(), *metal));
        }
        for copies in groups.values_mut() {
            copies.sort_unstable_by_key(|&(id, _)| id);
        }
        let have = self.before.balance();
        let Ok(locks) = state.locks() else {
            return result;
        };
        for item in state.inventory.items() {
            let Some(price) = crate::forge::PRICES.get(usize::from(item.level())) else {
                continue;
            };
            if have.gold < price.gold
                || have.metal >= price.metal
                || item.sharpened().is_err()
                || locks.busy().items.contains(&item.id())
            {
                continue;
            }
            let Some(copies) = groups.get(&group(item)) else {
                continue;
            };
            let mut ids = Vec::new();
            let mut missing = price.metal - have.metal;
            for &(id, metal) in copies {
                if id == item.id() {
                    continue;
                }
                let Some(rest) = missing.checked_sub(metal) else {
                    break;
                };
                ids.push(id);
                missing = rest;
                if missing == 0 {
                    if ids.len() < self.rows.len() {
                        result.insert(item.id(), ids);
                    }
                    break;
                }
            }
        }
        result
    }

    /// Повторный просмотр ограничен последним предложением. Снятые номера
    /// не становятся кандидатами даже при следующем пересчёте.
    pub fn narrow(
        &self,
        s: &State,
        keep: u32,
        selected: &HashSet<ItemId>,
    ) -> Result<Option<Self>, ForgeError> {
        let r = self.reserve.as_ref().ok_or(ForgeError::StalePreview)?;
        if keep != r.keep {
            return Err(ForgeError::StalePreview);
        }
        self.check_subset(s, selected)?;
        Self::collect(
            s,
            keep,
            |id| r.scope.contains(id),
            Some(selected.iter().copied().collect()),
            r.summary,
        )
    }

    pub fn keep(&self) -> Option<u32> {
        self.reserve.as_ref().map(|r| r.keep)
    }

    pub fn refresh(&self, s: &State) -> Result<Option<Self>, ForgeError> {
        if self.campaign != s.campaign {
            return Err(ForgeError::StalePreview);
        }
        let ids = self.ids();
        match &self.reserve {
            None => Self::new(s, &ids).map(Some),
            Some(r) => Self::collect(
                s,
                r.keep,
                |id| r.scope.contains(id),
                Some(ids.into_iter().collect()),
                r.summary,
            ),
        }
    }

    fn collect(
        s: &State,
        keep: u32,
        in_scope: impl Fn(&ItemId) -> bool,
        selected: Option<BTreeSet<ItemId>>,
        mut summary: Summary,
    ) -> Result<Option<Self>, ForgeError> {
        s.locks().map_err(|_| ForgeError::StalePreview)?;
        let company = &s.trails.company;
        let mut protected: BTreeSet<_> = company.targets.values().filter_map(|t| t.found).collect();
        for (end, departure) in s
            .last
            .iter()
            .map(|e| (e, s.trails.last_selection))
            .chain(company.previous.iter().map(|r| (&r.end, r.selection)))
        {
            if let Some(reward) = end.reward
                && departure.and_then(|d| d.goal) == Some(reward.spec)
            {
                protected.insert(reward.id);
            }
        }
        let mut free = Vec::new();
        for (item, price) in prices(s) {
            let id = item.id();
            if !in_scope(&id) || protected.contains(&id) || s.sort_history.entry(id).is_some() {
                continue;
            }
            match price {
                Ok(_) => free.push(item),
                Err(ForgeError::Treasury(reason)) => return Err(ForgeError::Treasury(reason)),
                Err(_) => continue,
            }
        }
        free.sort_unstable_by_key(|item| item.id());
        let mut blades = s
            .inventory
            .items()
            .filter(|item| item.usable_blade())
            .count();
        summary.free_count = free.len();
        summary.removed_count = 0;
        let mut scope = BTreeSet::new();
        let mut counts = HashMap::new();
        let mut ids = Vec::new();
        for item in free {
            let id = item.id();
            scope.insert(id);
            let saved = counts.entry(group(item)).or_insert(0u32);
            if *saved < keep {
                *saved += 1;
                continue;
            }
            if item.usable_blade() {
                if blades <= 1 {
                    continue;
                }
                blades -= 1;
            }
            if selected.as_ref().is_some_and(|old| !old.contains(&id)) {
                summary.removed_count += 1;
                continue;
            }
            ids.push(id);
        }
        if ids.is_empty() {
            return Ok(None);
        }
        let mut review = Self::new(s, &ids)?;
        summary.reserved_count = summary.free_count - summary.removed_count - ids.len();
        review.reserve = Some(Reserve {
            keep,
            scope,
            summary,
        });
        Ok(Some(review))
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{
        campaign::{Command, FOUNDER},
        inventory::{ItemDef, ItemSpec, Property, Quality},
        loadouts::{Loadout, Preset},
        treasury::{Amount, Treasury},
    };
    use std::num::NonZeroU128;

    fn spec() -> ItemSpec {
        ItemSpec {
            def: ItemDef::Chest,
            base: 2,
            quality: Quality::Green,
            property: None,
        }
    }
    fn stock() -> (State, [ItemId; 4]) {
        let mut s = State::new(NonZeroU128::MIN, "test", "Г", "А").unwrap();
        s.treasury = Treasury::from_validated(Amount { gold: 5, metal: 2 }, 1);
        let ids = std::array::from_fn(|_| s.inventory.issue(spec()).unwrap().id);
        (s, ids)
    }

    fn preview(s: &State, keep: u32) -> Option<Review> {
        Review::surplus(s, keep, &s.inventory.items().map(|i| i.id()).collect()).unwrap()
    }

    #[test]
    fn сверх_закреплённой_вещи_должны_остаться_две_свободные_копии() {
        let (mut s, ids) = stock();
        s.inventory.set_pinned(ids[1], true).unwrap();
        let before = s.clone();
        let review = preview(&s, 2).unwrap();
        assert_eq!(s, before);
        assert_eq!(review.ids(), [ids[3]]);
        assert_eq!(review.metal(), 1);
        review.apply(&mut s).unwrap();
        assert_eq!(s.inventory.storage().len(), 3);
        assert!(s.inventory.item(ids[1]).unwrap().pinned());
        assert_eq!(s.treasury.balance().metal, 3);
        let after = s.clone();
        assert!(review.apply(&mut s).is_err());
        assert_eq!(after, s);
    }
    #[test]
    fn защита_резерва_должна_уменьшить_предложение_без_замены_номеров() {
        let (mut s, ids) = stock();
        let old = preview(&s, 2).unwrap();
        let mut set = Loadout::empty("Запас");
        set.slots[1] = Some(ids[0]);
        s.loadouts[0]
            .save(Preset::Second, set, &s.inventory)
            .unwrap();
        let before = s.clone();
        assert!(old.apply(&mut s).is_err());
        assert_eq!(s, before);
        let fresh = old.refresh(&s).unwrap().unwrap();
        assert_eq!(fresh.ids(), [ids[3]]);
        s.inventory.set_pinned(ids[3], true).unwrap();
        assert!(fresh.refresh(&s).unwrap().is_none());
    }
    #[test]
    fn новая_находка_не_должна_попадать_в_предложение_даже_при_пересмотре() {
        let (mut s, ids) = stock();
        let visible = ids.into_iter().collect();
        let late = s.inventory.issue(spec()).unwrap();
        let r = Review::surplus(&s, 2, &visible).unwrap().unwrap();
        assert_eq!(r.ids(), ids[2..]);
        s.revision += 1;
        let fresh = r.refresh(&s).unwrap().unwrap();
        assert!(r.apply(&mut s).is_err());
        fresh.apply(&mut s).unwrap();
        assert_eq!(s.inventory.item(late.id).unwrap().issued(), late);
    }
    #[test]
    fn разные_места_базы_качества_и_ступени_не_должны_заменять_запас() {
        let (mut s, ids) = stock();
        s.inventory.sharpen(ids[0]).unwrap();
        for other in [
            ItemSpec {
                def: ItemDef::Gloves,
                ..spec()
            },
            ItemSpec { base: 3, ..spec() },
            ItemSpec {
                quality: Quality::Gray,
                ..spec()
            },
        ] {
            s.inventory.issue(other).unwrap();
        }
        assert_eq!(preview(&s, 1).unwrap().ids(), ids[2..]);
    }
    #[test]
    fn группу_должно_определять_действующее_свойство() {
        let (mut s, _) = stock();
        let blade = ItemSpec {
            def: ItemDef::Blade,
            base: 9,
            quality: Quality::Blue,
            property: Some(Property::Shield(4)),
        };
        let one = s.inventory.issue(blade).unwrap();
        let two = s
            .inventory
            .issue(ItemSpec {
                property: Some(Property::Group(3)),
                ..blade
            })
            .unwrap();
        let visible = HashSet::from([one.id, two.id]);
        assert!(Review::surplus(&s, 1, &visible).unwrap().is_none());
        s.inventory.reforge(two.id).unwrap();
        assert_eq!(
            Review::surplus(&s, 1, &visible).unwrap().unwrap().ids(),
            [two.id]
        );
    }
    #[test]
    fn подтверждение_должно_занять_одну_ревизию() {
        let s = super::super::tests::stock();
        let review = preview(&s, 2).unwrap();
        let n = review.metal();
        let command = Command::Salvage(Box::new(review));
        let next = s.apply(s.revision, command.clone()).unwrap().unwrap();
        assert_eq!(next.revision, s.revision + 1);
        assert_eq!(
            next.treasury.balance().metal,
            s.treasury.balance().metal + n
        );
        assert!(next.apply(s.revision, command).is_err());
    }
    #[test]
    fn цель_и_возврат_не_должны_считаться_свободными_копиями() {
        use crate::{
            loadouts::target::Target,
            sorting::{Entry, History, Receipt, Snapshot},
        };
        let (mut s, ids) = stock();
        s.trails.company.targets.insert(
            1,
            Target {
                hero: FOUNDER,
                preset: Preset::First,
                previous: None,
                key: crate::grants::CURRENT.latest(3, 0).unwrap(),
                spec: spec(),
                stop: false,
                found: Some(ids[0]),
            },
        );
        let item = *s.inventory.item(ids[1]).unwrap();
        s.sort_history = History::restore(
            1,
            &s.inventory,
            Snapshot {
                attempt: 1,
                entries: vec![Entry {
                    receipt: Receipt {
                        item,
                        metal: std::num::NonZeroU64::MIN,
                    },
                    returned: true,
                }],
            },
        )
        .unwrap();
        assert_eq!(preview(&s, 0).unwrap().ids(), ids[2..]);
        assert!(preview(&s, 2).is_none());
    }
    #[test]
    fn граница_запаса_должна_отвергать_сто() {
        let (s, ids) = stock();
        let visible = ids.into_iter().collect();
        assert!(Review::surplus(&s, 99, &visible).unwrap().is_none());
        assert!(Review::surplus(&s, 100, &visible).is_err());
    }

    #[test]
    fn три_серии_должны_сохранить_защиту_запас_и_снятый_номер() {
        use crate::{
            loadouts::target::Target,
            sorting::{Entry, History, Receipt, Snapshot},
        };
        let (mut s, hidden) = stock();
        let gloves = ItemSpec {
            def: ItemDef::Gloves,
            base: 3,
            ..spec()
        };
        let ids: [ItemId; 12] = std::array::from_fn(|_| s.inventory.issue(gloves).unwrap().id);
        s.inventory.set_pinned(ids[8], true).unwrap();
        let mut set = Loadout::empty("Запас");
        set.slots[2] = Some(ids[9]);
        s.loadouts[0]
            .save(Preset::Second, set, &s.inventory)
            .unwrap();
        s.trails.company.targets.insert(
            1,
            Target {
                hero: FOUNDER,
                preset: Preset::First,
                previous: None,
                key: crate::grants::CURRENT.latest(4, 0).unwrap(),
                spec: gloves,
                stop: false,
                found: Some(ids[10]),
            },
        );
        let item = s.inventory.remove_from_storage(ids[11]).unwrap();
        s.sort_history = History::restore(
            1,
            &s.inventory,
            Snapshot {
                attempt: 1,
                entries: vec![Entry {
                    receipt: Receipt {
                        item,
                        metal: std::num::NonZeroU64::MIN,
                    },
                    returned: false,
                }],
            },
        )
        .unwrap();
        let scope = ids[..11].iter().copied().collect();
        let before = s.clone();
        let review = Review::filtered_surplus(&s, 1, &scope).unwrap().unwrap();
        assert_eq!(review.ids(), ids[1..8]);
        assert_eq!(review.metal(), 7);
        let selected = ids[2..8].iter().copied().collect();
        let reduced = review.narrow(&s, 1, &selected).unwrap().unwrap();
        assert_eq!(
            reduced.summary(),
            Some(Summary {
                filtered: true,
                scope_count: 11,
                free_count: 8,
                reserved_count: 1,
                removed_count: 1
            })
        );
        assert_eq!(reduced.metal(), 6);
        assert_eq!(s, before);
        let late = s.inventory.issue(gloves).unwrap();
        s.revision += 1;
        assert!(reduced.apply(&mut s).is_err());
        let current = reduced.refresh(&s).unwrap().unwrap();
        assert_eq!(current.ids(), ids[2..8]);
        current.apply(&mut s).unwrap();
        let after = s.clone();
        assert!(current.apply(&mut s).is_err());
        assert_eq!(s, after);
        assert_eq!(s.treasury.balance().metal, 8);
        for id in hidden
            .into_iter()
            .chain([ids[0], ids[1], ids[8], ids[9], ids[10], late.id])
        {
            assert!(s.inventory.item(id).is_some());
        }
        assert_eq!(s.sort_history, before.sort_history);
    }

    #[test]
    fn сокращение_не_должно_добавлять_скрытое_или_менять_запас() {
        let (s, ids) = stock();
        let r = Review::filtered_surplus(&s, 1, &HashSet::from([ids[1], ids[2], ids[3]]))
            .unwrap()
            .unwrap();
        let selected = HashSet::from([ids[3]]);
        assert!(r.narrow_manual(&s, &selected).is_err());
        assert!(r.narrow(&s, 0, &selected).is_err());
        assert!(r.narrow(&s, 1, &HashSet::from([ids[0]])).is_err());
        let reduced = r.narrow(&s, 1, &selected).unwrap().unwrap();
        assert!(reduced.narrow(&s, 1, &HashSet::from([ids[2]])).is_err());
        assert_eq!(reduced.refresh(&s).unwrap(), Some(reduced));
    }

    #[test]
    fn смена_цены_в_сокращённом_списке_должна_требовать_новый_просмотр() {
        let (mut s, ids) = stock();
        let review = Review::filtered_surplus(&s, 1, &ids.into_iter().collect())
            .unwrap()
            .unwrap();
        let mut reduced = review
            .narrow(&s, 1, &HashSet::from([ids[2], ids[3]]))
            .unwrap()
            .unwrap();
        reduced.rows[0].1 += 1;
        let before = s.clone();
        assert_eq!(reduced.apply(&mut s), Err(ForgeError::StalePreview));
        assert_eq!(s, before);
        let fresh = reduced.refresh(&s).unwrap().unwrap();
        assert_eq!(fresh.metal(), 2);
        assert_ne!(fresh, reduced);
    }
}
