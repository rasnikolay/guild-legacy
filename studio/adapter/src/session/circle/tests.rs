use super::*;
use crate::{library::Library, wire};
use guild_systems::campaign::State;
use tempfile::TempDir;

fn start(legacy: bool) -> (TempDir, Session) {
    let dir = tempfile::tempdir().unwrap();
    let lib = Library::open(dir.path()).unwrap();
    let state = State::new(std::num::NonZeroU128::MIN, "test", "Север", "Арина").unwrap();
    if legacy {
        lib.select(&lib.insert(&state).unwrap()).unwrap();
    } else {
        lib.insert_next("next-1", &state).unwrap();
        lib.select("next-1").unwrap();
    }
    let game = Session::open(dir.path()).unwrap();
    (dir, game)
}
fn circle(game: &mut Session) -> Value {
    let p = game.request(json!({"op":"progress"}));
    assert_eq!(p["view"]["circle_enabled"], true);
    let mut reply = game.request(json!({"op":"guild_circle"}));
    assert_eq!(reply["ok"], true, "{}", reply["error"]);
    reply["view"]["circle"].take()
}
fn buy(game: &mut Session, key: &Value, path: &[u16], quantity: u8) -> Value {
    game.request(json!({"op":"circle_learn","key":key,"path":path,"quantity":quantity}))
}
fn reset(game: &mut Session, key: &Value) -> Value {
    game.request(json!({"op":"circle_reset","key":key}))
}
#[test]
fn просмотр_должен_показать_полный_круг_без_изменения_прежних_байтов() {
    let (_dir, mut game) = start(true);
    let old = wire::encode(&game.state).unwrap();
    let c = circle(&mut game);
    assert_eq!(c["nodes"].as_array().unwrap().len(), 373);
    assert_eq!(c["edges"].as_array().unwrap().len(), 424);
    assert_eq!(c["nodes"][0]["rank"], 1);
    assert_eq!(c["nodes"][0]["x"], 615.0);
    assert_eq!(c["nodes"][0]["y"], 424.0);
    let names: std::collections::BTreeSet<_> = c["nodes"]
        .as_array()
        .unwrap()
        .iter()
        .map(|n| n["name"].as_str().unwrap())
        .collect();
    assert_eq!(names.len(), 373);
    assert_eq!(c["points"], 4);
    assert_eq!(wire::encode(&game.state).unwrap(), old);
    assert!(!String::from_utf8(old).unwrap().contains("\"circle\""));
}
#[test]
fn покупка_должна_восстановить_путь_и_очки_при_повторном_входе() {
    let (dir, mut game) = start(false);
    let key = circle(&mut game)["key"].take();
    let p = buy(&mut game, &key, &[75, 1, 73], 1);
    assert_eq!(p["ok"], true, "{}", p["error"]);
    assert_eq!(p["view"]["circle"]["points"], 0);
    drop(game);
    let mut game = Session::open(dir.path()).unwrap();
    let c = circle(&mut game);
    for id in [75, 1, 73] {
        assert_eq!(c["nodes"][id]["rank"], 1);
    }
    assert_eq!(c["current"]["attack"], 2);
    assert_eq!(c["spent"], 4);
}
#[test]
fn повторное_подтверждение_не_должно_списывать_очки_дважды() {
    let (_dir, mut game) = start(false);
    let key = circle(&mut game)["key"].take();
    assert_eq!(buy(&mut game, &key, &[75], 1)["ok"], true);
    let old = game.state.clone();
    assert_eq!(buy(&mut game, &key, &[75], 1)["ok"], false);
    assert_eq!(old, game.state);
}
#[test]
fn неверный_путь_не_должен_попадать_в_запись() {
    let (dir, mut game) = start(false);
    let old = game.state.clone();
    let key = circle(&mut game)["key"].take();
    assert_eq!(buy(&mut game, &key, &[75, 110], 1)["ok"], false);
    assert_eq!(Session::open(dir.path()).unwrap().state, old);
}
#[test]
fn сброс_и_новая_покупка_должны_сохранить_первоначальный_резерв() {
    let (dir, mut game) = start(false);
    let key = circle(&mut game)["key"].take();
    let old = wire::encode(&game.state).unwrap();
    let mut buy1 = buy(&mut game, &key, &[75], 2);
    assert_eq!(buy1["ok"], true);
    let mut r = reset(&mut game, &buy1["view"]["circle"]["key"].take());
    assert_eq!(r["view"]["circle"]["points"], 4);
    assert_eq!(r["view"]["circle"]["current"]["health"], 0);
    let buy2 = buy(&mut game, &r["view"]["circle"]["key"].take(), &[110], 3);
    assert_eq!(buy2["ok"], true, "{}", buy2["error"]);
    assert_eq!(
        std::fs::read(dir.path().join("next-1/studio-before-circle.glstudio")).unwrap(),
        old
    );
}
#[test]
fn прежняя_кампания_должна_перейти_в_отдельную_копию_перед_покупкой() {
    let (dir, mut game) = start(true);
    let lib = Library::open(dir.path()).unwrap();
    let before = dir
        .path()
        .join(lib.selected().unwrap())
        .join("studio-current.bin");
    let bytes = std::fs::read(&before).unwrap();
    let key = circle(&mut game)["key"].take();
    let req = buy(&mut game, &key, &[75], 4);
    assert_eq!(req["page"], "saves");
    assert_eq!(
        game.request(json!({"op":"confirm_copy","key":req["view"]["preview"]["key"]}))["page"],
        "home"
    );
    assert!(lib.selected().unwrap().starts_with("next-"));
    let key = circle(&mut game)["key"].take();
    assert_eq!(buy(&mut game, &key, &[110], 4)["ok"], true);
    assert_eq!(std::fs::read(&before).unwrap(), bytes);
}
#[test]
fn боевой_набор_и_круг_должны_переноситься_вместе() {
    let (_dir, mut game) = start(false);
    let mut p = game.request(json!({"op":"progress"}));
    let key = p["view"]["battle_set"]["key"].take();
    let slots = json!(["", "", "", "", "power_strike"]);
    assert_eq!(
        game.request(json!({"op":"battle_set","key":key,"slots":slots}))["ok"],
        true
    );
    let key = circle(&mut game)["key"].take();
    assert_eq!(buy(&mut game, &key, &[146], 3)["ok"], true);
    let bytes = wire::encode(&game.state).unwrap();
    let loaded = wire::decode(&bytes).unwrap();
    assert_eq!(loaded.circle.rank(146), 3);
    assert_eq!(loaded.loadouts[0].selection().slots(), [0, 0, 0, 0, 1]);
    assert_eq!(bytes, wire::encode(&loaded).unwrap());
}
