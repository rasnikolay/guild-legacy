use super::*;
use crate::{library::Library, transfer, wire};
const RECRUITS: [(u64, &str); 2] = [(2, "Спутник 1"), (3, "Спутник 2")];
use tempfile::TempDir;

fn initial() -> State {
    // Имя основателя и название гильдии совпадают с именами гостей.
    State::new(1.try_into().unwrap(), "test", "Бран", "Лея").unwrap()
}

fn open(state: &State) -> (TempDir, Session) {
    let dir = tempfile::tempdir().unwrap();
    let library = Library::open(dir.path()).unwrap();
    library.insert_next("next-1", state).unwrap();
    library.select("next-1").unwrap();
    let game = Session::open(dir.path()).unwrap();
    (dir, game)
}

fn send(game: &mut Session, request: Value) -> Value {
    let reply = game.request(request);
    assert_eq!(reply["ok"], true, "{}", reply["error"]);
    reply
}

fn by_id<'a>(rows: &'a Value, key: &str, id: &str) -> &'a Value {
    rows.as_array()
        .unwrap()
        .iter()
        .find(|r| r[key] == id)
        .unwrap()
}

fn order(game: &mut Session, order: Value) -> Value {
    let panel = send(game, json!({"op":"lands"}));
    let lands = &panel["home"]["lands"];
    json!({"op":"land","key":lands["key"],"revision":lands["revision"],"order":order})
}

fn join(game: &mut Session, id: &str) -> Value {
    let request = order(game, json!({"action":"join","id":id}));
    send(game, request)
}

#[test]
fn приглашение_должно_сохранять_имя_и_биографию_при_обратном_порядке_найма() {
    let (_dir, mut game) = open(&initial());
    for (id, name, bio) in [
        (
            "3",
            "Бран",
            "Пока чинил мельницу, вырезал из щепок целый флот.",
        ),
        ("2", "Лея", "С детства возила письма на отцовском пароме."),
    ] {
        let map = send(&mut game, json!({"op":"map"}));
        let invitation = by_id(&map["view"]["company"]["recruits"], "id", id);
        assert_eq!(invitation["name"], name);
        assert_eq!(invitation["bio"], bio);
        let home = send(&mut game, json!({"op":"home"}));
        let guest = by_id(&home["home"]["lands"]["recruits"], "id", id);
        assert_eq!(guest["name"], name);
        assert_eq!(guest["bio"], bio);
        let reply = join(&mut game, id);
        let member = by_id(&reply["home"]["lands"]["candidates"], "id", id);
        assert_eq!(member["name"], name);
        assert_eq!(member["bio"], bio);
        let hero = by_id(&reply["home"]["heroes"], "id", id);
        assert_eq!(hero["name"], name);
        assert_eq!(hero["role"]["id"], "swordsman");
        assert_eq!(hero["weapon"], reply["home"]["weapon"]);
        assert_eq!(member["free"], true);
        assert_eq!(reply["home"]["founder"], "Лея");
        assert_eq!(reply["home"]["guild"], "Бран");
    }
}

#[test]
fn главы_должны_показывать_только_оставшихся_гостей_с_прежними_номерами() {
    let (_dir, mut game) = open(&initial());
    let page = send(&mut game, json!({"op":"chapters"}));
    assert_eq!(page["view"]["recruits"], json!([[2, "Лея"], [3, "Бран"]]));
    send(&mut game, json!({"op":"home"}));
    join(&mut game, "3");
    let page = send(&mut game, json!({"op":"chapters"}));
    assert_eq!(page["view"]["recruits"], json!([[2, "Лея"]]));
}

#[test]
fn обмен_тёзок_должен_передать_выбранный_клинок_только_после_подтверждения() {
    let (_dir, mut game) = open(&initial());
    join(&mut game, "3");
    join(&mut game, "2");
    let before = game.state.clone();
    let map = send(&mut game, json!({"op":"map"}));
    let founder = by_id(&map["view"]["company"]["heroes"], "id", "1");
    let blade = by_id(&founder["exchanges"], "owner_id", "2");
    assert_eq!(blade["owner"], "Лея");
    let page = send(
        &mut game,
        json!({"op":"company_preview","key":blade["key"]}),
    );
    let offer = &page["view"]["company_offer"];
    let transfer = &offer["transfer"];
    assert_eq!(transfer["item_id"], blade["item_id"]);
    assert_eq!(transfer["donor"]["hero_id"], "2");
    assert_eq!(transfer["recipient"]["hero_id"], "1");
    for row in offer["before"].as_array().unwrap() {
        assert!(row.as_str().unwrap().starts_with("Лея — "));
    }
    let item = &offer["impact"]["items"][0];
    assert_eq!(item["owner_before"], "Лея");
    assert_eq!(item["owner_after"], "Лея");
    assert_eq!(game.state, before);
    let confirm = json!({"op":"confirm","key":offer["key"]});
    send(&mut game, confirm.clone());
    let after = game.state.clone();
    assert_eq!(game.request(confirm)["ok"], false);
    let bag = send(&mut game, json!({"op":"bag"}));
    let rows = &bag["view"]["rows"];
    for (field, owner) in [("item_id", "1"), ("replaced_id", "2")] {
        let row = by_id(rows, "id", transfer[field].as_str().unwrap());
        assert_eq!(row["owner_id"], owner);
        assert_eq!(row["owner"], "Лея");
    }
    assert_eq!(game.store.read().unwrap(), Some(after));
}

#[test]
fn кузница_должна_называть_владельца_по_номеру_даже_при_обратном_найме() {
    let (_dir, mut game) = open(&initial());
    join(&mut game, "3");
    join(&mut game, "2");
    let bag = send(&mut game, json!({"op":"bag"}));
    let blade = by_id(&bag["view"]["rows"], "owner_id", "3");
    assert_eq!(blade["owner"], "Бран");
    let id =
        guild_systems::ids::ItemId::new(blade["id"].as_str().unwrap().parse().unwrap()).unwrap();
    let smith = crate::smith::view(&game.state, id, "test").unwrap();
    assert_eq!(smith["owner_id"], "3");
    assert!(smith["details"].as_str().unwrap().contains("№3 Бран"));
}

#[test]
fn повтор_через_таверну_не_должен_выдавать_оружие_после_найма_на_карте() {
    let (_dir, mut game) = open(&initial());
    let map = send(&mut game, json!({"op":"map"}));
    let key = &by_id(&map["view"]["company"]["recruits"], "id", "2")["key"];
    let command = json!({"op":"company","key":key});
    let joined = send(&mut game, command.clone());
    assert_eq!(
        by_id(&joined["view"]["company"]["heroes"], "id", "2")["name"],
        "Лея"
    );
    let before = game.state.clone();
    assert_eq!(game.request(command)["ok"], false);
    send(&mut game, json!({"op":"home"}));
    let duplicate = order(&mut game, json!({"action":"join","id":"2"}));
    assert_eq!(game.request(duplicate)["ok"], false);
    assert_eq!(game.store.read().unwrap(), Some(before));
}

#[test]
fn при_совпадении_имён_караул_должен_занимать_только_выбранный_номер() {
    let (_dir, mut game) = open(&initial());
    join(&mut game, "2");
    let assign = order(&mut game, json!({"action":"assign","index":0,"id":"2"}));
    let reply = send(&mut game, assign);
    let lands = &reply["home"]["lands"];
    assert_eq!(lands["plots"][0]["guard"], "2");
    assert_eq!(lands["plots"][0]["guard_name"], "Лея");
    let before = game.state.clone();
    for (id, on_guard) in [("2", true), ("1", false)] {
        let page = send(&mut game, json!({"op":"select_hero","id":id,"page":"home"}));
        assert_eq!(page["home"]["hero_id"], id);
        assert_eq!(page["home"]["hero_name"], "Лея");
        let hero = by_id(&page["home"]["heroes"], "id", id);
        assert_eq!(hero["on_guard"], on_guard);
    }
    let map = send(&mut game, json!({"op":"map"}));
    let rows = &map["view"]["company"]["heroes"];
    assert_eq!(by_id(rows, "id", "2")["on_guard"], true);
    assert_eq!(by_id(rows, "id", "1")["on_guard"], false);
    assert_eq!(game.state, before);
}

#[test]
fn поход_должен_сохранить_личный_вклад_тёзок_в_отчёте_после_переноса() {
    let (dir, mut game) = open(&initial());
    join(&mut game, "3");
    join(&mut game, "2");
    let current = game.state.clone();
    let map = send(&mut game, json!({"op":"map"}));
    let heroes = &map["view"]["company"]["heroes"];
    for (id, name) in [("1", "Лея"), ("2", "Лея"), ("3", "Бран")] {
        assert_eq!(by_id(heroes, "id", id)["name"], name);
    }
    assert_eq!(game.state, current);
    let key = &map["view"]["routes"][0]["key"];
    send(
        &mut game,
        json!({"op":"depart","key":key,"slots":["2","1","3","",""],"background":true}),
    );
    for _ in 0..3 {
        assert!((0..5000).any(|_| game.pulse(1).unwrap()["settle"] == true));
        send(&mut game, json!({"op":"settle"}));
    }
    let request = json!({"op":"report","run_id":"1"});
    let report = send(&mut game, request.clone());
    let members = &report["view"]["members"];
    let previous = &report["view"]["last_room"]["members"];
    for (id, name) in [("1", "Лея"), ("2", "Лея"), ("3", "Бран")] {
        assert_eq!(by_id(members, "hero_id", id)["name"], name);
        assert_eq!(by_id(previous, "hero_id", id)["name"], name);
        let row = by_id(&report["home"]["heroes"], "id", id);
        assert_eq!(row["last_contribution"]["attempt_id"], "1");
    }
    let file = dir.path().join("report.glstudio");
    transfer::export_new(&file, &game.state).unwrap();
    let (saved, _) = transfer::preview(&file).unwrap();
    assert_eq!(saved, game.state);
    let (_other, mut reopened) = open(&saved);
    let restored = send(&mut reopened, request);
    assert_eq!(restored["view"]["members"], *members);
    assert_eq!(reopened.state, saved);
}

#[test]
fn имена_для_показа_не_должны_менять_проверку_прежней_записи() {
    let (dir, mut game) = open(&initial());
    join(&mut game, "3");
    join(&mut game, "2");
    let bytes = wire::encode(&game.state).unwrap();
    let mut again = Session::open(dir.path()).unwrap();
    let home = send(&mut again, json!({"op":"home"}));
    let roster = again.state.roster().unwrap();
    for (id, saved) in RECRUITS {
        let hero = roster.hero(HeroId::new(id).unwrap()).unwrap();
        assert_eq!(hero.name, saved);
        let name = by_id(&home["home"]["heroes"], "id", &id.to_string())["name"]
            .as_str()
            .unwrap();
        let mut forged = again.state.clone();
        let companion = forged
            .trails
            .company
            .companions
            .iter_mut()
            .find(|h| h.id == hero.id)
            .unwrap();
        companion.name = name.to_owned();
        assert!(wire::encode(&forged).is_err());
    }
    assert_eq!(wire::encode(&again.state).unwrap(), bytes);
}

#[test]
fn прежняя_пара_должна_сохраниться_побайтно() {
    let bytes = include_bytes!("../../../tests/fixtures/members.json");
    let original = wire::decode(bytes).unwrap();
    assert_eq!(wire::encode(&original).unwrap(), bytes);
}
