use guild_local::LocalSlot;
use guild_profiles::contract::rename;
use guild_profiles::{SlotId, Snapshot, StoreError, advance, contract, insert, load};
use std::{fs, num::NonZeroU128};
use tempfile::tempdir;

fn id(value: u128) -> SlotId {
    SlotId(NonZeroU128::new(value).unwrap())
}

#[tokio::test(flavor = "current_thread")]
async fn файл_должен_сохранять_последнюю_ревизию() {
    let dir = tempdir().unwrap();
    contract::round_trip(&mut LocalSlot::new(dir.path(), id(1))).await;
}

#[tokio::test(flavor = "current_thread")]
async fn запись_должна_заметить_расхождение_равных_ревизий() {
    let dir = tempdir().unwrap();
    contract::reject_divergence(&mut LocalSlot::new(dir.path(), id(1))).await;
}

#[tokio::test(flavor = "current_thread")]
async fn повторный_импорт_не_должен_затирать_занятое_место() {
    let dir = tempdir().unwrap();
    contract::reject_reimport(&mut LocalSlot::new(dir.path(), id(1))).await;
}

#[tokio::test(flavor = "current_thread")]
async fn импорт_не_должен_занимать_место_с_единственным_резервом() {
    let root = tempdir().unwrap();
    let mut slot = LocalSlot::new(root.path(), id(1));
    let directory = root.path().join(id(1).to_string());
    let backup = contract::sample(1, "a");
    fs::create_dir(&directory).unwrap();
    fs::write(directory.join("previous.glsave"), backup.encode()).unwrap();

    let result = insert(&mut slot, contract::sample(2, "b")).await;
    assert!(matches!(result, Err(StoreError::Conflict)));
    assert!(load(&mut slot).await.unwrap().is_none());
    assert_eq!(
        fs::read(directory.join("previous.glsave")).unwrap(),
        backup.encode()
    );
}

#[tokio::test(flavor = "current_thread")]
async fn отказ_в_переименовании_не_должен_означать_повреждение_сохранения() {
    let root = tempdir().unwrap();
    let mut slot = LocalSlot::new(root.path(), id(1));
    let original = contract::sample(1, "a");
    let base = insert(&mut slot, original.clone()).await.unwrap();
    let result = advance(&mut slot, &base, rename(" ")).await;
    assert!(matches!(result, Err(StoreError::Rejected(_))));
    assert_eq!(
        load(&mut slot).await.unwrap().unwrap().snapshot(),
        &original
    );
}

#[tokio::test(flavor = "current_thread")]
async fn перенос_должен_оставлять_две_кампании_и_ответвление_независимыми() {
    let root = tempdir().unwrap();
    let open = |n| LocalSlot::new(root.path(), id(n));
    let a = contract::sample(1, "story_a");
    let b = contract::sample(2, "story_b");
    insert(&mut open(1), a.clone()).await.unwrap();
    insert(&mut open(2), b.clone()).await.unwrap();
    let imported = Snapshot::decode(
        &load(&mut open(1))
            .await
            .unwrap()
            .unwrap()
            .snapshot()
            .encode(),
    )
    .unwrap();
    let copy = insert(&mut open(3), imported).await.unwrap();
    let edited = advance(&mut open(3), &copy, rename("Отдельное продолжение"))
        .await
        .unwrap();
    for (i, expected) in [(1, &a), (2, &b), (3, edited.snapshot())] {
        assert_eq!(
            load(&mut open(i)).await.unwrap().unwrap().snapshot(),
            expected
        );
    }
}

#[tokio::test(flavor = "current_thread")]
async fn после_замены_должна_остаться_предыдущая_копия() {
    let dir = tempdir().unwrap();
    let mut slot = LocalSlot::new(dir.path(), id(1));
    let original = contract::sample(1, "a");
    let base = insert(&mut slot, original.clone()).await.unwrap();
    advance(&mut slot, &base, rename("Новая")).await.unwrap();
    assert_eq!(slot.backup().await.unwrap(), Some(original));
}

#[tokio::test(flavor = "current_thread")]
async fn при_занятой_блокировке_писатель_должен_отступить() {
    let dir = tempdir().unwrap();
    let mut slot = LocalSlot::new(dir.path(), id(1));
    let original = contract::sample(1, "a");
    let base = insert(&mut slot, original.clone()).await.unwrap();
    let lock = fs::File::options()
        .read(true)
        .write(true)
        .open(dir.path().join(id(1).to_string()).join("write.lock"))
        .unwrap();
    lock.lock().unwrap();
    let result = advance(&mut slot, &base, rename("Новая")).await;
    assert!(matches!(result, Err(StoreError::Busy)));
}

#[tokio::test(flavor = "current_thread")]
async fn сбой_резервирования_не_должен_изменить_профиль() {
    let dir = tempdir().unwrap();
    let mut slot = LocalSlot::new(dir.path(), id(1));
    let original = contract::sample(1, "a");
    let base = insert(&mut slot, original.clone()).await.unwrap();
    fs::create_dir(dir.path().join(id(1).to_string()).join("previous.glsave")).unwrap();
    assert!(advance(&mut slot, &base, rename("Новая")).await.is_err());
    assert_eq!(
        load(&mut slot).await.unwrap().unwrap().snapshot(),
        &original
    );
}

#[tokio::test(flavor = "current_thread")]
async fn изменения_из_одного_слота_не_должны_применяться_к_другому() {
    let root = tempdir().unwrap();
    let mut copy = LocalSlot::new(root.path(), id(2));
    let source = contract::sample(1, "a");
    let base = insert(&mut LocalSlot::new(root.path(), id(1)), source.clone())
        .await
        .unwrap();
    insert(&mut copy, source).await.unwrap();
    assert!(matches!(
        advance(&mut copy, &base, rename("Другая")).await,
        Err(StoreError::Conflict)
    ));
}

#[tokio::test(flavor = "current_thread")]
async fn резерв_должен_сохранять_исходные_байты_без_пересборки() {
    let root = tempdir().unwrap();
    let mut slot = LocalSlot::new(root.path(), id(1));
    let source = contract::sample(1, "a");
    let path = root.path().join(id(1).to_string());
    let mut bytes = source.encode();
    bytes.push(b'\n');
    fs::create_dir(&path).unwrap();
    fs::write(path.join("current.glsave"), &bytes).unwrap();
    let original = load(&mut slot).await.unwrap().unwrap();
    advance(&mut slot, &original, rename("Другая"))
        .await
        .unwrap();
    assert_eq!(fs::read(path.join("previous.glsave")).unwrap(), bytes);
}
