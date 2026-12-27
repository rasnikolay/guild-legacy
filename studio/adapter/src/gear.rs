//! Снимок для Gear.present. Срок действия ключей проверяет владелец сеанса.
use guild_systems::{
    campaign::{FOUNDER, State},
    inventory::{Item, ItemDef, Property, Quality, Slot, Source},
    stats::{Change, Stats, stats},
};
use serde_json::{Value, json};

const SLOTS: [Slot; 4] = [Slot::Blade, Slot::Chest, Slot::Gloves, Slot::Boots];
const BASE_HP: u32 = 30;

pub fn view(s: &State, prefix: &str) -> Value {
    let Some(equipped) = s.inventory.equipped(FOUNDER) else {
        return json!({
            "slots": SLOTS.map(|_| json!({"worn": {}, "items": []})),
            "message": "Снаряжение недоступно.",
        });
    };
    let current = stats(equipped, &s.progress);
    let forge = s.treasury.progress().forge_unlocked();

    // У каждой строки уже есть ссылка на вещь. Не ищем её снова по ID.
    let mut storage: [Vec<Value>; SLOTS.len()] = Default::default();
    for item in s.inventory.storage() {
        storage[item.slot() as usize].push(card(item, &current, prefix, true, forge));
    }

    // Переносим готовые строки в ответ без повторной сериализации всего склада.
    let busy = s
        .run()
        .is_some_and(|run| run.formation.participants().any(|id| id == FOUNDER));
    let slots = SLOTS.map(|slot| {
        let mut group = json!({"worn": {}});
        if let Some(item) = equipped.get(slot) {
            group["worn"] = card(item, &current, prefix, false, forge);
            if busy {
                lock_card(&mut group["worn"]);
            }
        }
        group["items"] = Value::Array(std::mem::take(&mut storage[slot as usize]));
        group
    });
    let mut result = json!({});
    result["slots"] = Value::Array(slots.into());
    result
}

pub fn item_title(item: &Item) -> String {
    crate::names::title(item).to_owned()
}

pub fn wide(item: &Item) -> bool {
    item.slot() == Slot::Blade
        && match item.issued().spec.def {
            ItemDef::LegacyBlade => item.id().get().is_multiple_of(2),
            _ => item.issued().spec.quality == Quality::Blue,
        }
}

pub(crate) fn color(quality: Quality) -> &'static str {
    match quality {
        Quality::Gray => "#c6cfd3",
        Quality::Green => "#9ce3b9",
        Quality::Blue => "#96caff",
    }
}

pub(crate) fn lock_card(row: &mut Value) {
    for field in ["can_pin", "can_forge", "can_unequip"] {
        row[field] = false.into();
    }
    row["busy_reason"] = "Вещь используется в походе.".into();
}

pub(crate) fn card(item: &Item, current: &Stats, prefix: &str, stored: bool, forge: bool) -> Value {
    let issued = item.issued();
    let spec = issued.spec;
    let (singular, plural) = match spec.quality {
        Quality::Gray => ("Серый", "Серые"),
        Quality::Green => ("Зелёный", "Зелёные"),
        Quality::Blue => ("Синий", "Синие"),
    };
    let quality = match item.slot() {
        Slot::Blade | Slot::Chest => singular,
        Slot::Gloves | Slot::Boots => plural,
    };
    let source = match issued.source {
        Source::Starter => "Начальное снаряжение",
        Source::Legacy => "Из прежнего сохранения",
        Source::Route => "Награда за вылазку",
    };
    let (effect, condition) = match item.effective_property() {
        None => (String::new(), ""),
        Some(Property::Group(n)) => (format!("Урон +{n}"), "Живы 2+ врага"),
        Some(Property::Shield(n)) => (format!("Урон +{n}"), "У цели есть щит"),
    };
    let change = current.compare_item(item).ok();
    let (stat, metric, rows) = match item.slot() {
        Slot::Blade | Slot::Gloves => (
            "Атака",
            "Урон до поглощения",
            change.as_ref().map(|c| {
                vec![
                    row("1 враг без щита", c.basic(1, false)),
                    row("2 врага, цель без щита", c.basic(2, false)),
                    row("1 враг со щитом", c.basic(1, true)),
                ]
            }),
        ),
        Slot::Chest | Slot::Boots => (
            "Здоровье",
            "Герой",
            change
                .as_ref()
                .map(|c| vec![row("Здоровье на старте", c.start_hp(BASE_HP))]),
        ),
    };
    let note = if change.is_none() {
        "Сравнение недоступно."
    } else if stored && current.equipment().get(item.slot()).is_some() {
        "Прежняя вещь вернётся на склад."
    } else {
        ""
    };
    let mut result = json!({
        "id": item.id().get().to_string(),"effective_trait":crate::smith::workshop::trait_key(item),
        "key": format!("{prefix}:{}", item.id().get()),
        "name": item_title(item),
        "short": crate::names::short(item),
        "rank": format!("+{}", item.level()),
        "quality": quality,
        "color": color(spec.quality),
        "wide": wide(item),
        "shape": crate::names::shape(item),
        "source": source,
        "stat": format!("{stat} +{}", item.value()),
        "detail": format!("База {} · Заточка +{}", spec.base, item.value() - spec.base),
        "effect": effect,
        "condition": condition,
        "note": note,
        "pinned": item.pinned(),
        "busy_reason":"",
        "can_pin": true,
        "can_forge": forge,
        "can_equip": stored && change.is_some(),
        "can_unequip": !stored && item.slot() != Slot::Blade,
        "can_trial": stored && change.is_some(),
        "metric": metric,
    });
    result["comparison"] = Value::Array(rows.unwrap_or_default());
    result
}

fn row(label: &str, change: Change) -> Value {
    let (delta, tone) = match change.delta {
        0 => ("0".to_owned(), "neutral"),
        n if n > 0 => (format!("+{n}"), "gain"),
        n => (format!("−{}", n.unsigned_abs()), "loss"),
    };
    json!({
        "label": label,
        "before": change.before.to_string(),
        "after": change.after.to_string(),
        "delta": delta,
        "tone": tone,
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use guild_systems::{
        growth::{PersonalChoice, PersonalProgress},
        inventory::{Inventory, ItemDef, ItemSpec},
    };
    use std::num::NonZeroU128;

    fn state(inventory: Inventory) -> State {
        State {
            campaign: NonZeroU128::MIN,
            story: String::new(),
            guild: String::new(),
            founder: String::new(),
            revision: 1,
            treasury: Default::default(),
            progress: Default::default(),
            loadouts: vec![
                guild_systems::loadouts::Loadouts::migrate(FOUNDER, &inventory).unwrap(),
            ],
            inventory,
            active: None,
            last: None,
            journal: None,
            trails: Default::default(),
            skills: Default::default(),
            sort_rules: Default::default(),
            sort_history: Default::default(),
        }
    }

    fn plain(def: ItemDef) -> ItemSpec {
        ItemSpec {
            def,
            base: 8,
            quality: Quality::Gray,
            property: None,
        }
    }

    #[test]
    fn форма_должна_переходить_вместе_с_вещью_при_обмене() {
        let mut s = state(Inventory::new(FOUNDER));
        let id = s.inventory.issue(plain(ItemDef::Blade)).unwrap().id;
        let before = view(&s, "g:1");
        s.inventory.equip(FOUNDER, id).unwrap();
        let after = view(&s, "g:2");
        let slot = &before["slots"][0];
        let swapped = &after["slots"][0];
        assert_eq!(slot["worn"]["shape"], "a");
        assert_eq!(slot["items"][0]["shape"], "f");
        assert_eq!(swapped["worn"]["shape"], slot["items"][0]["shape"]);
        assert_eq!(swapped["items"][0]["shape"], slot["worn"]["shape"]);
    }

    #[test]
    fn форма_должна_сохраниться_после_заточки() {
        let mut s = state(Inventory::migrate(FOUNDER, (2, 3), []).unwrap());
        let id = s.inventory.last_item_id();
        assert_eq!(view(&s, "g:1")["slots"][0]["worn"]["shape"], "c");
        s.inventory.sharpen(id).unwrap();
        assert_eq!(view(&s, "g:2")["slots"][0]["worn"]["shape"], "c");
    }

    #[test]
    fn форма_не_должна_зависеть_от_позиции_на_складе_после_разбора() {
        let mut s = state(Inventory::migrate(FOUNDER, (1, 3), [(2, 3), (3, 3)]).unwrap());
        let id = s.inventory.storage()[0].id();
        assert_eq!(view(&s, "g:1")["slots"][0]["items"][1]["shape"], "b");
        s.inventory.remove_from_storage(id).unwrap();
        assert_eq!(view(&s, "g:2")["slots"][0]["items"][0]["shape"], "b");
    }

    #[test]
    fn выбор_должен_сохранить_длинный_id_при_смене_ключа_и_места() {
        let mut s = state(Inventory::migrate(FOUNDER, (u64::MAX, 3), []).unwrap());
        let id = s.inventory.issue(plain(ItemDef::Blade)).unwrap().id;
        let before = view(&s, "g:1");
        s.inventory.equip(FOUNDER, id).unwrap();
        let after = view(&s, "g:2");
        let stock = &before["slots"][0]["items"][0];
        let worn = &after["slots"][0]["worn"];
        assert_eq!(stock["id"], id.get().to_string());
        assert_eq!(worn["id"], stock["id"]);
        assert_eq!(stock["key"], format!("g:1:{}", id.get()));
        assert_eq!(worn["key"], format!("g:2:{}", id.get()));
    }

    #[test]
    fn склад_должен_сохранить_порядок_строк_внутри_каждого_места() {
        let mut s = state(Inventory::new(FOUNDER));
        for def in [
            ItemDef::Boots,
            ItemDef::Gloves,
            ItemDef::Chest,
            ItemDef::Boots,
        ] {
            s.inventory.issue(plain(def)).unwrap();
        }
        let data = view(&s, "g");
        let slots = data["slots"].as_array().unwrap();
        assert_eq!(slots.len(), 4);
        assert_eq!(slots[0]["items"], json!([]));
        assert_eq!(slots[1]["items"][0]["id"], "4");
        assert_eq!(slots[2]["items"][0]["id"], "3");
        assert_eq!(slots[3]["items"][0]["id"], "2");
        assert_eq!(slots[3]["items"][1]["id"], "5");
    }

    #[test]
    fn доступ_к_кузнице_должен_совпадать_для_обоих_мест_хранения() {
        let mut s = state(Inventory::new(FOUNDER));
        s.inventory.issue(plain(ItemDef::Blade)).unwrap();
        for wins in [0, 1] {
            s.treasury =
                guild_systems::treasury::Treasury::from_validated(Default::default(), wins);
            let data = view(&s, "g");
            let slot = &data["slots"][0];
            assert_eq!(slot["worn"]["can_forge"], wins == 1);
            assert_eq!(slot["items"][0]["can_forge"], wins == 1);
        }
    }

    #[test]
    fn сравнение_должно_показать_разные_изменения_по_условиям() {
        let mut s = state(Inventory::new(FOUNDER));
        let one = s
            .inventory
            .issue(ItemSpec {
                quality: Quality::Green,
                property: Some(Property::Group(3)),
                ..plain(ItemDef::Blade)
            })
            .unwrap();
        s.inventory.equip(FOUNDER, one.id).unwrap();
        s.inventory
            .issue(ItemSpec {
                quality: Quality::Blue,
                property: Some(Property::Shield(4)),
                ..plain(ItemDef::Blade)
            })
            .unwrap();
        let data = view(&s, "g");
        let rows = &data["slots"][0]["items"][1]["comparison"];
        for (i, delta, tone) in [(0, "0", "neutral"), (1, "−3", "loss"), (2, "+4", "gain")] {
            assert_eq!(rows[i]["delta"], delta);
            assert_eq!(rows[i]["tone"], tone);
        }
    }

    #[test]
    fn прогноз_для_пустого_места_должен_учесть_здоровье_героя() {
        let mut s = state(Inventory::new(FOUNDER));
        s.progress = PersonalProgress::restore(400, Some(PersonalChoice::Health)).unwrap();
        s.inventory.issue(plain(ItemDef::Chest)).unwrap();
        let data = view(&s, "g");
        let slot = &data["slots"][1];
        assert_eq!(slot["worn"], json!({}));
        let row = &slot["items"][0]["comparison"][0];
        assert_eq!(row["before"], "35");
        assert_eq!(row["after"], "43");
    }
}
