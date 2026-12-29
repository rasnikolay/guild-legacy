//! Первый номер и найденные части сохраняются после разбора. Перечень
//! экземпляров содержит только оставшиеся вещи, независимо от владельца.
use super::{BAD_ITEM, Inventory, item_id};
use serde::{Deserialize, Deserializer, Serialize};

#[derive(Serialize, Deserialize)]
pub(super) struct Saved(String, u64, Vec<(String, u8)>);

pub(super) fn present<'de, D: Deserializer<'de>>(d: D) -> Result<Option<Saved>, D::Error> {
    Saved::deserialize(d).map(Some)
}

fn instances(inventory: &Inventory) -> Vec<(String, u8)> {
    let mut parts = inventory
        .items()
        .filter_map(|item| Some((item.id(), item.part()?.code())))
        .collect::<Vec<_>>();
    parts.sort_unstable_by_key(|&(id, _)| id);
    parts
        .into_iter()
        .map(|(id, code)| (id.get().to_string(), code))
        .collect()
}

pub(super) fn capture(inventory: &Inventory) -> Option<Saved> {
    let first = inventory.first_part()?;
    Some(Saved(
        first.get().to_string(),
        inventory.found_parts(),
        instances(inventory),
    ))
}

pub(super) fn restore(saved: Option<Saved>, inventory: &mut Inventory) -> Result<(), &'static str> {
    // У старой вещи могут полностью совпасть вид, качество и база.
    // Метка в Issue без независимой записи выдачи не меняет её происхождение.
    let Some(Saved(first, found, entries)) = saved else {
        return if inventory.first_part().is_some() {
            Err(BAD_ITEM)
        } else {
            Ok(())
        };
    };
    if entries != instances(inventory) {
        return Err(BAD_ITEM);
    }
    inventory
        .restore_first_part(item_id(&first)?, found)
        .map_err(|_| BAD_ITEM)
}

#[cfg(test)]
mod tests;
