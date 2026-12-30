//! Фильтры и страницы принадлежат клиенту. Ключ подтверждения живёт один показ.
use super::{Page, STALE, Session};
use crate::gear;
use guild_systems::{
    campaign::Command,
    forge::{ForgeError, PRICES},
    ids::ItemId,
    inventory::{InventoryError, MAX_LEVEL},
    salvage::{Bag, Review, release_candidates},
    stats::stats,
    treasury::TreasuryError,
};
use serde_json::{Value, json};
use std::collections::{BTreeMap, HashSet};

// Новый запрос выдаёт до четырёх экранов. Полная опись и её порядок остаются
// у прежнего входа, в том числе для общих фильтров и массового выбора.
const PAGE_SIZE: usize = 32;

struct Window {
    after: Option<ItemId>,
    restarted: bool,
}

// Владелец dispatch включает вместе с Request::SurplusPreview.
pub(super) const SURPLUS_ENABLED: bool = true;
// Включается вместе с полями scope_key и ids в dispatch.
pub(super) const FILTERED_ENABLED: bool = true;

fn sharpen_prices() -> Value {
    let mut by_rank = json!({});
    for (level, price) in PRICES.iter().enumerate() {
        by_rank[format!("+{level}")] = json!({
            "gold":price.gold,"metal":price.metal,"next":format!("+{}",level+1)
        });
    }
    json!({"limit":format!("+{MAX_LEVEL}"),"by_rank":by_rank})
}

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

fn release_key(prefix: &str, id: ItemId) -> String {
    format!("{prefix}:release:{}", id.get())
}

fn checked_release(
    state: &guild_systems::campaign::State,
    prefix: &str,
    visible: &HashSet<ItemId>,
    key: &str,
) -> Result<ItemId, String> {
    if prefix
        .rsplit_once(':')
        .is_none_or(|(_, rev)| rev != state.revision.to_string())
    {
        return Err(STALE.into());
    }
    let id = key
        .rsplit_once(':')
        .and_then(|(_, n)| n.parse().ok())
        .and_then(ItemId::new)
        .filter(|id| visible.contains(id) && key == release_key(prefix, *id))
        .ok_or(STALE)?;
    if !release_candidates(state).contains(&id) {
        return Err(STALE.into());
    }
    Ok(id)
}

impl Session {
    pub(super) fn bag_pin_item(&self, key: &str, pinned: bool) -> Result<ItemId, String> {
        if !self.live.storage_hold {
            return self.visible_item_key(key);
        }
        if pinned || self.page != Page::Bag || self.bag_offer.is_some() || self.sort_offer.is_some()
        {
            return Err(STALE.into());
        }
        checked_release(&self.state, &self.prefix, &self.visible_items, key)
    }

    pub(super) fn bag(&mut self) -> Result<Value, String> {
        self.show_bag("ready", "", None)
    }

    pub(super) fn bag_page(&mut self, after: Option<&str>) -> Result<Value, String> {
        let mut window = Window {
            after: None,
            restarted: false,
        };
        if let Some(key) = after {
            if self.page != Page::Bag {
                return Err(STALE.into());
            }
            let last = self.visible_item_key(key)?;
            if self.visible_items.iter().max() != Some(&last) {
                return Err(STALE.into());
            }
            if self.prefix.ends_with(&format!(":{}", self.state.revision)) {
                window.after = Some(last);
            } else {
                // Нельзя приклеивать продолжение к предыдущей ревизии.
                window.restarted = true;
            }
        }
        self.render_bag("ready", "", None, Some(window))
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
        self.render_bag(code, message, review, None)
    }

    fn render_bag(
        &mut self,
        code: &str,
        message: &str,
        review: Option<Review>,
        window: Option<Window>,
    ) -> Result<Value, String> {
        self.open_page(Page::Bag)?;
        let state = &self.state;
        let roster = state.roster()?;
        let locks = state.locks()?;
        let busy = locks.busy_reason(self.selected_hero);
        let hero = self.selected_hero;
        let current = stats(
            state.inventory.equipped(hero).ok_or(STALE)?,
            &roster.hero(hero).map_err(|_| STALE)?.progress,
        )
        .with_guild(state.circle.bonuses(hero));
        let owners: BTreeMap<_, _> = state
            .inventory
            .heroes()
            .flat_map(|(hero, gear)| gear.items().map(move |item| (item.id(), hero)))
            .collect();
        let latest = self.recent_items();
        let forge = state.treasury.progress().forge_unlocked();
        let mut rows = Vec::new();
        let mut salvage_count = 0usize;
        let mut sources = review
            .as_ref()
            .filter(|_| !self.live.storage_hold)
            .map(|r| r.sharpening_sources(state))
            .unwrap_or_default();
        let bag = Bag::new(state);
        let releases = if self.live.storage_hold && review.is_none() && self.sort_offer.is_none() {
            bag.release_candidates()
        } else {
            HashSet::new()
        };
        let mut partial = Vec::new();
        let mut more = false;
        let mut prices = bag.prices();
        let entries: &mut dyn Iterator<Item = _> = if let Some(page) = &window {
            partial.extend(
                prices
                    .by_ref()
                    .filter(|(item, _)| page.after.is_none_or(|id| item.id() > id)),
            );
            more = partial.len() > PAGE_SIZE;
            if more {
                partial.select_nth_unstable_by_key(PAGE_SIZE, |(item, _)| item.id());
                partial.truncate(PAGE_SIZE);
            }
            partial.sort_unstable_by_key(|(item, _)| item.id());
            &mut partial.into_iter()
        } else {
            &mut prices
        };
        for (item, price) in entries {
            let id = item.id();
            self.visible_items.insert(id);
            let owner = owners.get(&id).copied();
            let mut row =
                gear::inventory_card(item, &current, &self.prefix, owner.is_none(), forge);
            crate::gear_page::collections::reveal(&mut row, item, &state.trails.chapters);
            row["owner"] = match owner {
                None => "".into(),
                Some(hero) => {
                    crate::company::identity::name(roster.hero(hero).map_err(|_| STALE)?).into()
                }
            };
            row["owner_id"] = owner
                .map(|h| h.get().to_string())
                .unwrap_or_default()
                .into();
            if owner.is_some_and(|h| h != self.selected_hero) {
                row["can_unequip"] = false.into();
            }
            row["can_gear"] = (!self.live.storage_hold
                && review.is_none()
                && self.sort_offer.is_none()
                && owner.is_none_or(|hero| hero == self.selected_hero))
            .into();
            if let Some(reason) = busy {
                row["can_equip"] = false.into();
                // Занятость выбранного героя запрещает примерку. Отдельное
                // разрешение снять закрепление относится к самой вещи.
                if !releases.contains(&id) {
                    row["busy_reason"] = reason.into();
                }
            }
            if locks.busy().items.contains(&id) {
                gear::lock_card(&mut row);
            }
            row["slot"] = (item.slot() as usize).into();
            if item.level() < MAX_LEVEL && item.sharpened().is_err() {
                row["sharpen_blocked"] = "Характеристику больше нельзя повысить.".into();
            }
            row["new"] = latest.contains(&id).into();
            let refs = bag.references(id);
            let protected = crate::company::impact::labels(&roster, refs.iter().copied());
            row["reason"] = if protected.is_empty() {
                price.err().map(reason).unwrap_or("").into()
            } else {
                format!("Защита наборов — {}.", protected.join(", ")).into()
            };
            if !protected.is_empty() {
                row["protected_links"] = super::outfits::reference::links(refs, id);
            }
            row["protected_by"] = json!(protected);
            row["can_salvage"] = price.is_ok().into();
            salvage_count += usize::from(price.is_ok());
            if releases.contains(&id) {
                row["release_key"] = release_key(&self.prefix, id).into();
            }
            row["metal"] = price.unwrap_or(0).into();
            if let Some(ids) = sources.remove(&id) {
                row["sharpen_ids"] = Value::Array(
                    ids.into_iter()
                        .map(|n| json!(n.get().to_string()))
                        .collect(),
                );
            }
            rows.push(row);
        }
        let offer = review.map(|review| {
            let key = format!("{}:salvage", self.prefix);
            let offer = proposal(&review, &key);
            self.bag_offer = Some((key, review));
            offer
        });
        let mut view = json!({"surplus_enabled":SURPLUS_ENABLED,"metal":state.treasury.balance().metal.to_string(),
            "salvage_count":salvage_count,"revision":state.revision.to_string(),"code":code,"message":message,"offer":offer});
        if let Some(page) = window {
            view["surplus_enabled"] = false.into();
            view["restarted"] = page.restarted.into();
            view["next"] = if more {
                rows.last().ok_or(STALE)?["key"].clone()
            } else {
                Value::Null
            };
        } else if FILTERED_ENABLED && SURPLUS_ENABLED {
            view["scope_key"] = scope_key(&self.prefix).into();
        }
        view["sharpen_prices"] = sharpen_prices();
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
    fn справочник_сумки_должен_совпасть_с_пробой_при_нехватке_металла() {
        use guild_systems::forge::{self, Action};
        let s = State::new(std::num::NonZeroU128::MIN, "test", "Г", "А").unwrap();
        let money = Treasury::from_validated(Amount { gold: 6, metal: 1 }, 1);
        let id = s.inventory.last_item_id();
        let preview =
            forge::preview(&s.inventory, &money, s.revision, id, Action::Sharpen).unwrap();
        let table = sharpen_prices();
        assert_eq!(
            table["by_rank"]["+0"],
            json!({"gold":3,"metal":2,"next":"+1"})
        );
        assert_eq!(table["limit"], "+3");
        assert!(table["by_rank"].get("+3").is_none());
        assert_eq!(
            preview.balance_after(),
            Err(TreasuryError::InsufficientFunds {
                missing: Amount { gold: 0, metal: 1 }
            })
        );
    }

    #[test]
    fn справочник_сумки_должен_сохранить_выбор_номера_в_двух_наборах_при_пересчёте() {
        use guild_systems::{
            forge::{self, Action},
            inventory::{Inventory, Slot},
            loadouts::{Preset, references},
        };
        let mut s = State::new(std::num::NonZeroU128::MIN, "test", "Г", "А").unwrap();
        let spec = ItemSpec {
            def: ItemDef::Gloves,
            base: 3,
            quality: Quality::Green,
            property: None,
        };
        for _ in 2..=112 {
            s.inventory.issue(spec).unwrap();
        }
        let id = ItemId::new(12).unwrap();
        let other = ItemId::new(112).unwrap();
        s.inventory = Inventory::restore(
            other,
            s.inventory.heroes().map(|(hero, e)| (hero, e.clone())),
            s.inventory
                .storage()
                .iter()
                .copied()
                .filter(|item| item.id() == id || item.id().get() >= 102)
                .collect(),
        )
        .unwrap();
        assert_eq!(s.inventory.storage().len(), 12);
        for item in [id, other, other] {
            s.inventory.sharpen(item).unwrap();
        }
        for preset in [Preset::First, Preset::Second] {
            let mut set = s.loadouts[0].get(preset).clone();
            set.slots[Slot::Gloves as usize] = Some(id);
            s.loadouts[0].save(preset, set, &s.inventory).unwrap();
        }
        s.treasury = Treasury::from_validated(Amount { gold: 4, metal: 2 }, 1);
        let table = sharpen_prices();
        let quote = |s: &State, id| {
            forge::preview(&s.inventory, &s.treasury, s.revision, id, Action::Sharpen).unwrap()
        };
        for item in [id, other] {
            let preview = quote(&s, item);
            let step = &table["by_rank"][format!("+{}", preview.item().level())];
            let forge::Change::Sharpen { after, cost, .. } = preview.change() else {
                unreachable!()
            };
            assert_eq!(
                step,
                &json!({"gold":cost.gold,"metal":cost.metal,"next":format!("+{}",after.level())})
            );
            assert_eq!(preview.balance_after().is_ok(), item == id);
        }
        let before = s.clone();
        let shown = quote(&s, id);
        assert!(Review::new(&s, &[id]).is_err());
        assert_eq!(s, before);
        let mut credited = s.treasury.after_salvage(1).unwrap();
        assert_eq!(
            forge::confirm(&mut s.inventory, &mut credited, s.revision, &shown),
            Err(ForgeError::StalePreview)
        );
        assert_eq!(s.inventory, before.inventory);
        forge::confirm(&mut s.inventory, &mut s.treasury, s.revision, &shown).unwrap();
        assert!(forge::confirm(&mut s.inventory, &mut s.treasury, s.revision, &shown).is_err());
        assert_eq!(s.treasury.balance(), Amount::default());
        assert_eq!(s.inventory.item(other), before.inventory.item(other));
        assert_eq!(s.inventory.item(id).unwrap().level(), 2);
        assert_eq!(references(&s.loadouts, id).count(), 2);
        assert!(Review::new(&s, &[id]).is_err());
    }

    fn stock_session(n: usize) -> (tempfile::TempDir, Session) {
        use guild_systems::{inventory::Slot, loadouts::Preset};
        let mut s = State::new(std::num::NonZeroU128::MIN, "test", "Г", "А").unwrap();
        for _ in 0..n {
            s.inventory
                .issue(ItemSpec {
                    def: ItemDef::Gloves,
                    base: 3,
                    quality: Quality::Gray,
                    property: None,
                })
                .unwrap();
        }
        if n > 0 {
            let mut set = s.loadouts[0].get(Preset::First).clone();
            set.slots[Slot::Gloves as usize] = Some(s.inventory.last_item_id());
            s.loadouts[0]
                .save(Preset::First, set, &s.inventory)
                .unwrap();
        }
        opened(&s)
    }

    #[test]
    fn порции_должны_сохранить_состав_цены_и_защиту_в_порядке_номеров() {
        for n in [0, 1, 1000] {
            let (_dir, mut game) = stock_session(n);
            let full = game.request(json!({"op":"bag"}));
            let original = full["view"]["rows"].as_array().unwrap();
            assert_eq!(original.len(), n + 1);
            let mut sorted = original.iter().collect::<Vec<_>>();
            sorted.sort_by_key(|row| row["id"].as_str().unwrap().parse::<u128>().unwrap());
            let mut request = json!({"op":"bag_page"});
            let mut seen = 0;
            loop {
                let page = game.request(request);
                let view = &page["view"];
                let rows = view["rows"].as_array().unwrap();
                if n == 1000 && seen == 0 {
                    let bytes = serde_json::to_vec(&page).unwrap();
                    assert!(bytes.len() * 10 < serde_json::to_vec(&full).unwrap().len());
                }
                assert_eq!(rows.len(), PAGE_SIZE.min(sorted.len() - seen));
                assert_eq!(view["restarted"], false);
                for row in rows {
                    let mut expected = sorted[seen].clone();
                    expected["key"] = row["key"].clone();
                    assert!(*row == expected);
                    let id = game.visible_item_key(row["key"].as_str().unwrap()).unwrap();
                    assert_eq!(
                        row["protected_by"].as_array().unwrap().len(),
                        guild_systems::loadouts::references(&game.state.loadouts, id).count()
                    );
                    seen += 1;
                }
                if view["next"].is_null() {
                    break;
                }
                request = json!({"op":"bag_page","after":view["next"]});
            }
            assert_eq!(seen, sorted.len());
        }
    }

    #[test]
    fn порция_должна_совпасть_с_ценой_отдельного_действия() {
        let (_dir, mut game) = stock_session(2);
        game.state.treasury = Treasury::from_validated(Amount { gold: 6, metal: 1 }, 1);
        let page = game.request(json!({"op":"bag_page"}));
        let rows = page["view"]["rows"].as_array().unwrap();
        let id = game
            .visible_item_key(rows[1]["key"].as_str().unwrap())
            .unwrap();
        let price = Review::new(&game.state, &[id]).unwrap().metal();
        assert!(price > 0);
        assert_eq!(rows[1]["metal"], price);
        assert_eq!(rows[2]["can_salvage"], false);
        assert_eq!(rows[2]["metal"], 0);
    }

    #[test]
    fn порция_должна_отклонять_пропуск_строк_и_устаревшие_ключи() {
        let (_dir, mut game) = stock_session(PAGE_SIZE);
        let page = game.request(json!({"op":"bag_page"}));
        let first = &page["view"]["rows"][0]["key"];
        assert_eq!(
            game.request(json!({"op":"bag_page","after":first}))["ok"],
            false
        );
        assert_eq!(
            game.request(json!({"op":"bag_page","after":page["view"]["next"]}))["ok"],
            true
        );
        assert!(game.visible_item_key(first.as_str().unwrap()).is_err());
    }

    #[test]
    fn продолжение_сумки_должно_начинаться_заново_после_изменения_ревизии() {
        let (_dir, mut game) = stock_session(PAGE_SIZE);
        let first = game.request(json!({"op":"bag_page"}));
        let next = json!({"op":"bag_page","after":first["view"]["next"]});
        game.commit(Command::RenameFounder("Б".into())).unwrap();
        let current = game.request(next.clone());
        assert_eq!(current["view"]["restarted"], true);
        assert_ne!(current["view"]["revision"], first["view"]["revision"]);
        assert_eq!(
            current["view"]["rows"][0]["id"],
            first["view"]["rows"][0]["id"]
        );
        assert_eq!(game.request(next)["ok"], false);
    }

    fn held_stock() -> (State, ItemId) {
        let step = |s: &State, cmd| s.apply(s.revision, cmd).unwrap().unwrap();
        let mut s = State::new(std::num::NonZeroU128::MIN, "test", "Г", "А").unwrap();
        s = step(&s, Command::Begin);
        for _ in 0..3 {
            s = step(
                &s,
                Command::Finish {
                    point: s.active.unwrap(),
                    won: true,
                    steps: 30,
                },
            );
        }
        let id = s.last.unwrap().reward.unwrap().id;
        s = step(&s, Command::Pin(id, true));
        s = step(&s, Command::Begin);
        s.trails.company.storage_hold = true;
        (s, id)
    }

    fn opened(s: &State) -> (tempfile::TempDir, Session) {
        let dir = tempfile::tempdir().unwrap();
        let library = crate::library::Library::open(dir.path()).unwrap();
        library.insert_next("next-1", s).unwrap();
        library.select("next-1").unwrap();
        let game = Session::open(dir.path()).unwrap();
        (dir, game)
    }

    #[test]
    fn занятый_герой_не_должен_блокировать_свободную_строку_при_разгрузке() {
        let (s, id) = held_stock();
        let (_dir, mut game) = opened(&s);
        assert!(s.locks().unwrap().busy_reason(game.selected_hero).is_some());
        let reply = game.request(json!({"op":"bag"}));
        assert_eq!(reply["home"]["storage_hold"], true);
        let raw = serde_json::to_vec(&reply).unwrap();
        let data: Value = serde_json::from_slice(&raw).unwrap();
        let rows = data["view"]["rows"].as_array().unwrap();
        let ready = rows
            .iter()
            .filter(|row| row["release_key"].is_string())
            .collect::<Vec<_>>();
        assert_eq!(ready.len(), 1);
        assert_eq!(ready[0]["id"], id.get().to_string());
        assert_eq!(ready[0]["can_equip"], false);
        assert!(ready[0]["busy_reason"].as_str().unwrap_or("").is_empty());
        assert!(rows.iter().any(|row| row["id"] != id.get().to_string()
            && row["release_key"].is_null()
            && row["busy_reason"].as_str().is_some_and(|s| !s.is_empty())));
    }

    #[test]
    fn разгрузка_должна_снять_защиту_один_раз_и_дождаться_отдельного_разбора() {
        let (s, id) = held_stock();
        let (dir, mut game) = opened(&s);
        let bag = game.request(json!({"op":"bag"}));
        let row = bag["view"]["rows"]
            .as_array()
            .unwrap()
            .iter()
            .find(|r| r["id"] == id.get().to_string())
            .unwrap();
        let release = json!({"op":"pin","key":row["release_key"],"pinned":false});
        assert_eq!(game.request(release.clone())["ok"], true);
        assert_eq!(game.state.treasury, s.treasury);
        assert!(!game.state.inventory.item(id).unwrap().pinned());
        let after = game.state.clone();
        assert_eq!(game.request(release)["ok"], false);
        assert_eq!(game.state, after);
        let mut game = Session::open(dir.path()).unwrap();
        game.request(json!({"op":"bag"}));
        let preview = game.request(json!({"op":"salvage_preview","ids":[id.get().to_string()]}));
        assert_eq!(preview["view"]["offer"]["count"], 1);
        assert_eq!(game.state, after);
        let confirm = json!({"op":"confirm","key":preview["view"]["offer"]["key"]});
        assert_eq!(game.request(confirm)["ok"], true);
        assert!(game.state.inventory.item(id).is_none());
        let mut game = Session::open(dir.path()).unwrap();
        assert_eq!(game.request(json!({"op":"resume_storage"}))["ok"], true);
        assert_eq!(game.state.active, s.active);
        assert!(!game.live.storage_hold);
    }

    #[test]
    fn защищённая_набором_строка_не_должна_давать_ключ_для_разгрузки() {
        use guild_systems::loadouts::Preset;
        let (mut s, id) = held_stock();
        let mut saved = s.loadouts[0].get(Preset::Second).clone();
        saved.slots[s.inventory.item(id).unwrap().slot() as usize] = Some(id);
        s.loadouts[0]
            .save(Preset::Second, saved, &s.inventory)
            .unwrap();
        let (_dir, mut game) = opened(&s);
        let bag = game.request(json!({"op":"bag"}));
        let rows = bag["view"]["rows"].as_array().unwrap();
        assert!(rows.iter().all(|row| row["release_key"].is_null()));
        assert!(
            game.bag_pin_item(&release_key(&game.prefix, id), false)
                .is_err()
        );
    }

    #[test]
    fn разгрузка_должна_требовать_отдельного_просмотра_после_снятия_булавки() {
        let (s, id) = held_stock();
        let prefix = format!("8:{}", s.revision);
        let visible = HashSet::from([id]);
        assert_eq!(
            guild_systems::salvage::prices(&s)
                .filter(|(_, price)| price.is_ok())
                .count(),
            0
        );
        let key = release_key(&prefix, id);
        let selected = checked_release(&s, &prefix, &visible, &key).unwrap();
        let next = s
            .apply(s.revision, Command::Pin(selected, false))
            .unwrap()
            .unwrap();
        assert_eq!(next.treasury, s.treasury);
        assert_eq!(next.active, s.active);
        assert!(next.trails.company.storage_hold);
        assert_eq!(
            guild_systems::salvage::prices(&next)
                .filter(|(_, price)| price.is_ok())
                .count(),
            1
        );
        assert_eq!(manual(&next, &visible, None).unwrap().metal(), 1);
    }

    #[test]
    fn разгрузка_не_должна_принимать_обычный_ключ_или_чужой_показ() {
        let (mut s, id) = held_stock();
        let prefix = format!("8:{}", s.revision);
        let visible = HashSet::from([id]);
        let key = release_key(&prefix, id);
        assert!(checked_release(&s, &prefix, &visible, &format!("{prefix}:{}", id.get())).is_err());
        assert!(checked_release(&s, &prefix, &HashSet::new(), &key).is_err());
        assert!(checked_release(&s, &format!("9:{}", s.revision), &visible, &key).is_err());
        s.revision += 1;
        assert!(checked_release(&s, &prefix, &visible, &key).is_err());
    }

    #[test]
    fn разгрузка_при_отказе_записи_должна_сохранить_булавку_и_остановку() {
        let (mut s, id) = held_stock();
        let saved = s.clone();
        let draft = s
            .apply(s.revision, Command::Pin(id, false))
            .unwrap()
            .unwrap();
        assert!(!draft.inventory.item(id).unwrap().pinned());
        assert!(crate::session::storage::confirmed(
            &s,
            &saved,
            crate::store::NO_SPACE
        ));
        crate::session::recover_write(&mut s, &draft, saved.clone());
        assert_eq!(s, saved);
        assert!(Review::new(&s, &[id]).is_err());
    }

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

    fn filtered_blades() -> (State, Review) {
        use guild_systems::{campaign::FOUNDER, inventory::Slot, loadouts::Preset};
        let mut s = State::new(std::num::NonZeroU128::MIN, "test", "Г", "А").unwrap();
        s.treasury = Treasury::from_validated(Amount { gold: 5, metal: 0 }, 1);
        let spec = guild_systems::drops::for_win(std::num::NonZeroU64::MIN);
        let ids = (2..=13)
            .map(|_| s.inventory.issue(spec).unwrap().id)
            .collect();
        s.inventory.equip(FOUNDER, ItemId::new(2).unwrap()).unwrap();
        let mut saved = s.loadouts[0].get(Preset::Second).clone();
        saved.slots[Slot::Blade as usize] = ItemId::new(12);
        s.loadouts[0]
            .save(Preset::Second, saved, &s.inventory)
            .unwrap();
        let review = Review::filtered_surplus(&s, 1, &ids).unwrap().unwrap();
        (s, review)
    }

    #[test]
    fn металл_заточки_должен_сузить_только_выданные_номера() {
        use guild_systems::forge::{self, Action};
        let (mut s, review) = filtered_blades();
        let id = |n| ItemId::new(n).unwrap();
        let before = s.clone();
        assert_eq!(review.ids().len(), 9);
        let sources = review.sharpening_sources(&s);
        assert_eq!(sources[&id(2)], [id(4), id(5)]);
        assert!(!sources[&id(4)].contains(&id(4)));
        let selected = sources[&id(2)].iter().copied().collect();
        let narrow = selection(
            &s,
            "map",
            "preview",
            1,
            &selected,
            Some(("preview".into(), review)),
        )
        .unwrap()
        .unwrap();
        assert_eq!(narrow.metal(), 2);
        assert_eq!(s, before);
        narrow.apply(&mut s).unwrap();
        assert!(narrow.apply(&mut s).is_err());
        for n in 2..=13 {
            assert_eq!(s.inventory.item(id(n)).is_some(), !matches!(n, 4 | 5));
        }
        assert_eq!(s.treasury.balance(), Amount { gold: 5, metal: 2 });
        assert_eq!(s.inventory.item(id(2)).unwrap().value(), 8);
        let quote = forge::preview(
            &s.inventory,
            &s.treasury,
            s.revision,
            id(2),
            Action::Sharpen,
        )
        .unwrap();
        forge::confirm(&mut s.inventory, &mut s.treasury, s.revision, &quote).unwrap();
        assert_eq!(s.inventory.item(id(2)).unwrap().value(), 9);
        assert_eq!(s.treasury.balance(), Amount { gold: 2, metal: 0 });
    }

    #[test]
    fn металл_заточки_не_должен_подменять_номер_после_пополнения() {
        let (mut s, review) = filtered_blades();
        let ids = review.sharpening_sources(&s)[&ItemId::new(2).unwrap()]
            .iter()
            .copied()
            .collect();
        let narrowed = review.narrow(&s, 1, &ids).unwrap().unwrap();
        s.inventory
            .issue(guild_systems::drops::for_win(std::num::NonZeroU64::MIN))
            .unwrap();
        s.revision += 1;
        assert!(review.sharpening_sources(&s).is_empty());
        let before = s.clone();
        assert!(narrowed.apply(&mut s).is_err());
        assert_eq!(s, before);
    }
}
