//! Резерв считаем только среди свободных экземпляров исходного показа.
//! Пересмотр может уменьшить список, но не отмечает другие номера.
use super::{ForgeError, ItemId, Review, State, prices};
use std::collections::{BTreeSet, HashMap, HashSet};

#[derive(Clone, Debug, Eq, PartialEq)]
pub(super) struct Reserve {
    keep: u32,
    scope: BTreeSet<ItemId>,
}

impl Review {
    pub fn surplus(
        s: &State,
        keep: u32,
        visible: &HashSet<ItemId>,
    ) -> Result<Option<Self>, ForgeError> {
        if keep > 99 {
            return Err(ForgeError::StalePreview);
        }
        Self::collect(s, keep, |id| visible.contains(id), None)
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
            ),
        }
    }

    fn collect(
        s: &State,
        keep: u32,
        in_scope: impl Fn(&ItemId) -> bool,
        selected: Option<BTreeSet<ItemId>>,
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
        let mut scope = BTreeSet::new();
        let mut counts = HashMap::new();
        let mut ids = Vec::new();
        for item in free {
            let id = item.id();
            scope.insert(id);
            let spec = item.issued().spec;
            let group = (
                spec.def,
                spec.base,
                spec.quality,
                item.effective_property(),
                item.level(),
            );
            let saved = counts.entry(group).or_insert(0u32);
            if *saved < keep {
                *saved += 1;
                continue;
            }
            if selected.as_ref().is_some_and(|old| !old.contains(&id)) {
                continue;
            }
            if item.usable_blade() {
                if blades <= 1 {
                    continue;
                }
                blades -= 1;
            }
            ids.push(id);
        }
        if ids.is_empty() {
            return Ok(None);
        }
        let mut review = Self::new(s, &ids)?;
        review.reserve = Some(Reserve { keep, scope });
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
}
