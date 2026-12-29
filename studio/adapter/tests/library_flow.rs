use guild_studio::session::Session;
use serde_json::{Value, json};
use std::{
    fs,
    path::{Path, PathBuf},
};
use tempfile::{TempDir, tempdir};

fn start() -> (TempDir, Session) {
    let dir = tempdir().unwrap();
    let session = Session::open(dir.path()).unwrap();
    (dir, session)
}

fn legacy(dir: &TempDir) -> PathBuf {
    let path = dir.path().join("source.glsave");
    fs::write(&path, include_bytes!("fixtures/equipped-v3.json")).unwrap();
    path
}

fn go(s: &mut Session, request: Value, page: &str) -> Value {
    let reply = s.request(request);
    assert_eq!(reply["ok"], true, "{}", reply["error"]);
    assert_eq!(reply["page"], page);
    reply
}

fn saves(s: &mut Session) -> Vec<Value> {
    let reply = go(s, json!({"op":"saves"}), "saves");
    let view = &reply["view"];
    assert_eq!(view["preview"], json!({}));
    assert!(view["message"].is_string());
    let rows = view["rows"].as_array().unwrap();
    for row in rows {
        for field in ["key", "label", "number", "detail"] {
            assert!(row[field].is_string(), "{field}");
        }
        assert!(row["valid"].is_boolean() && row["current"].is_boolean());
    }
    rows.clone()
}

// Номер различает записи с одинаковым названием. Ключ берём только из свежего списка.
fn current(rows: &[Value]) -> &str {
    let mut selected = rows.iter().filter(|r| r["current"] == true);
    let row = selected.next().expect("Нет выбранной кампании");
    assert!(selected.next().is_none());
    assert_eq!(row["valid"], true);
    row["number"].as_str().unwrap()
}

fn key<'a>(rows: &'a [Value], number: &str) -> &'a str {
    let row = rows.iter().find(|r| r["number"] == number).unwrap();
    row["key"].as_str().unwrap()
}

fn create(s: &mut Session, guild: &str) {
    saves(s);
    let reply = go(
        s,
        json!({"op":"create","guild":guild,"founder":"Рен"}),
        "home",
    );
    assert_eq!(reply["home"]["guild"], guild);
    assert_eq!(reply["home"]["founder"], "Рен");
}

fn open(s: &mut Session, number: &str) -> Value {
    let rows = saves(s);
    go(s, json!({"op":"open","key":key(&rows, number)}), "home")["home"].take()
}

fn preview(s: &mut Session, request: Value) -> Value {
    let reply = go(s, request, "saves");
    let preview = &reply["view"]["preview"];
    for field in ["key", "label", "detail", "note"] {
        assert!(preview[field].is_string(), "{field}");
    }
    json!({"op":"confirm_copy","key":preview["key"]})
}

fn export_request(s: &mut Session, path: &Path) -> Value {
    let rows = saves(s);
    json!({"op":"export","key":key(&rows, current(&rows)),"path":path})
}

fn change_weapon(s: &mut Session) -> Value {
    let gear = go(s, json!({"op":"gear"}), "gear");
    let key = &gear["view"]["slots"][0]["items"][0]["key"];
    go(s, json!({"op":"equip","key":key}), "gear");
    let home = go(s, json!({"op":"home"}), "home");
    assert_ne!(home["home"]["attack"], gear["home"]["attack"]);
    home["home"].clone()
}

#[test]
fn два_импорта_одного_файла_должны_сохранить_снаряжение_независимо() {
    let (dir, mut s) = start();
    let source = json!({"op":"preview","path":legacy(&dir)});
    let initial = saves(&mut s);
    let first = preview(&mut s, source.clone());
    let original = go(&mut s, first, "home");
    let after_first = saves(&mut s);
    let second = preview(&mut s, source);
    go(&mut s, second, "home");
    let changed = change_weapon(&mut s);
    let after_second = saves(&mut s);

    assert_eq!(after_second.len(), initial.len() + 2);
    assert_ne!(current(&initial), current(&after_first));
    assert_ne!(current(&initial), current(&after_second));
    assert_ne!(current(&after_first), current(&after_second));
    assert_eq!(open(&mut s, current(&after_first)), original["home"]);
    assert_eq!(open(&mut s, current(&after_second)), changed);
}

#[test]
fn отмена_не_должна_оставить_копию_или_возможность_подтверждения() {
    let (dir, mut s) = start();
    let before = saves(&mut s);
    let confirm = preview(&mut s, json!({"op":"preview","path":legacy(&dir)}));
    let cancelled = go(&mut s, json!({"op":"cancel_copy"}), "saves");
    assert_eq!(cancelled["view"]["preview"], json!({}));
    assert_eq!(s.request(confirm)["ok"], false);
    drop(s);
    let after = saves(&mut Session::open(dir.path()).unwrap());
    assert_eq!(after.len(), before.len());
    assert_eq!(current(&after), current(&before));
}

#[test]
fn подтверждение_должно_открыть_просмотренный_снимок_даже_после_замены_файла() {
    let (_root, mut s) = start();
    let dir = tempdir().unwrap();
    let source = dir.path().join("source.glstudio");
    let replacement = dir.path().join("replacement.glstudio");
    create(&mut s, "Север");
    let request = export_request(&mut s, &source);
    go(&mut s, request, "saves");
    create(&mut s, "Юг");
    let request = export_request(&mut s, &replacement);
    go(&mut s, request, "saves");
    let before = saves(&mut s);
    let confirm = preview(&mut s, json!({"op":"preview","path":source}));
    assert_ne!(fs::read(&source).unwrap(), fs::read(&replacement).unwrap());
    fs::copy(&replacement, &source).unwrap();
    let reply = go(&mut s, confirm, "home");
    assert_eq!(reply["home"]["guild"], "Север");
    let after = saves(&mut s);
    assert_eq!(after.len(), before.len() + 1);
    assert!(before.iter().all(|row| row["number"] != current(&after)));
}

#[test]
fn перезапуск_должен_открыть_выбранную_кампанию_вместо_последней_созданной() {
    let (dir, mut s) = start();
    create(&mut s, "Север");
    let first = saves(&mut s);
    create(&mut s, "Юг");
    let selected = open(&mut s, current(&first));
    assert_eq!(selected["guild"], "Север");
    drop(s);
    let mut next = Session::open(dir.path()).unwrap();
    assert_eq!(
        go(&mut next, json!({"op":"home"}), "home")["home"],
        selected
    );
    assert_eq!(current(&saves(&mut next)), current(&first));
}

#[test]
fn резерв_должен_открыться_отдельно_от_обновлённого_оригинала() {
    let (_dir, mut s) = start();
    let before = go(&mut s, json!({"op":"home"}), "home");
    let changed = change_weapon(&mut s);
    let original = saves(&mut s);
    create(&mut s, "Север");
    let rows = saves(&mut s);
    let confirm = preview(
        &mut s,
        json!({"op":"backup","key":key(&rows, current(&original))}),
    );
    let restored = go(&mut s, confirm, "home");
    assert_eq!(restored["home"], before["home"]);
    let after = saves(&mut s);
    assert_eq!(after.len(), rows.len() + 1);
    assert_ne!(current(&after), current(&original));
    assert_eq!(open(&mut s, current(&original)), changed);
    assert_eq!(open(&mut s, current(&after)), before["home"]);
}

#[test]
fn единственный_резерв_должен_пережить_восстановление_и_перезапуск() {
    let (dir, mut s) = start();
    let before = go(&mut s, json!({"op":"home"}), "home");
    change_weapon(&mut s);
    drop(s);

    // Убираем основную запись только внутри временной студии.
    let main = dir.path().join("studio-current.bin");
    fs::rename(&main, dir.path().join("detached.bin")).unwrap();
    let backup = dir.path().join("studio-backup.bin");
    let bytes = fs::read(&backup).unwrap();
    let mut s = Session::open(dir.path()).unwrap();
    let rows = saves(&mut s);
    let unavailable = rows.iter().find(|r| r["valid"] == false).unwrap();
    let confirm = preview(&mut s, json!({"op":"backup","key":unavailable["key"]}));
    go(&mut s, confirm, "home");
    drop(s);

    let mut next = Session::open(dir.path()).unwrap();
    assert_eq!(
        go(&mut next, json!({"op":"home"}), "home")["home"],
        before["home"]
    );
    let after = saves(&mut next);
    assert_ne!(unavailable["number"], current(&after));
    assert!(!main.exists());
    assert_eq!(fs::read(&backup).unwrap(), bytes);
}

#[test]
fn старый_ключ_строки_не_должен_переключить_кампанию() {
    let (_dir, mut s) = start();
    create(&mut s, "Север");
    let old = saves(&mut s);
    let other = old.iter().find(|row| row["current"] == false).unwrap();
    let before = saves(&mut s);
    assert_eq!(
        s.request(json!({"op":"open","key":other["key"]}))["ok"],
        false
    );
    assert_eq!(current(&saves(&mut s)), current(&before));
}

#[test]
fn сбой_выбора_после_импорта_должен_оставить_в_списке_ровно_одну_новую_копию() {
    let (dir, mut s) = start();
    let before = saves(&mut s);
    let confirm = preview(&mut s, json!({"op":"preview","path":legacy(&dir)}));
    let selection = dir.path().join("studio-selected");
    fs::create_dir(&selection).unwrap();
    let reply = go(&mut s, confirm.clone(), "saves");
    assert!(!reply["view"]["message"].as_str().unwrap().is_empty());
    assert_eq!(reply["view"]["preview"], json!({}));
    assert_eq!(
        reply["view"]["rows"].as_array().unwrap().len(),
        before.len() + 1
    );
    fs::remove_dir(&selection).unwrap();
    assert_eq!(s.request(confirm)["ok"], false);
    let after = saves(&mut s);
    assert_eq!(after.len(), before.len() + 1);
    let copy = after
        .iter()
        .find(|r| !before.iter().any(|old| old["number"] == r["number"]))
        .unwrap();
    assert!(
        reply["view"]["message"]
            .as_str()
            .unwrap()
            .contains(copy["number"].as_str().unwrap())
    );
    open(&mut s, copy["number"].as_str().unwrap());
}

#[test]
fn экспорт_другой_кампании_не_должен_стереть_исходный_файл() {
    let (_root, mut s) = start();
    let dir = tempdir().unwrap();
    let source = dir.path().join("source.glstudio");
    create(&mut s, "Север");
    let request = export_request(&mut s, &source);
    go(&mut s, request, "saves");
    let bytes = fs::read(&source).unwrap();
    create(&mut s, "Юг");
    let overwrite = export_request(&mut s, &source);
    assert_eq!(s.request(overwrite)["ok"], false);
    assert_eq!(fs::read(&source).unwrap(), bytes);
    saves(&mut s);
    let confirm = preview(&mut s, json!({"op":"preview","path":source}));
    assert_eq!(go(&mut s, confirm, "home")["home"]["guild"], "Север");
}
