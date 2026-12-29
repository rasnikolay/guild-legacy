use super::*;
use guild_systems::{
    campaign::{FOUNDER, State},
    inventory::{ItemDef, ItemSpec, Quality},
    roster::JoinFact,
};

fn solo(stock: usize) -> PartyState {
    let mut state = State::new(NonZeroU128::MIN, "test", "Отряд", "Участник 1").unwrap();
    for _ in 0..stock {
        state
            .inventory
            .issue(ItemSpec {
                def: ItemDef::Boots,
                base: 6,
                quality: Quality::Gray,
                property: None,
            })
            .unwrap();
    }
    PartyState::migrate(&state, 1).unwrap()
}

fn second() -> HeroId {
    HeroId::new(42).unwrap()
}

fn pair(stock: usize) -> PartyState {
    let mut party = solo(stock);
    party
        .join(
            party.snapshot().version,
            JoinFact::Confirmed {
                id: second(),
                name: "Участник 2".into(),
            },
        )
        .unwrap();
    party
}

fn worn(party: &PartyState, owner: HeroId, slot: Slot) -> ItemId {
    party
        .snapshot()
        .inventory
        .equipped(owner)
        .unwrap()
        .get(slot)
        .unwrap()
        .id()
}

fn choose(exchange: &mut Exchange, party: &mut PartyState, view: &Value, row: usize) -> Value {
    let item = &view["rows"][row]["key"];
    exchange
        .apply(party, "list", &json!({"item": item}))
        .unwrap();
    exchange.view(party, "preview").unwrap()["preview"].clone()
}

#[test]
fn список_должен_показать_чужие_вещи_перед_складом_и_исключить_свои() {
    let party = pair(1);
    let view = Exchange::default().view(&party, "list").unwrap();
    let rows = view["rows"].as_array().unwrap();
    assert_eq!(rows.len(), 2);
    assert_eq!(rows[0]["owner"], "Участник 2");
    assert_eq!(rows[0]["equipped"], true);
    assert_eq!(rows[1]["owner"], "Склад");
    assert_eq!(rows[1]["equipped"], false);
}

#[test]
fn карточка_должна_показать_уровень_и_четыре_места_снаряжения() {
    let party = solo(0);
    let list = Exchange::default().view(&party, "list").unwrap();
    let hero = &list["heroes"][0];
    let blade = party
        .snapshot()
        .inventory
        .equipped(FOUNDER)
        .unwrap()
        .get(Slot::Blade)
        .unwrap();
    assert_eq!(hero["level"], 1);
    assert_eq!(hero["gear"], json!([item_title(blade), "—", "—", "—"]));
}

#[test]
fn подтверждение_должно_поменять_клинки_двух_участников_местами() {
    let mut party = pair(0);
    let before = party.clone();
    let first_blade = worn(&party, FOUNDER, Slot::Blade);
    let second_blade = worn(&party, second(), Slot::Blade);
    let mut exchange = Exchange::default();
    let initial = exchange.view(&party, "initial").unwrap();
    exchange
        .apply(
            &mut party,
            "initial",
            &json!({"hero": initial["heroes"][1]["key"]}),
        )
        .unwrap();
    let list = exchange.view(&party, "list").unwrap();
    assert_eq!(list["heroes"][0]["selected"], false);
    assert_eq!(list["heroes"][1]["selected"], true);
    let preview = choose(&mut exchange, &mut party, &list, 0);
    assert_eq!(preview["from"], "Участник 1");
    assert_eq!(preview["to"], "Участник 2");
    assert_eq!(preview["outgoing"], list["heroes"][1]["gear"][0]);
    assert_eq!(party, before);
    exchange
        .apply(&mut party, "preview", &json!({"confirm": preview["token"]}))
        .unwrap();
    assert_eq!(worn(&party, FOUNDER, Slot::Blade), second_blade);
    assert_eq!(worn(&party, second(), Slot::Blade), first_blade);
    assert!(party.snapshot().inventory.storage().is_empty());
}

#[test]
fn склад_должен_передать_выбранный_экземпляр_из_двух_одноимённых() {
    let mut party = solo(2);
    let selected = party.snapshot().inventory.storage()[1].id();
    let mut exchange = Exchange::default();
    let list = exchange.view(&party, "list").unwrap();
    assert_eq!(list["rows"][0]["title"], list["rows"][1]["title"]);
    let preview = choose(&mut exchange, &mut party, &list, 1);
    assert_eq!(preview["from"], "Склад");
    assert_eq!(preview["outgoing"], "—");
    exchange
        .apply(&mut party, "preview", &json!({"confirm": preview["token"]}))
        .unwrap();
    assert_eq!(worn(&party, FOUNDER, Slot::Boots), selected);
    let after = exchange.view(&party, "after").unwrap();
    assert_eq!(after["heroes"][0]["gear"][3], preview["title"]);
    assert_eq!(after["rows"].as_array().unwrap().len(), 1);
}

#[test]
fn отмена_должна_отозвать_просмотр_без_смены_владельца() {
    let mut party = pair(0);
    let before = party.clone();
    let mut exchange = Exchange::default();
    let list = exchange.view(&party, "list").unwrap();
    let preview = choose(&mut exchange, &mut party, &list, 0);
    exchange
        .apply(&mut party, "preview", &json!({"cancel": true}))
        .unwrap();
    let after = exchange.view(&party, "after").unwrap();
    assert_eq!(after["preview"], json!({}));
    assert!(
        exchange
            .apply(&mut party, "after", &json!({"confirm": preview["token"]}))
            .is_err()
    );
    assert_eq!(party, before);
}

#[test]
fn просмотр_не_должен_разрешать_смену_получателя_вещи_или_страницы() {
    let mut party = pair(7);
    let before = party.clone();
    let mut exchange = Exchange::default();
    let list = exchange.view(&party, "list").unwrap();
    choose(&mut exchange, &mut party, &list, 0);
    let current = exchange.view(&party, "current").unwrap();
    for action in [
        json!({"hero": current["heroes"][1]["key"]}),
        json!({"item": current["rows"][1]["key"]}),
        json!({"page": 2}),
        json!({"cancel": false}),
        json!({"cancel": true, "confirm": current["preview"]["token"]}),
    ] {
        assert!(exchange.apply(&mut party, "current", &action).is_err());
    }
    assert_eq!(party, before);
    exchange
        .apply(&mut party, "current", &json!({"cancel": true}))
        .unwrap();
}

#[test]
fn последняя_страница_должна_исчезнуть_после_передачи_её_единственной_вещи() {
    let mut party = pair(60);
    let last = party.snapshot().inventory.storage()[59].id();
    let mut exchange = Exchange::default();
    let first = exchange.view(&party, "first").unwrap();
    assert_eq!(first["page"], 1);
    assert_eq!(first["pages"], 11);
    assert_eq!(first["rows"].as_array().unwrap().len(), 6);
    exchange
        .apply(&mut party, "first", &json!({"page": 11}))
        .unwrap();
    let list = exchange.view(&party, "list").unwrap();
    assert_eq!(list["rows"].as_array().unwrap().len(), 1);
    let preview = choose(&mut exchange, &mut party, &list, 0);
    exchange
        .apply(&mut party, "preview", &json!({"confirm": preview["token"]}))
        .unwrap();
    let after = exchange.view(&party, "after").unwrap();
    assert_eq!(worn(&party, FOUNDER, Slot::Boots), last);
    assert_eq!(after["page"], 10);
    assert_eq!(after["pages"], 10);
}

#[test]
fn сдвиг_строк_не_должен_переназначить_старый_ключ_соседней_вещи() {
    let mut party = solo(2);
    let mut exchange = Exchange::default();
    let list = exchange.view(&party, "list").unwrap();
    let old = json!({"item": list["rows"][0]["key"]});
    let id = party.snapshot().inventory.storage()[0].id();
    let change = party
        .preview(party.snapshot().version, FOUNDER, id)
        .unwrap();
    party.confirm(change).unwrap();
    let before = party.clone();
    assert!(exchange.apply(&mut party, "list", &old).is_err());
    exchange.view(&party, "new").unwrap();
    assert!(exchange.apply(&mut party, "new", &old).is_err());
    assert_eq!(party, before);
}

#[test]
fn подтверждение_не_должно_принимать_чужой_ключ_или_старый_префикс() {
    let mut party = pair(0);
    let before = party.clone();
    let mut exchange = Exchange::default();
    let list = exchange.view(&party, "list").unwrap();
    let old = choose(&mut exchange, &mut party, &list, 0);
    let current = exchange.view(&party, "current").unwrap();
    let new_token = &current["preview"]["token"];
    assert!(
        exchange
            .apply(&mut party, "preview", &json!({"confirm": new_token}))
            .is_err()
    );
    assert!(
        exchange
            .apply(&mut party, "current", &json!({"confirm": old["token"]}))
            .is_err()
    );
    assert_eq!(party, before);
}

#[test]
fn повтор_не_должен_обменять_вещи_обратно() {
    let mut party = pair(0);
    let mut exchange = Exchange::default();
    let list = exchange.view(&party, "list").unwrap();
    let preview = choose(&mut exchange, &mut party, &list, 0);
    let action = json!({"confirm": preview["token"]});
    exchange.apply(&mut party, "preview", &action).unwrap();
    let after = party.clone();
    assert!(exchange.apply(&mut party, "preview", &action).is_err());
    exchange.view(&party, "after").unwrap();
    assert!(exchange.apply(&mut party, "after", &action).is_err());
    assert_eq!(party, after);
}

#[test]
fn отказ_при_записи_ревизии_не_должен_изменить_отряд() {
    let mut saved = solo(1).snapshot().clone();
    saved.version.revision = u64::MAX;
    let mut party = PartyState::restore(saved, 2).unwrap();
    let before = party.clone();
    let mut exchange = Exchange::default();
    let list = exchange.view(&party, "list").unwrap();
    let preview = choose(&mut exchange, &mut party, &list, 0);
    assert!(
        exchange
            .apply(&mut party, "preview", &json!({"confirm": preview["token"]}))
            .is_err()
    );
    assert_eq!(party, before);
}

#[test]
fn ключ_героя_не_должен_работать_для_выбора_вещи() {
    let mut party = pair(1);
    let mut exchange = Exchange::default();
    let list = exchange.view(&party, "list").unwrap();
    let action = json!({"item": list["heroes"][1]["key"]});
    assert!(exchange.apply(&mut party, "list", &action).is_err());
    assert_eq!(
        exchange.view(&party, "after").unwrap()["preview"],
        json!({})
    );
}

#[test]
fn снятая_вещь_должна_вернуться_на_склад_при_замене_со_склада() {
    let mut party = solo(2);
    let old = party.snapshot().inventory.storage()[0].id();
    let change = party
        .preview(party.snapshot().version, FOUNDER, old)
        .unwrap();
    party.confirm(change).unwrap();
    let mut exchange = Exchange::default();
    let list = exchange.view(&party, "list").unwrap();
    let preview = choose(&mut exchange, &mut party, &list, 0);
    assert_eq!(preview["outgoing"], list["heroes"][0]["gear"][3]);
    assert_eq!(preview["consequence"], "Снятая вещь вернётся на склад.");
    exchange
        .apply(&mut party, "preview", &json!({"confirm": preview["token"]}))
        .unwrap();
    assert_eq!(party.snapshot().inventory.storage()[0].id(), old);
}
