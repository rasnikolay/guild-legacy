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
fn пустой_склад_должен_сохранить_шестнадцать_мест_и_надетую_вещь() {
    let data = view(&state(), "g", None, Some((3, usize::MAX))).unwrap();
    assert!(data.get("focus_id").is_none());
    let slots = data["slots"].as_array().unwrap();
    assert_eq!(slots.len(), 16);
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
    assert!(view(&s, "g", ItemId::new(1), Some((16, 0))).is_err());
}

mod find_compare {
    use super::*;
    use guild_systems::{
        campaign::Command,
        drops,
        forge::{self, Action},
        loadouts::{Plan, Preset},
        roster::company::Change,
        treasury::Amount,
    };

    fn sample() -> (State, ItemId, ItemId) {
        let mut s = state();
        let blade = s
            .inventory
            .issue(drops::for_win(std::num::NonZeroU64::MIN))
            .unwrap();
        s.inventory.equip(FOUNDER, blade.id).unwrap();
        let gloves = ItemSpec {
            def: ItemDef::Gloves,
            base: 3,
            quality: Quality::Green,
            property: None,
        };
        let old = s.inventory.issue(gloves).unwrap().id;
        s.inventory.sharpen(old).unwrap();
        s.inventory.equip(FOUNDER, old).unwrap();
        for (preset, name) in [(Preset::First, "А"), (Preset::Second, "Б")] {
            let set = s.loadouts[0].capture_current(name, s.inventory.equipped(FOUNDER).unwrap());
            s.loadouts[0].save(preset, set, &s.inventory).unwrap();
        }
        let new = s
            .inventory
            .issue(ItemSpec {
                base: 4,
                quality: Quality::Blue,
                ..gloves
            })
            .unwrap()
            .id;
        s.treasury = Treasury::from_validated(Amount { gold: 7, metal: 2 }, 1);
        (s, old, new)
    }

    fn compare(s: &State, id: ItemId) -> Value {
        view(s, "gear", Some(id), None).unwrap()["find_compare"].take()
    }

    #[test]
    fn просмотр_должен_сравнить_две_цены_без_оплаты() {
        let (s, old, new) = sample();
        let before = s.clone();
        let rows = compare(&s, new);
        assert_eq!(rows["worn_id"], old.get().to_string());
        assert_eq!(rows["focus_id"], new.get().to_string());
        for (n, cost, left) in [(0, 4, "3"), (1, 3, "4")] {
            let row = &rows["items"][n];
            assert_eq!(row["basic"], 12);
            let offer = &row["sharpen"];
            assert_eq!(offer["basic"], 13);
            assert_eq!(offer["gold"], cost);
            assert_eq!(offer["metal"], 2);
            assert_eq!(offer["balance_after"], json!({"gold":left,"metal":"0"}));
        }
        assert_eq!(rows["items"][0]["sets"].as_array().unwrap().len(), 2);
        assert_eq!(rows["items"][1]["owner_id"], "");
        assert_eq!(s, before);
    }

    #[test]
    fn оплата_должна_остаться_однократной_и_отдельной_от_надевания() {
        let (mut s, old, new) = sample();
        let ticket =
            forge::preview(&s.inventory, &s.treasury, s.revision, new, Action::Sharpen).unwrap();
        forge::confirm(&mut s.inventory, &mut s.treasury, s.revision, &ticket).unwrap();
        let paid = s.clone();
        assert!(forge::confirm(&mut s.inventory, &mut s.treasury, s.revision, &ticket).is_err());
        let v = compare(&s, new);
        assert_eq!(v["worn_id"], old.get().to_string());
        let offer = &v["items"][1]["sharpen"];
        assert_eq!(offer["allowed"], false);
        assert_eq!(offer["gold"], 4);
        assert_eq!(offer["missing_metal"], 2);
        assert_eq!(offer["missing_gold"], 0);
        assert_eq!(s, paid);
        s.inventory.equip(FOUNDER, new).unwrap();
        let worn = compare(&s, new);
        assert_eq!(worn["items"].as_array().unwrap().len(), 1);
        assert_eq!(worn["items"][0]["basic"], 13);
        assert_eq!(worn["worn_id"], new.get().to_string());
        Plan::new(&s, FOUNDER, Preset::Second, None)
            .unwrap()
            .apply(&mut s)
            .unwrap();
        assert_eq!(compare(&s, new), v);
        assert_eq!(s.treasury.balance(), Amount { gold: 4, metal: 0 });
    }

    #[test]
    fn передача_должна_сменить_владельца_без_подстановки_другого_номера() {
        let s = state();
        let hero = HeroId::new(2).unwrap();
        let mut s = s
            .apply(s.revision, Command::Company(Change::Join(hero)))
            .unwrap()
            .unwrap();
        let id = issue(&mut s, ItemDef::Gloves);
        assert_eq!(compare(&s, id)["worn_id"], "");
        s.inventory.equip(hero, id).unwrap();
        assert!(view(&s, "x", Some(id), None).is_err());
        let row = view_for(&s, hero, "y", Some(id), None).unwrap();
        assert_eq!(
            row["find_compare"]["items"][0]["owner_id"],
            hero.get().to_string()
        );
    }

    #[test]
    fn занятость_должна_закрыть_заточку_надетой_вещи() {
        let s = state();
        let s = s
            .apply(
                s.revision,
                Command::SendParty(0, [Some(FOUNDER), None, None, None, None]),
            )
            .unwrap()
            .unwrap();
        let v = compare(&s, ItemId::new(1).unwrap());
        assert!(!v["reason"].as_str().unwrap().is_empty());
        assert_eq!(v["items"][0]["sharpen"]["allowed"], false);
        assert!(
            !v["items"][0]["sharpen"]["reason"]
                .as_str()
                .unwrap()
                .is_empty()
        );
    }
}

mod payout;
