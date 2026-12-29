use guild_studio::session::Session;
use serde_json::{Value, json};
use tempfile::{TempDir, tempdir};

fn open_demo() -> (TempDir, Session) {
    // В пустой папке Session сама переносит встроенный equipped-v3.json.
    let dir = tempdir().unwrap();
    let session = Session::open(dir.path()).unwrap();
    (dir, session)
}

fn request(session: &mut Session, command: Value) -> Value {
    let reply = session.request(command);
    assert_eq!(reply["ok"], true, "{}", reply["error"]);
    reply
}

fn action(session: &mut Session, op: &str) -> Value {
    request(session, json!({"op": op}))
}

fn apply(session: &mut Session, op: &str, key: &Value) -> Value {
    request(session, json!({"op": op, "key": key}))
}

fn pulse_until(session: &mut Session, reached: impl Fn(&Value) -> bool) -> Value {
    for _ in 0..1800 {
        let frame = session.pulse(4).unwrap();
        if frame["settle"] == true {
            assert_eq!(action(session, "settle")["page"], "run_ack");
        }
        if reached(&frame) {
            return frame;
        }
        assert_eq!(
            frame["finished"], false,
            "Встреча завершилась раньше ожидания"
        );
    }
    panic!("Превышен лимит шагов встречи");
}

fn win(session: &mut Session) {
    let mut reply = action(session, "begin");
    let mut steps = 0_u64;
    for room in 1..=3 {
        assert_eq!(reply["page"], "fight");
        assert_eq!(reply["home"]["room"], room);
        let end = pulse_until(session, |frame| frame["finished"] == true);
        steps += end["tick"].as_u64().unwrap();
        reply = apply(session, "finish", &reply["key"]);
    }
    assert_eq!(reply["page"], "receipt");
    assert_eq!(reply["view"]["won"], true);
    assert_eq!(reply["view"]["steps"], steps.to_string());
}

#[test]
fn сеанс_должен_открыть_личный_выбор_после_шестнадцатой_полной_победы() {
    let (dir, mut session) = open_demo();
    for wins in 0..16 {
        let progress = action(&mut session, "progress");
        assert_eq!(progress["home"]["wins"], wins.to_string());
        assert_eq!(progress["view"]["experience"], (wins * 25).to_string());
        assert_eq!(progress["view"]["options"], json!([]));
        action(&mut session, "home");
        win(&mut session);
    }

    let progress = action(&mut session, "progress");
    assert_eq!(progress["home"]["wins"], "16");
    assert_eq!(progress["view"]["experience"], "400");
    assert_eq!(progress["view"]["hero_level"], "5");
    assert_eq!(progress["view"]["current"], "");
    let options = progress["view"]["options"].as_array().unwrap();
    assert_eq!(options.len(), 2);
    assert!(options.iter().all(|option| option["enabled"] == true));

    let chosen = apply(&mut session, "choose", &options[0]["key"]);
    assert_eq!(chosen["home"]["attack"], "6");
    let changed = apply(&mut session, "choose", &chosen["view"]["options"][1]["key"]);
    assert_eq!(changed["home"]["gold"], progress["home"]["gold"]);
    assert_eq!(changed["home"]["metal"], progress["home"]["metal"]);
    drop(session);

    let mut resumed = Session::open(dir.path()).unwrap();
    let saved = action(&mut resumed, "progress");
    assert_eq!(saved["view"]["options"][1]["active"], true);
    assert_eq!(saved["home"]["attack"], progress["home"]["attack"]);
    assert_eq!(saved["home"]["health"], "35");
}

fn forge(session: &mut Session, item: &Value, action: &str) -> Value {
    let offer = apply(session, "forge", &item["key"]);
    let operation = &offer["view"][action];
    assert_eq!(operation["allowed"], true);
    apply(session, "confirm", &operation["token"])
}

fn stored_blade<'a>(gear: &'a Value, id: &Value) -> &'a Value {
    gear["view"]["slots"][0]["items"]
        .as_array()
        .unwrap()
        .iter()
        .find(|item| item["id"] == *id)
        .expect("Оружие должно быть на складе")
}

#[test]
fn возврат_оружия_v3_должен_сохранить_заточку_без_повторного_списания() {
    let (dir, mut session) = open_demo();
    win(&mut session);
    let mut gear = action(&mut session, "gear");
    // Оставляем запас ещё на одну заточку, чтобы увидеть повторное списание.
    for _ in 0..2 {
        gear = forge(
            &mut session,
            &gear["view"]["slots"][0]["items"][0],
            "salvage",
        );
    }
    assert_eq!(gear["home"]["metal"], "4");
    let old = &gear["view"]["slots"][0]["worn"];
    assert_eq!(old["rank"], "+0");
    assert_eq!(gear["home"]["attack"], "5");
    let paid = forge(&mut session, old, "sharpen");
    assert_eq!(paid["home"]["metal"], "2");
    assert_eq!(paid["home"]["attack"], "6");

    action(&mut session, "home");
    win(&mut session);
    let stock = action(&mut session, "gear");
    let blue = stored_blade(&stock, &stock["view"]["focus_id"]);
    assert_eq!(blue["quality"], "Синий");
    let swapped = apply(&mut session, "equip", &blue["key"]);
    assert_eq!(swapped["view"]["slots"][0]["worn"]["id"], blue["id"]);
    let previous = stored_blade(&swapped, &old["id"]);
    assert_eq!(previous["rank"], "+1");
    let back = apply(&mut session, "equip", &previous["key"]);
    assert_eq!(back["view"]["slots"][0]["worn"]["id"], old["id"]);
    assert_eq!(back["home"]["metal"], paid["home"]["metal"]);
    drop(session);

    let mut resumed = Session::open(dir.path()).unwrap();
    let saved = action(&mut resumed, "gear");
    let worn = &saved["view"]["slots"][0]["worn"];
    for field in ["id", "source", "quality", "effect", "condition"] {
        assert_eq!(worn[field], old[field], "{field}");
    }
    assert_eq!(worn["rank"], "+1");
    assert_eq!(saved["home"]["attack"], paid["home"]["attack"]);
    assert_eq!(saved["home"]["metal"], paid["home"]["metal"]);
}

#[test]
fn встреча_должна_учесть_прибавки_всех_четырёх_мест() {
    let (_dir, mut session) = open_demo();
    win(&mut session);
    let first = action(&mut session, "gear");
    let blade_id = &first["view"]["focus_id"];
    action(&mut session, "home");
    for _ in 1..5 {
        win(&mut session);
    }
    let mut gear = action(&mut session, "gear");
    assert_eq!(gear["view"]["slots"].as_array().unwrap().len(), 16);
    for slot in 0..4 {
        let item = if slot == 0 {
            stored_blade(&gear, blade_id)
        } else {
            &gear["view"]["slots"][slot]["items"][0]
        };
        let equipped = apply(&mut session, "equip", &item["key"]);
        assert_eq!(equipped["view"]["slots"][slot]["worn"]["id"], item["id"]);
        gear = equipped;
    }
    for (i, slot) in gear["view"]["slots"].as_array().unwrap().iter().enumerate() {
        assert_eq!(slot["worn"]["id"].is_string(), i < 4);
    }

    // Обычный удар до смены клинка проверяем при двух живых целях.
    let other = &gear["view"]["slots"][0]["items"][0];
    let trial = apply(&mut session, "trial", &other["key"]);
    let group = &trial["view"]["scenarios"][1];
    assert_eq!(group["id"], "group");
    assert_eq!(group["before"]["contacts"][0]["hp_loss"], 8 + 1 + 3);
    action(&mut session, "home");
    let fight = action(&mut session, "begin");
    // Две прибавки к здоровью, оружие и перчатки.
    assert_eq!(fight["view"]["hero_max"], 30 + 1 + 1);
    assert_eq!(fight["view"]["hero_hp"], fight["view"]["hero_max"]);
    assert_eq!(fight["home"]["attack"], "9");
    // Сильный удар по любой из двух целей удваивает атаку.
    let health = |frame: &Value| {
        let targets = frame["targets"].as_array().unwrap();
        assert_eq!(targets.len(), 2);
        targets
            .iter()
            .map(|t| t["hp"].as_u64().unwrap())
            .sum::<u64>()
    };
    let initial = health(&fight["view"]);
    let hit = pulse_until(&mut session, |frame| health(frame) != initial);
    assert!(
        hit["events"]
            .as_array()
            .unwrap()
            .iter()
            .any(|e| e["attack"] == "power_strike" && e["kind"] == "contact")
    );
    assert_eq!(initial - health(&hit), 2 * (8 + 1));
}
