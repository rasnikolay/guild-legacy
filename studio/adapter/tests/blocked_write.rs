use guild_studio::{session::Session, store::Store};
use guild_systems::{
    campaign::{ENCOUNTERS, State},
    ids::ItemId,
    treasury::Amount,
};
use serde_json::{Value, json};
use std::{
    fs::{self, File},
    path::Path,
};
use tempfile::tempdir;

fn request(session: &mut Session, command: Value, page: &str) -> Value {
    let reply = session.request(command);
    assert_eq!(reply["ok"], true, "{}", reply["error"]);
    assert_eq!(reply["page"], page);
    reply
}

fn win(session: &mut Session) {
    let mut reply = request(session, json!({"op":"begin"}), "fight");
    for room in 1..=ENCOUNTERS {
        assert!((0..1800).any(|_| {
            let frame = session.pulse(1).unwrap();
            assert_eq!(frame["finished"], frame["settle"] == true);
            frame["finished"] == true
        }));
        request(session, json!({"op":"settle"}), "run_ack");
        let page = if room == ENCOUNTERS {
            "receipt"
        } else {
            "fight"
        };
        reply = request(session, json!({"op":"finish","key":reply["key"]}), page);
    }
    assert_eq!(reply["view"]["won"], true);
}

// После ошибки запись читается заново. Сравниваем два двора без временных
// данных последнего боя, которые доступны только в сеансе наблюдения.
fn saved_home(root: &Path) -> Value {
    let mut session = Session::open(root).unwrap();
    request(&mut session, json!({"op":"home"}), "home")["home"].take()
}

fn confirmation(session: &mut Session, id: ItemId, rank: &str, action: &str) -> Value {
    let gear = request(session, json!({"op":"gear"}), "gear");
    let number = id.get().to_string();
    let item = gear["view"]["slots"][0]["items"]
        .as_array()
        .unwrap()
        .iter()
        .find(|item| item["id"] == number)
        .expect("Вещь должна остаться на складе");
    assert_eq!(item["rank"], rank);
    let forge = request(session, json!({"op":"forge","key":item["key"]}), "forge");
    let offer = &forge["view"][action];
    assert_eq!(offer["allowed"], true);
    assert!(offer["token"].is_string());
    json!({"op":"confirm","key":offer["token"]})
}

fn check_disk(store: &Store, current: &State, backup: &State) {
    assert!(
        store.read().unwrap().as_ref() == Some(current),
        "Основная запись не совпала"
    );
    assert!(
        store.backup().unwrap().as_ref() == Some(backup),
        "Резерв не совпал"
    );
}

fn bytes(root: &Path) -> [Vec<u8>; 2] {
    ["studio-current.bin", "studio-backup.bin"].map(|file| fs::read(root.join(file)).unwrap())
}

#[test]
fn прежний_разбор_не_должен_удалить_вещь_после_заточки_в_другом_окне() {
    let dir = tempdir().unwrap();
    let mut first = Session::open(dir.path()).unwrap();
    win(&mut first);
    let store = Store::open(dir.path()).unwrap();
    let before = store.read().unwrap().unwrap();
    let id = before.last.unwrap().reward.unwrap().id;
    let mut second = Session::open(dir.path()).unwrap();
    let salvage = confirmation(&mut second, id, "+0", "salvage");
    let sharpen = confirmation(&mut first, id, "+0", "sharpen");
    let paid = request(&mut first, sharpen, "forge");

    let mut expected = before.clone();
    expected.revision += 1;
    expected.inventory.sharpen(id).unwrap();
    expected.treasury = before.treasury.pay(Amount { gold: 3, metal: 2 }).unwrap();
    assert_eq!(paid["home"]["gold"], "2");
    assert_eq!(paid["home"]["metal"], "0");
    assert_eq!(paid["home"]["revision"], expected.revision.to_string());
    check_disk(&store, &expected, &before);

    let written = bytes(dir.path());
    let conflict = second.request(salvage.clone());
    assert_eq!(conflict["ok"], false);
    assert_eq!(conflict["page"], "home");
    assert_eq!(conflict["home"], saved_home(dir.path()));
    check_disk(&store, &expected, &before);
    // Разбор по-прежнему разрешён, но для изменившейся вещи нужен новый просмотр.
    let fresh = confirmation(&mut second, id, "+1", "salvage");
    assert_ne!(fresh, salvage);
    assert_eq!(second.request(salvage)["ok"], false);
    check_disk(&store, &expected, &before);
    assert!(bytes(dir.path()) == written);
}

#[test]
fn разбор_после_снятия_блокировки_должен_пройти_только_по_новому_подтверждению() {
    let dir = tempdir().unwrap();
    let mut session = Session::open(dir.path()).unwrap();
    win(&mut session);
    let home = saved_home(dir.path());
    let store = Store::open(dir.path()).unwrap();
    let before = store.read().unwrap().unwrap();
    let backup = store.backup().unwrap().unwrap();
    let id = before.last.unwrap().reward.unwrap().id;
    let old = confirmation(&mut session, id, "+0", "salvage");
    let written = bytes(dir.path());

    // Та же блокировка закрывает и контрольное чтение после отказа записи.
    let lock = File::options()
        .read(true)
        .write(true)
        .open(dir.path().join("studio-write.lock"))
        .unwrap();
    lock.try_lock().unwrap();
    let blocked = session.request(old.clone());
    drop(lock);
    assert_eq!(blocked["ok"], false);
    assert_eq!(blocked["page"], "saves");
    assert_eq!(blocked["home"], json!({}));
    assert_eq!(blocked["view"]["requires_selection"], true);
    assert_eq!(blocked["view"]["rows"][0]["valid"], false);
    assert_eq!(blocked["view"]["rows"][0]["current"], false);
    assert_eq!(session.request(old.clone())["ok"], false);
    check_disk(&store, &before, &backup);
    assert!(bytes(dir.path()) == written);

    let menu = request(&mut session, json!({"op":"saves"}), "saves");
    let rows = menu["view"]["rows"].as_array().unwrap();
    assert_eq!(rows.len(), 1);
    assert_eq!(rows[0]["valid"], true);
    let restored = request(
        &mut session,
        json!({"op":"open","key":rows[0]["key"]}),
        "home",
    );
    assert_eq!(restored["home"], home);

    let fresh = confirmation(&mut session, id, "+0", "salvage");
    assert_ne!(fresh, old);
    assert_eq!(session.request(old)["ok"], false);
    check_disk(&store, &before, &backup);
    assert!(bytes(dir.path()) == written);

    let done = request(&mut session, fresh.clone(), "gear");
    let mut expected = before.clone();
    expected.revision += 1;
    expected.inventory.remove_from_storage(id).unwrap();
    expected.last.as_mut().unwrap().salvaged = true;
    expected.treasury = before.treasury.after_salvage(1).unwrap();
    assert_eq!(done["home"]["gold"], "5");
    assert_eq!(done["home"]["metal"], "3");
    assert_eq!(done["home"]["revision"], expected.revision.to_string());
    let remaining = done["view"]["slots"][0]["items"].as_array().unwrap();
    let number = id.get().to_string();
    assert!(remaining.iter().all(|item| item["id"] != number));
    assert_eq!(session.request(fresh)["ok"], false);
    check_disk(&store, &expected, &before);
}
