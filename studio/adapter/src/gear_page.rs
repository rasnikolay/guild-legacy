//! Номер строки отсчитывается от нуля внутри места, без надетой вещи.
use crate::gear::card;
use guild_systems::{
    campaign::{FOUNDER, State},
    ids::ItemId,
    inventory::{Item, Slot},
    stats::stats,
};
use serde_json::{Value, json};

const SLOTS: [Slot; 4] = [Slot::Blade, Slot::Chest, Slot::Gloves, Slot::Boots];
const LIMIT: usize = 48;

#[derive(Default)]
struct Rows<'a> {
    total: usize,
    first: Vec<&'a Item>,
    later: Vec<&'a Item>,
    start: usize,
}

pub fn view(
    s: &State,
    prefix: &str,
    focus: Option<ItemId>,
    window: Option<(usize, usize)>,
) -> Result<Value, String> {
    if window.is_some_and(|(slot, _)| slot >= SLOTS.len()) {
        return Err("Неизвестное место снаряжения.".into());
    }
    let equipped = s
        .inventory
        .equipped(FOUNDER)
        .ok_or("Снаряжение недоступно.")?;
    let mut seeking = focus.filter(|id| !equipped.items().any(|item| item.id() == *id));
    let mut target = window.filter(|_| focus.is_none());
    let mut rows: [Rows<'_>; SLOTS.len()] = Default::default();

    // Пока ищем ID, сохраняем первую и текущую страницы каждого места.
    // Для запроса за концом склада последняя страница останется в later.
    for item in s.inventory.storage() {
        let slot = item.slot() as usize;
        let group = &mut rows[slot];
        let index = group.total;
        group.total += 1;
        if seeking == Some(item.id()) {
            target = Some((slot, index));
            seeking = None;
        }
        if index < LIMIT {
            group.first.push(item);
        } else if seeking.is_some()
            || target.is_some_and(|(place, row)| place == slot && index / LIMIT <= row / LIMIT)
        {
            if index.is_multiple_of(LIMIT) {
                group.later.clear();
                group.start = index;
            }
            group.later.push(item);
        }
    }
    if seeking.is_some() {
        return Err("Вещь не найдена.".into());
    }

    let current = stats(equipped, &s.progress);
    let forge = s.treasury.progress().forge_unlocked();
    let slots = SLOTS.map(|slot| {
        let group = &rows[slot as usize];
        let (start, items) =
            if target.is_some_and(|(place, _)| place == slot as usize) && group.start > 0 {
                (group.start, &group.later)
            } else {
                (0, &group.first)
            };
        let mut data = json!({"worn": {}, "start": start, "total": group.total});
        if let Some(item) = equipped.get(slot) {
            data["worn"] = card(item, &current, prefix, false, forge);
        }
        data["items"] = Value::Array(
            items
                .iter()
                .map(|item| card(item, &current, prefix, true, forge))
                .collect(),
        );
        data
    });
    let mut result = json!({});
    result["slots"] = Value::Array(slots.into());
    if let Some(id) = focus {
        result["focus_id"] = id.get().to_string().into();
    }
    Ok(result)
}

#[cfg(test)]
mod tests;
