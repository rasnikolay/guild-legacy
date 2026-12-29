use super::*;
use guild_systems::lands::Action::{Fulfill, Upgrade};

mod batches;

fn step(s: &State, now: u64, action: Action) -> State {
    s.apply_land(s.revision, now, action).unwrap().unwrap()
}

fn ready() -> State {
    let s = base();
    let second = HeroId::new(3).unwrap();
    let s = s
        .apply(s.revision, Command::Company(Change::Join(second)))
        .unwrap()
        .unwrap();
    let s = step(&s, 0, Assign(3, HeroId::new(2).unwrap()));
    let s = step(&s, 0, Assign(4, second));
    let s = step(&s, 30, Upgrade(3));
    let s = step(&s, 30, Upgrade(4));
    step(&s, 660, Settle)
}

#[test]
fn первый_заказ_должен_сохранить_прежние_байты_даже_после_следующей_сдачи() {
    let dir = tempfile::tempdir().unwrap();
    let store = Store::open(dir.path()).unwrap();
    let s = ready();
    store.initialize(&s).unwrap();
    let bytes = fs::read(dir.path().join("studio-current.bin")).unwrap();
    let json: serde_json::Value = serde_json::from_slice(&bytes).unwrap();
    let lands = &json["body"]["lands"];
    assert_eq!(
        lands,
        &serde_json::json!([
            1,
            660,
            [
                null,
                null,
                null,
                [0, 2, 660, [30, 600]],
                [0, 3, 660, [30, 600]],
                null
            ]
        ])
    );
    assert_eq!(encode(&decode(&bytes).unwrap()).unwrap(), bytes);
    let first = step(&s, 660, Fulfill(2));
    store.commit(&s, &first).unwrap();
    store
        .commit(&first, &step(&first, 660, Fulfill(2)))
        .unwrap();
    let backup = dir.path().join("studio-before-orders.glstudio");
    assert_eq!(fs::read(&backup).unwrap(), bytes);
    assert_eq!(transfer::preview(&backup).unwrap().0, s);
}

#[test]
fn занятый_резерв_должен_оставить_казну_и_материалы_без_изменений() {
    let dir = tempfile::tempdir().unwrap();
    let store = Store::open(dir.path()).unwrap();
    let s = ready();
    store.initialize(&s).unwrap();
    let backup = dir.path().join("studio-before-orders.glstudio");
    fs::write(&backup, b"busy").unwrap();
    assert!(store.commit(&s, &step(&s, 660, Fulfill(2))).is_err());
    assert_eq!(store.read().unwrap(), Some(s));
    assert_eq!(fs::read(backup).unwrap(), b"busy");
}

#[test]
fn потерянный_ответ_не_должен_повторить_сдачу_после_загрузки() {
    let dir = tempfile::tempdir().unwrap();
    let store = Store::open(dir.path()).unwrap();
    let s = ready();
    store.initialize(&s).unwrap();
    let paid = step(&s, 660, Fulfill(2));
    store.commit(&s, &paid).unwrap();
    let reopened = Store::open(dir.path()).unwrap();
    assert!(reopened.commit(&s, &paid).is_err());
    let restored = reopened.read().unwrap().unwrap();
    assert_eq!(restored, paid);
    assert!(restored.guild_orders(660)[2].can_fulfill);
    assert!(restored.apply_land(s.revision, 660, Fulfill(2)).is_err());
    assert_eq!(restored.treasury.balance().gold, 6);
    assert_eq!(
        restored.land_views(660).map(|p| p.stock),
        [0, 0, 0, 48, 32, 0]
    );
}

#[test]
fn экспорт_должен_сохранить_счётчики_и_доли_без_новой_выплаты() {
    let dir = tempfile::tempdir().unwrap();
    let path = dir.path().join("test.glstudio");
    let paid = step(&ready(), 666, Fulfill(2));
    transfer::export_new(&path, &paid).unwrap();
    for _ in 0..2 {
        let restored = transfer::preview(&path).unwrap().0;
        assert_eq!(restored, paid);
        assert_eq!(restored.trails.lands.completed, [0, 0, 1, 0]);
        assert_eq!(restored.land_views(667)[3].stock, 49);
        assert_eq!(step(&restored, 667, Fulfill(2)).treasury.balance().gold, 12);
    }
}

fn reject_paid(edit: impl FnOnce(&mut Envelope)) {
    let paid = step(&ready(), 660, Fulfill(2));
    let mut env: Envelope = serde_json::from_slice(&encode(&paid).unwrap()).unwrap();
    edit(&mut env);
    env.checksum = env.body.checksum().unwrap();
    assert!(decode(&serde_json::to_vec(&env).unwrap()).is_err());
}

#[test]
fn версия_один_не_должна_принимать_счётчики() {
    reject_paid(|env| env.body.lands.as_mut().unwrap().0 = 1);
}

#[test]
fn версия_два_должна_требовать_хотя_бы_одну_сдачу() {
    for counters in [None, Some([0; 4])] {
        reject_paid(|env| env.body.lands.as_mut().unwrap().3 = counters);
    }
}

#[test]
fn импорт_не_должен_принимать_расход_сверх_добычи() {
    reject_paid(|env| env.body.lands.as_mut().unwrap().3 = Some([0, 0, 3, 0]));
}

#[test]
fn импорт_не_должен_принимать_золото_сверх_подтверждённых_сдач() {
    reject_paid(|env| env.body.funds.0 += 1);
}

#[test]
fn импорт_должен_отклонять_переполнение_цены_даже_при_большой_ревизии() {
    reject_paid(|env| {
        env.body.revision = u64::MAX;
        env.body.lands.as_mut().unwrap().3 = Some([0, 0, u64::MAX / 45 + 1, 0]);
    });
}
