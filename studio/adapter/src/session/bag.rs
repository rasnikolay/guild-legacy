//! Фильтры и страницы принадлежат клиенту. Ключ подтверждения живёт один показ.
use super::{Page, STALE, Session, views};
use crate::gear;
use guild_systems::{
    campaign::Command,
    forge::ForgeError,
    ids::ItemId,
    inventory::InventoryError,
    salvage::{Review, prices},
    stats::stats,
    treasury::TreasuryError,
};
use serde_json::{Value, json};
use std::collections::{BTreeMap, HashSet};

// Владелец dispatch включает вместе с Request::SurplusPreview.
pub(super) const SURPLUS_ENABLED: bool = true;
// Включается вместе с полями scope_key и ids в dispatch.
pub(super) const FILTERED_ENABLED: bool = true;

fn checked_ids(visible: &HashSet<ItemId>, ids: Vec<String>) -> Result<HashSet<ItemId>, String> {
    if ids.is_empty() || ids.len() > visible.len() {
        return Err("Проверьте количество выбранных вещей.".into());
    }
    let mut selected = HashSet::with_capacity(ids.len());
    for raw in ids {
        let id = raw.parse().ok().and_then(ItemId::new).ok_or(STALE)?;
        if raw != id.get().to_string() || !visible.contains(&id) || !selected.insert(id) {
            return Err(STALE.into());
        }
    }
    Ok(selected)
}

fn scope_key(prefix: &str) -> String {
    format!("{prefix}:scope")
}

fn selection(
    state: &guild_systems::campaign::State,
    prefix: &str,
    key: &str,
    keep: u32,
    selected: &HashSet<ItemId>,
    previous: Option<(String, Review)>,
) -> Result<Option<Review>, ForgeError> {
    if key == scope_key(prefix) {
        return Review::filtered_surplus(state, keep, selected);
    }
    let (_, review) = previous
        .filter(|(issued, _)| issued == key)
        .ok_or(ForgeError::StalePreview)?;
    review.narrow(state, keep, selected)
}

fn manual(
    state: &guild_systems::campaign::State,
    selected: &HashSet<ItemId>,
    previous: Option<&Review>,
) -> Result<Review, ForgeError> {
    match previous {
        Some(review) => review.narrow_manual(state, selected),
        None => Review::new(state, &selected.iter().copied().collect::<Vec<_>>()),
    }
}

// Чужой ключ не расходует свежее предложение. Действующий принимаем один раз.
fn take_review(offer: &mut Option<(String, Review)>, key: &str) -> Result<Review, String> {
    if offer.as_ref().is_none_or(|(issued, _)| issued != key) {
        return Err(STALE.into());
    }
    Ok(offer.take().ok_or(STALE)?.1)
}

fn proposal(review: &Review, key: &str) -> Value {
    let ids = review
        .ids()
        .iter()
        .map(|id| id.get().to_string())
        .collect::<Vec<_>>();
    let mut offer = json!({"ids":ids,"count":ids.len(),"metal":review.metal(),"key":key});
    if let Some(summary) = review.summary() {
        offer["keep"] = json!(review.keep());
        offer["filtered"] = json!(summary.filtered);
        offer["scope_count"] = json!(summary.scope_count);
        offer["free_count"] = json!(summary.free_count);
        offer["excluded_count"] = json!(summary.scope_count - summary.free_count);
        offer["reserved_count"] = json!(summary.reserved_count);
        offer["removed_count"] = json!(summary.removed_count);
    }
    offer
}

fn reason(error: ForgeError) -> &'static str {
    match error {
        ForgeError::Inventory(InventoryError::NotInStorage) => "Надето",
        ForgeError::Inventory(InventoryError::Pinned) => "Закреплено",
        ForgeError::LastUsableBlade => "Нужно оставить хотя бы один пригодный клинок.",
        ForgeError::Treasury(TreasuryError::ForgeLocked) => {
            "Кузница откроется после первой победы."
        }
        ForgeError::Treasury(TreasuryError::MetalOverflow) => {
            "В казне не хватит места для металла."
        }
        _ => "Состав партии изменился. Проверьте выбор.",
    }
}

impl Session {
    pub(super) fn bag(&mut self) -> Result<Value, String> {
        self.show_bag("ready", "", None)
    }

    pub(super) fn salvage_preview(&mut self, ids: Vec<String>) -> Result<Value, String> {
        if self.page != Page::Bag {
            return Err(STALE.into());
        }
        let previous = self.bag_offer.take();
        let selected = match checked_ids(&self.visible_items, ids) {
            Ok(ids) => ids,
            Err(_) if previous.is_some() => {
                return self.show_bag("changed", reason(ForgeError::StalePreview), None);
            }
            Err(message) => return Err(message),
        };
        match manual(
            &self.state,
            &selected,
            previous.as_ref().map(|(_, review)| review),
        ) {
            Ok(review) => self.show_bag("preview", "", Some(review)),
            Err(error) => self.show_bag("changed", reason(error), None),
        }
    }

    pub(super) fn surplus_preview(&mut self, keep: u32) -> Result<Value, String> {
        if !SURPLUS_ENABLED || self.page != Page::Bag || keep > 99 {
            return Err(STALE.into());
        }
        self.bag_offer = None;
        self.show_surplus(Review::surplus(&self.state, keep, &self.visible_items))
    }

    pub(super) fn filtered_surplus(
        &mut self,
        keep: u32,
        scope_key: String,
        ids: Vec<String>,
    ) -> Result<Value, String> {
        if !FILTERED_ENABLED || !SURPLUS_ENABLED || self.page != Page::Bag || keep > 99 {
            return Err(STALE.into());
        }
        let previous = self.bag_offer.take();
        let ids = checked_ids(&self.visible_items, ids)?;
        let result = selection(&self.state, &self.prefix, &scope_key, keep, &ids, previous);
        self.show_surplus(result)
    }

    fn show_surplus(
        &mut self,
        result: Result<Option<Review>, ForgeError>,
    ) -> Result<Value, String> {
        match result {
            Ok(Some(review)) => self.show_bag("preview", "", Some(review)),
            Ok(None) => self.show_bag("ready", "Сверх запаса свободных вещей нет.", None),
            Err(error) => self.show_bag("changed", reason(error), None),
        }
    }

    pub(super) fn confirm_salvage(&mut self, key: String) -> Result<Value, String> {
        if self.page != Page::Bag {
            return Err(STALE.into());
        }
        let expected = take_review(&mut self.bag_offer, &key)?;
        let ids = expected.ids();
        match expected.refresh(&self.state) {
            Err(error) => return self.show_bag("changed", reason(error), None),
            Ok(None) => {
                return self.show_bag(
                    "changed",
                    "Свободных копий больше не хватает для этого запаса.",
                    None,
                );
            }
            Ok(Some(current)) if current != expected => {
                return self.show_bag(
                    "changed",
                    "Условия изменились. Подтвердите новый расчёт.",
                    Some(current),
                );
            }
            Ok(_) => {}
        }
        let message = format!(
            "Разобрано вещей — {}. Металл +{}.",
            ids.len(),
            expected.metal()
        );
        self.commit(Command::Salvage(Box::new(expected)))?;
        self.show_bag("applied", &message, None)
    }

    fn show_bag(
        &mut self,
        code: &str,
        message: &str,
        review: Option<Review>,
    ) -> Result<Value, String> {
        self.open_page(Page::Bag)?;
        let state = &self.state;
        let roster = state.roster()?;
        let locks = state.locks()?;
        let stats_for = |hero| {
            Ok::<_, String>(stats(
                state.inventory.equipped(hero).ok_or(STALE)?,
                &roster.hero(hero).map_err(|_| STALE)?.progress,
            ))
        };
        let current = stats_for(self.selected_hero)?;
        let owners: BTreeMap<_, _> = state
            .inventory
            .heroes()
            .flat_map(|(hero, gear)| gear.items().map(move |item| (item.id(), hero)))
            .collect();
        let latest = views::last_item(state);
        let forge = state.treasury.progress().forge_unlocked();
        let mut rows = Vec::new();
        for (item, price) in prices(state) {
            let id = item.id();
            self.visible_items.insert(id);
            let owner = owners.get(&id).copied();
            let worn = owner.map(stats_for).transpose()?;
            let mut row = gear::card(
                item,
                worn.as_ref().unwrap_or(&current),
                &self.prefix,
                owner.is_none(),
                forge,
            );
            row["owner"] = match owner {
                None => "".into(),
                Some(hero) => roster.hero(hero).map_err(|_| STALE)?.name.clone().into(),
            };
            row["owner_id"] = owner
                .map(|h| h.get().to_string())
                .unwrap_or_default()
                .into();
            if owner.is_some_and(|h| h != self.selected_hero) {
                row["can_unequip"] = false.into();
            }
            row["effective_trait"] = crate::smith::workshop::trait_key(item).into();
            if locks.busy().heroes.contains(&self.selected_hero) {
                row["can_equip"] = false.into();
            }
            if locks.busy().items.contains(&id) {
                gear::lock_card(&mut row);
            }
            row["slot"] = (item.slot() as usize).into();
            row["new"] = (latest == Some(id)).into();
            let protected = crate::company::impact::protection(&roster, &state.loadouts, id);
            row["reason"] = if protected.is_empty() {
                price.err().map(reason).unwrap_or("").into()
            } else {
                format!("Защита наборов — {}.", protected.join(", ")).into()
            };
            if !protected.is_empty() {
                row["protected_links"] = super::outfits::reference::links(state, id);
            }
            row["protected_by"] = json!(protected);
            row["can_salvage"] = price.is_ok().into();
            row["metal"] = price.unwrap_or(0).into();
            rows.push(row);
        }
        let offer = review.map(|review| {
            let key = format!("{}:salvage", self.prefix);
            let offer = proposal(&review, &key);
            self.bag_offer = Some((key, review));
            offer
        });
        let mut view = json!({"surplus_enabled":SURPLUS_ENABLED,"metal":state.treasury.balance().metal.to_string(),
            "revision":state.revision.to_string(),"code":code,"message":message,"offer":offer});
        if FILTERED_ENABLED && SURPLUS_ENABLED {
            view["scope_key"] = scope_key(&self.prefix).into();
        }
        view["rows"] = Value::Array(rows);
        self.add_sorting(&mut view);
        Ok(self.reply("bag", view))
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use guild_systems::{
        campaign::State,
        inventory::{ItemDef, ItemSpec, Quality},
        treasury::{Amount, Treasury},
    };

    #[test]
    fn фильтр_должен_принимать_только_разные_номера_строк_показа() {
        let visible = HashSet::from([ItemId::new(4).unwrap(), ItemId::new(7).unwrap()]);
        for ids in [vec![], vec!["4", "4"], vec!["04"], vec!["5"], vec!["-1"]] {
            assert!(checked_ids(&visible, ids.into_iter().map(String::from).collect()).is_err());
        }
        assert_eq!(
            checked_ids(&visible, vec!["7".into(), "4".into()]).unwrap(),
            visible
        );
    }

    #[test]
    fn сокращение_должно_проверять_ключ_и_сохранить_границу_фильтра() {
        let mut state = State::new(std::num::NonZeroU128::MIN, "test", "Г", "А").unwrap();
        state.treasury = Treasury::from_validated(Amount { gold: 5, metal: 2 }, 1);
        let ids: [ItemId; 5] = std::array::from_fn(|_| {
            state
                .inventory
                .issue(ItemSpec {
                    def: ItemDef::Gloves,
                    base: 3,
                    quality: Quality::Green,
                    property: None,
                })
                .unwrap()
                .id
        });
        state.inventory.set_pinned(ids[4], true).unwrap();
        let subset = ids[1..].iter().copied().collect();
        let before = state.clone();
        let scope = scope_key("1:2");
        assert!(selection(&state, "2:2", &scope, 1, &subset, None).is_err());
        let review = selection(&state, "1:2", &scope, 1, &subset, None)
            .unwrap()
            .unwrap();
        let key = "2:2:salvage";
        let initial = proposal(&review, key);
        assert_eq!(initial["count"], 2);
        let previous = Some((key.to_owned(), review));
        let remaining = HashSet::from([ids[3]]);
        assert!(selection(&state, "2:2", "old", 1, &remaining, previous.clone()).is_err());
        let current = selection(&state, "2:2", key, 1, &remaining, previous)
            .unwrap()
            .unwrap();
        assert_eq!(
            proposal(&current, "3:2:salvage"),
            json!({
                "key":"3:2:salvage","count":1,"metal":1,"keep":1,"filtered":true,
                "ids":[ids[3].get().to_string()],"scope_count":4,"free_count":3,
                "excluded_count":1,"reserved_count":1,"removed_count":1
            })
        );
        assert_eq!(before, state);
    }

    #[test]
    fn старый_ключ_не_должен_подтверждать_сокращённый_ручной_список() {
        let mut s = State::new(std::num::NonZeroU128::MIN, "test", "Г", "А").unwrap();
        s.treasury = Treasury::from_validated(Amount { gold: 5, metal: 5 }, 1);
        let ids: [ItemId; 3] = std::array::from_fn(|_| {
            s.inventory
                .issue(ItemSpec {
                    def: ItemDef::Gloves,
                    base: 3,
                    quality: Quality::Green,
                    property: None,
                })
                .unwrap()
                .id
        });
        let first = manual(&s, &HashSet::from(ids), None).unwrap();
        let old = "1:0:salvage";
        let latest = "2:0:salvage";
        let selected = HashSet::from([ids[2], ids[0]]);
        let mut offer = Some((latest.into(), manual(&s, &selected, Some(&first)).unwrap()));
        assert!(take_review(&mut offer, old).is_err());
        let current = take_review(&mut offer, latest).unwrap();
        assert_eq!(
            proposal(&current, latest),
            json!({"key":latest,"count":2,"metal":2,"ids":["2","4"]})
        );
        assert!(take_review(&mut offer, latest).is_err());
        assert_eq!(s.treasury.balance().metal, 5);
    }
}
