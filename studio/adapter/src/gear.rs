//! Снимок для Gear.present. Срок действия ключей проверяет владелец сеанса.
use guild_systems::{
    campaign::{FOUNDER, State},
    collections::{Bonus, Part},
    inventory::{Equipment, Item, ItemDef, Property, Quality, Slot, Source},
    roster::company::Locks,
    stats::{Change, Stats, stats},
};
use serde_json::{Value, json};

const SLOTS: [Slot; Slot::COUNT] = Slot::ALL;
const BASE_HP: u32 = 30;

pub(crate) fn appearance(worn: &Equipment) -> Value {
    let shape = |slot| worn.get(slot).map(crate::names::shape).unwrap_or("");
    json!({
        "wide":worn.get(Slot::Blade).is_some_and(wide),
        "chest":worn.get(Slot::Chest).is_some(),
        "gloves":worn.get(Slot::Gloves).is_some(),"boots":worn.get(Slot::Boots).is_some(),
        "shapes":{"blade":shape(Slot::Blade), "chest":shape(Slot::Chest),
                  "gloves":shape(Slot::Gloves), "boots":shape(Slot::Boots)}

    })
}

pub fn view(s: &State, prefix: &str) -> Value {
    let Some(equipped) = s.inventory.equipped(FOUNDER) else {
        return json!({
            "slots": SLOTS.map(|_| json!({"worn": {}, "items": []})),
            "message": "Снаряжение недоступно.",
        });
    };
    let current = stats(equipped, &s.progress).with_guild(s.circle.bonuses(FOUNDER));
    let forge = s.treasury.progress().forge_unlocked();

    // У каждой строки уже есть ссылка на вещь. Не ищем её снова по ID.
    let mut storage: [Vec<Value>; SLOTS.len()] = Default::default();
    for item in s.inventory.storage() {
        for &slot in destinations(item) {
            storage[slot as usize].push(card_at(item, &current, prefix, true, forge, slot));
        }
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

pub(crate) fn destinations(item: &Item) -> &'static [Slot] {
    if item.slot().is_ring() {
        &[Slot::Ring1, Slot::Ring2]
    } else {
        &Slot::ALL[item.slot() as usize..=item.slot() as usize]
    }
}

pub fn item_title(item: &Item) -> String {
    crate::names::title(item).to_owned()
}

// Номера семейств заданы каталогом ядра в порядке design/balance/sets.js.
fn part_name(part: Part) -> &'static str {
    ["Пламя", "Утёс", "Прилив", "Рассвет", "Шторм", "Полночь"][usize::from(part.family() - 1)]
}

pub(crate) fn part_view(part: Part) -> Value {
    json!({
        "code":part.code(), "family":part.family(), "index":part.index(),
        "name":part_name(part), "stage":part.stage(), "slot":part.slot() as usize
    })
}

pub(crate) fn source(origin: Source) -> std::borrow::Cow<'static, str> {
    match origin {
        Source::Starter => "Начальное снаряжение".into(),
        Source::Legacy => "Из прежнего сохранения".into(),
        Source::Route => "Награда за вылазку".into(),
        Source::Collection(_) => match origin.part() {
            Some(p) => format!(
                "Повтор рубежа {} · «{}» · часть {}",
                p.stage(),
                part_name(p),
                p.index()
            )
            .into(),
            None => "Источник недоступен".into(),
        },
    }
}

pub fn wide(item: &Item) -> bool {
    item.slot() == Slot::Blade
        && match item.issued().spec.def {
            ItemDef::LegacyBlade => item.id().get().is_multiple_of(2),
            _ => item.issued().spec.quality == Quality::Blue,
        }
}

pub(crate) fn quality_key(quality: Quality) -> &'static str {
    match quality {
        Quality::Gray => "gray",
        Quality::Green => "green",
        Quality::Blue => "blue",
    }
}

pub(crate) fn color(quality: Quality) -> &'static str {
    match quality {
        Quality::Gray => "#c6cfd3",
        Quality::Green => "#9ce3b9",
        Quality::Blue => "#96caff",
    }
}

pub(crate) enum CardPlace {
    Stock,
    Personal,
    WornInBag,
    Release,
}

pub(crate) fn reserved(locks: &Locks, item: &Item) -> bool {
    locks.busy().items.contains(&item.id())
}

// Запрет примерки относится к выбранному герою. У свободной вещи
// нет владельца, обе цены для неё проверяются снова при открытии.
pub(crate) fn apply_locks(
    row: &mut Value,
    item: &Item,
    locks: &Locks,
    busy: Option<&str>,
    place: CardPlace,
) {
    if reserved(locks, item) {
        lock_card(row);
        return;
    }
    let Some(reason) = busy else {
        return;
    };
    row["can_equip"] = false.into();
    match place {
        CardPlace::Release => return,
        CardPlace::Stock => row["can_forge_from_stock"] = row["can_forge"].clone(),
        // Личная карточка учитывает занятость владельца. В общей описи
        // прежнее разрешение зависит от брони самой вещи.
        CardPlace::Personal => lock_card(row),
        CardPlace::WornInBag => {}
    }
    row["busy_reason"] = reason.into();
}

fn lock_card(row: &mut Value) {
    for field in ["can_pin", "can_forge", "can_unequip", "can_equip"] {
        row[field] = false.into();
    }
    row["busy_reason"] = "Вещь используется в походе.".into();
}

pub(crate) fn quality(item: &Item) -> &'static str {
    let labels = match item.issued().spec.quality {
        Quality::Gray => ["Серый", "Серые", "Серая", "Серое"],
        Quality::Green => ["Зелёный", "Зелёные", "Зелёная", "Зелёное"],
        Quality::Blue => ["Синий", "Синие", "Синяя", "Синее"],
    };
    match item.slot() {
        Slot::Gloves | Slot::Boots | Slot::Bracers | Slot::Shoulders => labels[1],
        Slot::Offhand | Slot::Brooch | Slot::Seal | Slot::Relic => labels[2],
        Slot::Ring1 | Slot::Ring2 => labels[3],
        _ => labels[0],
    }
}

pub(crate) fn stat(slot: Slot) -> &'static str {
    if slot.is_attack() {
        "Атака"
    } else {
        "Здоровье"
    }
}

pub(crate) fn effect(property: Option<Property>) -> (String, &'static str) {
    match property {
        None => (String::new(), ""),
        Some(Property::Group(n)) => (format!("Урон +{n}"), "Живы 2+ врага"),
        Some(Property::Shield(n)) => (format!("Урон +{n}"), "У цели есть щит"),
    }
}

pub(crate) fn card(item: &Item, current: &Stats, prefix: &str, stored: bool, forge: bool) -> Value {
    card_at(item, current, prefix, stored, forge, item.slot())
}

pub(crate) fn card_at(
    item: &Item,
    current: &Stats,
    prefix: &str,
    stored: bool,
    forge: bool,
    slot: Slot,
) -> Value {
    let issued = item.issued();
    let spec = issued.spec;
    let quality = quality(item);
    let source = source(issued.source);
    let (effect, condition) = effect(item.effective_property());
    let change = current.compare_item_at(item, slot).ok();
    let (stat, metric, rows) = match slot.is_attack() {
        true => (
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
        false => (
            "Здоровье",
            "Герой",
            change
                .as_ref()
                .map(|c| vec![row("Здоровье на старте", c.start_hp(BASE_HP))]),
        ),
    };
    let note = if change.is_none() {
        "Сравнение недоступно."
    } else if stored && current.equipment().get(slot).is_some() {
        "Прежняя вещь вернётся на склад."
    } else {
        ""
    };
    let mut result = json!({
        "slot":slot as usize, "id": item.id().get().to_string(),"effective_trait":crate::smith::workshop::trait_key(item),
        "key": format!("{prefix}:{}", item.id().get()),
        "name": item_title(item),
        "short": crate::names::short(item),
        "rank": format!("+{}", item.level()),
        "quality": quality,
        "quality_key": quality_key(spec.quality),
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
    if let Some(part) = item.part() {
        result["part"] = part_view(part);
    }
    if stored && let Some(swap) = change {
        crate::gear_page::collections::attach(&mut result, &swap);
        let before = swap.before.collection().bonus;
        let after = swap.after.collection().bonus;
        let mut score = values(
            item_score(swap.before.equipment().get(slot)) + extra(before, after),
            item_score(swap.after.equipment().get(slot)) + extra(after, before),
        );
        score["hint"] = if before == after {
            "Оценка вещи с заточкой. За единицу здоровья — 1 балл, атаки или условного урона — 5. Бонус действует только при своём условии."
        } else {
            "Сравнение с учётом комплекта и заточки. За единицу здоровья — 1 балл, атаки или условного урона — 5. Учтена только разница бонусов. Польза зависит от условий боя."
        }.into();
        result["score"] = score;
    }
    result["comparison"] = Value::Array(rows.unwrap_or_default());
    result
}

/// Одна строка в описи, две разные замены при примерке кольца.
pub(crate) fn inventory_card(
    item: &Item,
    current: &Stats,
    prefix: &str,
    stored: bool,
    forge: bool,
) -> Value {
    let mut row = card(item, current, prefix, stored, forge);
    if stored && item.slot().is_ring() {
        let other = card_at(item, current, prefix, true, forge, Slot::Ring2);
        let compare = |slot: Slot, value: &Value| {
            let worn = current.equipment().get(slot);
            let mut choice = json!({"slot":slot as usize, "comparison":value["comparison"],"note":value["note"],
                "score":value["score"],
                "worn_id":worn.map(|i|i.id().get().to_string()).unwrap_or_default()});
            if let Some(change) = value.get("collection_change") {
                choice["collection_change"] = change.clone();
            }
            choice
        };
        row["ring_comparisons"] = json!([compare(Slot::Ring1, &row), compare(Slot::Ring2, &other)]);
    }
    row
}

// Повторная копия части и сохранённые пары на других местах не дают очков.
fn extra(side: Bonus, other: Bonus) -> u64 {
    let single = side.single.saturating_sub(other.single);
    let group = side.group.saturating_sub(other.group);
    let health = side.health.saturating_sub(other.health);
    5 * (u64::from(single) + u64::from(group)) + u64::from(health)
}

// Ориентир для сравнения одного места. Вес не участвует в подборе и бою.
// Урон при выполнении условия учитываем один раз. Вклад прежнего героя и
// остальных мест не меняет оценку самой вещи.
fn item_score(item: Option<&Item>) -> u64 {
    let Some(item) = item else { return 0 };
    let value = u64::from(item.value());
    let bonus = match item.effective_property() {
        Some(Property::Group(n) | Property::Shield(n)) => u64::from(n),
        None => 0,
    };
    (if item.slot().is_attack() {
        5 * value
    } else {
        value
    }) + 5 * bonus
}

fn row(label: &str, change: Change) -> Value {
    let mut row = values(u64::from(change.before), u64::from(change.after));
    row["label"] = label.into();
    row
}

fn values(before: u64, after: u64) -> Value {
    use std::cmp::Ordering;
    let (delta, tone) = match after.cmp(&before) {
        Ordering::Equal => ("0".to_owned(), "neutral"),
        Ordering::Greater => (format!("+{}", after - before), "gain"),
        Ordering::Less => (format!("−{}", before - after), "loss"),
    };
    json!({
        "before": before.to_string(),
        "after": after.to_string(),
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
            circle: Default::default(),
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
        assert_eq!(slots.len(), Slot::COUNT);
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

    #[test]
    fn оценка_должна_учитывать_заточку_и_действующее_условное_свойство() {
        let mut s = state(Inventory::new(FOUNDER));
        let id = s
            .inventory
            .issue(ItemSpec {
                quality: Quality::Green,
                property: Some(Property::Group(3)),
                ..plain(ItemDef::Blade)
            })
            .unwrap()
            .id;
        s.inventory.sharpen(id).unwrap();
        let data = view(&s, "g");
        let score = &data["slots"][0]["items"][0]["score"];
        assert_eq!(score["before"], "15");
        assert_eq!(score["after"], "60");
        assert_eq!(score["delta"], "+45");
        assert_eq!(score["tone"], "gain");
        assert!(score["hint"].as_str().unwrap().contains("услов"));
        // Сам бой хранит условие отдельно от обычного удара.
        assert_eq!(data["slots"][0]["items"][0]["comparison"][0]["after"], "9");
    }

    #[test]
    fn оценка_пустого_места_должна_начинаться_с_нуля_без_личных_бонусов() {
        let mut s = state(Inventory::new(FOUNDER));
        s.progress = PersonalProgress::restore(400, Some(PersonalChoice::Health)).unwrap();
        s.inventory.issue(plain(ItemDef::Helm)).unwrap();
        let data = view(&s, "g");
        let score = &data["slots"][Slot::Helm as usize]["items"][0]["score"];
        assert_eq!(score["before"], "0");
        assert_eq!(score["after"], "8");
    }

    #[test]
    fn одно_кольцо_должно_сравниваться_с_каждым_местом_отдельно() {
        let mut s = State::new(NonZeroU128::MIN, "test", "Гильдия", "Герой").unwrap();
        for (slot, base) in [(Slot::Ring1, 8), (Slot::Ring2, 9)] {
            let id = s
                .inventory
                .issue(ItemSpec {
                    base,
                    ..plain(ItemDef::Ring)
                })
                .unwrap()
                .id;
            s.inventory.equip_at(FOUNDER, id, slot).unwrap();
        }
        let id = s.inventory.issue(plain(ItemDef::Ring)).unwrap().id;
        let data = crate::gear_page::desktop(&s, FOUNDER, "g", Some(id), None).unwrap();
        let row = &data["rows"][0];
        let first = &row["ring_comparisons"][0]["score"];
        let second = &row["ring_comparisons"][1]["score"];
        assert_eq!(row["score"], *first);
        assert_eq!(
            first,
            &data["slots"][Slot::Ring1 as usize]["items"][0]["score"]
        );
        assert_eq!(
            second,
            &data["slots"][Slot::Ring2 as usize]["items"][0]["score"]
        );
        assert_eq!(first["delta"], "0");
        assert_eq!(first["tone"], "neutral");
        assert_eq!(second["delta"], "−5");
        assert_eq!(second["tone"], "loss");
    }
}
