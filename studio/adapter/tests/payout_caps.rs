use guild_studio::{session::Session, store::Store};
use guild_systems::{
    campaign::{Command, ENCOUNTERS, EXPERIENCE, FOUNDER, State},
    growth::PersonalProgress,
    ids::ItemId,
    inventory::Inventory,
};
use serde_json::json;
use std::{fs, num::NonZeroU128};
use tempfile::{TempDir, tempdir};

fn setup(xp: u64, counter: u128) -> (TempDir, Store) {
    let mut state = State::new(NonZeroU128::MIN, "test", "Тест", "Рен").unwrap();
    state.progress = PersonalProgress::restore(xp, None).unwrap();
    let gear = state.inventory.equipped(FOUNDER).unwrap().clone();
    state.inventory =
        Inventory::restore(ItemId::new(counter).unwrap(), [(FOUNDER, gear)], vec![]).unwrap();

    let dir = tempdir().unwrap();
    let store = Store::open(dir.path()).unwrap();
    store.initialize(&state).unwrap();
    assert_eq!(store.read().unwrap(), Some(state));
    (dir, store)
}

fn refused_begin(xp: u64, counter: u128) -> String {
    let (dir, store) = setup(xp, counter);
    // Закрепляем стартовую вещь, чтобы у текущей записи был отличимый резерв.
    let initial = store.read().unwrap().unwrap();
    let blade = initial.inventory.items().next().unwrap().id();
    let pinned = initial
        .apply(initial.revision, Command::Pin(blade, true))
        .unwrap()
        .unwrap();
    store.commit(&initial, &pinned).unwrap();

    let current = dir.path().join("studio-current.bin");
    let backup = dir.path().join("studio-backup.bin");
    let before = fs::read(&current).unwrap();
    let previous = fs::read(&backup).unwrap();
    let mut session = Session::open(dir.path()).unwrap();
    let reply = session.request(json!({"op":"begin"}));

    assert_eq!(
        reply["ok"], false,
        "Начало должно быть отклонено до записи первой точки"
    );
    assert_eq!(reply["page"], "home");
    assert_eq!(reply["home"]["room"], 0);
    assert!(session.pulse(0).is_err());
    assert!(
        fs::read(current).unwrap() == before,
        "Изменилась основная запись"
    );
    assert!(fs::read(backup).unwrap() == previous, "Изменился резерв");
    reply["error"]
        .as_str()
        .expect("Нужна причина отказа")
        .to_lowercase()
}

#[test]
fn начало_должно_объяснить_отказ_если_не_поместится_опыт() {
    let error = refused_begin(u64::MAX - 24, 1);
    assert!(error.contains("опыт"), "Не указана причина отказа: {error}");
}

#[test]
fn начало_должно_объяснить_отказ_если_исчерпаны_номера_вещей() {
    let error = refused_begin(0, u128::MAX);
    assert!(
        (error.contains("вещ") || error.contains("предмет"))
            && (error.contains("номер") || error.contains("предел") || error.contains("выда")),
        "Не объяснено, почему нельзя выдать вещь: {error}"
    );
}

#[test]
fn вылазка_должна_сохранить_итог_если_помещается_ровно_одна_награда() {
    let (dir, store) = setup(u64::MAX - EXPERIENCE, u128::MAX - 1);
    let mut session = Session::open(dir.path()).unwrap();
    let mut reply = session.request(json!({"op":"begin"}));
    assert_eq!(reply["ok"], true, "{}", reply["error"]);
    for room in 1..=ENCOUNTERS {
        assert_eq!(reply["page"], "fight");
        assert_eq!(reply["home"]["room"], room);
        assert!(
            (0..1800).any(|_| session.pulse(4).unwrap()["finished"] == true),
            "Встреча {room} не завершилась"
        );
        reply = session.request(json!({"op":"finish","key":reply["key"]}));
        assert_eq!(reply["ok"], true, "{}", reply["error"]);
    }
    assert_eq!(reply["page"], "receipt");
    assert_eq!(reply["view"]["won"], true);

    let saved = store.read().unwrap().unwrap();
    assert!(saved.active.is_none());
    assert_eq!(saved.progress.total_experience(), u64::MAX);
    assert_eq!(saved.inventory.last_item_id().get(), u128::MAX);
    let reward = saved.last.unwrap().reward.unwrap();
    assert_eq!(reward.id.get(), u128::MAX);
    assert_eq!(saved.inventory.item(reward.id).unwrap().issued(), reward);
}
