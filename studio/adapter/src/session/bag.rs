//! Фильтры и страницы принадлежат клиенту. Ключ подтверждения живёт один показ.
use super::{Page, STALE, Session, views};
use crate::gear;
use guild_systems::{
    campaign::{Command, FOUNDER},
    forge::ForgeError,
    ids::ItemId,
    inventory::InventoryError,
    salvage::{Review, prices},
    stats::stats,
    treasury::TreasuryError,
};
use serde_json::{Value, json};
use std::collections::{BTreeMap, BTreeSet};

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
        self.bag_offer = None;
        let mut selected = BTreeSet::new();
        if ids.is_empty() || ids.len() > self.visible_items.len() {
            return Err("Проверьте количество выбранных вещей.".into());
        }
        for raw in ids {
            let id = raw.parse().ok().and_then(ItemId::new).ok_or(STALE)?;
            if raw != id.get().to_string()
                || !self.visible_items.contains(&id)
                || !selected.insert(id)
            {
                return Err(STALE.into());
            }
        }
        let ids = selected.into_iter().collect::<Vec<_>>();
        match Review::new(&self.state, &ids) {
            Ok(review) => self.show_bag("preview", "", Some(review)),
            Err(error) => self.show_bag("changed", reason(error), None),
        }
    }

    pub(super) fn confirm_salvage(&mut self, key: String) -> Result<Value, String> {
        if self.page != Page::Bag
            || self
                .bag_offer
                .as_ref()
                .is_none_or(|(issued, _)| *issued != key)
        {
            return Err(STALE.into());
        }
        let (_, expected) = self.bag_offer.take().ok_or(STALE)?;
        let ids = expected.ids();
        match Review::new(&self.state, &ids) {
            Err(error) => return self.show_bag("changed", reason(error), None),
            Ok(current) if current != expected => {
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
        let current = stats(
            state.inventory.equipped(FOUNDER).ok_or(STALE)?,
            &state.progress,
        );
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
            let owner = owners.get(&id);
            let mut row = gear::card(item, &current, &self.prefix, owner.is_none(), forge);
            row["owner"] = match owner {
                None => "".into(),
                Some(&FOUNDER) => state.founder.clone().into(),
                Some(hero) => format!("Герой №{}", hero.get()).into(),
            };
            row["slot"] = (item.slot() as usize).into();
            row["new"] = (latest == Some(id)).into();
            row["reason"] = guild_systems::loadouts::protected_by(&state.loadouts, id)
                .map(|name| format!("Нужна набору «{name}»."))
                .unwrap_or_else(|| price.err().map(reason).unwrap_or("").to_owned())
                .into();
            row["can_salvage"] = price.is_ok().into();
            row["metal"] = price.unwrap_or(0).into();
            rows.push(row);
        }
        let offer = review.map(|review| {
            let key = format!("{}:salvage", self.prefix);
            let ids = review
                .ids()
                .iter()
                .map(|id| id.get().to_string())
                .collect::<Vec<_>>();
            let offer = json!({"ids":ids,"count":ids.len(),"metal":review.metal(),"key":key});
            self.bag_offer = Some((key, review));
            offer
        });
        let mut view = json!({"metal":state.treasury.balance().metal.to_string(),
            "revision":state.revision.to_string(),"code":code,"message":message,"offer":offer});
        view["rows"] = Value::Array(rows);
        self.add_sorting(&mut view);
        Ok(self.reply("bag", view))
    }
}
