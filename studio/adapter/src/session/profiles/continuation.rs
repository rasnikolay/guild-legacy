use super::*;
use crate::session::atlas;
use guild_systems::{campaign::Command, drops::atlas_data, ids::HeroId, roster::company::Change};
use tempfile::TempDir;

fn dispatch(game: &mut Session, r: u8, d: u8, ids: [&str; 5]) -> Value {
    let map = game.request(json!({"op":"map"}));
    assert_eq!(map["page"], "map", "{:?}", map["error"]);
    let key = atlas::offer(&game.state, &game.prefix, atlas_data::get(r, d).unwrap())
        .unwrap()
        .key;
    assert!(!key.is_empty());
    game.request(json!({"op":"depart","key":key,"slots":ids,"background":true}))
}

fn complete(game: &mut Session) {
    for _ in 0..5000 {
        if game.state.active.is_none() {
            return;
        }
        if game.pulse(1).unwrap()["settle"] == true {
            game.settle().unwrap();
        }
    }
    panic!("Поход не завершён")
}

// Условия допуска получаем только завершением обычных боёв.
fn ready() -> (TempDir, State, Session) {
    let tmp = tempfile::tempdir().unwrap();
    let library = Library::open(tmp.path()).unwrap();
    let mut s = State::new(NonZeroU128::MIN, "r02", "Тест", "А").unwrap();
    for n in [2, 3] {
        s = s
            .apply(
                s.revision,
                Command::Company(Change::Join(HeroId::new(n).unwrap())),
            )
            .unwrap()
            .unwrap();
    }
    let id = library.insert(&s).unwrap();
    library.select(&id).unwrap();
    let mut game = Session::open(tmp.path()).unwrap();
    for (r, d) in [(0, 0), (4, 0), (4, 1)] {
        assert!(!game.state.trails.unlocked(10, 0));
        let answer = dispatch(&mut game, r, d, ["1", "2", "3", "", ""]);
        assert_eq!(answer["page"], "home", "{:?}", answer["error"]);
        complete(&mut game);
        assert!(game.state.last.unwrap().reward.is_some(), "route {r} {d}");
        if r == 0 {
            game.commit(Command::Equip(game.state.last.unwrap().reward.unwrap().id))
                .unwrap();
        }
    }
    assert!(game.state.trails.unlocked(10, 0));
    (tmp, game.state.clone(), game)
}

fn preview(game: &mut Session) -> Value {
    let answer = dispatch(game, 10, 0, ["1", "2", "3", "", ""]);
    assert_eq!(answer["page"], "saves", "{:?}", answer["error"]);
    let key = answer["view"]["preview"]["key"].clone();
    assert!(key.is_string());
    json!({"op":"confirm_copy","key":key})
}

#[test]
fn отмена_должна_оставить_исходную_кампанию() {
    let (tmp, s, mut game) = ready();
    let old = preview(&mut game);
    assert_eq!(game.request(json!({"op":"cancel_copy"}))["ok"], true);
    assert_eq!(game.request(old)["ok"], false);
    assert_eq!(Session::open(tmp.path()).unwrap().state, s);
    assert!(!tmp.path().join("studio-selected-next").exists());
    assert!(!tmp.path().join("next-1").exists());
}

#[test]
fn изменённый_источник_не_должен_создавать_продолжение() {
    let (tmp, _, mut game) = ready();
    let request = preview(&mut game);
    let mut other = Session::open(tmp.path()).unwrap();
    assert_eq!(
        dispatch(&mut other, 4, 0, ["1", "", "", "", ""])["ok"],
        true
    );
    assert_eq!(game.request(request)["page"], "saves");
    assert_eq!(Session::open(tmp.path()).unwrap().state, other.state);
    assert!(!tmp.path().join("next-1").exists());
}

#[test]
fn занятое_имя_не_должно_подменять_копию() {
    let (tmp, s, mut game) = ready();
    let request = preview(&mut game);
    std::fs::create_dir(tmp.path().join("next-1")).unwrap();
    assert_eq!(game.request(request)["page"], "saves");
    assert_eq!(Session::open(tmp.path()).unwrap().state, s);
    assert!(!tmp.path().join("next-2").exists());
    assert_eq!(
        std::fs::read_dir(tmp.path().join("next-1"))
            .unwrap()
            .count(),
        0
    );
}

#[test]
fn соседний_поход_должен_продолжиться_без_копирования() {
    let (tmp, _, mut game) = ready();
    assert_eq!(dispatch(&mut game, 4, 0, ["1", "", "", "", ""])["ok"], true);
    let original = game.state.clone();
    let answer = dispatch(&mut game, 10, 0, ["2", "", "", "", ""]);
    assert_eq!(answer["ok"], false);
    assert!(answer["error"].as_str().unwrap().contains("возвращения"));
    assert_eq!(game.state, original);
    assert!(!tmp.path().join("next-1").exists());
    complete(&mut game);
}

#[test]
fn сохранение_связки_должно_спросить_до_первой_записи() {
    let (tmp, s, mut game) = ready();
    let map = game.request(json!({"op":"map"}));
    assert_eq!(map["page"], "map");
    let key = atlas::offer(&s, &game.prefix, atlas_data::get(10, 0).unwrap())
        .unwrap()
        .key;
    let answer=game.request(json!({"op":"preset_save","input":{"key":key,"slots":["1","","","",""],"choices":[{"hero_id":"1","choice":"first"}]}}));
    assert_eq!(answer["page"], "saves", "{:?}", answer["error"]);
    assert!(answer["view"]["preview"]["key"].is_string());
    assert_eq!(Session::open(tmp.path()).unwrap().state, s);
}

#[test]
fn продолжение_должно_выдать_одну_награду_после_входа() {
    let (tmp, s, mut game) = ready();
    let source = tmp.path().join("slot-1/studio-current.bin");
    let bytes = std::fs::read(&source).unwrap();
    let request = preview(&mut game);
    assert_eq!(game.request(request.clone())["page"], "home");
    assert_eq!(game.state, s);
    assert_eq!(game.request(request)["ok"], false);
    let mut game = Session::open(tmp.path()).unwrap();
    assert_eq!(game.profiles.selected, "next-1");
    assert_eq!(
        dispatch(&mut game, 10, 0, ["1", "2", "3", "", ""])["page"],
        "home"
    );
    game.pulse(1).unwrap();
    game.checkpoint().unwrap();
    let mut reopened = Session::open(tmp.path()).unwrap();
    assert_eq!(reopened.state, game.state);
    let key = reopened.state.trails.history.started.unwrap();
    assert_eq!((key.route, key.difficulty, key.version), (10, 0, 7));
    let mut invalid = reopened.state.clone();
    invalid.trails.rules = guild_systems::room::Rules::Scenario;
    invalid
        .trails
        .company
        .runs
        .get_mut(&invalid.active.unwrap().attempt)
        .unwrap()
        .focused_power = false;
    assert!(invalid.validate().is_err());
    let expected = reopened
        .state
        .run()
        .unwrap()
        .mission
        .as_ref()
        .unwrap()
        .departure
        .draw(s.campaign, reopened.state.active.unwrap().attempt)
        .unwrap();
    complete(&mut reopened);
    assert_eq!(reopened.state.last.unwrap().reward.unwrap().spec, expected);
    assert_eq!(
        reopened.state.treasury.balance().gold,
        s.treasury.balance().gold + 6
    );
    assert_eq!(reopened.state.trails.completed(10, 0), Some(1));
    let mut again = Session::open(tmp.path()).unwrap();
    again.settle().unwrap();
    assert_eq!(again.state, reopened.state);
    assert_eq!(
        std::fs::read_to_string(tmp.path().join("studio-selected")).unwrap(),
        "slot-1"
    );
    assert_eq!(std::fs::read(&source).unwrap(), bytes);
    assert_eq!(
        again
            .profiles
            .library
            .slot("slot-1")
            .unwrap()
            .read()
            .unwrap(),
        Some(s)
    );
}
