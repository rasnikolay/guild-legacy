use super::*;
use guild_systems::{
    campaign::{Command, FOUNDER},
    ids::ItemId,
    inventory::Inventory,
};
use std::num::NonZeroU128;
use tempfile::{TempDir, tempdir};

mod chapters;

fn empty() -> (TempDir, Store) {
    let dir = tempdir().unwrap();
    let store = Store::open(&dir.path().join("trial")).unwrap();
    (dir, store)
}

fn initial() -> State {
    State::new(NonZeroU128::MAX, "test", "Тест", "Имя").unwrap()
}

fn begin(state: &State) -> State {
    state
        .apply(state.revision, Command::Begin)
        .unwrap()
        .unwrap()
}

// Смена защиты требует ровно одну запись и не резервирует новую награду.
fn pin(state: &State) -> State {
    let id = state
        .inventory
        .equipped(FOUNDER)
        .unwrap()
        .get(guild_systems::inventory::Slot::Blade)
        .unwrap()
        .id();
    state
        .apply(state.revision, Command::Pin(id, true))
        .unwrap()
        .unwrap()
}

fn saved() -> (TempDir, Store, State) {
    let (dir, store) = empty();
    let base = initial();
    store.initialize(&base).unwrap();
    (dir, store, base)
}

#[test]
fn открытие_не_должно_принимать_относительный_путь() {
    assert!(Store::open(Path::new("trial")).is_err());
}

#[test]
fn инициализация_должна_занять_пустое_место_только_один_раз() {
    let (_dir, store) = empty();
    assert_eq!(store.read().unwrap(), None);
    let base = initial();
    store.initialize(&base).unwrap();
    assert!(store.initialize(&begin(&base)).is_err());
    assert_eq!(store.read().unwrap(), Some(base));
    assert_eq!(store.backup().unwrap(), None);
}

#[test]
fn второй_читатель_не_должен_перезаписать_результат_первого() {
    let (_dir, first, _) = saved();
    let second = Store::open(&first.root).unwrap();
    let a = first.read().unwrap().unwrap();
    let b = second.read().unwrap().unwrap();
    let next = begin(&a);
    first.commit(&a, &next).unwrap();
    let mut stale = begin(&b);
    stale.guild = "Другая".into();
    assert!(second.commit(&b, &stale).is_err());
    assert_eq!(second.read().unwrap(), Some(next));
    assert_eq!(second.backup().unwrap(), Some(a));
}

#[test]
fn вторая_запись_должна_оставить_в_резерве_точные_байты_первой() {
    let (_dir, store, base) = saved();
    let first = begin(&base);
    store.commit(&base, &first).unwrap();
    let bytes = fs::read(store.root.join(CURRENT)).unwrap();
    let finish = Command::Finish {
        point: first.active.unwrap(),
        won: false,
        steps: 1,
    };
    let second = first.apply(first.revision, finish).unwrap().unwrap();
    store.commit(&first, &second).unwrap();
    assert_eq!(fs::read(store.root.join(BACKUP)).unwrap(), bytes);
    assert_eq!(store.read().unwrap(), Some(second));
}

#[test]
fn повтор_после_остановки_между_заменами_должен_принять_прочитанную_базу() {
    let (_dir, store, base) = saved();
    fs::copy(store.root.join(CURRENT), store.root.join(BACKUP)).unwrap();
    let reopened = Store::open(&store.root).unwrap();
    let current = reopened.read().unwrap().unwrap();
    let next = begin(&current);
    reopened.commit(&current, &next).unwrap();
    assert_eq!(reopened.read().unwrap(), Some(next));
    assert_eq!(reopened.backup().unwrap(), Some(base));
}

#[test]
fn повтор_после_потери_ответа_не_должен_сдвинуть_резерв() {
    let (_dir, store, base) = saved();
    let next = begin(&base);
    store.commit(&base, &next).unwrap();
    let reopened = Store::open(&store.root).unwrap();
    assert!(reopened.commit(&base, &next).is_err());
    assert_eq!(reopened.read().unwrap(), Some(next));
    assert_eq!(reopened.backup().unwrap(), Some(base));
}

#[test]
fn запись_не_должна_принимать_другую_базу_той_же_ревизии() {
    let (_dir, store, base) = saved();
    let mut other = base.clone();
    other.guild = "Другая".into();
    assert!(store.commit(&other, &begin(&other)).is_err());
    assert_eq!(store.read().unwrap(), Some(base));
}

#[test]
fn запись_не_должна_пропускать_ревизии() {
    let (_dir, store, base) = saved();
    let mut next = begin(&base);
    next.revision += 1;
    assert!(store.commit(&base, &next).is_err());
    assert_eq!(store.backup().unwrap(), None);
}

#[test]
fn запись_не_должна_менять_кампанию() {
    let (_dir, store, base) = saved();
    let mut next = begin(&base);
    next.campaign = NonZeroU128::MIN;
    assert!(store.commit(&base, &next).is_err());
    assert_eq!(store.read().unwrap(), Some(base));
}

#[test]
fn ревизия_должна_достичь_предела_без_перехода_к_началу() {
    let (_dir, store) = empty();
    let mut base = initial();
    base.revision = u64::MAX - 1;
    store.initialize(&base).unwrap();
    assert!(matches!(
        base.apply(base.revision, Command::Begin),
        Err(guild_systems::campaign::Error::Overflow)
    ));
    let last = pin(&base);
    assert_eq!(last.revision, u64::MAX);
    store.commit(&base, &last).unwrap();
    assert!(store.commit(&last, &initial()).is_err());
    assert_eq!(store.read().unwrap(), Some(last));
    assert_eq!(store.backup().unwrap(), Some(base));
}

#[test]
fn запись_должна_сохранить_все_разряды_счётчика_имущества() {
    let (_dir, store) = empty();
    let mut base = initial();
    let gear = base.inventory.equipped(FOUNDER).unwrap().clone();
    base.inventory =
        Inventory::restore(ItemId::new(u128::MAX).unwrap(), [(FOUNDER, gear)], vec![]).unwrap();
    store.initialize(&base).unwrap();
    assert!(matches!(
        base.apply(base.revision, Command::Begin),
        Err(guild_systems::campaign::Error::Inventory(
            guild_systems::inventory::InventoryError::IdExhausted
        ))
    ));
    let next = pin(&base);
    store.commit(&base, &next).unwrap();
    assert_eq!(store.read().unwrap(), Some(next));
    assert_eq!(store.backup().unwrap(), Some(base));
}

#[test]
fn повреждённая_копия_должна_сохраниться_с_доступным_резервом() {
    let (_dir, store, base) = saved();
    let next = begin(&base);
    store.commit(&base, &next).unwrap();
    let path = store.root.join(CURRENT);
    fs::write(&path, b"broken").unwrap();
    assert!(store.read().is_err());
    assert!(store.initialize(&base).is_err());
    assert!(store.commit(&base, &next).is_err());
    assert_eq!(fs::read(path).unwrap(), b"broken");
    assert_eq!(store.backup().unwrap(), Some(base));
}

#[test]
fn единственный_резерв_должен_допускать_восстановление_в_отдельной_папке() {
    let (_dir, store, base) = saved();
    store.commit(&base, &begin(&base)).unwrap();
    fs::remove_file(store.root.join(CURRENT)).unwrap();
    assert!(store.read().is_err());
    assert!(store.initialize(&base).is_err());
    let (_other_dir, other) = empty();
    other.initialize(&store.backup().unwrap().unwrap()).unwrap();
    assert_eq!(other.read().unwrap(), Some(base.clone()));
    assert_eq!(store.backup().unwrap(), Some(base));
}

#[test]
fn запись_не_должна_заменять_повреждённый_резерв() {
    let (_dir, store, base) = saved();
    let path = store.root.join(BACKUP);
    fs::write(&path, b"broken").unwrap();
    assert!(store.commit(&base, &begin(&base)).is_err());
    assert_eq!(fs::read(path).unwrap(), b"broken");
    assert_eq!(store.read().unwrap(), Some(base));
}

#[test]
fn чтение_не_должно_принимать_снимок_сверх_предела() {
    let (_dir, store, base) = saved();
    let mut bytes = encode(&base).unwrap();
    bytes.resize(MAX_BYTES + 1, b' ');
    fs::write(store.root.join(CURRENT), &bytes).unwrap();
    assert!(store.read().is_err());
    assert!(store.initialize(&base).is_err());
    assert_eq!(fs::read(store.root.join(CURRENT)).unwrap(), bytes);
}

#[test]
fn занятая_копия_должна_отказать_сразу_и_освободиться_с_файлом() {
    let (_dir, store, base) = saved();
    let other = Store::open(&store.root).unwrap();
    let lock = store.lock().unwrap();
    assert!(other.commit(&base, &begin(&base)).is_err());
    drop(lock);
    assert_eq!(other.read().unwrap(), Some(base));
}

#[cfg(unix)]
#[test]
fn запись_не_должна_следовать_ссылке_на_файл_блокировки() {
    let (dir, store) = empty();
    let target = dir.path().join("target");
    std::os::unix::fs::symlink(&target, store.root.join(LOCK)).unwrap();
    assert!(store.initialize(&initial()).is_err());
    assert!(!target.exists());
}

fn first_extended(s: &State) -> State {
    let mut next = s.clone();
    for number in 1..=10 {
        next.earn_road(guild_systems::chapters::Stage::new(number).unwrap())
            .unwrap();
    }
    next.finish_road_change().unwrap();
    next
}

#[test]
fn расширение_должно_сохранить_байты_v7_после_смены_обычного_резерва() {
    let (_dir, store, old) = saved();
    let bytes = fs::read(store.root.join(CURRENT)).unwrap();
    assert_eq!(crate::wire::version(&bytes), Some(7));
    let next = first_extended(&old);
    store.commit(&old, &next).unwrap();
    let encoded = fs::read(store.root.join(CURRENT)).unwrap();
    assert_eq!(crate::wire::version(&encoded), Some(8));
    store.commit(&next, &pin(&next)).unwrap();
    assert_eq!(fs::read(store.root.join(BACKUP)).unwrap(), encoded);
    assert_eq!(fs::read(store.root.join(BEFORE_EQUIPMENT)).unwrap(), bytes);
}

#[test]
fn занятое_место_до_расширения_не_должно_менять_файлы() {
    let (_dir, store, old) = saved();
    let bytes = fs::read(store.root.join(CURRENT)).unwrap();
    let other = State::new(NonZeroU128::MIN, "test", "Тест", "Имя").unwrap();
    let other = encode(&other).unwrap();
    fs::write(store.root.join(BEFORE_EQUIPMENT), &other).unwrap();
    assert!(store.commit(&old, &first_extended(&old)).is_err());
    assert_eq!(fs::read(store.root.join(CURRENT)).unwrap(), bytes);
    assert_eq!(fs::read(store.root.join(BEFORE_EQUIPMENT)).unwrap(), other);
    assert!(!store.root.join(BACKUP).exists());
}

#[test]
fn план_должен_сохранить_исходную_версию_при_переходе_на_расширенную_запись() {
    let before = initial();
    let next = first_extended(&before);
    for (version, first) in [
        (4, Some(BEFORE_GRANTS)),
        (6, Some(BEFORE_CATALOGUE)),
        (7, None),
        (8, None),
    ] {
        let plan = plan_write(version, &before, &next);
        let names = plan.iter().map(|p| p.name).collect::<Vec<_>>();
        if let Some(first) = first {
            assert_eq!(names.first(), Some(&first));
        }
        assert_eq!(names.contains(&BEFORE_EQUIPMENT), version != 8);
    }
}
