use guild_studio::session::Session;
use guild_systems::campaign::ENCOUNTERS;
use serde_json::{Value, json};
use sha2::{Digest, Sha256};
use tempfile::{TempDir, tempdir};

fn request(s: &mut Session, command: Value) -> Value {
    let reply = s.request(command);
    assert_eq!(reply["ok"], true, "{}", reply["error"]);
    reply
}

fn page(s: &mut Session, op: &str) -> Value {
    request(s, json!({"op":op}))
}

fn apply(s: &mut Session, op: &str, key: &Value) -> Value {
    request(s, json!({"op":op,"key":key}))
}

// Порядок полей входит в контрольную сумму старых форматов.
fn import(version: u8, body: &str) -> (TempDir, Session) {
    let dir = tempdir().unwrap();
    let path = dir.path().join("test.glsave");
    let checksum = Sha256::digest(body.as_bytes());
    let file = format!(
        r#"{{"kind":"guild-legacy","format":{version},"body":{body},"checksum":"{checksum:x}"}}"#
    );
    std::fs::write(&path, file).unwrap();
    let mut s = Session::open(dir.path()).unwrap();
    page(&mut s, "saves");
    let preview = request(&mut s, json!({"op":"preview","path":path}));
    let copy = apply(&mut s, "confirm_copy", &preview["view"]["preview"]["key"]);
    assert_eq!(copy["page"], "home");
    (dir, s)
}

fn expedition(s: &mut Session) -> Value {
    page(s, "home");
    let mut reply = page(s, "begin");
    for room in 1..=ENCOUNTERS {
        assert_eq!(reply["home"]["room"], room);
        assert!(
            (0..1800).any(|_| s.pulse(1).unwrap()["finished"] == true),
            "Встреча {room} не завершилась"
        );
        assert_eq!(page(s, "settle")["page"], "run_ack");
        reply = apply(s, "finish", &reply["key"]);
        if reply["page"] == "receipt" {
            return reply;
        }
    }
    panic!("Нет итога вылазки")
}

fn win_and_get_reward_id(s: &mut Session) -> String {
    assert_eq!(expedition(s)["view"]["won"], true);
    page(s, "gear")["view"]["focus_id"]
        .as_str()
        .unwrap()
        .to_owned()
}

fn blade(s: &mut Session, id: &str) -> Value {
    let gear = page(s, "gear");
    let slot = &gear["view"]["slots"][0];
    slot["items"]
        .as_array()
        .unwrap()
        .iter()
        .chain([&slot["worn"]])
        .find(|item| item["id"] == id)
        .unwrap_or_else(|| panic!("Нет клинка {id}"))
        .clone()
}

fn equip(s: &mut Session, id: &str) -> Value {
    let item = blade(s, id);
    assert_eq!(item["can_equip"], true);
    apply(s, "equip", &item["key"])
}

fn forge(s: &mut Session, id: &str, action: &str) {
    let item = blade(s, id);
    let offer = apply(s, "forge", &item["key"]);
    let operation = &offer["view"][action];
    assert_eq!(operation["allowed"], true, "{}", operation["reason"]);
    apply(s, "confirm", &operation["token"]);
}

const ATTACK: usize = 0;
const HEALTH: usize = 1;

fn choose(s: &mut Session, index: usize) -> Value {
    let progress = page(s, "progress");
    apply(s, "choose", &progress["view"]["options"][index]["key"])
}

#[test]
fn герой_v2_должен_сохранить_возможность_победы_после_смены_бонуса() {
    let (_dir, mut s) = import(
        2,
        concat!(
            r#"{"identity":{"campaign_id":"00000000000000000000000000000001","story":"test","guild":"Тест","revision":2},"#,
            r#""equipped":{"id":1,"damage":2},"storage":[{"id":2,"damage":3}],"experience":400}"#
        ),
    );
    // Уровень уже позволяет выбрать атаку, а кузница ещё закрыта.
    let ready = choose(&mut s, ATTACK);
    assert_eq!(ready["home"]["forge"], false);
    assert_eq!(ready["home"]["attack"], "3");
    let reward = win_and_get_reward_id(&mut s);

    // Заточка заменяет прибавку от бонуса. Теперь можно разобрать оба запаса.
    forge(&mut s, "1", "sharpen");
    forge(&mut s, "2", "salvage");
    forge(&mut s, &reward, "salvage");
    let changed = choose(&mut s, HEALTH);
    assert_eq!(changed["home"]["attack"], "3");
    let next = expedition(&mut s);
    assert_eq!(next["view"]["won"], true);
    assert_eq!(next["home"]["wins"], "2");
}

#[test]
fn герой_v3_должен_вернуться_к_победам_с_пустой_казной_после_поражения() {
    let (dir, mut s) = import(
        3,
        concat!(
            r#"{"identity":{"campaign_id":"00000000000000000000000000000002","story":"test","guild":"Тест","revision":8},"#,
            r#""equipped":{"id":5,"damage":5},"storage":[[1,1],[2,1],[3,1],[4,1]],"experience":375,"founder_name":"Рен","#,
            r#""expedition":{"gold":5,"active":null,"last":{"attempt":1,"encounter":3,"steps":1200,"outcome":"victory","#,
            r#""reward":{"gold":5,"experience":25,"weapon":{"id":5,"damage":5}}}}}"#
        ),
    );
    forge(&mut s, "1", "sharpen");
    assert_eq!(page(&mut s, "home")["home"]["level"], "4");
    let reward = win_and_get_reward_id(&mut s);
    assert_eq!(choose(&mut s, ATTACK)["home"]["level"], "5");
    equip(&mut s, "2");
    // Импорт закрепляет исходную экипировку в первом наборе. Заменяем
    // ссылку обычной командой до проверки возможности разбора.
    let gear = page(&mut s, "gear");
    let save = &gear["view"]["loadouts"][0]["save_key"];
    let draft = request(
        &mut s,
        json!({"op":"loadout_preview","key":save,"name":"Запас"}),
    );
    apply(&mut s, "confirm", &draft["view"]["loadout_offer"]["key"]);

    // Две ступени у запасного клинка, одна у надетого. Потрачено 3 + 4 + 3.
    forge(&mut s, "3", "salvage");
    forge(&mut s, "4", "salvage");
    forge(&mut s, "1", "sharpen");
    forge(&mut s, "5", "salvage");
    forge(&mut s, &reward, "salvage");
    forge(&mut s, "2", "sharpen");

    // Атака 3 у героя зависит от бонуса. На складе остался клинок с собственной атакой 3.
    let spare = blade(&mut s, "1");
    let offer = apply(&mut s, "forge", &spare["key"]);
    assert_eq!(offer["home"]["attack"], "3");
    assert_eq!(offer["view"]["salvage"]["allowed"], false);
    choose(&mut s, HEALTH);
    assert_eq!(expedition(&mut s)["view"]["won"], false);
    drop(s);

    let mut s = Session::open(dir.path()).unwrap();
    let saved = page(&mut s, "gear");
    assert_eq!(saved["view"]["slots"][0]["worn"]["id"], "2");
    assert_eq!(saved["home"]["attack"], "2");
    assert_eq!(saved["home"]["gold"], "0");
    assert_eq!(saved["home"]["metal"], "0");
    let ready = equip(&mut s, "1");
    assert_eq!(ready["home"]["attack"], "3");
    let next = expedition(&mut s);
    assert_eq!(next["view"]["won"], true);
    assert_eq!(next["home"]["wins"], "3");
    assert_eq!(next["home"]["gold"], "5");
}
