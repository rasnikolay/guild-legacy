use guild_studio::{library::Library, session::Session, wire};
use guild_systems::campaign::ENCOUNTERS;
use serde_json::{Value, json};
use std::{fs, path::Path};
use tempfile::tempdir;

const CURRENT: &str = "studio-current.bin";
const BACKUP: &str = "studio-backup.bin";
const SELECTED: &str = "studio-selected";

fn go(s: &mut Session, request: Value, page: &str) -> Value {
    let reply = s.request(request);
    assert_eq!(reply["ok"], true, "{}", reply["error"]);
    assert_eq!(reply["page"], page);
    reply
}

fn bytes(path: &Path) -> Option<Vec<u8>> {
    match fs::read(path) {
        Ok(data) => Some(data),
        Err(e) if e.kind() == std::io::ErrorKind::NotFound => None,
        Err(e) => panic!("Не удалось прочитать {path:?}: {e}"),
    }
}

struct Original<'a> {
    slot: &'a Path,
    current: Option<Vec<u8>>,
    backup: Vec<u8>,
}

impl<'a> Original<'a> {
    fn capture(slot: &'a Path) -> Self {
        Self {
            slot,
            current: bytes(&slot.join(CURRENT)),
            backup: fs::read(slot.join(BACKUP)).unwrap(),
        }
    }

    fn check(&self) {
        assert!(
            bytes(&self.slot.join(CURRENT)) == self.current,
            "Основная запись изменилась"
        );
        assert!(
            fs::read(self.slot.join(BACKUP)).unwrap() == self.backup,
            "Резерв изменился"
        );
    }
}

fn recover(root: &Path, original: Original<'_>, session: Option<Session>) {
    let library = Library::open(root).unwrap();
    let before = library.list().unwrap();
    let choice = bytes(&root.join(SELECTED));
    let expected = wire::decode(&original.backup).unwrap();
    let valid = original
        .current
        .as_deref()
        .is_some_and(|b| wire::decode(b).is_ok());
    // Используем ключ из первого ответа, как при показе меню в клиенте.
    let (mut s, menu) = match session {
        Some(mut s) => {
            // После завершённой вылазки новая попытка требует записи.
            let reply = s.request(json!({"op":"begin"}));
            assert_eq!(reply["ok"], false);
            assert_eq!(reply["page"], "saves", "{}", reply["error"]);
            assert!(!reply["view"]["message"].as_str().unwrap().is_empty());
            (s, reply)
        }
        None => {
            let mut s = Session::open(root).unwrap();
            let menu = go(&mut s, json!({"op":"home"}), "saves");
            (s, menu)
        }
    };
    original.check();
    assert_eq!(menu["home"], json!({}));
    assert_eq!(menu["view"]["requires_selection"], true);
    let rows = menu["view"]["rows"].as_array().unwrap();
    assert!(rows.iter().all(|row| row["current"] == false));
    let mut matching = rows.iter().filter(|row| row["valid"] == valid);
    let row = matching.next().expect("В списке нет исходной записи");
    assert!(matching.next().is_none());
    let preview = go(&mut s, json!({"op":"backup","key":row["key"]}), "saves");
    let copy = &preview["view"]["preview"];
    assert_eq!(copy["label"], expected.guild);
    assert!(copy["key"].is_string());
    assert_eq!(library.list().unwrap(), before);
    assert_eq!(bytes(&root.join(SELECTED)), choice);
    original.check();

    let confirm = json!({"op":"confirm_copy","key":copy["key"]});
    let restored = go(&mut s, confirm.clone(), "home");
    let selected = library.selected().unwrap();
    assert!(!before.contains(&selected));
    assert_eq!(s.request(confirm)["ok"], false);
    drop(s);
    let mut reopened = Session::open(root).unwrap();
    let home = go(&mut reopened, json!({"op":"home"}), "home");
    assert_eq!(home["home"], restored["home"]);
    assert_eq!(home["home"]["revision"], expected.revision.to_string());
    assert_eq!(library.selected().unwrap(), selected);
    assert_eq!(library.list().unwrap().len(), before.len() + 1);
    assert_eq!(
        library.slot(&selected).unwrap().read().unwrap(),
        Some(expected)
    );
    original.check();
}

fn damage_after_expedition(root: &Path) -> Session {
    let mut s = Session::open(root).unwrap();
    let mut fight = go(&mut s, json!({"op":"begin"}), "fight");
    for room in 1..=ENCOUNTERS {
        assert_eq!(fight["home"]["room"], room);
        assert!((0..1800).any(|_| {
            let frame = s.pulse(1).unwrap();
            assert_eq!(frame["finished"], frame["settle"] == true);
            frame["finished"] == true
        }));
        go(&mut s, json!({"op":"settle"}), "run_ack");
        let next = if room == ENCOUNTERS {
            "receipt"
        } else {
            "fight"
        };
        fight = go(&mut s, json!({"op":"finish","key":fight["key"]}), next);
    }
    assert_eq!(fight["view"]["won"], true);
    let previous = wire::decode(&fs::read(root.join(BACKUP)).unwrap()).unwrap();
    assert_eq!(previous.active.unwrap().encounter, ENCOUNTERS);
    assert!(previous.last.is_none());
    fs::write(root.join(CURRENT), b"broken").unwrap();
    s
}

#[test]
fn перезапуск_после_повреждения_итога_должен_предложить_резерв_вылазки() {
    let dir = tempdir().unwrap();
    let root = dir.path();
    drop(damage_after_expedition(root));
    recover(root, Original::capture(root), None);
}

#[test]
fn сбой_записи_после_вылазки_должен_оставить_доступ_к_резерву_без_перезапуска() {
    let dir = tempdir().unwrap();
    let root = dir.path();
    let s = damage_after_expedition(root);
    recover(root, Original::capture(root), Some(s));
}

#[test]
fn выбранный_слот_без_основной_записи_должен_дать_восстановить_единственный_резерв() {
    let dir = tempdir().unwrap();
    let root = dir.path();
    let mut s = Session::open(root).unwrap();
    go(&mut s, json!({"op":"saves"}), "saves");
    go(
        &mut s,
        json!({"op":"create","guild":"Север","founder":"Рен"}),
        "home",
    );
    go(&mut s, json!({"op":"begin"}), "fight");
    drop(s);
    let slot = root.join(Library::open(root).unwrap().selected().unwrap());
    fs::rename(slot.join(CURRENT), root.join("detached.bin")).unwrap();
    recover(root, Original::capture(&slot), None);
}

#[test]
fn выбор_несуществующего_слота_должен_открыть_список_с_доступным_резервом() {
    let dir = tempdir().unwrap();
    let root = dir.path();
    let mut s = Session::open(root).unwrap();
    go(&mut s, json!({"op":"begin"}), "fight");
    drop(s);
    fs::write(root.join(SELECTED), b"slot-99").unwrap();
    recover(root, Original::capture(root), None);
    assert!(!root.join("slot-99").try_exists().unwrap());
}

#[test]
fn недоступная_запись_выбора_не_должна_помешать_создать_копию_резерва() {
    let dir = tempdir().unwrap();
    let root = dir.path();
    let mut s = Session::open(root).unwrap();
    go(&mut s, json!({"op":"begin"}), "fight");
    drop(s);
    let original = Original::capture(root);
    let library = Library::open(root).unwrap();
    let before = library.list().unwrap();
    let selection = root.join(SELECTED);
    fs::create_dir(&selection).unwrap();
    let mut s = Session::open(root).unwrap();
    let menu = go(&mut s, json!({"op":"home"}), "saves");
    let source = &menu["view"]["rows"][0];
    assert_eq!(source["current"], false);
    // Успешный ответ здесь означает новый список с отказом в открытии.
    let refused = go(&mut s, json!({"op":"open","key":source["key"]}), "saves");
    assert_eq!(refused["view"]["requires_selection"], true);
    assert_eq!(refused["home"], json!({}));
    assert!(!refused["view"]["message"].as_str().unwrap().is_empty());
    assert_eq!(refused["view"]["rows"][0]["current"], false);
    assert_eq!(
        s.request(json!({"op":"backup","key":source["key"]}))["ok"],
        false
    );
    assert_eq!(s.request(json!({"op":"begin"}))["ok"], false);
    assert!(s.pulse(1).is_err());
    assert!(library.selected().is_err());
    assert_eq!(library.list().unwrap(), before);
    original.check();

    let refreshed = go(&mut s, json!({"op":"home"}), "saves");
    assert_eq!(refreshed["home"], json!({}));
    assert_eq!(refreshed["view"]["requires_selection"], true);
    let source = &refreshed["view"]["rows"][0];
    let preview = go(&mut s, json!({"op":"backup","key":source["key"]}), "saves");
    let key = &preview["view"]["preview"]["key"];
    assert_eq!(library.list().unwrap(), before);
    original.check();
    let confirm = json!({"op":"confirm_copy","key":key});
    let saved = go(&mut s, confirm.clone(), "saves");
    assert_eq!(saved["home"], json!({}));
    assert_eq!(saved["view"]["requires_selection"], true);
    assert!(!saved["view"]["message"].as_str().unwrap().is_empty());
    assert_eq!(s.request(confirm)["ok"], false);
    assert!(library.selected().is_err());
    assert!(selection.is_dir());
    assert!(!root.join("studio-selected-next").try_exists().unwrap());
    assert_eq!(library.list().unwrap().len(), before.len() + 1);
    let rows = saved["view"]["rows"].as_array().unwrap();
    assert_eq!(rows.len(), 2);
    assert!(rows.iter().all(|row| row["current"] == false));
    let copy = rows
        .iter()
        .find(|row| row["number"] != source["number"])
        .unwrap();
    original.check();

    fs::remove_dir(selection).unwrap();
    let opened = go(&mut s, json!({"op":"open","key":copy["key"]}), "home");
    let selected = library.selected().unwrap();
    assert!(!before.contains(&selected));
    let mut restarted = Session::open(root).unwrap();
    let restored = go(&mut restarted, json!({"op":"home"}), "home");
    assert_eq!(restored["home"], opened["home"]);
    assert_eq!(library.selected().unwrap(), selected);
    assert_eq!(library.list().unwrap().len(), before.len() + 1);
    assert_eq!(
        library.slot(&selected).unwrap().read().unwrap(),
        Some(wire::decode(&original.backup).unwrap())
    );
    original.check();
}

fn pin(root: &Path, index: usize) -> Session {
    let mut s = Session::open(root).unwrap();
    let gear = go(&mut s, json!({"op":"gear"}), "gear");
    let key = &gear["view"]["slots"][0]["items"][index]["key"];
    go(&mut s, json!({"op":"pin","key":key,"pinned":true}), "gear");
    go(&mut s, json!({"op":"home"}), "home");
    s
}

fn row_key(s: &mut Session) -> Value {
    let menu = go(s, json!({"op":"saves"}), "saves");
    let row = &menu["view"]["rows"][0];
    assert_eq!(row["valid"], true);
    assert!(row["key"].is_string());
    row["key"].clone()
}

fn check_branch(op: &str, page: &str) {
    let dir = tempdir().unwrap();
    let other = tempdir().unwrap();
    let root = dir.path();
    let mut s = pin(root, 0);
    let old = row_key(&mut s);
    // В двух продолжениях одной базы закрепили разные вещи. Экран не обновляем.
    drop(pin(other.path(), 1));
    let first = Original::capture(root);
    let second = Original::capture(other.path());
    assert!(first.backup == second.backup);
    let a = wire::decode(first.current.as_deref().unwrap()).unwrap();
    let b = wire::decode(second.current.as_deref().unwrap()).unwrap();
    assert_eq!(a.campaign, b.campaign);
    assert_eq!(a.revision, b.revision);
    assert_ne!(a.inventory, b.inventory);
    fs::copy(other.path().join(CURRENT), root.join(CURRENT)).unwrap();
    let replaced = Original::capture(root);
    let external = tempfile::tempdir().unwrap();
    let target = external.path().join("copy.glstudio");
    let request = |key: Value| {
        let mut req = json!({"op":op,"key":key});
        if op == "export" {
            req["path"] = json!(target);
        }
        req
    };
    let refused = s.request(request(old));
    assert_eq!(refused["ok"], false);
    assert!(!target.try_exists().unwrap());
    assert!(!root.join(SELECTED).try_exists().unwrap());
    replaced.check();

    let fresh = row_key(&mut s);
    let reply = go(&mut s, request(fresh), page);
    if op == "open" {
        let gear = go(&mut s, json!({"op":"gear"}), "gear");
        assert_eq!(gear["view"]["slots"][0]["items"][1]["pinned"], true);
    } else if op == "backup" {
        assert!(reply["view"]["preview"]["key"].is_string());
    } else if op == "export" {
        assert_eq!(wire::decode(&fs::read(target).unwrap()).unwrap(), b);
    }
    replaced.check();
}

#[test]
fn старый_ключ_не_должен_открыть_другую_ветку_той_же_ревизии() {
    check_branch("open", "home");
}

#[test]
fn старый_ключ_не_должен_показать_резерв_после_смены_ветки_той_же_ревизии() {
    check_branch("backup", "saves");
}

#[test]
fn старый_ключ_не_должен_экспортировать_другую_ветку_той_же_ревизии() {
    check_branch("export", "saves");
}
