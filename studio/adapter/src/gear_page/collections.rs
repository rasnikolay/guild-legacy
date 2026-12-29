//! Фактический комплект героя и результат примерки. Взятая со склада
//! вещь может снять эффект, даже если у неё самой нет метки.
use crate::gear::part_view;
use guild_systems::{
    chapters::{Drop, Road, Stage},
    collections::{Bonus, Part},
    ids::HeroId,
    inventory::Item,
    stats::{Comparison, Stats},
};
use serde_json::{Value, json};

pub(crate) mod journal;
#[cfg(test)]
mod tests;

fn bonus(value: Bonus) -> Value {
    json!({"single":value.single,"group":value.group,"health":value.health})
}

fn thresholds(part: Part) -> Value {
    Value::Array(
        part.thresholds()
            .map(|(count, extra)| json!({"count":count, "bonus":bonus(extra)}))
            .collect(),
    )
}

pub(crate) fn effects(row: &mut Value, part: Part) {
    if let Some(pair) = part.pair_bonus() {
        row["pair_bonus"] = bonus(pair);
    }
    row["thresholds"] = thresholds(part);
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
        let family = parts[0].family();
        let mut row = json!({"family":family, "name":worn[0]["name"], "count":count,
            "bonus":bonus(equipped.family_bonus(family)), "worn":worn, "missing":[]});
        if let Some((max, _)) = parts[0].thresholds().last() {
            row["max_threshold"] = max.into();
        }
        if let Some((threshold, next)) = parts[0].thresholds().find(|&(n, _)| n > count) {
            row["next_threshold"] = threshold.into();
            row["next_bonus"] = bonus(next);
        }
        families.push(row);
    }
    json!({"bonus":bonus(equipped.bonus),"families":families})
}

fn reward(part: Part, road: &Road) -> Option<Drop> {
    let stage = Stage::new(part.stage()).ok()?;
    if !road.permits(stage) {
        return None;
    }
    stage.drops().find(|d| d.source.part() == Some(part))
}

fn source(part: Part, road: &Road) -> Option<Value> {
    let drop = reward(part, road)?;
    let mut entry = part_view(part);
    entry["first_pct"] = drop.first_pct.into();
    entry["repeat_pct"] = drop.repeat_pct.into();
    Some(entry)
}

// Только у владельца страницы есть состояние глав. У каждой стороны
// примерки свой список надетых частей и, следовательно, свой список источников.
fn sources(view: &mut Value, road: &Road) {
    for row in view["families"].as_array_mut().into_iter().flatten() {
        let Some(worn) = row["worn"].as_array() else {
            continue;
        };
        let Some(part) = worn
            .first()
            .and_then(|item| item["code"].as_u64())
            .and_then(|n| u8::try_from(n).ok())
            .and_then(Part::new)
        else {
            continue;
        };
        row["missing"] = Value::Array(
            part.active_family()
                .filter(|p| !worn.iter().any(|item| item["code"] == p.code()))
                .filter_map(|p| source(p, road))
                .collect(),
        );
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
    if let Some(part) = item.part() {
        effects(row, part);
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
