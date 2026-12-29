//! Дневная проверка файловой записи и срока действия подтверждения.
use guild_studio::session::Session;
use serde_json::{Value, json};
use tempfile::tempdir;

fn preview(session: &mut Session) -> Value {
    let gear = session.request(json!({"op":"gear"}));
    let key = &gear["view"]["loadouts"][1]["save_key"];
    let result = session.request(json!({"op":"loadout_preview","key":key,"name":"Запас"}));
    assert_eq!(result["ok"], true);
    let token = &result["view"]["loadout_offer"]["key"];
    assert!(token.is_string());
    json!({"op":"confirm","key":token})
}

#[test]
fn отмена_должна_закрыть_старое_подтверждение() {
    let dir = tempdir().unwrap();
    let mut session = Session::open(dir.path()).unwrap();
    let request = preview(&mut session);
    session.request(json!({"op":"gear"}));
    assert_eq!(session.request(request)["ok"], false);
}

#[test]
fn подтверждение_должно_сохранить_состав_и_прежние_байты() {
    let dir = tempdir().unwrap();
    let mut session = Session::open(dir.path()).unwrap();
    let before = std::fs::read(dir.path().join("studio-current.bin")).unwrap();
    let request = preview(&mut session);
    let saved = session.request(request);
    assert_eq!(saved["ok"], true);
    let mut reopened = Session::open(dir.path()).unwrap();
    let gear = reopened.request(json!({"op":"gear"}));
    let sets = &gear["view"]["loadouts"];
    assert_eq!(sets[1]["name"], "Запас");
    assert_eq!(sets[1]["items"], sets[0]["items"]);
    assert_eq!(
        std::fs::read(dir.path().join("studio-before-loadouts.glstudio")).unwrap(),
        before
    );
}
