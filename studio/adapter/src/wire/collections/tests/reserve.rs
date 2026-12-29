use super::*;
use crate::store::Store;
use guild_systems::forge::{self, Action};

const RESERVE: &str = "studio-before-collections.glstudio";

fn unlocked() -> State {
    let mut s = step(&base(), Command::Begin);
    while let Some(point) = s.active {
        s = step(
            &s,
            Command::Finish {
                point,
                won: true,
                steps: 50,
            },
        );
    }
    s
}

fn salvage(s: &State) -> State {
    let id = s.inventory.first_part().unwrap();
    let preview =
        forge::preview(&s.inventory, &s.treasury, s.revision, id, Action::Salvage).unwrap();
    step(s, Command::Forge(Box::new(preview)))
}

#[test]
fn разбор_и_повторная_выдача_должны_сохранить_первое_открытие_и_резерв() {
    let dir = tempfile::tempdir().unwrap();
    let store = Store::open(dir.path()).unwrap();
    let original = unlocked();
    store.initialize(&original).unwrap();
    let current = dir.path().join("studio-current.bin");
    let mut raw = fs::read(&current).unwrap();
    raw.push(b'\n');
    fs::write(&current, &raw).unwrap();
    let reserve = dir.path().join(RESERVE);
    assert!(!reserve.exists());
    let mut issued = original.clone();
    let first = receive(&mut issued, 50);
    store.commit(&original, &issued).unwrap();
    assert_eq!(fs::read(&reserve).unwrap(), raw);
    assert_eq!(transfer::preview(&reserve).unwrap().0, original);
    let spent = salvage(&issued);
    store.commit(&issued, &spent).unwrap();
    let reopened = Store::open(dir.path()).unwrap();
    let mut again = reopened.read().unwrap().unwrap();
    assert_eq!(again, spent);
    assert_eq!(
        saved(&again)["body"]["collections"],
        json!([first.get().to_string(), 1, []])
    );
    assert!(again.inventory.item(first).is_none());
    let next = receive(&mut again, 50);
    assert_ne!(next, first);
    reopened.commit(&spent, &again).unwrap();
    let s = reopened.read().unwrap().unwrap();
    assert_eq!(s.inventory.first_part(), Some(first));
    assert_eq!(s.inventory.found_parts(), Part::new(1).unwrap().bit());
    assert_eq!(
        saved(&s)["body"]["collections"][2],
        json!([[next.get().to_string(), 1]])
    );
    assert_eq!(reopened.backup().unwrap(), Some(spent));
    assert_eq!(fs::read(reserve).unwrap(), raw);
}

#[test]
fn прерванная_запись_должна_принять_только_точный_резерв() {
    let dir = tempfile::tempdir().unwrap();
    let store = Store::open(dir.path()).unwrap();
    let old = base();
    store.initialize(&old).unwrap();
    let file = dir.path().join(RESERVE);
    let raw = encode(&old).unwrap();
    fs::write(&file, &raw).unwrap();
    let mut next = old.clone();
    receive(&mut next, 50);
    store.commit(&old, &next).unwrap();
    assert!(store.commit(&old, &next).is_err());
    assert_eq!(store.read().unwrap(), Some(next));
    assert_eq!(fs::read(file).unwrap(), raw);
}

#[test]
fn занятое_место_резерва_должно_отменить_выдачу_без_изменения_копий() {
    let dir = tempfile::tempdir().unwrap();
    let store = Store::open(dir.path()).unwrap();
    let old = base();
    store.initialize(&old).unwrap();
    let before = step(&old, Command::Pin(old.inventory.storage()[0].id(), true));
    store.commit(&old, &before).unwrap();
    let file = dir.path().join(RESERVE);
    let stale = encode(&old).unwrap();
    fs::write(&file, &stale).unwrap();
    let mut next = before.clone();
    receive(&mut next, 50);
    assert!(store.commit(&before, &next).is_err());
    assert_eq!(store.read().unwrap(), Some(before));
    assert_eq!(store.backup().unwrap(), Some(old));
    assert_eq!(fs::read(file).unwrap(), stale);
}

#[test]
fn импорт_после_разбора_не_должен_создавать_ложный_резерв() {
    let mut s = unlocked();
    receive(&mut s, 50);
    let spent = salvage(&s);
    let dir = tempfile::tempdir().unwrap();
    let store = Store::open(dir.path()).unwrap();
    store.initialize(&spent).unwrap();
    let mut next = store.read().unwrap().unwrap();
    receive(&mut next, 50);
    store.commit(&spent, &next).unwrap();
    assert!(!dir.path().join(RESERVE).exists());
    assert_eq!(store.backup().unwrap(), Some(spent));
}

#[test]
fn маска_должна_подтверждаться_выдачей_даже_без_живых_частей() {
    let mut s = unlocked();
    receive(&mut s, 50);
    let spent = salvage(&s);
    let mut v = saved(&spent);
    v["body"]["collections"][1] = json!(Part::new(2).unwrap().bit());
    assert!(decode(&bytes(v)).is_err());
}

#[test]
fn формат_с_четырьмя_местами_не_должен_принимать_даже_пустую_опись_частей() {
    let mut s = unlocked();
    receive(&mut s, 50);
    let mut v = saved(&salvage(&s));
    v["format"] = json!(7);
    // В формате v7 остаётся награда обычной вылазки из последнего итога.
    let reward = s.last.unwrap().reward.unwrap().id.get().to_string();
    v["body"]["storage"]
        .as_array_mut()
        .unwrap()
        .retain(|row| row[0][0] == reward);
    v["body"].as_object_mut().unwrap().remove("loadouts");
    assert!(decode(&bytes(v.clone())).is_err());
    v["body"].as_object_mut().unwrap().remove("collections");
    assert!(decode(&bytes(v)).is_ok());
}
