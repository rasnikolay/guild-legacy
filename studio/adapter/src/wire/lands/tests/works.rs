mod reserves;
use super::*;
use guild_systems::lands::Action::{Assist, Build, Fulfill, FulfillBatch, Recall, Upgrade};
use serde_json::{Value, json};

const SINGLE: Action = Fulfill(1);
const BATCH: Action = FulfillBatch { index: 1, count: 2 };
const NOW: u64 = 2150;

fn step(s: &State, now: u64, action: Action) -> State {
    s.apply_land(s.revision, now, action).unwrap().unwrap()
}

// Один и тот же лес расходуют стройки и сдачи. Сначала запасаем зерно,
// затем переводим обоих спутников на лес и камень.
fn yard(now: u64) -> State {
    let second = HeroId::new(3).unwrap();
    let mut s = base();
    s = s
        .apply(s.revision, Command::Company(Change::Join(second)))
        .unwrap()
        .unwrap();
    for (at, action) in [
        (0, Assign(2, second)),
        (30, Upgrade(2)),
        (1060, Recall(2)),
        (1060, Assign(0, HeroId::new(2).unwrap())),
        (1060, Assign(1, second)),
        (1120, Upgrade(0)),
        (1120, Upgrade(1)),
        (now, Settle),
    ] {
        s = step(&s, at, action);
    }
    s
}

fn raw(s: &State) -> Value {
    let data: Value = serde_json::from_slice(&encode(s).unwrap()).unwrap();
    data["body"]["lands"].clone()
}

#[test]
fn только_первая_оплата_любой_стройки_должна_включать_версию_четыре() {
    let before = yard(1190);
    let original = raw(&before);
    assert_eq!(original[0], 1);
    assert!(before.yard_works(1190).iter().all(|w| w.can_build));
    assert_eq!(raw(&before), original);
    for i in [0, 1] {
        let paid = step(&before, 1190, Build(i));
        let mut rows = json!([null, null]);
        rows[i] = json!([1190, 0, 0]);
        assert_eq!(
            raw(&paid),
            json!([4, 1190, original[2], [0, 0, 0, 0], 0, rows])
        );
        assert_eq!(paid.land_views(1190).map(|p| p.stock), [0, 0, 255, 0, 0, 0]);
        let restored = decode(&encode(&paid).unwrap()).unwrap();
        assert_eq!(restored, paid);
        assert_eq!(restored.treasury, before.treasury);
    }
}

#[test]
fn экспорт_должен_сохранить_помощь_срок_и_доли_добычи_без_нового_списания() {
    let dir = tempfile::tempdir().unwrap();
    let paid = step(&yard(1190), 1190, Build(0));
    let assisted = step(&paid, 1191, Assist(0));
    let file = dir.path().join("yard.glstudio");
    transfer::export_new(&file, &assisted).unwrap();
    let copy = transfer::preview(&file).unwrap().0;
    assert_eq!(copy, assisted);
    assert_eq!(copy.yard_works(1218)[0].remaining_secs, 1);
    assert!(copy.yard_works(1219)[0].built);
    let built = step(&copy, 1222, Settle);
    let restored = decode(&encode(&built).unwrap()).unwrap();
    assert_eq!(raw(&restored)[5], json!([[1190, 1, 3], null]));
    assert_eq!(restored, built);
    assert_eq!(restored.land_views(1222)[0].stock, 9);
    assert_eq!(restored.land_views(1223)[0].stock, 10);
    assert!(
        restored
            .apply_land(restored.revision, 1223, Assist(0))
            .is_err()
    );
}

fn reject(s: &State, edit: impl FnOnce(&mut Saved)) {
    let mut env: Envelope = serde_json::from_slice(&encode(s).unwrap()).unwrap();
    edit(env.body.lands.as_mut().unwrap());
    env.checksum = env.body.checksum().unwrap();
    assert!(decode(&serde_json::to_vec(&env).unwrap()).is_err());
}

#[test]
fn версия_четыре_должна_требовать_две_позиции_и_хотя_бы_одну_оплату() {
    let paid = step(&yard(NOW), NOW, Build(0));
    reject(&paid, |p| p.5 = None);
    reject(&paid, |p| p.5 = Some([None; 2]));
    for rows in [
        json!(null),
        json!([[NOW, 0, 0]]),
        json!([[NOW, 0], null]),
        json!([[NOW, 0, 0], null, null]),
    ] {
        let mut data = raw(&paid);
        data[5] = rows;
        assert!(serde_json::from_value::<Saved>(data).is_err());
    }
}

#[test]
fn прежняя_версия_не_должна_принимать_оплаченную_работу() {
    let paid = step(&step(&yard(NOW), NOW, BATCH), NOW, Build(1));
    reject(&paid, |p| p.0 = 3);
}

#[test]
fn версия_четыре_не_должна_принимать_счётчик_команд_без_партии() {
    let paid = step(&step(&yard(NOW), NOW, SINGLE), NOW, Build(1));
    reject(&paid, |p| p.4 = Some(1));
}

#[test]
fn стройка_с_помощью_и_сдача_должны_требовать_отдельные_ревизии() {
    let paid = step(&step(&yard(NOW), NOW, BATCH), NOW, Build(0));
    // На два назначения, два улучшения, партию и стройку нужно хотя бы шесть записей.
    let assists = u8::try_from(paid.revision - 5).unwrap();
    assert!(assists < 30);
    reject(&paid, |p| p.5 = Some([Some((NOW, assists, 0)), None]));
}

#[test]
fn импорт_не_должен_принимать_оплату_раньше_добычи_материалов() {
    let paid = step(&yard(1190), 1190, Build(0));
    reject(&paid, |p| p.5 = Some([Some((1189, 0, 0)), None]));
}

#[test]
fn импорт_не_должен_расходовать_один_запас_на_сдачу_и_стройку() {
    // Здесь хватает на три комплекта или на стройку и два комплекта.
    let s = step(&step(&yard(2050), 2050, SINGLE), 2050, BATCH);
    assert_eq!(s.land_views(2050)[0].stock, 6);
    reject(&s, |p| {
        p.0 = 4;
        p.5 = Some([None, Some((2050, 0, 0))]);
    });
}

#[test]
fn импорт_должен_отклонять_невозможные_сроки_работы_и_караула() {
    let paid = step(&yard(NOW), NOW, Build(0));
    for row in [(NOW + 1, 0, 0), (NOW, 31, 0), (NOW, 0, 1)] {
        reject(&paid, |p| p.5 = Some([Some(row), None]));
    }
}

#[test]
fn импорт_не_должен_совмещать_две_стройки_по_времени() {
    let paid = step(&yard(NOW), NOW, Build(0));
    reject(&paid, |p| p.5 = Some([Some((NOW, 0, 0)); 2]));
}
