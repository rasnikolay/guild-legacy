use super::*;
use guild_systems::{campaign::Error, chapters::Stage};
use std::path::Path;
use tempfile::tempdir;

const CURRENT: &str = "studio-current.bin";
const WORKS: &str = "studio-before-works.glstudio";
const ORDERS: &str = "studio-before-orders.glstudio";
const BATCHES: &str = "studio-before-batch.glstudio";
const COLLECTIONS: &str = "studio-before-collections.glstudio";

// Входящие байты могут отличаться от повторного кодирования того же состояния.
fn commit(root: &Path, before: &State, after: &State, reserve: Option<&str>) {
    let current = root.join(CURRENT);
    let mut bytes = fs::read(&current).unwrap();
    bytes.push(b'\n');
    fs::write(&current, &bytes).unwrap();
    Store::open(root).unwrap().commit(before, after).unwrap();
    let reopened = Store::open(root).unwrap();
    assert_eq!(reopened.read().unwrap().as_ref(), Some(after));
    assert_eq!(reopened.backup().unwrap().as_ref(), Some(before));
    if let Some(name) = reserve {
        let path = root.join(name);
        assert_eq!(fs::read(&path).unwrap(), bytes);
        assert_eq!(transfer::preview(&path).unwrap().0, *before);
    }
}

fn sequence(actions: [Action; 3]) -> State {
    let dir = tempdir().unwrap();
    let root = dir.path();
    let mut s = yard(NOW);
    Store::open(root).unwrap().initialize(&s).unwrap();
    let mut snapshots = Vec::new();
    for action in actions {
        let next = step(&s, NOW, action);
        let reserve = match action {
            Build(_) => Some(WORKS),
            _ if s.trails.lands.completed == [0; 4] => Some(ORDERS),
            BATCH => Some(BATCHES),
            _ => None,
        };
        commit(root, &s, &next, reserve);
        if let Some(name) = reserve {
            snapshots.push((name, fs::read(root.join(name)).unwrap()));
        }
        s = next;
    }
    assert_eq!(s.trails.lands.completed, [0, 3, 0, 0]);
    assert_eq!(s.trails.lands.order_commands, Some(2));
    assert_eq!(s.treasury.balance().gold, 18);
    assert_eq!(s.land_views(NOW).map(|p| p.stock), [18, 192, 30, 0, 0, 0]);
    assert_eq!(raw(&s)[4], 2);
    assert_eq!(root.join(BATCHES).exists(), snapshots.len() == 3);
    let second = step(&s, NOW + 30, Build(1));
    commit(root, &s, &second, None);
    for (name, bytes) in snapshots {
        assert_eq!(fs::read(root.join(name)).unwrap(), bytes);
    }
    second
}

#[test]
fn стройка_с_одиночной_сдачей_и_партией_должна_дать_один_итог_при_любом_порядке() {
    let work = Build(0);
    let expected = sequence([work, SINGLE, BATCH]);
    for actions in [
        [work, BATCH, SINGLE],
        [SINGLE, work, BATCH],
        [BATCH, work, SINGLE],
        [SINGLE, BATCH, work],
        [BATCH, SINGLE, work],
    ] {
        assert_eq!(sequence(actions), expected, "{actions:?}");
    }
}

#[test]
fn занятый_резерв_должен_отменить_расход_и_сохранить_обе_ревизии() {
    let dir = tempdir().unwrap();
    let store = Store::open(dir.path()).unwrap();
    let initial = yard(NOW);
    store.initialize(&initial).unwrap();
    let s = step(&initial, NOW, BATCH);
    store.commit(&initial, &s).unwrap();
    let current = dir.path().join(CURRENT);
    let backup = dir.path().join("studio-backup.bin");
    let reserve = dir.path().join(WORKS);
    let original = fs::read(&current).unwrap();
    let previous = fs::read(&backup).unwrap();
    let mut similar = original.clone();
    similar.push(b'\n');
    for occupied in [&previous, &similar] {
        fs::write(&reserve, occupied).unwrap();
        assert!(store.commit(&s, &step(&s, NOW, Build(1))).is_err());
        assert_eq!(fs::read(&current).unwrap(), original);
        assert_eq!(fs::read(&backup).unwrap(), previous);
        assert_eq!(&fs::read(&reserve).unwrap(), occupied);
    }
}

#[test]
fn прежняя_смета_после_сдачи_не_должна_списать_запас_или_занять_резерв() {
    let dir = tempdir().unwrap();
    let store = Store::open(dir.path()).unwrap();
    let before = yard(NOW);
    store.initialize(&before).unwrap();
    let quote = step(&before, NOW, Build(0));
    let sold = step(&before, NOW, SINGLE);
    store.commit(&before, &sold).unwrap();
    assert!(sold.yard_works(NOW)[0].can_build);
    assert!(store.commit(&before, &quote).is_err());
    assert_eq!(
        sold.apply_land(before.revision, NOW, Build(0)),
        Err(Error::StaleRevision)
    );
    assert_eq!(store.read().unwrap().as_ref(), Some(&sold));
    assert!(!dir.path().join(WORKS).exists());
    commit(dir.path(), &sold, &step(&sold, NOW, Build(0)), Some(WORKS));
}

#[test]
fn точный_резерв_после_сбоя_должен_пропустить_оплату_лишь_один_раз() {
    let dir = tempdir().unwrap();
    let store = Store::open(dir.path()).unwrap();
    let s = step(&yard(NOW), NOW, SINGLE);
    store.initialize(&s).unwrap();
    let reserve = dir.path().join(WORKS);
    let bytes = fs::read(dir.path().join(CURRENT)).unwrap();
    fs::write(&reserve, &bytes).unwrap();
    let paid = step(&s, NOW, Build(1));
    store.commit(&s, &paid).unwrap();
    let reopened = Store::open(dir.path()).unwrap();
    assert!(reopened.commit(&s, &paid).is_err());
    let restored = reopened.read().unwrap().unwrap();
    assert_eq!(restored, paid);
    assert_eq!(
        restored.apply_land(s.revision, NOW, Build(1)),
        Err(Error::StaleRevision)
    );
    assert!(
        restored
            .apply_land(restored.revision, NOW + 35, Build(1))
            .is_err()
    );
    assert_eq!(fs::read(reserve).unwrap(), bytes);
}

#[test]
fn импорт_оплаченной_стройки_не_должен_создавать_резерв_задним_числом() {
    let dir = tempdir().unwrap();
    let first = step(&yard(NOW), NOW, Build(1));
    let file = dir.path().join("paid.glstudio");
    transfer::export_new(&file, &first).unwrap();
    let copy = transfer::preview(&file).unwrap().0;
    let store = Store::open(dir.path()).unwrap();
    store.initialize(&copy).unwrap();
    let second = step(&copy, NOW + 35, Build(0));
    store.commit(&copy, &second).unwrap();
    assert_eq!(store.read().unwrap(), Some(second));
    assert!(!dir.path().join(WORKS).exists());
}

fn first_part(s: &State) -> State {
    let mut next = s.clone();
    for _ in 0..50 {
        next.earn_road_with_loot(Stage::new(50).unwrap()).unwrap();
        if next.inventory.first_part().is_some() {
            next.finish_road_change().unwrap();
            return next;
        }
    }
    panic!("Контрольная выдача не состоялась");
}

#[test]
fn первая_отметка_коллекции_и_стройка_должны_сохранить_каждая_свой_резерв_в_обоих_порядках() {
    let mut base = step(&yard(NOW), NOW, BATCH);
    for n in 1..=80 {
        base.earn_road(Stage::new(n).unwrap()).unwrap();
        if n == 40 {
            base.trails.chapters.advance().unwrap();
        }
    }
    base.finish_road_change().unwrap();
    assert!(base.inventory.first_part().is_none());
    for first in [COLLECTIONS, WORKS] {
        let dir = tempdir().unwrap();
        let root = dir.path();
        Store::open(root).unwrap().initialize(&base).unwrap();
        let (middle, end, last) = if first == COLLECTIONS {
            let marked = first_part(&base);
            let paid = step(&marked, NOW, Build(0));
            (marked, paid, WORKS)
        } else {
            let paid = step(&base, NOW, Build(0));
            let marked = first_part(&paid);
            (paid, marked, COLLECTIONS)
        };
        commit(root, &base, &middle, Some(first));
        commit(root, &middle, &end, Some(last));
        assert_eq!(transfer::preview(&root.join(first)).unwrap().0, base);
        assert_eq!(transfer::preview(&root.join(last)).unwrap().0, middle);
    }
}
