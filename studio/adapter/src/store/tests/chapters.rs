use super::*;
use crate::{library::Library, session::Session, transfer};
use serde_json::{Value, json};

// Прежняя Studio уже записала главы и расширение снаряжения.
// Последняя совместимая ревизия новее обоих исходных резервов.
fn old_slot() -> (TempDir, Store, State) {
    let dir = tempdir().unwrap();
    let library = Library::open(dir.path()).unwrap();
    let base = initial();
    library.insert_next("next-1", &base).unwrap();
    library.select("next-1").unwrap();
    let store = Store::open(&dir.path().join("next-1")).unwrap();
    let old = first_extended(&base);
    store.commit(&base, &old).unwrap();
    assert!(!store.root.join(BEFORE_CHAPTER_BATTLES).exists());
    (dir, store, old)
}

fn repeat(dir: &TempDir) -> Value {
    let mut session = Session::open(dir.path()).unwrap();
    let view = session.request(json!({"op":"chapters"}));
    assert_eq!(view["page"], "chapters");
    session.request(json!({"op":"chapter","key":view["view"]["key"],
        "order":{"kind":"repeat","stage":1,"count":1}}))
}

#[test]
fn первый_зачёт_должен_сохранить_последние_прежние_байты_после_двух_побед() {
    let (dir, store, old) = old_slot();
    // Убедимся, что сохранены исходные байты, включая пробелы вне тела.
    let mut bytes = fs::read(store.root.join(CURRENT)).unwrap();
    bytes.push(b'\n');
    fs::write(store.root.join(CURRENT), &bytes).unwrap();
    let original = store.root.join("studio-before-chapters.glstudio");
    let orders = store.root.join("studio-before-orders.glstudio");
    let early = fs::read(&original).unwrap();
    assert_ne!(early, bytes);
    fs::write(&orders, &early).unwrap();
    assert_eq!(repeat(&dir)["view"]["receipt"]["wins"], 1);
    let first = store.read().unwrap().unwrap();
    assert_eq!(first.skills.chapter_battles[&FOUNDER], 1);
    assert_eq!(repeat(&dir)["view"]["receipt"]["wins"], 1);
    assert_eq!(store.backup().unwrap(), Some(first));
    let reserve = store.root.join("studio-before-chapter-battles.glstudio");
    assert_eq!(fs::read(&reserve).unwrap(), bytes);
    assert_eq!(transfer::preview(&reserve).unwrap().0, old);
    assert_eq!(fs::read(original).unwrap(), early);
    assert_eq!(fs::read(orders).unwrap(), early);
}

#[test]
fn занятый_резерв_должен_отменить_награду_и_зачёт_владения() {
    let (dir, store, old) = old_slot();
    let reserve = store.root.join(BEFORE_CHAPTER_BATTLES);
    let current = fs::read(store.root.join(CURRENT)).unwrap();
    let backup = fs::read(store.root.join(BACKUP)).unwrap();
    // Даже читаемая ревизия той же кампании может отставать от текущей.
    fs::write(&reserve, &backup).unwrap();
    let reply = repeat(&dir);
    assert_eq!(reply["ok"], false);
    assert!(reply["view"]["receipt"].is_null());
    assert_eq!(fs::read(&reserve).unwrap(), backup);
    assert_eq!(fs::read(store.root.join(BACKUP)).unwrap(), backup);
    assert_eq!(fs::read(store.root.join(CURRENT)).unwrap(), current);
    assert_eq!(store.read().unwrap(), Some(old));
}

#[test]
fn пересоздание_после_прерывания_должно_зачесть_победу_один_раз() {
    let (dir, store, old) = old_slot();
    let reserve = store.root.join(BEFORE_CHAPTER_BATTLES);
    let bytes = fs::read(store.root.join(CURRENT)).unwrap();
    // Остановка после создания отдельной копии и до замены основных файлов.
    fs::write(&reserve, &bytes).unwrap();
    drop(store);
    assert_eq!(repeat(&dir)["view"]["receipt"]["wins"], 1);
    let reopened = Store::open(&dir.path().join("next-1")).unwrap();
    let saved = reopened.read().unwrap().unwrap();
    assert_eq!(saved.skills.chapter_battles[&FOUNDER], 1);
    assert_eq!(
        saved.trails.chapters.wins[0],
        old.trails.chapters.wins[0] + 1
    );
    assert!(reopened.commit(&old, &saved).is_err());
    assert_eq!(reopened.read().unwrap(), Some(saved));
    assert_eq!(fs::read(reserve).unwrap(), bytes);
}

#[test]
fn восстановленная_копия_должна_создать_свой_резерв_без_зачёта_прежних_побед() {
    let (dir, store, old) = old_slot();
    assert_eq!(repeat(&dir)["view"]["receipt"]["wins"], 1);
    let source = store.root.join(BEFORE_CHAPTER_BATTLES);
    let restored = transfer::preview(&source).unwrap().0;
    assert_eq!(restored, old);
    let library = Library::open(dir.path()).unwrap();
    library.insert_next("next-2", &restored).unwrap();
    library.select("next-2").unwrap();
    let copy = Store::open(&dir.path().join("next-2")).unwrap();
    assert_eq!(copy.read().unwrap(), Some(old));
    assert!(!copy.root.join(BEFORE_CHAPTER_BATTLES).exists());
    assert_eq!(repeat(&dir)["view"]["receipt"]["wins"], 1);
    assert_eq!(copy.read().unwrap(), store.read().unwrap());
    assert_eq!(
        fs::read(copy.root.join(BEFORE_CHAPTER_BATTLES)).unwrap(),
        fs::read(source).unwrap()
    );
}

#[test]
fn импорт_с_владением_не_должен_создавать_ложную_совместимую_копию() {
    let (dir, store, _) = old_slot();
    assert_eq!(repeat(&dir)["view"]["receipt"]["wins"], 1);
    let credited = store.read().unwrap().unwrap();
    let (_other, imported) = empty();
    imported.initialize(&credited).unwrap();
    imported.commit(&credited, &pin(&credited)).unwrap();
    assert!(!imported.root.join(BEFORE_CHAPTER_BATTLES).exists());
    assert_eq!(imported.backup().unwrap(), Some(credited));
}
