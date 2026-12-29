//! Метка берётся из строки выдачи. Качество, вид и сила сами по себе
//! не отличают часть комплекта от обычной вещи.
use super::{Road, Stage, Value};
use crate::{gear, gear_page::collections};
use guild_systems::inventory::Source;

pub(super) fn describe(item: &mut Value, source: Source) {
    if let Some(part) = source.part() {
        item["part"] = gear::part_view(part);
        if let Some(next) = part.pair_bonus() {
            item["pair_bonus"] = collections::bonus(next);
        }
    }
}

pub(super) fn entry(stage: Stage, road: &Road) -> Value {
    let mut entry = super::entry(stage);
    if road.permits(stage)
        && let Some(rows) = entry.get_mut("drops").and_then(Value::as_array_mut)
    {
        for (row, drop) in rows.iter_mut().zip(stage.drops()) {
            describe(&mut row["item"], drop.source);
        }
    }
    entry
}
