//! Фактический комплект героя и результат примерки. Взятая со склада
//! вещь может снять эффект, даже если у неё самой нет метки.
use crate::gear::part_view;
use guild_systems::{
    chapters::{Road, Stage},
    collections::{Bonus, Part},
    ids::HeroId,
    inventory::Item,
    stats::{Comparison, Stats},
};
use serde_json::{Value, json};

#[cfg(test)]
mod tests;

pub(crate) fn bonus(value: Bonus) -> Value {
    json!({"single":value.single,"group":value.group,"health":value.health})
}

fn summary(stats: &Stats) -> Value {
    let equipped = stats.collection();
    let mut families = Vec::new();
    for (i, &count) in equipped.counts.iter().enumerate() {
        if count == 0 {
            continue;
        }
        let mut parts: Vec<_> = stats
            .equipment()
            .items()
            .filter_map(Item::part)
            .filter(|p| usize::from(p.family()) == i + 1)
            .collect();
        parts.sort_unstable();
        parts.dedup();
        let worn: Vec<_> = parts.iter().copied().map(part_view).collect();
        let mut row = json!({"family":i+1, "name":worn[0]["name"], "count":count,
            "worn":worn, "missing":[]});
        if let [part] = parts.as_slice()
            && let Some(next) = part.pair_bonus()
        {
            row["next_bonus"] = bonus(next);
        }
        families.push(row);
    }
    json!({"bonus":bonus(equipped.bonus),"families":families})
}

// В карточке вещи нет состояния глав. Только у владельца страницы
// можно открыть источник второй части. Исходим из уже надетой части.
fn sources(view: &mut Value, road: &Road) {
    for row in view["families"].as_array_mut().into_iter().flatten() {
        if row.get("next_bonus").is_some()
            && let Some(code) = row["worn"][0]["code"]
                .as_u64()
                .and_then(|n| u8::try_from(n).ok())
            && let Some(mate) = Part::new(code).and_then(Part::mate)
            && Stage::new(mate.stage()).is_ok_and(|stage| road.permits(stage))
        {
            row["missing"] = json!([part_view(mate)]);
        }
    }
}

pub(crate) fn view(hero: HeroId, stats: &Stats, road: &Road) -> Value {
    let mut result = summary(stats);
    result["hero_id"] = hero.get().to_string().into();
    sources(&mut result, road);
    result
}

fn side(stats: &Stats) -> Value {
    let mut result = summary(stats);
    result["stats"] = json!({"single":stats.basic(1,false),
        "group":stats.basic(2,false),"health":stats.start_hp(30)});
    result
}

pub(crate) fn attach(row: &mut Value, swap: &Comparison) {
    if row.get("part").is_some() || swap.before.collection() != swap.after.collection() {
        row["collection_change"] = json!({"before":side(&swap.before),"after":side(&swap.after)});
    }
}

fn reveal_change(row: &mut Value, road: &Road) {
    if let Some(change) = row.get_mut("collection_change") {
        sources(&mut change["before"], road);
        sources(&mut change["after"], road);
    }
}

pub(crate) fn reveal(row: &mut Value, item: &Item, road: &Road) {
    if let Some(pair) = item.part().and_then(Part::pair_bonus) {
        row["pair_bonus"] = bonus(pair);
    }
    reveal_change(row, road);
    if let Some(rings) = row
        .get_mut("ring_comparisons")
        .and_then(Value::as_array_mut)
    {
        for ring in rings {
            reveal_change(ring, road);
        }
    }
}
