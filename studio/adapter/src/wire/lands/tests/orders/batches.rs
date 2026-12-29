use super::*;
use guild_systems::chapters::Stage;

const BATCH: Action = Action::FulfillBatch { index: 2, count: 2 };
const FIRST: &str = "studio-before-orders.glstudio";
const NEXT: &str = "studio-before-batch.glstudio";
const COLLECTION: &str = "studio-before-collections.glstudio";

fn prior(v: u8) -> State {
    let s = ready();
    if v == 1 { s } else { step(&s, 660, Fulfill(2)) }
}

fn raw(s: &State) -> serde_json::Value {
    let json: serde_json::Value = serde_json::from_slice(&encode(s).unwrap()).unwrap();
    json["body"]["lands"].clone()
}

#[test]
fn версия_три_должна_впервые_появиться_после_партии() {
    for v in [1, 2] {
        let before = prior(v);
        assert_eq!(raw(&before)[0], v);
        assert_eq!(raw(&before).as_array().unwrap().len(), usize::from(v) + 2);
        let paid = step(&before, 1260, BATCH);
        let lands = raw(&paid);
        assert_eq!(lands[0], 3);
        assert_eq!(lands[3][2], v + 1);
        assert_eq!(lands[4], v);
        let restored = decode(&encode(&paid).unwrap()).unwrap();
        assert_eq!(restored, paid);
        let next = step(&restored, 1260, Fulfill(2));
        assert_eq!(raw(&next)[4], v + 1);
    }
}

fn reject(s: &State, edit: impl FnOnce(&mut Saved)) {
    let mut env: Envelope = serde_json::from_slice(&encode(s).unwrap()).unwrap();
    edit(env.body.lands.as_mut().unwrap());
    env.checksum = env.body.checksum().unwrap();
    assert!(decode(&serde_json::to_vec(&env).unwrap()).is_err());
}

#[test]
fn версия_три_должна_требовать_отдельный_счётчик_команд() {
    let s = step(&ready(), 660, BATCH);
    for count in [None, Some(0), Some(2), Some(u64::MAX)] {
        reject(&s, |lands| lands.4 = count);
    }
}

#[test]
fn версия_два_не_должна_разрешать_партию_одной_ревизией() {
    let s = step(
        &ready(),
        28860,
        Action::FulfillBatch {
            index: 2,
            count: 95,
        },
    );
    reject(&s, |lands| lands.0 = 2);
    reject(&s, |lands| {
        lands.0 = 2;
        lands.4 = None;
    });
}

#[test]
fn одна_команда_не_должна_объяснять_97_комплектов_при_достаточном_запасе() {
    let s = step(&ready(), 28_860, BATCH);
    let s = step(&s, 29_460, Settle);
    assert!(s.land_views(29_460)[3].stock >= 95 * 45);
    reject(&s, |lands| lands.3 = Some([0, 0, 97, 0]));
}

#[test]
fn версия_три_не_должна_принимать_число_команд_выше_доступных_ревизий() {
    let s = step(
        &ready(),
        28_860,
        Action::FulfillBatch {
            index: 2,
            count: 95,
        },
    );
    reject(&s, |lands| lands.4 = Some(s.revision));
}

#[test]
fn неверные_байты_резерва_должны_отменить_первую_партию_без_расхода() {
    for (v, name) in [(1, FIRST), (2, NEXT)] {
        let dir = tempfile::tempdir().unwrap();
        let store = Store::open(dir.path()).unwrap();
        let before = prior(v);
        store.initialize(&before).unwrap();
        let reserve = dir.path().join(name);
        let mut bytes = encode(&before).unwrap();
        bytes.push(b'\n');
        fs::write(&reserve, &bytes).unwrap();
        let paid = step(&before, 1260, BATCH);
        assert!(store.commit(&before, &paid).is_err());
        assert_eq!(store.read().unwrap(), Some(before));
        assert_eq!(store.backup().unwrap(), None);
        assert_eq!(fs::read(reserve).unwrap(), bytes);
    }
}

#[test]
fn точный_резерв_должен_разрешить_повтор_после_прерванной_записи() {
    for (v, name) in [(1, FIRST), (2, NEXT)] {
        let dir = tempfile::tempdir().unwrap();
        let store = Store::open(dir.path()).unwrap();
        let before = prior(v);
        store.initialize(&before).unwrap();
        let reserve = dir.path().join(name);
        let bytes = encode(&before).unwrap();
        fs::write(&reserve, &bytes).unwrap();
        let paid = step(&before, 1260, BATCH);
        store.commit(&before, &paid).unwrap();
        assert!(store.commit(&before, &paid).is_err());
        assert_eq!(store.read().unwrap(), Some(paid));
        assert_eq!(fs::read(reserve).unwrap(), bytes);
    }
}

fn collect(before: &State) -> State {
    let mut s = before.clone();
    for _ in 0..50 {
        s.earn_road_with_loot(Stage::new(50).unwrap()).unwrap();
        if s.inventory.first_part().is_some() {
            s.finish_road_change().unwrap();
            return s;
        }
    }
    panic!("Контрольная выдача не состоялась");
}

fn check_reserves(collection_first: bool) {
    for (v, name, absent) in [(1, FIRST, NEXT), (2, NEXT, FIRST)] {
        let dir = tempfile::tempdir().unwrap();
        let store = Store::open(dir.path()).unwrap();
        let mut s = prior(v);
        for n in 1..=80 {
            s.earn_road(Stage::new(n).unwrap()).unwrap();
            if n == 40 {
                s.trails.chapters.advance().unwrap();
            }
        }
        s.finish_road_change().unwrap();
        assert!(s.inventory.first_part().is_none());
        store.initialize(&s).unwrap();
        let current = dir.path().join("studio-current.bin");
        for is_collection in [collection_first, !collection_first] {
            let mut original = fs::read(&current).unwrap();
            original.push(b'\n');
            fs::write(&current, &original).unwrap();
            let next = if is_collection {
                collect(&s)
            } else {
                step(&s, 1260, BATCH)
            };
            store.commit(&s, &next).unwrap();
            let reserve = dir
                .path()
                .join(if is_collection { COLLECTION } else { name });
            assert_eq!(fs::read(&reserve).unwrap(), original);
            assert_eq!(transfer::preview(&reserve).unwrap().0, s);
            s = next;
        }
        assert!(!dir.path().join(absent).exists());
        let paid = step(&s, 1860, BATCH);
        store.commit(&s, &paid).unwrap();
        let archived = transfer::preview(&dir.path().join(COLLECTION)).unwrap().0;
        assert_eq!(
            archived.trails.lands.order_commands.is_some(),
            !collection_first
        );
        let archived = transfer::preview(&dir.path().join(name)).unwrap().0;
        assert_eq!(archived.inventory.first_part().is_some(), collection_first);
        assert_eq!(store.read().unwrap(), Some(paid));
    }
}

#[test]
fn партия_после_коллекции_должна_оставить_два_независимых_резерва() {
    check_reserves(true);
}

#[test]
fn коллекция_после_партии_должна_оставить_два_независимых_резерва() {
    check_reserves(false);
}
