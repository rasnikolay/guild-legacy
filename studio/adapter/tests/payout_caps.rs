use guild_studio::{session::Session, store::Store};
use guild_systems::{
    campaign::{Command, ENCOUNTERS, EXPERIENCE, FOUNDER, State},
    growth::PersonalProgress,
    ids::{HeroId, ItemId},
    inventory::Inventory,
    roster::company::Change,
};
use serde_json::{Value, json};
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

    let reply = refused(&dir, |_| json!({"op":"begin"}));
    assert_eq!(reply["page"], "home");
    assert_eq!(reply["home"]["room"], 0);
    assert_eq!(reply["home"]["revision"], pinned.revision.to_string());
    reply["error"]
        .as_str()
        .expect("Нужна причина отказа")
        .to_lowercase()
}

fn refused(dir: &TempDir, prepare: impl FnOnce(&mut Session) -> Value) -> Value {
    let current = dir.path().join("studio-current.bin");
    let backup = dir.path().join("studio-backup.bin");
    let before = fs::read(&current).unwrap();
    let previous = fs::read(&backup).unwrap();
    let mut session = Session::open(dir.path()).unwrap();
    let command = prepare(&mut session);
    let reply = session.request(command);

    assert_eq!(
        reply["ok"], false,
        "Начало должно быть отклонено до записи первой точки"
    );
    // Без наблюдаемой арены опрос возвращает пустой кадр. Фоновый
    // поход проверяем отдельно по состоянию двора после физического шага.
    assert_eq!(session.pulse(0).unwrap(), json!({}));
    assert_eq!(session.pulse(1).unwrap(), json!({}));
    let home = session.request(json!({"op":"home"}));
    assert_eq!(home["ok"], true);
    assert_eq!(home["home"]["runs"], json!([]));
    assert_eq!(home["home"]["room"], 0);
    let reopened = Session::open(dir.path())
        .unwrap()
        .request(json!({"op":"home"}));
    assert_eq!(reopened["home"], home["home"]);
    assert!(
        fs::read(current).unwrap() == before,
        "Изменилась основная запись"
    );
    assert!(fs::read(backup).unwrap() == previous, "Изменился резерв");
    reply
}

#[test]
fn начало_должно_объяснить_отказ_если_не_поместится_опыт() {
    let error = refused_begin(u64::MAX - EXPERIENCE + 1, 1);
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

fn win(session: &mut Session, command: Value) {
    let mut reply = session.request(command);
    assert_eq!(reply["ok"], true, "{}", reply["error"]);
    for room in 1..=ENCOUNTERS {
        assert_eq!(reply["page"], "fight");
        assert_eq!(reply["home"]["room"], room);
        assert!(
            (0..1800).any(|_| {
                let frame = session.pulse(1).unwrap();
                assert_eq!(frame["finished"], frame["settle"] == true);
                frame["finished"] == true
            }),
            "Встреча {room} не завершилась"
        );
        let ack = session.request(json!({"op":"settle"}));
        assert_eq!(ack["ok"], true, "{}", ack["error"]);
        assert_eq!(ack["page"], "run_ack");
        reply = session.request(json!({"op":"finish","key":reply["key"]}));
        assert_eq!(reply["ok"], true, "{}", reply["error"]);
    }
    assert_eq!(reply["page"], "receipt");
    assert_eq!(reply["view"]["won"], true);
}

#[test]
fn вылазка_должна_сохранить_итог_если_помещается_ровно_одна_награда() {
    let (dir, store) = setup(u64::MAX - EXPERIENCE, u128::MAX - 1);
    let mut session = Session::open(dir.path()).unwrap();
    win(&mut session, json!({"op":"begin"}));
    let saved = store.read().unwrap().unwrap();
    assert!(saved.active.is_none());
    assert_eq!(saved.progress.total_experience(), u64::MAX);
    assert_eq!(saved.inventory.last_item_id().get(), u128::MAX);
    let reward = saved.last.unwrap().reward.unwrap();
    assert_eq!(reward.id.get(), u128::MAX);
    assert_eq!(saved.inventory.item(reward.id).unwrap().issued(), reward);
    drop(session);
    refused(&dir, |_| json!({"op":"begin"}));
    assert_eq!(store.read().unwrap(), Some(saved));
}

fn team(xp: u64) -> (TempDir, Store) {
    let (dir, store) = setup(xp, 1);
    let initial = store.read().unwrap().unwrap();
    let join = Command::Company(Change::Join(HeroId::new(2).unwrap()));
    let joined = initial.apply(initial.revision, join).unwrap().unwrap();
    store.commit(&initial, &joined).unwrap();
    (dir, store)
}

fn depart(session: &mut Session) -> Value {
    let map = session.request(json!({"op":"map"}));
    assert_eq!(map["page"], "map");
    let key = &map["view"]["routes"][0]["key"];
    // Проверка опыта второго участника идёт после успешной проверки первого.
    json!({"op":"depart","key":key,"slots":["2","1","","",""]})
}

#[test]
fn предел_опыта_второго_участника_должен_остановить_весь_отряд_с_причиной() {
    let (dir, store) = team(u64::MAX - EXPERIENCE + 1);
    let before = store.read().unwrap().unwrap();
    let reply = refused(&dir, depart);
    assert_eq!(store.read().unwrap(), Some(before));
    assert!(
        reply["error"].as_str().unwrap().contains("опыт"),
        "{}",
        reply["error"]
    );
}

#[test]
fn оба_участника_должны_получить_опыт_если_награда_помещается_ровно_до_предела() {
    let (dir, store) = team(u64::MAX - EXPERIENCE);
    let mut session = Session::open(dir.path()).unwrap();
    let command = depart(&mut session);
    win(&mut session, command);
    let saved = store.read().unwrap().unwrap();
    assert_eq!(saved.progress.total_experience(), u64::MAX);
    let companion = &saved.trails.company.companions[0];
    assert_eq!(companion.progress.total_experience(), EXPERIENCE);
    assert_eq!(saved.treasury.wins(), 1);
}
