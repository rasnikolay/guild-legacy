//! Метка берётся из строки выдачи. Качество, вид и сила сами по себе
//! не отличают часть комплекта от обычной вещи.
use super::{Road, Stage, Value, chapters, forecast};
use crate::{gear, gear_page::collections};
use guild_systems::inventory::Source;

pub(super) fn describe(item: &mut Value, source: Source) {
    if let Some(part) = source.part() {
        item["part"] = gear::part_view(part);
        collections::effects(item, part);
    }
}

pub(super) fn entry(stage: Stage, road: &Road) -> Value {
    let mut entry = chapters::describe(stage);
    let permitted = road.permits(stage);
    entry["stage"] = stage.number().into();
    entry["chapter"] = stage.chapter().into();
    entry["local"] = stage.local().into();
    entry["label"] = super::farms::label(stage).into();
    entry["available"] = permitted.into();
    // У закрытых рубежей остаётся прежний общий прогноз без меток.
    // Вне рубежа сама строка может выдать источник части.
    if !permitted && !stage.boss() {
        return entry;
    }
    let mut rows = Vec::new();
    for drop in stage.drops() {
        let mut row = forecast(drop);
        if permitted {
            describe(&mut row["item"], drop.source);
        }
        rows.push(row);
    }
    if !rows.is_empty() {
        entry["drops"] = Value::Array(rows);
    }
    entry
}
