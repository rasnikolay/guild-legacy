//! Из списка защиты разрешена только смена одной существующей ссылки.
//! Все остальные поля проверяем полным сравнением с обычным планом записи.
use super::{PRESETS, Plan, Preset, STALE, Value, json};
use guild_systems::{
    campaign::State,
    ids::{HeroId, ItemId},
    inventory::Location,
    loadouts::{Loadout, SetRef},
};

fn link(hero: HeroId, preset: Preset, old: ItemId) -> Value {
    let preset = match preset {
        Preset::First => "first",
        Preset::Second => "second",
    };
    json!({"hero_id":hero.get().to_string(),"preset":preset,"item_id":old.get().to_string()})
}

pub(in crate::session) fn links(refs: &[SetRef<'_>], id: ItemId) -> Value {
    Value::Array(
        refs.iter()
            .copied()
            .map(|(hero, preset, _)| link(hero, preset, id))
            .collect(),
    )
}

fn check(
    s: &State,
    hero: HeroId,
    plan: &Plan,
    slot: usize,
) -> Result<(ItemId, ItemId), &'static str> {
    let mut before = plan.before().clone();
    let old = before.slots[slot].ok_or(STALE)?;
    s.locks()?.guard(&s.inventory, Some(hero), &[old])?;
    match s.inventory.location(old) {
        None => return Err("Вещь больше не найдена."),
        Some(Location::Equipped(owner, _)) if owner != hero => {
            return Err("Вещь надета на другого героя.");
        }
        _ => {}
    }
    let new = plan.after().slots[slot].ok_or("Сначала наденьте замену в это место.")?;
    if old == new {
        return Err("В наборе уже указана надетая вещь.");
    }
    before.slots[slot] = Some(new);
    if &before != plan.after() {
        return Err("Отличаются и другие вещи или умения. Сравните набор целиком.");
    }
    Ok((old, new))
}

fn key(prefix: &str, s: &State, hero: HeroId, preset: Preset, old: ItemId, new: ItemId) -> String {
    format!(
        "{prefix}:reference:{}:{}:{}:{}:{}",
        s.revision,
        hero.get(),
        preset as usize,
        old.get(),
        new.get()
    )
}

pub(super) fn rows(s: &State, prefix: &str, hero: HeroId, preset: Preset, set: &Loadout) -> Value {
    let plan = Plan::new(s, hero, preset, Some(&set.name));
    let mut rows = Vec::new();
    for (slot, old) in set.slots.iter().enumerate() {
        let Some(old) = *old else { continue };
        let mut row = link(hero, preset, old);
        let checked = plan
            .as_ref()
            .map_err(|e| *e)
            .and_then(|p| check(s, hero, p, slot));
        let (token, new_id, reason) = match checked {
            Ok((_, new)) => (
                key(prefix, s, hero, preset, old, new),
                new.get().to_string(),
                "",
            ),
            Err(reason) => (String::new(), String::new(), reason),
        };
        row["key"] = json!(token);
        row["new_id"] = json!(new_id);
        row["reason"] = json!(reason);
        rows.push(row);
    }
    Value::Array(rows)
}

pub(super) fn preview(
    s: &State,
    prefix: &str,
    hero: HeroId,
    token: &str,
) -> Result<Plan, &'static str> {
    let pair = s
        .loadouts
        .iter()
        .find(|pair| pair.owner() == hero)
        .ok_or(STALE)?;
    for preset in PRESETS {
        let set = pair.get(preset);
        let Ok(plan) = Plan::new(s, hero, preset, Some(&set.name)) else {
            continue;
        };
        for slot in 0..set.slots.len() {
            if let Ok((old, new)) = check(s, hero, &plan, slot)
                && token == key(prefix, s, hero, preset, old, new)
            {
                return Ok(plan);
            }
        }
    }
    Err(STALE)
}

pub(super) fn recheck(s: &State, hero: HeroId, plan: &Plan) -> Result<(), &'static str> {
    let (owner, preset) = plan.destination();
    if owner != hero || !plan.saving() {
        return Err(STALE);
    }
    let fresh = Plan::new(s, hero, preset, Some(&plan.before().name))?;
    if &fresh != plan {
        return Err(STALE);
    }
    let slot = plan
        .before()
        .slots
        .iter()
        .zip(plan.after().slots)
        .position(|(&a, b)| a != b)
        .ok_or(STALE)?;
    check(s, hero, plan, slot)?;
    Ok(())
}

#[cfg(test)]
mod tests {
    fn indexed_links(state: &State, id: ItemId) -> Value {
        let bag = guild_systems::salvage::Bag::new(state);
        links(bag.references(id), id)
    }

    use super::*;
    use guild_systems::{
        campaign::{Command, FOUNDER},
        inventory::{ItemDef, ItemSpec, Quality, Slot},
        loadouts::skills::{Passive, Selection},
        roster::company::Change,
        salvage::Review,
    };
    use std::num::NonZeroU128;

    fn id(n: u128) -> ItemId {
        ItemId::new(n).unwrap()
    }
    fn shared() -> State {
        let mut s = State::new(NonZeroU128::MIN, "test", "Г", "А").unwrap();
        for _ in 2..=24 {
            s.inventory
                .issue(ItemSpec {
                    def: ItemDef::Gloves,
                    quality: Quality::Green,
                    base: 3,
                    property: None,
                })
                .unwrap();
        }
        let mut set = s.loadouts[0].get(Preset::First).clone();
        set.slots[Slot::Gloves as usize] = Some(id(17));
        for preset in PRESETS {
            set.name = s.loadouts[0].get(preset).name.clone();
            s.loadouts[0]
                .save(preset, set.clone(), &s.inventory)
                .unwrap();
        }
        s.inventory.equip(FOUNDER, id(24)).unwrap();
        s
    }
    fn row(s: &State) -> Value {
        let p = Preset::Second;
        let values = rows(s, "gear", FOUNDER, p, s.loadouts[0].get(p));
        values
            .as_array()
            .unwrap()
            .iter()
            .find(|r| r["item_id"] == "17")
            .unwrap()
            .clone()
    }

    #[test]
    fn ссылка_из_сумки_должна_заменить_только_вторые_перчатки_после_подтверждения() {
        let mut s = shared();
        let before = s.clone();
        let refs = indexed_links(&s, id(17));
        assert_eq!(refs.as_array().unwrap().len(), 2);
        let r = row(&s);
        for field in ["item_id", "hero_id", "preset"] {
            assert_eq!(refs[1][field], r[field]);
        }
        assert_eq!(r["new_id"], "24");
        let key = r["key"].as_str().unwrap();
        let p = preview(&s, "gear", FOUNDER, key).unwrap();
        assert_eq!(p.destination(), (FOUNDER, Preset::Second));
        let impact = crate::company::impact::loadout(&s, &p).unwrap();
        for (number, old, new) in [("17", 2, 1), ("24", 0, 1)] {
            let item = impact["items"]
                .as_array()
                .unwrap()
                .iter()
                .find(|r| r["id"] == number)
                .unwrap();
            assert_eq!(item["sets_before"].as_array().unwrap().len(), old);
            assert_eq!(item["sets_after"].as_array().unwrap().len(), new);
            assert_eq!(item["owner_before"], item["owner_after"]);
        }
        assert!(preview(&s, "back", FOUNDER, key).is_err());
        assert_eq!(s, before);
        recheck(&s, FOUNDER, &p).unwrap();
        assert!(p.apply(&mut s).unwrap());
        assert_eq!(s.inventory, before.inventory);
        let mut expected = before.loadouts[0].get(Preset::Second).clone();
        expected.slots[Slot::Gloves as usize] = Some(id(24));
        assert_eq!(s.loadouts[0].get(Preset::Second), &expected);
        assert_eq!(
            s.loadouts[0].get(Preset::First),
            before.loadouts[0].get(Preset::First)
        );
        assert!(Review::new(&s, &[id(17)]).is_err());
        assert!(recheck(&s, FOUNDER, &p).is_err());
        assert!(preview(&s, "gear", FOUNDER, key).is_err());
    }

    #[test]
    fn возврат_к_номеру_должен_сохранить_оставшуюся_ссылку_и_ручной_выбор() {
        use guild_systems::treasury::{Amount, Treasury};
        let mut s = shared();
        s.treasury = Treasury::from_validated(Amount { gold: 5, metal: 5 }, 1);
        let draft = Review::new(&s, &[id(11), id(12)]).unwrap();
        let before = indexed_links(&s, id(17));
        let old = row(&s);
        let p = preview(&s, "gear", FOUNDER, old["key"].as_str().unwrap()).unwrap();
        assert!(p.apply(&mut s).unwrap());
        s.revision += 1;
        assert_eq!(indexed_links(&s, id(17)), json!([before[0]]));
        assert_eq!(indexed_links(&s, id(24))[0]["preset"], "second");
        assert!(Review::new(&s, &[id(17)]).is_err());
        let current = draft.refresh(&s).unwrap().unwrap();
        assert_ne!(draft, current);
        assert_eq!(current.ids(), [id(11), id(12)]);
        assert_eq!(s.treasury.balance().metal, 5);
    }

    #[test]
    fn отличие_умения_должно_оставить_только_просмотр() {
        let mut s = shared();
        s.loadouts[0].set_selection(Selection {
            passive: Some(Passive::Vigor),
            ..Default::default()
        });
        let r = row(&s);
        assert_eq!(r["key"], "");
        assert_ne!(r["reason"], "");
    }

    #[test]
    fn второй_слот_должен_закрыть_старый_ключ_и_подтверждение() {
        let mut s = shared();
        let r = row(&s);
        let key = r["key"].as_str().unwrap();
        let p = preview(&s, "gear", FOUNDER, key).unwrap();
        let boots = s
            .inventory
            .issue(ItemSpec {
                def: ItemDef::Boots,
                quality: Quality::Gray,
                base: 1,
                property: None,
            })
            .unwrap();
        s.inventory.equip(FOUNDER, boots.id).unwrap();
        assert_eq!(row(&s)["key"], "");
        assert!(preview(&s, "gear", FOUNDER, key).is_err());
        assert!(recheck(&s, FOUNDER, &p).is_err());
    }

    #[test]
    fn передача_прежней_вещи_должна_закрыть_подтверждение_даже_при_тех_же_ссылках() {
        let mut s = shared();
        let other = HeroId::new(2).unwrap();
        s = s
            .apply(s.revision, Command::Company(Change::Join(other)))
            .unwrap()
            .unwrap();
        let p = preview(&s, "gear", FOUNDER, row(&s)["key"].as_str().unwrap()).unwrap();
        s.inventory.equip(other, id(17)).unwrap();
        assert_eq!(row(&s)["key"], "");
        assert!(recheck(&s, FOUNDER, &p).is_err());
    }

    #[test]
    fn занятый_владелец_должен_видеть_причину_без_ключа() {
        let s = shared();
        let s = s.apply(s.revision, Command::Begin).unwrap().unwrap();
        let r = row(&s);
        assert_eq!(r["key"], "");
        assert_ne!(r["reason"], "");
    }
}
