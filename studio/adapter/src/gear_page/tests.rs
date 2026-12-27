use super::*;
use guild_systems::{
    inventory::{Inventory, ItemDef, ItemSpec, Quality},
    treasury::Treasury,
};
use std::num::NonZeroU128;

fn state() -> State {
    State::new(NonZeroU128::MIN, "test", "Гильдия", "Герой").unwrap()
}

fn issue(s: &mut State, def: ItemDef) -> ItemId {
    s.inventory
        .issue(ItemSpec {
            def,
            base: 8,
            quality: Quality::Gray,
            property: None,
        })
        .unwrap()
        .id
}

#[test]
fn пустой_склад_должен_сохранить_четыре_места_и_надетую_вещь() {
    let data = view(&state(), "g", None, Some((3, usize::MAX))).unwrap();
    assert!(data.get("focus_id").is_none());
    let slots = data["slots"].as_array().unwrap();
    assert_eq!(slots.len(), 4);
    assert_eq!(slots[0]["worn"]["id"], "1");
    for slot in slots {
        assert_eq!(slot["start"], 0);
        assert_eq!(slot["total"], 0);
        assert_eq!(slot["items"], json!([]));
    }
    assert_eq!(slots[3]["worn"], json!({}));
}

#[test]
fn окно_должно_считать_строки_отдельно_для_каждого_места() {
    let mut s = state();
    for _ in 0..100 {
        for def in [
            ItemDef::Boots,
            ItemDef::Blade,
            ItemDef::Chest,
            ItemDef::Gloves,
        ] {
            issue(&mut s, def);
        }
    }
    let data = view(&s, "g", None, Some((2, 48))).unwrap();
    let slots = data["slots"].as_array().unwrap();
    for (slot, (first_id, start)) in slots.iter().zip([(3, 0), (4, 0), (5, 48), (2, 0)]) {
        assert_eq!(slot["start"], start);
        assert_eq!(slot["total"], 100);
        let items = slot["items"].as_array().unwrap();
        assert_eq!(items.len(), 48);
        for (i, item) in items.iter().enumerate() {
            assert_eq!(item["id"], (first_id + (start + i) * 4).to_string());
        }
    }
}

#[test]
fn запрос_за_концом_должен_вернуть_последнюю_неполную_страницу_большого_склада() {
    let mut s = state();
    for _ in 0..100_000 {
        issue(&mut s, ItemDef::Blade);
    }
    let data = view(&s, "g", None, Some((0, usize::MAX))).unwrap();
    let slot = &data["slots"][0];
    assert_eq!(slot["total"], 100_000);
    assert_eq!(slot["start"], 99_984);
    assert_eq!(slot["items"].as_array().unwrap().len(), 16);
    assert_eq!(slot["items"][15]["id"], "100001");
}

#[test]
fn фокус_должен_выбрать_страницу_экземпляра_вместо_запрошенного_окна() {
    let mut s = state();
    s.inventory = Inventory::migrate(FOUNDER, (u64::MAX, 3), []).unwrap();
    for _ in 0..120 {
        issue(&mut s, ItemDef::Boots);
        issue(&mut s, ItemDef::Chest);
    }
    let id = s.inventory.storage()[2 * 73 + 1].id();
    s.inventory.set_pinned(id, true).unwrap();
    let data = view(&s, "g:2", Some(id), Some((3, 110))).unwrap();
    assert_eq!(data["focus_id"], id.get().to_string());
    let chest = &data["slots"][1];
    assert_eq!(chest["start"], 48);
    assert_eq!(chest["items"].as_array().unwrap().len(), 48);
    let item = &chest["items"][25];
    assert_eq!(item["id"], data["focus_id"]);
    assert_eq!(item["key"], format!("g:2:{}", id.get()));
    assert_eq!(item["pinned"], true);
    assert_eq!(data["slots"][3]["start"], 0);
}

#[test]
fn фокус_после_замены_должен_перейти_на_надетый_экземпляр() {
    let mut s = state();
    for _ in 0..60 {
        issue(&mut s, ItemDef::Blade);
    }
    let id = issue(&mut s, ItemDef::Blade);
    s.inventory.equip(FOUNDER, id).unwrap();
    let data = view(&s, "g", Some(id), None).unwrap();
    let slot = &data["slots"][0];
    assert_eq!(data["focus_id"], id.get().to_string());
    assert_eq!(slot["worn"]["id"], data["focus_id"]);
    assert_eq!(slot["start"], 0);
    assert_eq!(slot["total"], 61);
}

#[test]
fn склад_должен_сохранить_позицию_прежней_вещи_при_обмене() {
    let mut s = state();
    let previous = s
        .inventory
        .equipped(FOUNDER)
        .unwrap()
        .get(Slot::Blade)
        .unwrap()
        .id();
    for _ in 0..96 {
        issue(&mut s, ItemDef::Blade);
    }
    let id = s.inventory.storage()[95].id();
    s.inventory.equip(FOUNDER, id).unwrap();
    let data = view(&s, "g", Some(previous), None).unwrap();
    let slot = &data["slots"][0];
    assert_eq!(slot["start"], 48);
    assert_eq!(slot["items"][47]["id"], previous.get().to_string());
}

#[test]
fn карточки_должны_сохранить_доступные_действия_и_сравнения() {
    let mut s = state();
    let id = issue(&mut s, ItemDef::Gloves);
    s.inventory.equip(FOUNDER, id).unwrap();
    issue(&mut s, ItemDef::Gloves);
    s.treasury = Treasury::from_validated(Default::default(), 1);
    let data = view(&s, "g", None, None).unwrap();
    let slot = &data["slots"][2];
    let worn = &slot["worn"];
    let stored = &slot["items"][0];
    assert_eq!(worn["can_unequip"], true);
    assert_eq!(worn["can_equip"], false);
    assert_eq!(stored["can_unequip"], false);
    assert_eq!(stored["can_equip"], true);
    assert_eq!(stored["can_trial"], true);
    assert_eq!(worn["can_forge"], true);
    assert_eq!(stored["can_forge"], true);
    assert!(!stored["comparison"].as_array().unwrap().is_empty());
}

#[test]
fn склад_должен_отклонить_неизвестный_экземпляр() {
    let s = state();
    assert!(view(&s, "g", ItemId::new(2), Some((0, 0))).is_err());
}

#[test]
fn склад_должен_отклонить_неизвестное_место_даже_при_фокусе() {
    let s = state();
    assert!(view(&s, "g", ItemId::new(1), Some((4, 0))).is_err());
}
