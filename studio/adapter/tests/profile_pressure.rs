use guild_studio::{library::Library, session::Session, transfer};
use guild_systems::campaign::State;
use serde_json::{Value, json};
use std::{fs, num::NonZeroU128, path::Path, sync::Barrier, thread};
use tempfile::tempdir;

fn go(session: &mut Session, request: Value, page: &str) -> Value {
    let reply = session.request(request);
    assert_eq!(reply["ok"], true, "{}", reply["error"]);
    assert_eq!(reply["page"], page);
    reply
}

fn menu(session: &mut Session) -> Value {
    go(session, json!({"op":"saves"}), "saves")
}

fn confirm(preview: &Value) -> Value {
    let key = preview["view"]["preview"]["key"].as_str().unwrap();
    json!({"op":"confirm_copy","key":key})
}

fn prepare(session: &mut Session, path: &Path) -> Value {
    menu(session);
    confirm(&go(session, json!({"op":"preview","path":path}), "saves"))
}

fn current(menu: &Value) -> &str {
    let rows = menu["view"]["rows"].as_array().unwrap();
    let mut selected = rows.iter().filter(|row| row["current"] == true);
    let row = selected.next().unwrap();
    assert!(selected.next().is_none());
    row["number"].as_str().unwrap()
}

fn must_select(menu: &Value) {
    assert_eq!(menu["home"], json!({}));
    assert_eq!(menu["view"]["requires_selection"], true);
    let rows = menu["view"]["rows"].as_array().unwrap();
    assert!(!rows.is_empty());
    assert!(rows.iter().all(|row| row["current"] == false));
}

#[test]
fn одновременные_импорты_при_занятом_выборе_должны_сохранить_обе_копии_ровно_по_разу() {
    let dir = tempdir().unwrap();
    let root = dir.path();
    let mut first = Session::open(root).unwrap();
    let mut second = Session::open(root).unwrap();
    let library = Library::open(root).unwrap();
    let demo = library.slot("demo").unwrap();
    let original = demo.read().unwrap().unwrap();
    let source = |id, founder: &str| {
        let state = State::new(NonZeroU128::new(id).unwrap(), "r02", "Север", founder).unwrap();
        let path = root.join(format!("{id}.glstudio"));
        transfer::export_new(&path, &state).unwrap();
        (path, state)
    };
    let (a, left) = source(1, "Рен");
    let (b, right) = source(2, "Лин");
    let one = prepare(&mut first, &a);
    let two = prepare(&mut second, &b);
    assert_eq!(first.request(two.clone())["ok"], false);
    assert_eq!(second.request(one.clone())["ok"], false);

    // Между просмотром и записью появился незаконченный слот. Занимаем
    // только выбор, чтобы исход подтверждений не зависел от порядка потоков.
    let occupied = root.join("slot-1");
    fs::create_dir(&occupied).unwrap();
    fs::write(occupied.join("pending"), b"1").unwrap();
    let lock = fs::File::create(root.join("studio-selection.lock")).unwrap();
    lock.try_lock().unwrap();
    let start = Barrier::new(2);
    let submit = |s: &mut Session, command: &Value| {
        start.wait();
        go(s, command.clone(), "saves")
    };
    let (x, y) = thread::scope(|scope| {
        let other = scope.spawn(|| submit(&mut second, &two));
        (submit(&mut first, &one), other.join().unwrap())
    });
    drop(lock);

    for (s, reply, command) in [(&mut first, x, one), (&mut second, y, two)] {
        assert_eq!(reply["view"]["preview"], json!({}));
        assert!(!reply["view"]["message"].as_str().unwrap().is_empty());
        // Выбор не подтверждён. Показать исходный двор до явного входа нельзя.
        must_select(&reply);
        assert_eq!(s.request(command)["ok"], false);
    }
    assert_eq!(library.selected().unwrap(), "demo");
    assert_eq!(demo.read().unwrap(), Some(original));
    assert_eq!(library.list().unwrap(), ["demo", "slot-2", "slot-3"]);
    assert_eq!(fs::read(occupied.join("pending")).unwrap(), b"1");

    // Пока соседняя запись не опубликована, первый ответ может содержать
    // только одну копию. Сверяем полный список после завершения обоих запросов.
    let list = menu(&mut first);
    must_select(&list);
    let rows = list["view"]["rows"].as_array().unwrap();
    assert_eq!(rows.len(), 3);
    let mut expected = vec![left, right];
    for (slot, row) in (2..=3).zip(&rows[1..]) {
        let store = library.slot(&format!("slot-{slot}")).unwrap();
        let saved = store.read().unwrap().unwrap();
        let index = expected
            .iter()
            .position(|state| state == &saved)
            .expect("Снимок подменён или записан повторно");
        expected.swap_remove(index);
        assert_eq!(row["number"], format!("Кампания №{slot}"));
        assert_eq!(row["valid"], true);
        assert_eq!(row["label"], saved.guild);
        assert!(row["detail"].as_str().unwrap().contains(&saved.founder));
        assert_eq!(row["meta"]["founder"], saved.founder);
        assert!(row["meta"]["created_at"].is_u64());
        assert_eq!(row["meta"]["last_played_at"], Value::Null);
    }
}

#[test]
fn восстановление_в_другом_окне_должно_разделить_записи_и_потребовать_явный_выбор() {
    let dir = tempdir().unwrap();
    let root = dir.path();
    let mut restoring = Session::open(root).unwrap();
    let mut importing = Session::open(root).unwrap();
    let library = Library::open(root).unwrap();
    let demo = library.slot("demo").unwrap();
    let original = demo.read().unwrap().unwrap();
    let source = root.join("copy.glstudio");
    transfer::export_new(&source, &original).unwrap();

    go(&mut restoring, json!({"op":"begin"}), "fight");
    go(&mut restoring, json!({"op":"home"}), "home");
    let changed = demo.read().unwrap().unwrap();
    let list = menu(&mut restoring);
    let key = &list["view"]["rows"][0]["key"];
    let backup = go(&mut restoring, json!({"op":"backup","key":key}), "saves");
    let import = prepare(&mut importing, &source);
    let imported = go(&mut importing, import, "home");
    assert_eq!(library.selected().unwrap(), "slot-1");
    let restored = go(&mut restoring, confirm(&backup), "home");
    assert_eq!(restored["home"], imported["home"]);
    assert_eq!(library.selected().unwrap(), "slot-2");

    // Обе подписи и снимки совпадают. Запись из первого слота после
    // восстановления должна попасть именно в него, не меняя выбор для запуска.
    let fight = go(&mut importing, json!({"op":"begin"}), "fight");
    go(&mut importing, json!({"op":"home"}), "home");
    // При входе в список окно обнаруживает новый указатель запуска.
    // Данные обоих слотов по-прежнему доступны для явного выбора.
    must_select(&menu(&mut importing));
    assert_eq!(current(&menu(&mut restoring)), "Кампания №2");
    let first = library.slot("slot-1").unwrap();
    let second = library.slot("slot-2").unwrap();
    let updated = first.read().unwrap().unwrap();
    assert_eq!(fight["home"]["revision"], updated.revision.to_string());
    assert_eq!(updated.revision, original.revision + 1);
    assert_eq!(first.backup().unwrap(), Some(original.clone()));
    assert_eq!(second.read().unwrap(), Some(original.clone()));
    assert_eq!(second.backup().unwrap(), None);
    assert_eq!(demo.read().unwrap(), Some(changed));
    assert_eq!(demo.backup().unwrap(), Some(original));

    let mut reopened = Session::open(root).unwrap();
    let home = go(&mut reopened, json!({"op":"home"}), "home");
    assert_eq!(home["home"], restored["home"]);
    assert_eq!(current(&menu(&mut reopened)), "Кампания №2");
}
