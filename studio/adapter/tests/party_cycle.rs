#![cfg(feature = "prototypes")]

use guild_studio::{
    exchange::Exchange,
    gear::item_title,
    transfer,
    wire::{self, crew::Crew, squad::Campaign},
};
use guild_systems::{
    campaign::{Checkpoint, Command, FOUNDER, State},
    ids::HeroId,
    inventory::{Inventory, Item, Slot},
    roster::JoinFact,
};
use serde_json::{Value, json};
use std::{fs, num::NonZeroU128, path::Path};
use tempfile::tempdir;

const FIRST: &str = "Первый";
const SECOND: &str = "Второй";

fn source() -> State {
    let mut state = State::new(NonZeroU128::MIN, "cycle", "Проверка", FIRST).unwrap();
    state.inventory = Inventory::migrate(FOUNDER, (7, 9), [(u64::MAX, 5)]).unwrap();
    state
}

fn carry(copy: &Campaign, destination: &Path) -> Campaign {
    let generation = copy.party.snapshot().version.generation + 1;
    let crew = Crew::capture(&copy.party).unwrap();
    transfer::export_squad(destination, copy).unwrap();
    let opened = transfer::preview_squad(destination, generation).unwrap();
    assert_eq!(opened.party, crew.restore(generation).unwrap());
    assert_eq!(opened.party.snapshot().version.generation, generation);
    assert_eq!(opened.encode().unwrap(), copy.encode().unwrap());
    opened
}

fn blade(copy: &Campaign, owner: HeroId) -> Item {
    *copy
        .party
        .snapshot()
        .inventory
        .equipped(owner)
        .unwrap()
        .get(Slot::Blade)
        .unwrap()
}

// В обоих сценариях получатель — основатель. На складе тоже есть клинок.
fn preview(exchange: &mut Exchange, copy: &mut Campaign, owner: &str, prefix: &str) -> Value {
    let list = format!("{prefix}-list");
    let view = exchange.view(&copy.party, &list).unwrap();
    assert_eq!(view["preview"], json!({}));
    let row = view["rows"]
        .as_array()
        .unwrap()
        .iter()
        .find(|row| row["owner"] == owner && row["slot"] == "Клинок")
        .unwrap();
    exchange
        .apply(&mut copy.party, &list, &json!({"item": row["key"]}))
        .unwrap();
    let view = exchange.view(&copy.party, prefix).unwrap();
    let pending = &view["preview"];
    assert_eq!(pending["from"], owner);
    assert_eq!(pending["to"], FIRST);
    assert_eq!(pending["title"], row["title"]);
    assert_eq!(pending["outgoing"], item_title(&blade(copy, FOUNDER)));
    json!({"confirm": pending["token"].as_str().unwrap()})
}

#[test]
fn перенос_должен_сохранить_обмен_клинками_без_права_повторить_подтверждение() {
    let home = tempdir().unwrap();
    let away = tempdir().unwrap();
    let original = home.path().join("start.glstudio");
    let outgoing = away.path().join("copy.glparty");
    let returning = home.path().join("copy.glparty");
    let state = source();
    transfer::export_new(&original, &state).unwrap();
    let mut start = transfer::preview_squad(&original, 2).unwrap();
    let guest = HeroId::new(42).unwrap();
    start
        .party
        .join(
            start.party.snapshot().version,
            JoinFact::Confirmed {
                id: guest,
                name: SECOND.into(),
            },
        )
        .unwrap();
    let first = blade(&start, FOUNDER);
    let second = blade(&start, guest);
    assert_ne!(first.value(), second.value());
    let before = start.encode().unwrap();
    let mut exchange = Exchange::default();
    let pending = preview(&mut exchange, &mut start, SECOND, "start");
    let mut middle = carry(&start, &outgoing);
    assert_eq!(middle.encode().unwrap(), before);

    // Ревизия и владельцы ещё совпадают, изменилось только поколение сеанса.
    assert!(
        exchange
            .apply(&mut middle.party, "start", &pending)
            .is_err()
    );
    assert_eq!(middle.encode().unwrap(), before);
    let used = preview(&mut exchange, &mut middle, SECOND, "middle");
    exchange.apply(&mut middle.party, "middle", &used).unwrap();
    let mut end = carry(&middle, &returning);
    let saved = end.party.snapshot();
    assert_eq!(
        saved.version.revision,
        start.party.snapshot().version.revision + 1
    );
    assert_eq!(blade(&end, FOUNDER), second);
    assert_eq!(blade(&end, guest), first);
    assert_eq!(saved.inventory.storage(), state.inventory.storage());
    assert_eq!(saved.inventory.items().count(), 3);

    // На действующем экране уже доступен обратный обмен. Старый ключ не должен
    // ни выполнить его, ни помешать подтвердить новый выбор.
    let after = end.encode().unwrap();
    let reverse = preview(&mut exchange, &mut end, SECOND, "return");
    assert!(exchange.apply(&mut end.party, "return", &used).is_err());
    assert_eq!(end.encode().unwrap(), after);
    exchange.apply(&mut end.party, "return", &reverse).unwrap();
    assert_eq!(blade(&end, FOUNDER), first);
    assert_eq!(blade(&end, guest), second);
    assert_eq!(fs::read(returning).unwrap(), after);
    assert_eq!(fs::read(outgoing).unwrap(), before);
    assert_eq!(fs::read(original).unwrap(), wire::encode(&state).unwrap());
}

fn next(state: &State, command: Command) -> State {
    state.apply(state.revision, command).unwrap().unwrap()
}

#[test]
fn двойной_перенос_должен_сохранить_одиночное_продолжение_после_смены_клинка() {
    let home = tempdir().unwrap();
    let away = tempdir().unwrap();
    let outgoing = away.path().join("solo.glparty");
    let returning = home.path().join("solo.glparty");
    let begun = next(&source(), Command::Begin);
    let original = next(
        &begun,
        Command::Finish {
            point: begun.active.unwrap(),
            won: true,
            steps: 137,
        },
    );
    let start = Campaign::migrate(&original, 2).unwrap();
    let mut middle = carry(&start, &outgoing);
    assert_eq!(middle.old_route().unwrap(), original);

    let mut exchange = Exchange::default();
    let confirm = preview(&mut exchange, &mut middle, "Склад", "solo");
    exchange.apply(&mut middle.party, "solo", &confirm).unwrap();
    let expected = next(
        &original,
        Command::Equip(original.inventory.storage()[0].id()),
    );
    let end = carry(&middle, &returning);
    let resumed = end.old_route().unwrap();
    assert_eq!(resumed, expected);
    let point = original.active.unwrap();
    let advanced = next(
        &resumed,
        Command::Finish {
            point,
            won: true,
            steps: 83,
        },
    );
    assert_eq!(
        advanced.active,
        Some(Checkpoint {
            attempt: point.attempt,
            encounter: point.encounter + 1,
            completed_steps: 137 + 83,
        })
    );
    assert_eq!(
        transfer::preview_squad(&outgoing, 5)
            .unwrap()
            .old_route()
            .unwrap(),
        original
    );
}
