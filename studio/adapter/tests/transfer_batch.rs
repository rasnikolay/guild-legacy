//! Для окна локальной проверки. Каждый тест создаёт свой пустой каталог.
//! Данные заданы здесь, от установленной игры и образцов на диске не зависят.
use guild_studio::{library::Library, session::Session, store::Store, wire};
use guild_systems::{
    campaign::{Command, ENCOUNTERS, Error, State},
    growth::PersonalChoice,
    tempo::{Defaults, Speed},
    treasury::Amount,
};
use serde_json::{Value, json};
use sha2::{Digest, Sha256};
use std::{
    fs::{self, File},
    num::NonZeroU128,
};

fn v6() -> Vec<u8> {
    // Порядок полей входит в контрольную сумму. Исходная запись не зависит
    // от сериализатора новой версии. Опыт получен до появления истории побед.
    let body = concat!(
        r#"{"id":"41","story":"test","guild":"A","founder":"B","revision":8,"#,
        r#""funds":[0,0,0],"growth":[400,"Attack"],"counter":"2","#,
        r#""gear":[[1,9]],"storage":[[2,8]],"route":[null,null],"#,
        r#""tempo":[2,4],"grants":[[],null,null]}"#
    );
    let checksum = Sha256::digest(body.as_bytes());
    format!(r#"{{"kind":"guild-r02-lab","format":6,"body":{body},"checksum":"{checksum:x}"}}"#)
        .into_bytes()
}

fn view(s: &mut Session, request: Value, page: &str) -> Value {
    let reply = s.request(request);
    assert_eq!(reply["ok"], true, "{}", reply["error"]);
    assert_eq!(reply["page"], page);
    reply["view"].clone()
}

#[test]
fn первая_запись_после_переноса_должна_оставить_темп_и_личный_выбор_в_своём_слоте() {
    let dir = tempfile::tempdir().unwrap();
    let root = dir.path();
    let bytes = v6();
    let old = wire::decode(&bytes).unwrap();
    fs::write(root.join("studio-current.bin"), &bytes).unwrap();
    let library = Library::open(root).unwrap();
    let first = library.selected().unwrap();
    let store = library.slot(&first).unwrap();
    let other = State::new(NonZeroU128::MIN, "test", "В", "Г").unwrap();
    let second = library.insert(&other).unwrap();

    let mut session = Session::open(root).unwrap();
    let progress = view(&mut session, json!({"op":"progress"}), "progress");
    assert_eq!(progress["experience"], "400");
    assert_eq!(old.progress.choice(), Some(PersonalChoice::Attack));
    let health = progress["options"]
        .as_array()
        .unwrap()
        .iter()
        .find(|row| row["enabled"] == true)
        .unwrap();
    assert_eq!(fs::read(root.join("studio-current.bin")).unwrap(), bytes);
    view(
        &mut session,
        json!({"op":"choose","key":health["key"]}),
        "progress",
    );
    drop(session);
    let chosen = store.read().unwrap().unwrap();
    assert_eq!(chosen.revision, old.revision + 1);
    assert_eq!(chosen.progress.choice(), Some(PersonalChoice::Health));
    assert_eq!(store.backup().unwrap(), Some(old.clone()));

    let mut session = Session::open(root).unwrap();
    let map = view(&mut session, json!({"op":"map"}), "map");
    assert_eq!(map["tempo"]["new_speed"], 2);
    assert_eq!(map["tempo"]["cleared_speed"], 4);
    view(
        &mut session,
        json!({"op":"set_tempo","key":map["tempo"]["key"],"new_speed":4,"cleared_speed":1}),
        "map",
    );
    drop(session);
    library.select(&second).unwrap();
    let mut session = Session::open(root).unwrap();
    let settings = view(&mut session, json!({"op":"map"}), "map");
    assert_eq!(settings["tempo"]["new_speed"], 1);
    assert_eq!(settings["tempo"]["cleared_speed"], 2);
    drop(session);
    assert_eq!(library.slot(&second).unwrap().read().unwrap(), Some(other));
    library.select(&first).unwrap();
    let mut session = Session::open(root).unwrap();
    let shown = view(&mut session, json!({"op":"progress"}), "progress");
    assert_eq!(shown["current"], health["effect"]);
    let saved = store.read().unwrap().unwrap();
    assert_eq!(
        saved.trails.defaults,
        Defaults {
            new: Speed::Quad,
            cleared: Speed::Normal
        }
    );
    assert_eq!(saved.progress, chosen.progress);
    assert_eq!(saved.revision, old.revision + 2);
    assert_eq!(saved.treasury, old.treasury);
    assert_eq!(saved.inventory, old.inventory);
    assert_eq!(store.backup().unwrap(), Some(chosen));
    assert_eq!(
        fs::read(root.join("studio-before-catalogue.glstudio")).unwrap(),
        bytes
    );
}

fn finish(s: &State) -> Command {
    Command::Finish {
        point: s.active.unwrap(),
        won: true,
        steps: 97,
    }
}

fn apply(s: &State, c: Command) -> State {
    s.apply(s.revision, c).unwrap().unwrap()
}

#[test]
fn отказ_записи_последнего_зала_должен_оставить_одну_выдачу_после_восстановления() {
    let dir = tempfile::tempdir().unwrap();
    let root = dir.path();
    let store = Store::open(root).unwrap();
    let initial = State::new(NonZeroU128::MIN, "test", "А", "Б").unwrap();
    let mut point = apply(&initial, Command::Begin);
    for _ in 1..ENCOUNTERS {
        point = apply(&point, finish(&point));
    }
    store.initialize(&point).unwrap();
    let command = finish(&point);
    let draft = apply(&point, command.clone());
    // Блокировку держим лишь на попытке записи. Повтор идёт от заново
    // прочитанной точки, без публикации оставшегося в памяти черновика.
    let lock = File::options()
        .read(true)
        .write(true)
        .open(root.join("studio-write.lock"))
        .unwrap();
    lock.try_lock().unwrap();
    assert!(store.commit(&point, &draft).is_err());
    drop(lock);
    let reopened = Store::open(root).unwrap();
    let base = reopened.read().unwrap().unwrap();
    assert_eq!(base, point);
    assert_eq!(reopened.backup().unwrap(), None);
    let next = apply(&base, command.clone());
    assert_eq!(next, draft);
    reopened.commit(&base, &next).unwrap();

    // Успех записи устанавливаем чтением, как при потере ответа.
    let saved = Store::open(root).unwrap().read().unwrap().unwrap();
    assert_eq!(saved.revision, point.revision + 1);
    assert_eq!(saved.progress.total_experience(), 25);
    assert_eq!(saved.treasury.balance(), Amount { gold: 5, metal: 2 });
    assert_eq!(saved.inventory.storage().len(), 1);
    let reward = saved.last.unwrap().reward.unwrap();
    assert_eq!(saved.inventory.storage()[0].issued(), reward);
    assert_eq!(
        saved.apply(saved.revision, command),
        Err(Error::StaleResult)
    );
    assert!(reopened.commit(&base, &next).is_err());
    let mut session = Session::open(root).unwrap();
    let receipt = view(&mut session, json!({"op":"receipt"}), "receipt");
    assert_eq!(receipt["find_id"], reward.id.get().to_string());
    assert_eq!(reopened.read().unwrap(), Some(saved));
    assert_eq!(reopened.backup().unwrap(), Some(point));
}
