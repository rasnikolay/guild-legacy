//! Один экран передачи. Хост выдаёт новый префикс каждому показу.
//! Идентификаторы и сам просмотр остаются в памяти этого сеанса.
use crate::gear::item_title;
use guild_systems::{
    ids::{HeroId, ItemId},
    inventory::{Item, Slot},
    party_state::PartyState,
    roster::{PARTY_LIMIT, Preview, Roster, Version},
};
use serde::Deserialize;
use serde_json::{Value, json};
use std::num::NonZeroU128;

const PAGE_SIZE: usize = 6;
const SLOTS: [Slot; 4] = [Slot::Blade, Slot::Chest, Slot::Gloves, Slot::Boots];
const STORAGE: &str = "Склад";
const EMPTY: &str = "—";
const STALE: &str = "Снаряжение изменилось. Откройте передачу заново.";
const INVALID: &str = "Выберите действие на текущем экране.";

#[derive(Default)]
pub struct Exchange {
    source: Option<(NonZeroU128, Version)>,
    selected: Option<HeroId>,
    page: usize,
    keys: Option<Keys>,
    preview: Option<Preview>,
}

struct Keys {
    prefix: String,
    heroes: Vec<(String, HeroId)>,
    items: Vec<(String, ItemId)>,
    pages: usize,
}

#[derive(Deserialize)]
#[serde(rename_all = "lowercase")]
enum Action<'a> {
    Hero(&'a str),
    Item(&'a str),
    Page(usize),
    Confirm(&'a str),
    Cancel(bool),
}

impl Exchange {
    pub fn view(&mut self, party: &PartyState, prefix: &str) -> Result<Value, String> {
        self.keys = None;
        let data = party.snapshot();
        let roster = &data.roster;
        if prefix.trim().is_empty()
            || prefix.contains(char::is_control)
            || roster.heroes().len() > PARTY_LIMIT
        {
            return Err(STALE.into());
        }
        let source = (data.campaign, data.version);
        if self.source != Some(source) {
            if self.source.is_some_and(|(campaign, version)| {
                campaign != data.campaign || version.generation != data.version.generation
            }) {
                self.selected = None;
                self.page = 0;
            }
            self.preview = None;
            self.source = Some(source);
        }
        let selected = *self.selected.get_or_insert(roster.founder());
        roster.hero(selected).map_err(|_| STALE)?;

        let mut heroes = Vec::new();
        let mut hero_keys = Vec::new();
        let mut worn = Vec::new();
        for hero in roster.heroes() {
            let equipment = data.inventory.equipped(hero.id).ok_or(STALE)?;
            let name = label(roster, hero.id)?;
            let key = format!("{prefix}:h{}", heroes.len());
            let gear = SLOTS.map(|slot| title(equipment.get(slot)));
            heroes.push(json!({
                "key": key, "name": name, "selected": hero.id == selected,
                "level": hero.progress.level(), "gear": gear,
            }));
            hero_keys.push((key, hero.id));
            if hero.id != selected {
                worn.extend(equipment.items().map(|item| (item, Some(name.clone()))));
            }
        }

        // Для длинного склада строим строки только видимой страницы.
        let storage = data.inventory.storage();
        let pages = (worn.len() + storage.len()).div_ceil(PAGE_SIZE).max(1);
        self.page = self.page.min(pages - 1);
        let candidates = worn
            .into_iter()
            .chain(storage.iter().map(|item| (item, None)));
        let mut rows = Vec::new();
        let mut item_keys = Vec::new();
        for (item, owner) in candidates.skip(self.page * PAGE_SIZE).take(PAGE_SIZE) {
            let key = format!("{prefix}:i{}", rows.len());
            rows.push(json!({
                "key": key, "title": item_title(item), "slot": slot_name(item.slot()),
                "owner": owner.as_deref().unwrap_or(STORAGE), "equipped": owner.is_some(),
            }));
            item_keys.push((key, item.id()));
        }
        let preview = match &self.preview {
            Some(p) => preview_view(p, roster, prefix)?,
            None => json!({}),
        };
        let message = if rows.is_empty() {
            "Нет вещей для передачи."
        } else {
            ""
        };
        self.keys = Some(Keys {
            prefix: prefix.into(),
            heroes: hero_keys,
            items: item_keys,
            pages,
        });
        Ok(json!({
            "heroes": heroes, "rows": rows, "page": self.page + 1,
            "pages": pages, "preview": preview, "message": message,
        }))
    }

    pub fn apply(
        &mut self,
        party: &mut PartyState,
        prefix: &str,
        action: &Value,
    ) -> Result<(), String> {
        let data = party.snapshot();
        let keys = self
            .keys
            .as_ref()
            .filter(|keys| keys.prefix == prefix)
            .ok_or(STALE)?;
        if self.source != Some((data.campaign, data.version)) {
            return Err(STALE.into());
        }
        let action = Action::deserialize(action).map_err(|_| INVALID)?;
        match (self.preview.is_some(), action) {
            (true, Action::Cancel(true)) => self.preview = None,
            (true, Action::Confirm(token)) if token == format!("{prefix}:ok") => {
                self.keys = None;
                party
                    .confirm(self.preview.take().ok_or(STALE)?)
                    .map_err(|_| STALE)?;
            }
            (true, _) => return Err("Подтвердите передачу или отмените её.".into()),
            (false, Action::Hero(key)) => {
                self.selected = Some(resolve(&keys.heroes, key)?);
                self.page = 0;
            }
            (false, Action::Item(key)) => {
                let item = resolve(&keys.items, key)?;
                let recipient = self.selected.ok_or(STALE)?;
                self.preview = Some(
                    party
                        .preview(data.version, recipient, item)
                        .map_err(|_| STALE)?,
                );
            }
            (false, Action::Page(page)) if (1..=keys.pages).contains(&page) => {
                self.page = page - 1;
            }
            _ => return Err(INVALID.into()),
        }
        self.keys = None;
        Ok(())
    }
}

fn resolve<T: Copy>(keys: &[(String, T)], key: &str) -> Result<T, &'static str> {
    keys.iter()
        .find(|(issued, _)| issued == key)
        .map(|(_, id)| *id)
        .ok_or(STALE)
}

/// Один способ представления имени в карточке, передаче и на поле.
/// При совпадении имён ставим различимый префикс перед длинным текстом.
pub(crate) fn label(roster: &Roster, id: HeroId) -> Result<String, &'static str> {
    let hero = roster.hero(id).map_err(|_| STALE)?;
    let names = roster.heroes();
    if names.iter().any(|h| h.name == STORAGE) || names.windows(2).any(|p| p[0].name == p[1].name) {
        let rank = if id == roster.founder() { 1 } else { 2 };
        Ok(format!("{rank} · {}", hero.name))
    } else {
        Ok(hero.name.clone())
    }
}

fn title(item: Option<&Item>) -> String {
    item.map(item_title).unwrap_or_else(|| EMPTY.into())
}

fn slot_name(slot: Slot) -> &'static str {
    match slot {
        Slot::Blade => "Клинок",
        Slot::Chest => "Нагрудник",
        Slot::Gloves => "Перчатки",
        slot => crate::names::slot_name(slot),
    }
}

fn preview_view(p: &Preview, roster: &Roster, prefix: &str) -> Result<Value, String> {
    let from = match p.previous_owner() {
        Some((id, _)) => label(roster, id)?,
        None => STORAGE.to_owned(),
    };
    let to = label(roster, p.recipient().0)?;
    let outgoing = p.replaced();
    let consequence = match (p.previous_owner(), outgoing) {
        (Some(_), Some(_)) => format!("{from} получит снятую вещь взамен."),
        (Some(_), None) => {
            let item = match p.incoming().slot() {
                Slot::Blade => "клинка",
                Slot::Chest => "нагрудника",
                Slot::Gloves => "перчаток",
                Slot::Boots => "сапог",
                _ => "этой вещи",
            };
            format!("{from} останется без {item}.")
        }
        (None, Some(_)) => "Снятая вещь вернётся на склад.".into(),
        (None, None) => "Вещь займёт свободное место.".into(),
    };
    Ok(json!({
        "token": format!("{prefix}:ok"), "title": item_title(&p.incoming()),
        "from": from, "to": to, "outgoing": title(outgoing.as_ref()), "consequence": consequence,
    }))
}

#[cfg(test)]
mod tests;
