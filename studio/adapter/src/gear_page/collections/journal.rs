//! История открытий общая для гильдии. Владельцы и склад отражают
//! сегодняшнюю опись, а прибавки относятся только к выбранному герою.
use super::{bonus, part_view, reward, thresholds};
use crate::company::identity::name;
use guild_systems::{
    campaign::State,
    collections::Part,
    ids::HeroId,
    inventory::{Inventory, Item},
    stats::stats,
};
use serde_json::{Value, json};
use std::collections::BTreeMap;

#[derive(Default)]
struct Copies {
    stored: usize,
    owners: BTreeMap<HeroId, usize>,
}

fn copies(inventory: &Inventory) -> BTreeMap<Part, Copies> {
    let mut result = BTreeMap::<Part, Copies>::new();
    if inventory.found_parts() == 0 {
        return result;
    }
    for part in inventory.storage().iter().filter_map(Item::part) {
        result.entry(part).or_default().stored += 1;
    }
    for (hero, gear) in inventory.heroes() {
        for part in gear.items().filter_map(Item::part) {
            let owners = &mut result.entry(part).or_default().owners;
            *owners.entry(hero).or_default() += 1;
        }
    }
    result
}

// Даже когда в описи не осталось ни одной копии, бит открытия сохраняется.
fn known_families(mut found: u64) -> BTreeMap<u8, Part> {
    let mut families = BTreeMap::new();
    while found != 0 {
        let code = (found.trailing_zeros() + 1) as u8;
        found &= found - 1;
        if let Some(part) = Part::new(code) {
            families.entry(part.family()).or_insert(part);
        }
    }
    families
}

pub(crate) fn view(s: &State, selected: HeroId) -> Result<Value, &'static str> {
    let roster = s.roster()?;
    let hero = roster.hero(selected).map_err(|_| "Герой недоступен.")?;
    let equipped = s
        .inventory
        .equipped(selected)
        .ok_or("Снаряжение недоступно.")?;
    let summary = stats(equipped, &hero.progress).collection();
    let road = &s.trails.chapters;
    let found = s.inventory.found_parts();
    let mut inventory = copies(&s.inventory);
    let mut families = Vec::new();
    for (family, sample) in known_families(found) {
        let mut parts = Vec::new();
        let mut discovered = 0;
        for part in sample.active_family() {
            let Some(drop) = reward(part, road) else {
                continue;
            };
            let seen = found & part.bit() != 0;
            discovered += usize::from(seen);
            let copies = inventory.remove(&part).unwrap_or_default();
            let worn = copies.owners.contains_key(&selected);
            let mut owners = Vec::new();
            for (id, count) in copies.owners {
                let owner = roster.hero(id).map_err(|_| "Владелец вещи недоступен.")?;
                owners
                    .push(json!({"hero_id":id.get().to_string(),"name":name(owner),"count":count}));
            }
            parts.push(json!({
                "code":part.code(), "index":part.index(), "slot":part.slot() as usize,
                "found":seen, "stored":copies.stored, "worn":worn, "owners":owners,
                "stage":part.stage(), "first_pct":drop.first_pct, "repeat_pct":drop.repeat_pct,
                "can_repeat":part.stage() <= road.cleared() && drop.repeat_pct > 0
            }));
        }
        families.push(json!({
            "family":family, "name":part_view(sample)["name"], "found":discovered,
            "count":summary.counts[usize::from(family-1)], "bonus":bonus(summary.family_bonus(family)),
            "thresholds":thresholds(sample), "parts":parts
        }));
    }
    Ok(json!({
        "hero_id":selected.get().to_string(), "hero_name":name(hero), "bonus":bonus(summary.bonus),
        "found":found.count_ones(), "families":families
    }))
}
