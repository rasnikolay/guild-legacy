use guild_studio::session::Session;
use guild_systems::campaign::ENCOUNTERS;
use serde_json::{Value, json};
use sha2::{Digest, Sha256};
use tempfile::{TempDir, tempdir};

const COUNT: usize = 120;
const FIRST_ID: u64 = i64::MAX as u64 + 1;

fn request(s: &mut Session, command: Value, page: &str) -> Value {
    let reply = s.request(command);
    assert_eq!(reply["ok"], true, "{}", reply["error"]);
    assert_eq!(reply["page"], page);
    reply
}

fn import_v2() -> (TempDir, Session) {
    // В v2 порядок полей входит в контрольную сумму. Соседние ID различаются
    // на единицу и не должны округляться по пути до карточки и обратно.
    let identity = format!(
        r#"{{"campaign_id":"00000000000000000000000000000001","story":"test","guild":"Тест","revision":{}}}"#,
        i64::MAX
    );
    let equipped = format!(r#"{{"id":{},"damage":9}}"#, u64::MAX);
    let storage = (0..COUNT)
        .map(|index| format!(r#"{{"id":{},"damage":5}}"#, FIRST_ID + index as u64))
        .collect::<Vec<_>>()
        .join(",");
    let body = format!(
        r#"{{"identity":{identity},"equipped":{equipped},"storage":[{storage}],"experience":0}}"#
    );
    let checksum = Sha256::digest(body.as_bytes());
    let file =
        format!(r#"{{"kind":"guild-legacy","format":2,"body":{body},"checksum":"{checksum:x}"}}"#);
    let dir = tempdir().unwrap();
    let path = dir.path().join("test.glsave");
    std::fs::write(&path, file).unwrap();
    let mut s = Session::open(dir.path()).unwrap();
    request(&mut s, json!({"op":"saves"}), "saves");
    let preview = request(&mut s, json!({"op":"preview","path":path}), "saves");
    let key = &preview["view"]["preview"]["key"];
    request(&mut s, json!({"op":"confirm_copy","key":key}), "home");
    (dir, s)
}

fn gear(s: &mut Session) -> Value {
    request(s, json!({"op":"gear"}), "gear")
}

fn select(s: &mut Session, index: usize) -> Value {
    let reply = request(s, json!({"op":"stock_page","slot":0,"index":index}), "gear");
    assert_eq!(reply["view"]["page_slot"], 0);
    assert_eq!(reply["view"]["page_index"], index);
    reply
}

fn row(reply: &Value, index: usize) -> &Value {
    let slot = &reply["view"]["slots"][0];
    let start = slot["start"].as_u64().unwrap() as usize;
    slot["items"]
        .get(index - start)
        .expect("Строка вне страницы")
}

fn focused<'a>(reply: &'a Value, index: usize, id: &str) -> &'a Value {
    assert_eq!(reply["view"]["focus_id"], id);
    let item = row(reply, index);
    assert_eq!(item["id"], id);
    item
}

fn win(s: &mut Session) -> Value {
    let mut fight = request(s, json!({"op":"begin"}), "fight");
    for room in 1..=ENCOUNTERS {
        assert!((0..1800).any(|_| {
            let frame = s.pulse(4).unwrap();
            if frame["settle"] == true {
                request(s, json!({"op":"settle"}), "run_ack");
            }
            frame["finished"] == true
        }));
        let next = if room == ENCOUNTERS {
            "receipt"
        } else {
            "fight"
        };
        fight = request(s, json!({"op":"finish","key":fight["key"]}), next);
    }
    assert_eq!(fight["view"]["won"], true);
    gear(s)
}

#[test]
fn склад_v2_должен_сохранить_обмен_и_закрепление_при_повторном_выборе_дальней_строки() {
    let (dir, mut s) = import_v2();
    let first = gear(&mut s);
    let middle = select(&mut s, 67);
    assert_eq!(row(&middle, 67)["id"], (FIRST_ID + 67).to_string());
    let last = select(&mut s, 113);
    let start = |reply: &Value| reply["view"]["slots"][0]["start"].as_u64().unwrap();
    assert!(start(&first) < start(&middle) && start(&middle) < start(&last));
    let id = (FIRST_ID + 113).to_string();
    let item = row(&last, 113);
    assert_eq!(item["id"], id);
    let pinned = request(
        &mut s,
        json!({"op":"pin","key":item["key"],"pinned":true}),
        "gear",
    );
    assert_eq!(
        pinned["home"]["revision"],
        (i64::MAX as u64 + 1).to_string()
    );
    let chosen = focused(&pinned, 113, &id);
    assert_eq!(chosen["pinned"], true);
    let worn = request(&mut s, json!({"op":"equip","key":chosen["key"]}), "gear");
    assert_eq!(worn["view"]["focus_id"], id);
    assert_eq!(worn["view"]["slots"][0]["worn"]["id"], id);

    // При обмене с соседом закрепление должно переместиться вместе с вещью.
    let back = select(&mut s, 114);
    assert_eq!(row(&back, 113)["id"], u64::MAX.to_string());
    let neighbor = row(&back, 114);
    request(&mut s, json!({"op":"equip","key":neighbor["key"]}), "gear");
    drop(s);

    let mut resumed = Session::open(dir.path()).unwrap();
    gear(&mut resumed);
    let saved = select(&mut resumed, 114);
    assert_eq!(saved["view"]["slots"][0]["worn"]["id"], neighbor["id"]);
    let restored = row(&saved, 114);
    assert_eq!(restored["id"], id);
    assert_eq!(restored["pinned"], true);
    let trial = request(
        &mut resumed,
        json!({"op":"trial","key":restored["key"]}),
        "trial",
    );
    assert_eq!(trial["view"]["candidate_id"], id);
    focused(&gear(&mut resumed), 114, &id);
}

#[test]
fn склад_v2_должен_вернуться_к_новой_вещи_после_победы_и_заточки() {
    let (_dir, mut s) = import_v2();
    let reward = win(&mut s);
    let id = (u128::from(u64::MAX) + 1).to_string();
    let item = focused(&reward, COUNT, &id);
    let offer = request(&mut s, json!({"op":"forge","key":item["key"]}), "forge");
    let token = &offer["view"]["sharpen"]["token"];
    request(&mut s, json!({"op":"confirm","key":token}), "forge");
    let back = gear(&mut s);
    assert_eq!(focused(&back, COUNT, &id)["rank"], "+1");
}

#[test]
fn склад_не_должен_принимать_ключ_вещи_с_другой_страницы() {
    let (_dir, mut s) = import_v2();
    let first = gear(&mut s);
    let hidden = row(&first, 0);
    let last = select(&mut s, 113);
    let visible = row(&last, 113);
    // Даже с префиксом текущего экрана нельзя выбрать отсутствующую на нём вещь.
    let (prefix, _) = visible["key"].as_str().unwrap().rsplit_once(':').unwrap();
    let forged = format!("{prefix}:{}", hidden["id"].as_str().unwrap());
    for key in [forged.as_str(), hidden["key"].as_str().unwrap()] {
        assert_eq!(s.request(json!({"op":"equip","key":key}))["ok"], false);
    }
    let unchanged = select(&mut s, 0);
    assert_eq!(unchanged["home"], first["home"]);
    assert_eq!(row(&unchanged, 0)["id"], hidden["id"]);
}

#[test]
fn ключ_другого_сеанса_не_должен_работать_для_той_же_строки_и_ревизии() {
    let (dir, mut s) = import_v2();
    gear(&mut s);
    let first = select(&mut s, 113);
    let mut other = Session::open(dir.path()).unwrap();
    gear(&mut other);
    let second = select(&mut other, 113);
    assert_eq!(first["home"]["revision"], second["home"]["revision"]);
    assert_eq!(row(&first, 113)["id"], row(&second, 113)["id"]);
    let foreign = &row(&first, 113)["key"];
    assert_eq!(
        other.request(json!({"op":"equip","key":foreign}))["ok"],
        false
    );
    let after = select(&mut other, 113);
    assert_eq!(after["home"], second["home"]);
    assert_eq!(row(&after, 113)["id"], row(&second, 113)["id"]);
}

#[test]
fn повтор_после_разбора_не_должен_затронуть_соседнюю_вещь_или_снова_начислить_металл() {
    let (_dir, mut s) = import_v2();
    let stock = win(&mut s);
    let item = row(&stock, 113);
    let next = row(&stock, 114);
    let offer = request(&mut s, json!({"op":"forge","key":item["key"]}), "forge");
    let confirm = json!({"op":"confirm","key":offer["view"]["salvage"]["token"]});
    let removed = request(&mut s, confirm.clone(), "gear");
    assert_eq!(removed["view"]["slots"][0]["total"], COUNT);
    assert_eq!(s.request(confirm)["ok"], false);
    let current = select(&mut s, 113);
    assert_eq!(current["home"], removed["home"]);
    assert_eq!(row(&current, 113)["id"], next["id"]);
    assert_eq!(
        s.request(json!({"op":"forge","key":item["key"]}))["ok"],
        false
    );
    let after = select(&mut s, 113);
    assert_eq!(after["home"], removed["home"]);
    assert_eq!(row(&after, 113)["id"], next["id"]);
}
