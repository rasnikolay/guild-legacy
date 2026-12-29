//! Дневная проверка на отдельных временных слотах.
use guild_studio::session::Session;
use serde_json::{Value, json};
use tempfile::tempdir;

fn settings(session: &mut Session) -> Value {
    let map = session.request(json!({"op":"map"}));
    json!({"op":"set_tempo","key":map["view"]["tempo"]["key"],"new_speed":2,"cleared_speed":4})
}

#[test]
fn занятое_место_резерва_не_должно_изменить_списки() {
    let dir = tempdir().unwrap();
    let mut session = Session::open(dir.path()).unwrap();
    let request = settings(&mut session);
    std::fs::create_dir(dir.path().join("studio-before-tempo.glstudio")).unwrap();
    let failed = session.request(request);
    assert_eq!(failed["ok"], false);
    let restored = session.request(json!({"op":"map"}));
    assert_eq!(restored["view"]["tempo"]["new_speed"], 1);
    assert_eq!(restored["view"]["tempo"]["cleared_speed"], 2);
}

#[test]
fn первая_запись_темпа_должна_оставить_прежние_байты() {
    let dir = tempdir().unwrap();
    let mut session = Session::open(dir.path()).unwrap();
    let before = std::fs::read(dir.path().join("studio-current.bin")).unwrap();
    let request = settings(&mut session);
    assert_eq!(session.request(request)["ok"], true);
    assert_eq!(
        std::fs::read(dir.path().join("studio-before-tempo.glstudio")).unwrap(),
        before
    );
}

#[test]
fn смена_темпа_должна_сохранить_билет_и_паузу_после_открытия() {
    let dir = tempdir().unwrap();
    let mut session = Session::open(dir.path()).unwrap();
    let fight = session.request(json!({"op":"begin"}));
    let ack =
        session.request(json!({"op":"set_run_tempo","key":fight["key"],"speed":4,"paused":true}));
    assert_eq!(ack["page"], "tempo_ack");
    assert_eq!(ack["key"], fight["key"]);
    assert_eq!(session.pulse(4).unwrap()["tick"], 0);
    let mut reopened = Session::open(dir.path()).unwrap();
    let resumed = reopened.request(json!({"op":"begin"}));
    assert_eq!(resumed["view"]["run"], ack["view"]["run"]);
}
