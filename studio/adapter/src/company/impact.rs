//! Одинаковые предметы различаем по ID. Надетая вещь и ссылки на неё
//! меняются независимо, поэтому показываем обе стороны отдельно.
use super::{HeroId, ItemId, Loadouts, Preset, Roster, STALE, Value, json, label};
use guild_systems::{
    campaign::State,
    forge::{self, Action, Change as ForgeChange, ForgeError},
    inventory::{InventoryError, Item, Location, Slot},
    loadouts::{Plan, references},
    roster::company::{Exchange, Locks},
    skills::Selection,
    stats::Stats,
    treasury::TreasuryError,
};

pub(crate) fn protection(roster: &Roster, sets: &[Loadouts], id: ItemId) -> Vec<String> {
    labels(roster, references(sets, id))
}

pub(crate) fn labels<'a>(
    roster: &Roster,
    refs: impl Iterator<Item = guild_systems::loadouts::SetRef<'a>>,
) -> Vec<String> {
    refs.map(|(hero, preset, name)| {
        let owner = roster
            .hero(hero)
            .map(|h| super::identity::name(h).to_owned())
            .unwrap_or_else(|_| format!("№{}", hero.get()));
        format!("{owner} · {} · {name}", preset as usize + 1)
    })
    .collect()
}

// Здесь нет ключа оплаты. При переходе кузница заново проверит именно этот ID.
fn sharpen(s: &State, item: &Item, current: &Stats, selection: Selection, slot: Slot) -> Value {
    let preview = match forge::preview(
        &s.inventory,
        &s.treasury,
        s.revision,
        item.id(),
        Action::Sharpen,
    ) {
        Ok(p) => p,
        Err(error) => {
            let reason = match error {
                ForgeError::Treasury(TreasuryError::ForgeLocked) => {
                    "Кузница откроется после первой победы."
                }
                ForgeError::Inventory(InventoryError::LevelLimit) => "Достигнут предел заточки.",
                _ => "Заточка недоступна. Обновите снаряжение.",
            };
            return json!({"allowed":false,"reason":reason});
        }
    };
    let (ForgeChange::Sharpen { after, cost, .. }, Ok(diff)) =
        (preview.change(), current.preview_sharpen_at(item, slot))
    else {
        return json!({"allowed":false,"reason":"Сравнение недоступно."});
    };
    let balance = preview.balance_after().ok();
    let have = preview.balance_before();
    json!({"allowed":balance.is_some(),"reason":if balance.is_some(){""}else{"Для заточки не хватает ресурсов."},
        "gold":cost.gold,"metal":cost.metal,"level":after.level(),
        "missing_gold":cost.gold.saturating_sub(have.gold),"missing_metal":cost.metal.saturating_sub(have.metal),
        "balance_after":balance.map(|b|json!({"gold":b.gold.to_string(),"metal":b.metal.to_string()})),
        "basic":selection.single_damage(diff.after.basic(1,false)),"hp":diff.after.start_hp(30).saturating_add(selection.health_bonus())})
}

/// Сравниваем с фактическим местом героя, включая случай уже надетой находки.
pub(crate) fn find_compare(
    s: &State,
    roster: &Roster,
    locks: &Locks,
    hero: HeroId,
    current: &Stats,
    focus: ItemId,
    slot: Slot,
) -> Result<Value, String> {
    let found = s.inventory.item(focus).ok_or(STALE)?;
    let worn = current.equipment().get(slot);
    let person = roster.hero(hero).map_err(|_| STALE)?;
    let selection = s
        .loadouts
        .iter()
        .find(|pair| pair.owner() == hero)
        .ok_or(STALE)?
        .selection();
    let reason = locks
        .guard(&s.inventory, Some(hero), &[focus])
        .err()
        .unwrap_or("");
    // В фокусе может быть и вещь из сумки. Сравнение не доказывает,
    // какой клинок был выбран в мастерской перед походом.
    let blades = (reason.is_empty()
        && found.slot() == guild_systems::inventory::Slot::Blade
        && worn.is_some_and(|old| old.id() != focus))
    .then(|| crate::arena::Build::from_selection(hero, selection));
    let mut items = Vec::new();
    for item in worn
        .into_iter()
        .filter(|old| old.id() != focus)
        .chain([found])
    {
        let id = item.id();
        let (owner_id, owner_name) = match s.inventory.location(id) {
            Some(Location::Storage) => (String::new(), "Склад"),
            Some(Location::Equipped(owner, _)) if owner == hero => {
                (hero.get().to_string(), super::identity::name(person))
            }
            _ => return Err("Вещь сменила владельца. Обновите отчёт.".into()),
        };
        let stats = current
            .compare_item_at(item, slot)
            .map_err(|_| STALE)?
            .after;
        let offer = match locks.guard(&s.inventory, None, &[id]) {
            Ok(()) => sharpen(s, item, current, selection, slot),
            Err(message) => json!({"allowed":false,"reason":message}),
        };
        let mut row = json!({"id":id.get().to_string(),"title":label(*item),"owner_id":owner_id,"owner_name":owner_name,
            "sets":protection(roster,&s.loadouts,id),"pinned":item.pinned(),"level":item.level(),
            "basic":selection.single_damage(stats.basic(1,false)),"hp":stats.start_hp(30).saturating_add(selection.health_bonus()),"sharpen":offer});
        if let Some(build) = blades {
            let strike = crate::arena::strike_preview(&stats, build);
            row["issued_trait"] =
                crate::smith::workshop::property_key(item.issued().spec.property).into();
            row["effective_trait"] = crate::smith::workshop::trait_key(item).into();
            row["group"] = strike.group.into();
            row["shielded"] = strike.shielded.into();
        }
        items.push(row);
    }
    Ok(
        json!({"hero_id":hero.get().to_string(),"hero_name":super::identity::name(person),"focus_id":focus.get().to_string(),"slot":slot as usize,
        "worn_id":worn.map(|i|i.id().get().to_string()).unwrap_or_default(),"reason":reason,"items":items}),
    )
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
        Some(id) => roster
            .hero(id)
            .map(super::identity::name)
            .map_err(|_| STALE),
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

    #[test]
    fn кузница_должна_различать_двойников_и_совпасть_с_примеркой_до_и_после_оплаты() {
        use guild_systems::{
            skills::Passive,
            treasury::{Amount, Treasury},
        };
        let (mut s, target) = shared();
        let worn = ItemId::new(16).unwrap();
        s.inventory.equip(FOUNDER, worn).unwrap();
        s.treasury = Treasury::from_validated(Amount { gold: 7, metal: 2 }, 1);
        s.loadouts[0].set_selection(Selection {
            passive: Some(Passive::Focus),
            ..Selection::default()
        });
        let initial = s.clone();
        let gear = crate::gear_page::view(&s, "test", Some(target), None).unwrap();
        let forecast = &gear["find_compare"]["items"][1];
        let smith = crate::smith::view(&s, target, "new").unwrap();
        let other = crate::smith::view(&s, worn, "other").unwrap();
        assert_eq!(smith["name"], other["name"]);
        assert_ne!(smith["sharpen"]["token"], other["sharpen"]["token"]);
        let offer = &smith["sharpen"];
        assert_eq!(offer["worn"], "Надето №16 · удар 8 · здоровье 30");
        assert_eq!(
            offer["stats"][2],
            json!([
                "Обычный удар",
                forecast["basic"].to_string(),
                forecast["sharpen"]["basic"].to_string()
            ])
        );
        let summary = offer["summary"].as_str().unwrap();
        assert!(
            summary.contains("№17")
                && summary.contains("Останется на складе")
                && summary.contains("4 золота, 0 металла")
        );
        assert_eq!(s, initial);
        let plan = forge::preview(
            &s.inventory,
            &s.treasury,
            s.revision,
            target,
            Action::Sharpen,
        )
        .unwrap();
        forge::confirm(&mut s.inventory, &mut s.treasury, s.revision, &plan).unwrap();
        assert_eq!(s.inventory.location(target), Some(Location::Storage));
        assert_eq!(s.inventory.item(worn), initial.inventory.item(worn));
        assert_eq!(s.treasury.balance(), Amount { gold: 4, metal: 0 });
        s.inventory.equip(FOUNDER, target).unwrap();
        let now = crate::gear_page::view(&s, "next", Some(target), None).unwrap();
        assert_eq!(
            now["find_compare"]["items"][0]["basic"],
            forecast["sharpen"]["basic"]
        );
    }

    #[test]
    fn сравнение_должно_учесть_точность_обоих_вариантов_до_и_после_заточки() {
        use guild_systems::{
            skills::Passive,
            treasury::{Amount, Treasury},
        };
        let (mut s, id) = shared();
        s.inventory
            .equip(FOUNDER, ItemId::new(16).unwrap())
            .unwrap();
        s.treasury = Treasury::from_validated(Amount { gold: 3, metal: 2 }, 1);
        s.loadouts[0].set_selection(Selection {
            passive: Some(Passive::Focus),
            ..Selection::default()
        });
        let page = crate::gear_page::view(&s, "test", Some(id), None).unwrap();
        let items = page["find_compare"]["items"].as_array().unwrap();
        assert_eq!(items.len(), 2);
        for row in items {
            assert_eq!(row["basic"], 8);
            assert_eq!(row["sharpen"]["basic"], 9);
        }
    }

    #[test]
    fn сравнение_клинков_должно_сохранить_обе_ссылки_до_выбора_набора() {
        let mut s = State::new(NonZeroU128::MIN, "test", "Г", "А").unwrap();
        let win = |mut s: State| {
            s = s.apply(s.revision, Command::Begin).unwrap().unwrap();
            for _ in 0..guild_systems::campaign::ENCOUNTERS {
                let cmd = Command::Finish {
                    point: s.active.unwrap(),
                    won: true,
                    steps: 30,
                };
                s = s.apply(s.revision, cmd).unwrap().unwrap();
            }
            s
        };
        s = win(s);
        let old = s.last.unwrap().reward.unwrap().id;
        s = s.apply(s.revision, Command::Equip(old)).unwrap().unwrap();
        for (preset, name) in [(Preset::First, "Один"), (Preset::Second, "Два")] {
            let plan = Plan::new(&s, FOUNDER, preset, Some(name)).unwrap();
            s = s
                .apply(s.revision, Command::Loadout(Box::new(plan)))
                .unwrap()
                .unwrap();
        }
        s = win(s);
        let found = s.last.unwrap().reward.unwrap().id;
        let before = s.clone();
        let gear = crate::gear_page::view(&s, "test", Some(found), None).unwrap();
        let pair = &gear["find_compare"];
        assert_eq!(pair["focus_id"], found.get().to_string());
        assert_eq!(pair["worn_id"], old.get().to_string());
        assert_eq!(
            pair["items"][0]["sets"],
            json!(["А · 1 · Один", "А · 2 · Два"])
        );
        assert_eq!(pair["items"][1]["sets"], json!([]));
        assert_eq!(pair["items"][0]["group"], 11);
        assert_eq!(pair["items"][0]["shielded"], 8);
        assert_eq!(pair["items"][1]["group"], 8);
        assert_eq!(pair["items"][1]["shielded"], 12);
        assert_eq!(s, before);
        s = s.apply(s.revision, Command::Equip(found)).unwrap().unwrap();
        assert_eq!(s.loadouts, before.loadouts);
        let plan = Plan::new(&s, FOUNDER, Preset::Second, Some("Два")).unwrap();
        let saved = s.clone();
        let preview = loadout(&s, &plan).unwrap();
        assert_eq!(preview["items"][0]["sets_after"], json!(["А · 1 · Один"]));
        assert_eq!(s, saved);
        s = s
            .apply(s.revision, Command::Loadout(Box::new(plan)))
            .unwrap()
            .unwrap();
        assert_eq!(
            s.loadouts[0].get(Preset::First),
            before.loadouts[0].get(Preset::First)
        );
        assert_eq!(
            s.loadouts[0].get(Preset::Second).slots[Slot::Blade as usize],
            Some(found)
        );
        assert_eq!(s.inventory, saved.inventory);
        assert_eq!(s.treasury, before.treasury);
        assert_eq!(s.last, before.last);
    }

    #[test]
    fn сравнение_клинков_должно_брать_действующее_свойство_и_пассивное_умение() {
        use guild_systems::{
            forge::workshop,
            inventory::Property,
            skills::Passive,
            treasury::{Amount, Treasury},
        };
        let mut s = State::new(NonZeroU128::MIN, "test", "Г", "А").unwrap();
        let spec = ItemSpec {
            def: ItemDef::Blade,
            base: 9,
            quality: Quality::Blue,
            property: Some(Property::Shield(4)),
        };
        let old = s.inventory.issue(spec).unwrap().id;
        let found = s.inventory.issue(spec).unwrap().id;
        s.inventory.equip(FOUNDER, old).unwrap();
        s.treasury = Treasury::from_validated(Amount::default(), 1);
        let mut w = workshop::Workshop {
            alloy: 3,
            plan_escort: true,
            plan_mining: true,
        };
        workshop::Review::new(&s, w, old, workshop::Action::Reforge)
            .unwrap()
            .confirm(&mut s, &mut w)
            .unwrap();
        s.skills.training = true;
        s.loadouts[0].set_selection(Selection {
            passive: Some(Passive::Momentum),
            ..Default::default()
        });
        let gear = crate::gear_page::view(&s, "test", Some(found), None).unwrap();
        let rows = &gear["find_compare"]["items"];
        assert_eq!(rows[0]["issued_trait"], "shield");
        assert_eq!(rows[0]["effective_trait"], "group");
        assert_eq!(rows[0]["group"], 13);
        assert_eq!(rows[0]["shielded"], 9);
        assert_eq!(rows[1]["issued_trait"], "shield");
        assert_eq!(rows[1]["effective_trait"], "shield");
        assert_eq!(rows[1]["group"], 10);
        assert_eq!(rows[1]["shielded"], 13);
        let same = crate::gear_page::view(&s, "test", Some(old), None).unwrap();
        assert!(same["find_compare"]["items"][0].get("group").is_none());
    }
}
