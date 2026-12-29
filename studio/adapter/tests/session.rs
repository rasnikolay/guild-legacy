use guild_studio::{session::Session, store::Store, worker::Worker};
use guild_systems::{
    campaign::{FOUNDER, State},
    growth::PersonalProgress,
    inventory::Slot,
};
use serde_json::{Value, json};
use std::time::{Duration, Instant};
use tempfile::{TempDir, tempdir};

fn open() -> (TempDir, Session) {
    let dir = tempdir().unwrap();
    let session = Session::open(dir.path()).unwrap();
    (dir, session)
}
fn read(dir: &TempDir) -> State {
    Store::open(dir.path()).unwrap().read().unwrap().unwrap()
}
fn go(s: &mut Session, req: Value) -> Value {
    let v = s.request(req);
    assert_eq!(v["ok"], true, "{}", v["error"]);
    v
}
fn action(s: &mut Session, op: &str) -> Value {
    go(s, json!({"op":op}))
}
fn run_room(s: &mut Session) {
    for _ in 0..1800 {
        if s.pulse(4).unwrap()["finished"] == true {
            assert_eq!(action(s, "settle")["page"], "run_ack");
            return;
        }
    }
    panic!("Встреча не завершилась");
}
fn win(s: &mut Session) -> Value {
    let mut v = action(s, "begin");
    for room in 1..=3 {
        assert_eq!(v["home"]["room"], room);
        run_room(s);
        v = go(s, json!({"op":"finish","key":v["key"]}));
    }
    assert_eq!(v["page"], "receipt");
    assert_eq!(v["view"]["won"], true);
    v
}
fn weapon(s: &mut Session) -> Value {
    action(s, "gear")["view"]["slots"][0]["worn"].take()
}
fn preview(s: &mut Session) -> Value {
    let blade = weapon(s);
    go(s, json!({"op":"forge","key":blade["key"]}))["view"]["sharpen"]["token"].take()
}

#[test]
fn загрузка_должна_восстановить_поменянное_оружие_и_его_вид() {
    let (dir, mut s) = open();
    let stock = action(&mut s, "gear");
    assert_eq!(stock["home"]["equipment"]["wide"], true);
    let key = &stock["view"]["slots"][0]["items"][0]["key"];
    let result = go(&mut s, json!({"op":"equip","key":key}));
    assert_eq!(result["home"]["attack"], "3");
    drop(s);
    let mut next = Session::open(dir.path()).unwrap();
    let worn = weapon(&mut next);
    assert_eq!(worn["id"], "1");
    assert_eq!(worn["wide"], false);
}

#[test]
fn ключ_экрана_не_должен_работать_после_возврата_к_тому_же_предмету() {
    let (dir, mut s) = open();
    let first = weapon(&mut s);
    action(&mut s, "home");
    let second = weapon(&mut s);
    assert_ne!(first["key"], second["key"]);
    let snapshot = read(&dir);
    assert_eq!(
        s.request(json!({"op":"pin","key":first["key"],"pinned":true}))["ok"],
        false
    );
    assert_eq!(snapshot, read(&dir));
}

#[test]
fn сеанс_не_должен_принимать_поддельный_итог_из_окна() {
    let (dir, mut s) = open();
    let fight = action(&mut s, "begin");
    let before = read(&dir);
    assert_eq!(
        s.request(json!({"op":"finish","key":fight["key"],"won":true,"steps":1}))["ok"],
        false
    );
    assert_eq!(
        s.request(json!({"op":"finish","key":fight["key"]}))["ok"],
        false
    );
    assert_eq!(before, read(&dir));
}

#[test]
fn возобновление_не_должно_принять_итог_с_прежним_ключом() {
    let (dir, mut s) = open();
    let old = action(&mut s, "begin");
    let before = read(&dir);
    action(&mut s, "home");
    let current = action(&mut s, "begin");
    assert_ne!(old["key"], current["key"]);
    assert_eq!(read(&dir), before);
    run_room(&mut s);
    let settled = read(&dir);
    assert_eq!(
        s.request(json!({"op":"finish","key":old["key"]}))["ok"],
        false
    );
    assert_eq!(read(&dir), settled);
    go(&mut s, json!({"op":"finish","key":current["key"]}));
    assert_eq!(read(&dir).active.unwrap().encounter, 2);
}

#[test]
fn перезапуск_должен_оставить_подтверждённое_наблюдение_и_второй_зал() {
    let (dir, mut s) = open();
    assert!(
        action(&mut s, "journal")["view"]
            .as_array()
            .unwrap()
            .is_empty()
    );
    action(&mut s, "home");
    let old = action(&mut s, "begin");
    run_room(&mut s);
    go(&mut s, json!({"op":"finish","key":old["key"]}));
    drop(s);
    let before = read(&dir);
    assert!(before.journal.is_some());
    let mut s = Session::open(dir.path()).unwrap();
    assert_eq!(
        action(&mut s, "journal")["view"].as_array().unwrap().len(),
        1
    );
    action(&mut s, "home");
    assert_eq!(action(&mut s, "begin")["home"]["room"], 2);
    assert_eq!(read(&dir), before);
}

#[test]
fn автоматический_бой_не_должен_принимать_ручной_приказ() {
    let (_dir, mut s) = open();
    action(&mut s, "begin");
    let view = s.pulse(0).unwrap();
    let id = view["targets"][1]["id"].as_u64().unwrap() as u32;
    assert!(!s.select(id));
    assert!(!s.strike());
    assert_eq!(s.pulse(0).unwrap(), view);
    assert!(s.pulse(4).unwrap()["tick"].as_u64().unwrap() > 0);
}

#[test]
fn заточка_должна_списать_цену_один_раз_и_сохраниться() {
    let (dir, mut s) = open();
    let end = win(&mut s);
    assert_eq!(end["home"]["gold"], "5");
    let key = preview(&mut s);
    let req = json!({"op":"confirm","key":key});
    let result = go(&mut s, req.clone());
    assert_eq!(result["view"]["confirmed_token"], key);
    assert_eq!(result["home"]["gold"], "2");
    assert_eq!(result["home"]["metal"], "0");
    let snapshot = read(&dir);
    assert_eq!(s.request(req)["ok"], false);
    assert_eq!(snapshot, read(&dir));
    drop(s);
    let mut next = Session::open(dir.path()).unwrap();
    assert_eq!(weapon(&mut next)["rank"], "+1");
}

#[test]
fn кузница_не_должна_принимать_чужой_просмотр_даже_на_той_же_копии() {
    let (dir, mut a) = open();
    win(&mut a);
    let mut b = Session::open(dir.path()).unwrap();
    let from_a = preview(&mut a);
    let from_b = preview(&mut b);
    assert_ne!(from_a, from_b);
    assert_eq!(b.request(json!({"op":"confirm","key":from_a}))["ok"], false);
    go(&mut b, json!({"op":"confirm","key":from_b}));
    assert_eq!(read(&dir).treasury.balance().gold, 2);
}

#[test]
fn устаревшее_окно_должно_перечитать_казну_без_повторного_списания() {
    let (dir, mut s) = open();
    win(&mut s);
    let mut rival = Session::open(dir.path()).unwrap();
    let first = preview(&mut s);
    let stale = preview(&mut rival);
    go(&mut s, json!({"op":"confirm","key":first}));
    let saved = read(&dir);
    let v = rival.request(json!({"op":"confirm","key":stale}));
    assert_eq!(v["ok"], false);
    assert_eq!(v["page"], "home");
    assert_eq!(v["home"]["gold"], "2");
    assert_eq!(saved, read(&dir));
}

#[test]
fn закрепление_должно_исключать_разбор_даже_с_прежним_токеном() {
    let (dir, mut s) = open();
    win(&mut s);
    let old = action(&mut s, "gear");
    let key = &old["view"]["slots"][0]["items"][0]["key"];
    let offer = go(&mut s, json!({"op":"forge","key":key}));
    let token = &offer["view"]["salvage"]["token"];
    assert!(token.is_string());
    let a = action(&mut s, "gear");
    let pin = go(
        &mut s,
        json!({"op":"pin","pinned":true,"key":a["view"]["slots"][0]["items"][0]["key"]}),
    );
    let view = go(
        &mut s,
        json!({"op":"forge","key":pin["view"]["slots"][0]["items"][0]["key"]}),
    );
    assert_eq!(view["view"]["salvage"]["allowed"], false);
    let saved = read(&dir);
    assert_eq!(s.request(json!({"op":"confirm","key":token}))["ok"], false);
    assert_eq!(read(&dir), saved);
}

#[test]
fn домашний_выбор_не_должен_менять_уже_начатую_попытку() {
    let dir = tempdir().unwrap();
    let mut state = State::new(std::num::NonZeroU128::MIN, "test", "Тест", "Рен").unwrap();
    state.progress = PersonalProgress::restore(400, None).unwrap();
    Store::open(dir.path()).unwrap().initialize(&state).unwrap();
    let mut s = Session::open(dir.path()).unwrap();
    let old = action(&mut s, "begin");
    assert_eq!(s.request(json!({"op":"progress"}))["ok"], false);
    action(&mut s, "home");
    let view = action(&mut s, "progress");
    let key = &view["view"]["options"][1]["key"];
    assert!(key.is_string());
    assert_eq!(s.request(json!({"op":"choose","key":key}))["ok"], false);
    action(&mut s, "home");
    let next = action(&mut s, "begin");
    assert_eq!(old["home"]["room"], next["home"]["room"]);
    assert_eq!(next["view"]["hero_max"], old["view"]["hero_max"]);
    assert_eq!(read(&dir).progress.total_experience(), 400);
}

#[test]
fn тренировка_со_складской_вещью_не_должна_менять_владельца() {
    let (dir, mut s) = open();
    let before = read(&dir);
    let gear = action(&mut s, "gear");
    let view = go(
        &mut s,
        json!({"op":"trial","key":gear["view"]["slots"][0]["items"][0]["key"]}),
    );
    assert_eq!(view["view"]["mode"], "candidate");
    assert_eq!(before, read(&dir));
}

fn receive(worker: &mut Worker) -> Value {
    let deadline = Instant::now() + Duration::from_secs(8);
    loop {
        if let Some(text) = worker.poll() {
            return serde_json::from_str(&text).unwrap();
        }
        assert!(Instant::now() < deadline);
        std::thread::yield_now()
    }
}

#[test]
fn поток_должен_завершать_принятую_запись_при_закрытии_окна() {
    let dir = tempdir().unwrap();
    let root = dir.path().join("r02-studio-v4");
    let mut worker = Worker::default();
    assert!(worker.submit(&json!({"op":"init","root":root}).to_string()));
    assert_eq!(receive(&mut worker)["ok"], true);
    assert!(worker.submit(r#"{"op":"gear"}"#));
    let keys = receive(&mut worker);
    let key = &keys["view"]["slots"][0]["items"][0]["key"];
    assert!(worker.submit(&json!({"op":"equip","key":key}).to_string()));
    assert!(worker.current().is_none());
    assert!(!worker.submit(r#"{"op":"home"}"#));
    drop(worker);
    let s = Store::open(&root).unwrap().read().unwrap().unwrap();
    assert_eq!(
        s.inventory
            .equipped(FOUNDER)
            .unwrap()
            .get(Slot::Blade)
            .unwrap()
            .value(),
        3
    );
}

#[test]
fn поток_не_должен_открывать_каталог_обычных_профилей() {
    let dir = tempdir().unwrap();
    let root = dir.path().join("r01-preview");
    let mut worker = Worker::default();
    assert!(worker.submit(&json!({"op":"init","root":root}).to_string()));
    assert_eq!(receive(&mut worker)["ok"], false);
    assert!(!root.exists());
}
