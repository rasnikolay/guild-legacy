//! Одинаковые предметы различаем по ID. Надетая вещь и ссылки на неё
//! меняются независимо, поэтому показываем обе стороны отдельно.
use super::{HeroId, ItemId, Loadouts, Preset, Roster, STALE, Value, json, label};
use guild_systems::{
    campaign::State,
    inventory::Location,
    loadouts::{Plan, references},
    roster::company::Exchange,
};

pub(crate) fn protection(roster: &Roster, sets: &[Loadouts], id: ItemId) -> Vec<String> {
    references(sets, id)
        .map(|(hero, preset, name)| {
            let owner = roster
                .hero(hero)
                .map(|h| h.name.clone())
                .unwrap_or_else(|_| format!("№{}", hero.get()));
            format!("{owner} · {} · {name}", preset as usize + 1)
        })
        .collect()
}

fn rows(
    s: &State,
    hero: HeroId,
    after: &[Loadouts],
    changes: impl IntoIterator<Item = (ItemId, Option<HeroId>)>,
) -> Result<Value, String> {
    let roster = s.roster()?;
    let name = |id: Option<HeroId>| match id {
        None => Ok("Склад"),
        Some(id) => roster.hero(id).map(|h| h.name.as_str()).map_err(|_| STALE),
    };
    let mut items = Vec::new();
    for (id, owner) in changes {
        let before = match s.inventory.location(id) {
            Some(Location::Equipped(h, _)) => name(Some(h))?,
            Some(Location::Storage) => "Склад",
            None => "Утрачено",
        };
        let title = s
            .inventory
            .item(id)
            .map(|item| label(*item))
            .unwrap_or_else(|| format!("№{}", id.get()));
        items.push(json!({"id":id.get().to_string(),"title":title,"owner_before":before,
            "owner_after":if s.inventory.item(id).is_some(){name(owner)?}else{before},
            "sets_before":protection(&roster,&s.loadouts,id),"sets_after":protection(&roster,after,id)}));
    }
    Ok(
        json!({"hero_id":hero.get().to_string(),"hero_name":name(Some(hero))?,"preset":"","name":"","items":items}),
    )
}

pub(crate) fn loadout(s: &State, plan: &Plan) -> Result<Value, String> {
    let (hero, preset) = plan.destination();
    let mut sets = s.loadouts.clone();
    if plan.saving() {
        sets.iter_mut()
            .find(|p| p.owner() == hero)
            .ok_or(STALE)?
            .save(preset, plan.after().clone(), &s.inventory)
            .map_err(guild_systems::loadouts::message)?;
    }
    let mut ids = Vec::new();
    for id in plan
        .before()
        .slots
        .into_iter()
        .chain(plan.after().slots)
        .flatten()
    {
        if ids.contains(&id) {
            continue;
        }
        ids.push(id);
    }
    let mut result = rows(
        s,
        hero,
        &sets,
        ids.into_iter().map(|id| {
            let owner = if plan.saving() {
                match s.inventory.location(id) {
                    Some(Location::Equipped(h, _)) => Some(h),
                    _ => None,
                }
            } else {
                plan.after().slots.contains(&Some(id)).then_some(hero)
            };
            (id, owner)
        }),
    )?;
    result["preset"] = json!(match preset {
        Preset::First => "first",
        Preset::Second => "second",
    });
    result["name"] = json!(plan.after().name);
    Ok(result)
}

pub(crate) fn exchange(s: &State, plan: &Exchange) -> Result<Value, String> {
    let p = plan.preview();
    let hero = p.recipient().0;
    let before = p.previous_owner().map(|v| v.0);
    rows(
        s,
        hero,
        &s.loadouts,
        std::iter::once((p.incoming().id(), Some(hero)))
            .chain(p.replaced().map(|item| (item.id(), before))),
    )
}

#[cfg(test)]
mod tests {
    use super::*;
    use guild_systems::{
        campaign::{Command, FOUNDER},
        inventory::{ItemDef, ItemSpec, Quality, Slot},
        loadouts::target::Target,
        roster::company::Change,
        salvage::Review,
    };
    use std::num::NonZeroU128;

    fn shared() -> (State, ItemId) {
        let mut s = State::new(NonZeroU128::MIN, "test", "Г", "А").unwrap();
        let spec = ItemSpec {
            def: ItemDef::Gloves,
            base: 3,
            quality: Quality::Green,
            property: None,
        };
        for _ in 2..=17 {
            s.inventory.issue(spec).unwrap();
        }
        let id = s.inventory.last_item_id();
        assert_eq!(id.get(), 17);
        for preset in [Preset::First, Preset::Second] {
            let mut set = s.loadouts[0].get(preset).clone();
            set.slots[Slot::Gloves as usize] = Some(id);
            s.loadouts[0].save(preset, set, &s.inventory).unwrap();
        }
        (s, id)
    }

    #[test]
    fn замена_двойником_должна_оставить_защиту_второго_набора_на_складе() {
        let (mut s, id) = shared();
        let other = ItemId::new(16).unwrap();
        let t = Target {
            hero: FOUNDER,
            preset: Preset::First,
            previous: Some(id),
            key: guild_systems::grants::CURRENT.latest(0, 0).unwrap(),
            spec: s.inventory.item(other).unwrap().issued().spec,
            stop: false,
            found: Some(other),
        };
        let before = s.clone();
        let preview = crate::company::targets::receipt(&s, "report", &t);
        let items = preview["impact"]["items"].as_array().unwrap();
        let old = items.iter().find(|i| i["id"] == "17").unwrap();
        assert_eq!(
            old["sets_before"],
            json!(["А · 1 · Первый", "А · 2 · Второй"])
        );
        assert_eq!(old["sets_after"], json!(["А · 2 · Второй"]));
        assert_eq!(old["owner_after"], "Склад");
        assert_eq!(s, before);
        assert!(Review::new(&s, &[id]).is_err());
        let plan = t.plan(&s).unwrap();
        assert!(plan.apply(&mut s).unwrap());
        assert_eq!(s.inventory, before.inventory);
        assert!(Review::new(&s, &[id]).is_err());
        assert!(Review::new(&s, &[other]).is_err());
        assert!(plan.apply(&mut s).is_err());
    }

    #[test]
    fn после_передачи_нельзя_применить_старый_просмотр_даже_при_той_же_ревизии() {
        let (s, id) = shared();
        let other = HeroId::new(2).unwrap();
        let mut s = s
            .apply(s.revision, Command::Company(Change::Join(other)))
            .unwrap()
            .unwrap();
        let plan = Plan::new(&s, FOUNDER, Preset::First, None).unwrap();
        let review = loadout(&s, &plan).unwrap();
        assert_eq!(review["items"][1]["owner_after"], "А");
        s.inventory.equip(other, id).unwrap();
        let before = s.clone();
        assert!(plan.apply(&mut s).is_err());
        assert_eq!(s, before);
        let exchange_plan = Exchange::new(
            &s.roster().unwrap(),
            &s.inventory,
            &s.locks().unwrap(),
            s.revision,
            FOUNDER,
            id,
        )
        .unwrap();
        let review = exchange(&s, &exchange_plan).unwrap();
        let row = &review["items"][0];
        assert_ne!(row["owner_before"], row["owner_after"]);
        assert_eq!(row["sets_after"], row["sets_before"]);
        assert_eq!(s, before);
    }
}
