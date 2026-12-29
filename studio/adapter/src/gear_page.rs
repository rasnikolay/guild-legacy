//! Номер строки отсчитывается от нуля внутри места, без надетой вещи.
pub(crate) mod collections;
use crate::gear;
use guild_systems::{
    campaign::{FOUNDER, State},
    ids::{HeroId, ItemId},
    inventory::{Item, Location, Slot},
    stats::stats,
};
use serde_json::{Value, json};

const SLOTS: [Slot; Slot::COUNT] = Slot::ALL;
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
    build(s, hero, prefix, focus, window, false)
}

pub(crate) fn desktop(
    s: &State,
    hero: HeroId,
    prefix: &str,
    focus: Option<ItemId>,
    window: Option<(usize, usize)>,
) -> Result<Value, String> {
    build(s, hero, prefix, focus, window, true)
}

fn build(
    s: &State,
    hero: HeroId,
    prefix: &str,
    focus: Option<ItemId>,
    window: Option<(usize, usize)>,
    inventory: bool,
) -> Result<Value, String> {
    let roster = s.roster()?;
    let person = roster.hero(hero).map_err(|_| "Герой недоступен.")?;
    let locks = s.locks()?;
    let busy = locks.busy_reason(hero);
    if window.is_some_and(|(slot, _)| slot >= SLOTS.len()) {
        return Err("Неизвестное место снаряжения.".into());
    }
    let equipped = s.inventory.equipped(hero).ok_or("Снаряжение недоступно.")?;
    let mut seeking = focus.filter(|id| !equipped.items().any(|item| item.id() == *id));
    let mut target = window.filter(|_| focus.is_none());
    let mut rows: [Rows<'_>; SLOTS.len()] = Default::default();
    // При фокусе обе руки должны показать страницу с этим кольцом.
    let shown = |place: usize, slot: usize| {
        place == slot || (focus.is_some() && SLOTS[place].is_ring() && SLOTS[slot].is_ring())
    };

    // Пока ищем ID, сохраняем первую и текущую страницы каждого места.
    // Для запроса за концом склада последняя страница останется в later.
    for item in s.inventory.storage() {
        for &place in gear::destinations(item) {
            let slot = place as usize;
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
                || target
                    .is_some_and(|(place, row)| shown(place, slot) && index / LIMIT <= row / LIMIT)
            {
                if index.is_multiple_of(LIMIT) {
                    group.later.clear();
                    group.start = index;
                }
                group.later.push(item);
            }
        }
    }
    if let Some(id) = seeking {
        return Err(match s.inventory.location(id) {
            Some(Location::Equipped(_, _)) => "Вещь надета на другого героя. Обновите отчёт.",
            _ => "Вещь не найдена.",
        }
        .into());
    }

    let current = stats(equipped, &person.progress).with_guild(s.circle.bonuses(hero));
    let forge = s.treasury.progress().forge_unlocked();
    let stock = format!("{prefix}:stock");
    let index = guild_systems::loadouts::references_by_item(&s.loadouts);
    let row = |item: &Item, stored, slot| {
        let mut row = match slot {
            Some(slot) => gear::card_at(item, &current, prefix, stored, forge, slot),
            None => gear::inventory_card(item, &current, &stock, true, forge),
        };
        collections::reveal(&mut row, item, &s.trails.chapters);
        let protection = crate::company::impact::labels(
            &roster,
            index.get(&item.id()).into_iter().flatten().copied(),
        );
        if !protection.is_empty() {
            row["protected_by"] = json!(protection);
        }
        if let Some(reason) = busy {
            row["can_equip"] = false.into();
            if !stored {
                crate::gear::lock_card(&mut row);
            }
            // Вещи караульного не входят в бронь похода.
            if stored || !locks.busy().items.contains(&item.id()) {
                row["busy_reason"] = reason.into();
            }
        }
        row
    };
    let slots = SLOTS.map(|slot| {
        let group = &rows[slot as usize];
        let (start, items) =
            if target.is_some_and(|(place, _)| shown(place, slot as usize)) && group.start > 0 {
                (group.start, &group.later)
            } else {
                (0, &group.first)
            };
        let mut data = json!({"worn": {}, "start": start, "total": group.total});
        if let Some(item) = equipped.get(slot) {
            data["worn"] = row(item, false, Some(slot));
        }
        data["items"] = Value::Array(
            items
                .iter()
                .map(|item| row(item, true, Some(slot)))
                .collect(),
        );
        data
    });
    let mut result = json!({"collection":collections::view(hero, &current, &s.trails.chapters)});
    result["slots"] = Value::Array(slots.into());
    if inventory {
        // Один экземпляр на строку для общих фильтров, даже у двух мест кольца.
        result["rows"] = Value::Array(
            s.inventory
                .storage()
                .iter()
                .map(|item| row(item, true, None))
                .collect(),
        );
    }
    if let Some(id) = focus {
        result["focus_id"] = id.get().to_string().into();
        let slot = s.inventory.item(id).ok_or("Вещь не найдена.")?.slot();
        let compare = |place| {
            crate::company::impact::find_compare(s, &roster, &locks, hero, &current, id, place)
        };
        result["focus_slot"] = (slot as usize).into();
        result["find_compare"] = compare(slot)?;
        if slot.is_ring() && s.inventory.location(id) == Some(Location::Storage) {
            result["ring_find_compare"] = json!([result["find_compare"], compare(Slot::Ring2)?]);
        }
    }
    Ok(result)
}

#[cfg(test)]
mod tests;
