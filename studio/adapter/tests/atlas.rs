use guild_studio::{session::Session, store::Store, wire};
use guild_systems::campaign::{Command, State};
use serde_json::{Value, json};
use std::fs;
use tempfile::{TempDir, tempdir};

fn open() -> (TempDir, Session) {
    let dir = tempdir().unwrap();
    let session = Session::open(dir.path()).unwrap();
    (dir, session)
}
fn call(s: &mut Session, req: Value) -> Value {
    let reply = s.request(req);
    assert_eq!(reply["ok"], true, "{}", reply["error"]);
    reply
}
fn start(s: &mut Session, route: usize) -> Value {
    let map = call(s, json!({"op":"map"}));
    let choice = &map["view"]["routes"][route];
    assert_eq!(choice["unlocked"], true);
    let mut reply = call(s, json!({"op":"depart","key":choice["key"]}));
    reply["offer"] = choice["loot"].clone();
    reply
}
fn complete(s: &mut Session, mut fight: Value, speed: u8) -> Value {
    let table = fight["offer"].clone();
    for _ in 0..3 {
        if fight["page"] != "fight" {
            break;
        }
        assert!(s.set_auto(true));
        for _ in 0..3000 {
            if s.pulse(speed).unwrap()["finished"] == true {
                break;
            }
        }
        let key = fight["key"].clone();
        fight = call(s, json!({"op":"finish","key":key}));
        assert_eq!(s.request(json!({"op":"finish","key":key}))["ok"], false);
    }
    assert_eq!(fight["page"], "receipt");
    if fight["view"]["won"] == true {
        let v = &fight["view"];
        assert!(table.as_array().unwrap().iter().any(|offer| {
            offer["name"] == v["title"]
                && offer["color"] == v["color"]
                && offer["shape"] == v["shape"]
                && offer["percent"].as_u64().unwrap() > 0
                && v["description"]
                    .as_str()
                    .unwrap()
                    .starts_with(offer["stat"].as_str().unwrap())
        }));
    }
    fight
}
fn win(s: &mut Session, route: usize) -> Value {
    let fight = start(s, route);
    let v = complete(s, fight, 4);
    assert_eq!(v["view"]["won"], true);
    v
}

#[test]
fn просмотр_закрытый_путь_и_чужой_ключ_не_должны_менять_запись() {
    let (dir, mut s) = open();
    let file = dir.path().join("studio-current.bin");
    let bytes = fs::read(&file).unwrap();
    let old = call(&mut s, json!({"op":"map"}));
    let map = call(&mut s, json!({"op":"map"}));
    let routes = &map["view"]["routes"];
    let valid = routes[0]["key"].as_str().unwrap();
    for key in [
        valid.replace("depart:0", "depart:1"),
        valid.replace("depart:0", "depart:2"),
        old["view"]["routes"][0]["key"]
            .as_str()
            .unwrap()
            .to_string(),
        format!("{valid}0"),
    ] {
        assert_eq!(s.request(json!({"op":"depart","key":key}))["ok"], false);
    }
    assert_eq!(routes[1]["loot"], json!([]));
    assert_eq!(routes[2]["key"], "");
    assert_eq!(fs::read(file).unwrap(), bytes);
    assert!(!dir.path().join("studio-backup.bin").exists());
}

#[test]
fn после_победы_должна_остаться_независимая_копия_прежней_версии() {
    let (dir, mut s) = open();
    let before = fs::read(dir.path().join("studio-current.bin")).unwrap();
    win(&mut s, 0);
    win(&mut s, 0);
    let path = dir.path().join("studio-before-atlas.glstudio");
    assert_eq!(before, fs::read(&path).unwrap());
    assert_eq!(
        guild_studio::transfer::preview(&path).unwrap().0,
        wire::decode(&before).unwrap()
    );
}

#[test]
fn при_занятом_имени_архива_игра_не_должна_стереть_исходник() {
    let (dir, mut s) = open();
    let current = dir.path().join("studio-current.bin");
    let original = fs::read(&current).unwrap();
    let protected = dir.path().join("studio-before-atlas.glstudio");
    fs::write(&protected, b"other").unwrap();
    assert_eq!(s.request(json!({"op":"begin"}))["ok"], false);
    assert_eq!(fs::read(protected).unwrap(), b"other");
    assert_eq!(fs::read(current).unwrap(), original);
}

#[test]
fn шесть_гарантий_должны_смениться_таблицей_и_все_выдачи_должны_совпасть_с_анонсом() {
    let (_dir, mut s) = open();
    for count in 0..9 {
        let fight = start(&mut s, 0);
        let loot = fight["offer"].as_array().unwrap();
        assert_eq!(loot.len(), if count < 6 { 1 } else { 6 });
        assert_eq!(
            loot.iter()
                .map(|row| row["percent"].as_u64().unwrap())
                .sum::<u64>(),
            100
        );
        let v = complete(&mut s, fight, 4);
        assert_eq!(v["home"]["wins"], (count + 1).to_string());
    }
}

fn prepare(s: &mut Session) {
    win(s, 0);
    let gear = call(s, json!({"op":"gear"}));
    let id = gear["view"]["focus_id"].clone();
    let item = gear["view"]["slots"][0]["items"]
        .as_array()
        .unwrap()
        .iter()
        .find(|row| row["id"] == id)
        .unwrap();
    call(s, json!({"op":"equip","key":item["key"]}));
    call(s, json!({"op":"home"}));
}

#[test]
fn одинаковая_попытка_должна_дать_ту_же_вещь_при_повторном_входе_и_другом_темпе() {
    let (dir, mut s) = open();
    prepare(&mut s);
    let fight = start(&mut s, 1);
    let active = Store::open(dir.path()).unwrap().read().unwrap().unwrap();
    let other = tempdir().unwrap();
    Store::open(other.path())
        .unwrap()
        .initialize(&active)
        .unwrap();
    let fast = complete(&mut s, fight, 4);
    assert_eq!(fast["view"]["won"], true);
    let mut reopened = Session::open(other.path()).unwrap();
    let continued = start(&mut reopened, 1);
    assert_eq!(continued["home"]["revision"], active.revision.to_string());
    let slow = complete(&mut reopened, continued, 1);
    assert_eq!(fast, slow);
    assert_eq!(slow["home"]["gold"], "12");
    assert_eq!(slow["view"]["experience"], "+40 опыта");
    assert_eq!(
        call(&mut reopened, json!({"op":"map"}))["view"]["routes"][2]["unlocked"],
        true
    );
}

#[test]
fn поражение_на_втором_маршруте_не_должно_открыть_третий_или_начислить_награду() {
    let (_dir, mut s) = open();
    win(&mut s, 0);
    let fight = start(&mut s, 1);
    let finish = complete(&mut s, fight, 4);
    assert_eq!(finish["view"]["won"], false);
    assert_eq!(finish["home"]["gold"], "5");
    assert_eq!(finish["home"]["wins"], "1");
    let map = call(&mut s, json!({"op":"map"}));
    assert_eq!(map["view"]["routes"][2]["unlocked"], false);
    assert_eq!(map["view"]["routes"][1]["best"], "—");
    assert_eq!(map["view"]["routes"][0]["unlocked"], true);
}

#[test]
fn активный_маршрут_нельзя_подменить_через_другую_карточку() {
    let (dir, mut s) = open();
    prepare(&mut s);
    start(&mut s, 1);
    call(&mut s, json!({"op":"home"}));
    let map = call(&mut s, json!({"op":"map"}));
    assert_eq!(map["view"]["routes"][0]["key"], "");
    let key = map["view"]["routes"][1]["key"]
        .as_str()
        .unwrap()
        .replace("route:1", "route:0");
    assert_eq!(s.request(json!({"op":"depart","key":key}))["ok"], false);
    let file = Store::open(dir.path()).unwrap().read().unwrap().unwrap();
    assert_eq!(file.trails.current, 1);
    assert!(file.apply(file.revision, Command::Depart(0)).is_err());
    assert!(
        file.apply(file.revision, Command::Depart(1))
            .unwrap()
            .is_none()
    );
}

#[test]
fn неверная_история_не_должна_открывать_пути_или_подменять_итог() {
    let mut initial = State::new(std::num::NonZeroU128::MIN, "test", "Тест", "Имя").unwrap();
    for id in [1, 2, 3, 255] {
        assert!(initial.apply(1, Command::Depart(id)).is_err());
        initial.trails.current = id;
        assert!(wire::encode(&initial).is_err());
        initial.trails.current = 0;
    }
    initial.trails.history.wins.insert(
        guild_systems::grants::CURRENT.latest(0, 0).unwrap(),
        u64::MAX,
    );
    assert!(wire::encode(&initial).is_err());
}

#[cfg(feature = "prototypes")]
#[test]
fn пробный_отряд_должен_сохранить_счётчики_и_последний_маршрут() {
    let (dir, mut s) = open();
    prepare(&mut s);
    win(&mut s, 1);
    let base = Store::open(dir.path()).unwrap().read().unwrap().unwrap();
    let group = wire::squad::Campaign::migrate(&base, 2).unwrap();
    let copy = wire::squad::Campaign::decode(&group.encode().unwrap(), 3).unwrap();
    assert_eq!(copy.solo().unwrap().trails, base.trails);
}
