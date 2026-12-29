use guild_studio::{library::Library, session::Session, store::Store};
use guild_systems::campaign::{ENCOUNTERS, State};
use serde_json::{Value, json};
use tempfile::{TempDir, tempdir};

fn open() -> (TempDir, Session, Store) {
    let dir = tempdir().unwrap();
    let session = Session::open(dir.path()).unwrap();
    let store = Store::open(dir.path()).unwrap();
    (dir, session, store)
}

fn read(store: &Store) -> State {
    store.read().unwrap().unwrap()
}

fn request(session: &mut Session, command: Value, page: &str) -> Value {
    let reply = session.request(command);
    assert_eq!(reply["ok"], true, "{}", reply["error"]);
    assert_eq!(reply["page"], page);
    reply
}

fn journal(session: &mut Session) -> Vec<Value> {
    let mut reply = request(session, json!({"op":"journal"}), "journal");
    let Value::Array(rows) = reply["view"].take() else {
        panic!("Журнал должен вернуть список");
    };
    rows
}

fn finish_command(session: &mut Session, fight: &Value) -> Value {
    assert!(fight["key"].is_string());
    assert!((0..1800).any(|_| {
        let frame = session.pulse(1).unwrap();
        assert_eq!(frame["finished"], frame["settle"] == true);
        frame["finished"] == true
    }));
    json!({"op":"finish","key":fight["key"]})
}

// Бой уже рассчитан, но сеанс ещё не получил команду подтверждения.
fn pending_finish(session: &mut Session, room: u8) -> Value {
    let mut fight = request(session, json!({"op":"begin"}), "fight");
    for _ in 1..room {
        let finish = finish_command(session, &fight);
        request(session, json!({"op":"settle"}), "run_ack");
        fight = request(session, finish, "fight");
    }
    assert_eq!(fight["home"]["room"], room);
    finish_command(session, &fight)
}

#[test]
fn журнал_должен_показать_наблюдение_только_после_подтверждения_и_сохранить_его() {
    let (dir, mut session, store) = open();
    let finish = pending_finish(&mut session, 1);
    let pending = read(&store);
    assert!(pending.journal.is_none());
    assert_eq!(session.request(finish.clone())["ok"], false);
    assert_eq!(read(&store), pending);
    assert!(journal(&mut Session::open(dir.path()).unwrap()).is_empty());

    request(&mut session, json!({"op":"settle"}), "run_ack");
    let confirmed = read(&store);
    assert_eq!(confirmed.revision, pending.revision + 1);
    let saved = confirmed.journal.as_ref().unwrap();
    assert!(
        saved
            .rows
            .iter()
            .any(|row| !row.evidence.observations.is_empty())
    );
    request(&mut session, finish, "fight");
    request(&mut session, json!({"op":"home"}), "home");
    assert_eq!(read(&store), confirmed);
    let visible = journal(&mut session);
    assert!(visible.iter().any(|row| {
        row["observations"]
            .as_array()
            .is_some_and(|items| !items.is_empty())
    }));

    drop(session);
    let mut reopened = Session::open(dir.path()).unwrap();
    assert!(journal(&mut reopened) == visible);
}

#[test]
fn конфликт_при_выдаче_не_должен_добавить_факт_или_изменить_рекорд() {
    let (dir, mut session, store) = open();
    let finish = pending_finish(&mut session, ENCOUNTERS);

    let pending = read(&store);
    // Второе окно меняет ревизию закреплением вещи, не завершая встречу.
    // Конфликт должен возникнуть при записи исхода, до смены экрана.
    let mut other = Session::open(dir.path()).unwrap();
    let gear = request(&mut other, json!({"op":"gear"}), "gear");
    let item = &gear["view"]["slots"][0]["items"][0];
    request(
        &mut other,
        json!({"op":"pin","key":item["key"],"pinned":true}),
        "gear",
    );
    let current = read(&store);
    assert_eq!(current.revision, pending.revision + 1);
    assert!(current.journal == pending.journal);
    let visible = journal(&mut other);
    assert!(!visible.is_empty());

    let rejected = session.request(json!({"op":"settle"}));
    assert_eq!(rejected["ok"], false);
    assert_eq!(rejected["page"], "home");
    assert_eq!(rejected["home"]["revision"], current.revision.to_string());
    assert_eq!(session.request(finish)["ok"], false);
    assert!(journal(&mut session) == visible);
    // Сравниваем и сохранённые факты с рекордами, даже если экран их не выводит.
    assert!(read(&store) == current);
    assert_eq!(store.backup().unwrap(), Some(pending));
}

#[test]
fn повторное_завершение_не_должно_изменять_статистику_журнала() {
    let (dir, mut session, store) = open();
    let finish = pending_finish(&mut session, ENCOUNTERS);
    let before = read(&store);
    request(&mut session, json!({"op":"settle"}), "run_ack");
    let confirmed = read(&store);
    assert_eq!(confirmed.revision, before.revision + 1);
    assert_ne!(confirmed.journal, before.journal);
    let visible = journal(&mut Session::open(dir.path()).unwrap());

    request(&mut session, json!({"op":"settle"}), "run_ack");
    assert_eq!(read(&store), confirmed);
    let receipt = request(&mut session, finish.clone(), "receipt");
    assert_eq!(receipt["view"]["won"], true);
    assert_eq!(session.request(finish)["ok"], false);
    assert!(journal(&mut session) == visible);
    assert!(read(&store) == confirmed);
    assert_eq!(store.backup().unwrap(), Some(before));
}

#[test]
fn новая_кампания_с_теми_же_именами_не_должна_наследовать_журнал() {
    let (dir, mut session, store) = open();
    let finish = pending_finish(&mut session, 1);
    request(&mut session, json!({"op":"settle"}), "run_ack");
    request(&mut session, finish, "fight");
    request(&mut session, json!({"op":"home"}), "home");
    assert!(!journal(&mut session).is_empty());
    let original = read(&store);

    request(&mut session, json!({"op":"home"}), "home");
    request(&mut session, json!({"op":"saves"}), "saves");
    request(
        &mut session,
        json!({"op":"create","guild":original.guild,"founder":original.founder}),
        "home",
    );
    let library = Library::open(dir.path()).unwrap();
    let fresh = read(&library.slot(&library.selected().unwrap()).unwrap());
    assert_ne!(fresh.campaign, original.campaign);
    assert_eq!(fresh.founder, original.founder);
    assert_eq!(fresh.guild, original.guild);
    assert!(fresh.journal.is_none());
    assert!(journal(&mut session).is_empty());
    assert_eq!(read(&store), original);
}
