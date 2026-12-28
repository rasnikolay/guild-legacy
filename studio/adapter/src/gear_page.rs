//! Номер строки отсчитывается от нуля внутри места, без надетой вещи.
use crate::gear::card;
use guild_systems::{
    campaign::{FOUNDER, State},
    ids::{HeroId, ItemId},
    inventory::{Item, Location, Slot},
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
    view_for(s, FOUNDER, prefix, focus, window)
}

pub fn view_for(
    s: &State,
    hero: HeroId,
    prefix: &str,
    focus: Option<ItemId>,
    window: Option<(usize, usize)>,
) -> Result<Value, String> {
    let roster = s.roster()?;
    let person = roster.hero(hero).map_err(|_| "Герой недоступен.")?;
    let locks = s.locks()?;
    let busy = locks.busy().heroes.contains(&hero);
    if window.is_some_and(|(slot, _)| slot >= SLOTS.len()) {
        return Err("Неизвестное место снаряжения.".into());
    }
    let equipped = s.inventory.equipped(hero).ok_or("Снаряжение недоступно.")?;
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
    if let Some(id) = seeking {
        return Err(match s.inventory.location(id) {
            Some(Location::Equipped(_, _)) => "Вещь надета на другого героя. Обновите отчёт.",
            _ => "Вещь не найдена.",
        }
        .into());
    }

    let current = stats(equipped, &person.progress);
    let forge = s.treasury.progress().forge_unlocked();
    let row = |item: &Item, stored| {
        let mut row = card(item, &current, prefix, stored, forge);
        row["effective_trait"] = crate::smith::workshop::trait_key(item).into();
        let protection = crate::company::impact::protection(&roster, &s.loadouts, item.id());
        if !protection.is_empty() {
            row["protected_by"] = json!(protection);
        }
        if busy {
            row["can_equip"] = false.into();
            if !stored {
                crate::gear::lock_card(&mut row);
            }
        }
        row
    };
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
            data["worn"] = row(item, false);
        }
        data["items"] = Value::Array(items.iter().map(|item| row(item, true)).collect());
        data
    });
    let mut result = json!({});
    result["slots"] = Value::Array(slots.into());
    if let Some(id) = focus {
        result["focus_id"] = id.get().to_string().into();
        result["find_compare"] =
            crate::company::impact::find_compare(s, &roster, &locks, hero, &current, id)?;
    }
    Ok(result)
}

#[cfg(test)]
mod tests;
