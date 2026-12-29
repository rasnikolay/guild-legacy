use super::*;
use crate::library::Library;
use guild_systems::{campaign::Error, lands::Action, roster::company::Change};
use tempfile::TempDir;

fn initial() -> State {
    let s = State::new(1.try_into().unwrap(), "r02", "Ясень", "Игнат").unwrap();
    s.apply(
        s.revision,
        Command::Company(Change::Join(HeroId::new(2).unwrap())),
    )
    .unwrap()
    .unwrap()
}

fn open(s: &State) -> (TempDir, Session) {
    let dir = tempfile::tempdir().unwrap();
    let library = Library::open(dir.path()).unwrap();
    library.insert_next("next-1", s).unwrap();
    library.select("next-1").unwrap();
    let game = Session::open(dir.path()).unwrap();
    (dir, game)
}

fn send(game: &mut Session, request: Value) -> Value {
    let reply = game.request(request);
    assert_eq!(reply["ok"], true, "{}", reply["error"]);
    reply
}

fn order(game: &mut Session, name: &str) -> Value {
    let page = send(game, json!({"op":"founder_name"}));
    assert_eq!(page["page"], "home");
    let home = &page["home"];
    assert_eq!(home["founder"], game.state.founder);
    assert_eq!(home["founder_id"], "1");
    json!({"op":"rename_founder","key":home["rename_key"],"campaign_id":home["campaign_id"],
        "revision":home["revision"],"name":name})
}

fn rename(game: &mut Session, name: &str) -> Value {
    let request = order(game, name);
    send(game, request)
}

#[test]
fn имя_должно_проверяться_как_при_создании_включая_предел_в_байтах() {
    let s = initial();
    for raw in [
        "".into(),
        " \t\n".into(),
        "Ле\nя".into(),
        "И\u{85}я".into(),
        "Я".repeat(513),
        "Я".repeat(512),
        "  Ёж  в тумане\t".into(),
    ] {
        let expected = State::new(s.campaign, &s.story, &s.guild, &raw).map(|s| s.founder);
        let actual = s
            .apply(s.revision, Command::RenameFounder(raw))
            .map(|v| v.unwrap().founder);
        assert_eq!(actual, expected);
    }
}

#[test]
fn пустое_имя_и_отмена_должны_сохранить_прежнюю_копию() {
    let s = initial();
    let (_dir, mut game) = open(&s);
    let request = order(&mut game, " \t ");
    assert_eq!(game.request(request)["ok"], false);
    let abandoned = order(&mut game, "Новое имя");
    send(&mut game, json!({"op":"home"}));
    assert_eq!(game.request(abandoned)["ok"], false);
    assert_eq!(game.store.read().unwrap(), Some(s));
    assert!(game.store.backup().unwrap().is_none());
}

#[test]
fn повтор_имени_после_обрезки_не_должен_занимать_ревизию() {
    let mut s = initial();
    s.revision = u64::MAX;
    let (_dir, mut game) = open(&s);
    let same = order(&mut game, " \tИгнат\n");
    let unchanged = send(&mut game, same.clone());
    assert_eq!(unchanged["home"]["revision"], u64::MAX.to_string());
    assert_eq!(game.request(same)["ok"], false);
    assert_eq!(
        s.apply(s.revision, Command::RenameFounder("Лея".into())),
        Err(Error::Overflow)
    );
    assert_eq!(game.store.read().unwrap(), Some(s));
    assert!(game.store.backup().unwrap().is_none());
}

#[test]
fn команда_должна_требовать_ключ_текущего_показа_кампанию_и_точную_ревизию() {
    let mut s = initial();
    s.revision = (1_u64 << 53) + 1;
    let (_dir, mut game) = open(&s);
    let expired = order(&mut game, "Бран");
    let current = order(&mut game, "Лея");
    assert_ne!(current["key"], expired["key"]);
    assert_eq!(game.request(expired)["ok"], false);
    for (field, invalid) in [
        ("campaign_id", json!("2")),
        ("revision", json!((s.revision - 1).to_string())),
        ("revision", json!(s.revision)),
        ("hero_id", json!("2")),
    ] {
        let mut bad = current.clone();
        bad[field] = invalid;
        assert_eq!(game.request(bad)["ok"], false);
    }
    assert_eq!(game.store.read().unwrap(), Some(s.clone()));
    let changed = send(&mut game, current.clone());
    assert_eq!(changed["home"]["revision"], (s.revision + 1).to_string());
    assert_eq!(game.request(current)["ok"], false);
    assert_eq!(game.store.backup().unwrap(), Some(s));
}

#[test]
fn после_внешней_смены_слота_нельзя_писать_даже_в_идентичную_копию() {
    let s = initial();
    let (dir, mut game) = open(&s);
    let request = order(&mut game, "Лея");
    let library = Library::open(dir.path()).unwrap();
    library.insert_next("next-2", &s).unwrap();
    library.select("next-2").unwrap();
    assert_eq!(game.request(request)["ok"], false);
    for slot in ["next-1", "next-2"] {
        assert_eq!(
            library.slot(slot).unwrap().read().unwrap().as_ref(),
            Some(&s)
        );
    }
}

#[test]
fn параллельный_сеанс_не_должен_затирать_подтверждённое_имя() {
    let s = initial();
    let (dir, mut first) = open(&s);
    let mut second = Session::open(dir.path()).unwrap();
    let request = order(&mut second, "Бран");
    rename(&mut first, "Лея");
    assert_eq!(second.request(request)["ok"], false);
    let saved = Session::open(dir.path()).unwrap().state;
    assert_eq!(saved.founder, "Лея");
    assert_eq!(saved.revision, s.revision + 1);
}

fn depart(game: &mut Session, second: &str) {
    let map = send(game, json!({"op":"map"}));
    let key = &map["view"]["routes"][0]["key"];
    send(
        game,
        json!({"op":"depart","key":key,"slots":["1",second,"","",""],"background":true}),
    );
}

fn room_end(game: &mut Session) {
    assert!((0..5000).any(|_| game.pulse(1).unwrap()["settle"] == true));
}

fn last_room(game: &mut Session) {
    depart(game, "2");
    for _ in 0..2 {
        room_end(game);
        send(game, json!({"op":"settle"}));
    }
}

#[test]
fn новое_имя_должно_сохранить_выбор_караул_и_поход_тёзок() {
    let s = initial();
    let guarded = s
        .apply_land(s.revision, 100, Action::Assign(0, HeroId::new(2).unwrap()))
        .unwrap()
        .unwrap();
    let (dir, mut game) = open(&guarded);
    depart(&mut game, "");
    let before = game.state.clone();
    for id in ["1", "2"] {
        send(&mut game, json!({"op":"select_hero","id":id,"page":"home"}));
        let page = send(&mut game, json!({"op":"founder_name"}));
        assert_eq!(page["home"]["hero_id"], id);
    }
    assert_eq!(game.state, before);
    let reply = rename(&mut game, "  Лея  ");
    let home = &reply["home"];
    assert_eq!(home["founder"], "Лея");
    assert_eq!(home["hero_id"], "2");
    assert_eq!(home["lands"]["plots"][0]["guard"], "2");
    for (id, on_guard) in [("1", false), ("2", true)] {
        let hero = home["heroes"]
            .as_array()
            .unwrap()
            .iter()
            .find(|r| r["id"] == id)
            .unwrap();
        assert_eq!(hero["name"], "Лея");
        assert_eq!(hero["on_guard"], on_guard);
        assert_ne!(hero["busy_reason"], "");
    }
    let mut expected = before;
    expected.founder = "Лея".into();
    expected.revision += 1;
    assert_eq!(Session::open(dir.path()).unwrap().state, expected);
}

#[test]
fn неподтверждённый_итог_должен_отклонить_смену_имени_и_начислиться_один_раз() {
    let (_dir, mut game) = open(&initial());
    last_room(&mut game);
    let request = order(&mut game, "Лея");
    let before = game.state.clone();
    room_end(&mut game);
    assert_eq!(game.request(request.clone())["ok"], false);
    assert_eq!(game.store.read().unwrap().as_ref(), Some(&before));
    send(&mut game, json!({"op":"settle"}));
    let paid = game.state.clone();
    assert_eq!(paid.revision, before.revision + 1);
    assert_eq!(paid.founder, before.founder);
    assert_eq!(paid.treasury.wins(), 1);
    assert_eq!(game.request(request)["ok"], false);
    send(&mut game, json!({"op":"settle"}));
    assert_eq!(game.store.read().unwrap(), Some(paid));
}

#[test]
fn после_выплаты_подстановка_свежей_ревизии_не_должна_оживлять_старый_ключ() {
    let (_dir, mut game) = open(&initial());
    last_room(&mut game);
    let mut stale = order(&mut game, "Лея");
    room_end(&mut game);
    let ack = send(&mut game, json!({"op":"settle"}));
    stale["revision"] = ack["home"]["revision"].clone();
    let paid = game.state.clone();
    assert_eq!(game.request(stale)["ok"], false);
    assert_eq!(game.store.read().unwrap(), Some(paid));
}

fn report(game: &mut Session) -> Value {
    let reply = send(game, json!({"op":"report","run_id":"1"}));
    send(game, json!({"op":"home"}));
    reply["view"].clone()
}

fn completed() -> (TempDir, Session) {
    let (dir, mut game) = open(&initial());
    last_room(&mut game);
    room_end(&mut game);
    send(&mut game, json!({"op":"settle"}));
    (dir, game)
}

#[test]
fn в_залах_текущего_сеанса_должна_измениться_только_подпись_основателя() {
    let (_dir, mut game) = completed();
    rename(&mut game, "Лея");
    let mut previous = report(&mut game);
    let home = rename(&mut game, "Алёна");
    let current = report(&mut game);
    for path in ["/members", "/last_room/members"] {
        let rows = previous.pointer_mut(path).unwrap().as_array_mut().unwrap();
        assert_eq!(rows.len(), 2);
        assert!(rows.iter().all(|m| m["name"] == "Лея"));
        let founder = rows.iter_mut().find(|m| m["hero_id"] == "1").unwrap();
        founder["name"] = "Алёна".into();
        assert_eq!(current.pointer(path), previous.pointer(path));
    }
    assert_eq!(
        home["home"]["reports"][0]["last_room"],
        current["last_room"]
    );
}

#[test]
fn отказ_записи_не_должен_менять_подписи_и_итог_зала() {
    let (dir, mut game) = completed();
    let previous = report(&mut game);
    let saved = game.state.clone();
    let request = order(&mut game, "Лея");
    std::fs::write(dir.path().join("next-1/studio-backup.bin"), b"broken").unwrap();
    assert_eq!(game.request(request)["ok"], false);
    assert_eq!(game.store.read().unwrap(), Some(saved));
    let current = report(&mut game);
    assert_eq!(current["members"], previous["members"]);
    assert!(previous["last_room"].is_object());
    assert_eq!(current["last_room"], previous["last_room"]);
}

#[test]
fn отчёт_после_переименования_и_переноса_должен_сохранить_личный_вклад_тёзок() {
    let (_dir, mut game) = completed();
    let mut previous = report(&mut game);
    let mut expected = game.state.clone();
    rename(&mut game, "Лея");
    expected.founder = "Лея".into();
    expected.revision += 1;
    assert_eq!(game.state, expected);
    let external = tempfile::tempdir().unwrap();
    let file = external.path().join("copy.glstudio");
    let list = send(&mut game, json!({"op":"saves"}));
    let key = &list["view"]["rows"]
        .as_array()
        .unwrap()
        .iter()
        .find(|r| r["current"] == true)
        .unwrap()["key"];
    send(&mut game, json!({"op":"export","path":file,"key":key}));
    let other = tempfile::tempdir().unwrap();
    let mut copy = Session::open(other.path()).unwrap();
    send(&mut copy, json!({"op":"saves"}));
    let preview = send(&mut copy, json!({"op":"preview","path":file}));
    send(
        &mut copy,
        json!({"op":"confirm_copy","key":preview["view"]["preview"]["key"]}),
    );
    let mut reopened = Session::open(other.path()).unwrap();
    assert_eq!(reopened.state, expected);
    let current = report(&mut reopened);
    // В переносе есть подтверждённый итог, дополнительные залы живут только в сеансе.
    let members = previous["members"].as_array_mut().unwrap();
    assert_eq!(members.len(), 2);
    let founder = members.iter_mut().find(|m| m["hero_id"] == "1").unwrap();
    assert_eq!(founder["name"], "Игнат");
    founder["name"] = "Лея".into();
    assert_eq!(current["members"], previous["members"]);
}
