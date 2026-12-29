use guild_local::{LocalSlot, export_save};
use guild_profiles::{Loaded, SlotId, StoreError, contract::sample, insert};
use std::{fs, io, num::NonZeroU128, path::Path};
use tempfile::tempdir;

const ID: SlotId = SlotId(NonZeroU128::MIN);

async fn source(root: &Path) -> Loaded {
    insert(&mut LocalSlot::new(root, ID), sample(1, "a"))
        .await
        .unwrap()
}

async fn assert_denied(selected: &Loaded, path: &Path) {
    let Err(StoreError::Storage(error)) = export_save(selected, path).await else {
        panic!("expected export to a reserved directory to be denied");
    };
    assert_eq!(
        error.downcast_ref::<io::Error>().unwrap().kind(),
        io::ErrorKind::PermissionDenied
    );
}

#[tokio::test(flavor = "current_thread")]
async fn экспорт_не_должен_занимать_место_с_единственным_резервом_через_две_точки() {
    let root = tempdir().unwrap();
    let selected = source(root.path()).await;
    let slot = root.path().join("other").join(ID.to_string());
    fs::create_dir_all(slot.join("inner")).unwrap();
    let backup = slot.join("previous.glsave");
    let original = sample(2, "b").encode();
    fs::write(&backup, &original).unwrap();

    assert_denied(&selected, &slot.join("inner/../current.glsave")).await;
    assert!(!slot.join("current.glsave").try_exists().unwrap());
    assert_eq!(fs::read(backup).unwrap(), original);
}

#[tokio::test(flavor = "current_thread")]
async fn экспорт_не_должен_оставлять_скрытый_файл_внутри_текущего_слота() {
    let root = tempdir().unwrap();
    let selected = source(root.path()).await;
    let slot = root.path().join(ID.to_string());
    let current = slot.join("current.glsave");
    let original = fs::read(&current).unwrap();
    let inner = slot.join("inner");
    fs::create_dir(&inner).unwrap();

    assert_denied(&selected, &inner.join(".copy.glsave")).await;
    assert!(fs::read_dir(inner).unwrap().next().is_none());
    assert_eq!(fs::read(current).unwrap(), original);
}

#[cfg(unix)]
#[tokio::test(flavor = "current_thread")]
async fn экспорт_не_должен_писать_через_ссылку_на_родителя_слота() {
    let root = tempdir().unwrap();
    let parent = root.path().join("profiles");
    let selected = source(&parent).await;
    let inner = parent.join(ID.to_string()).join("inner");
    fs::create_dir(&inner).unwrap();
    let alias = root.path().join("alias");
    std::os::unix::fs::symlink(&parent, &alias).unwrap();

    let path = alias.join(ID.to_string()).join("inner/previous.glsave");
    assert_denied(&selected, &path).await;
    assert!(fs::read_dir(inner).unwrap().next().is_none());
}

#[cfg(unix)]
#[tokio::test(flavor = "current_thread")]
async fn экспорт_должен_разрешать_ссылку_до_перехода_к_родителю() {
    let root = tempdir().unwrap();
    let selected = source(root.path()).await;
    let inner = root.path().join(ID.to_string()).join("inner");
    let child = inner.join("child");
    fs::create_dir_all(&child).unwrap();
    let alias = root.path().join("alias");
    std::os::unix::fs::symlink(child, &alias).unwrap();

    assert_denied(&selected, &alias.join("../copy.glsave")).await;
    assert!(!inner.join("copy.glsave").try_exists().unwrap());
    assert!(!root.path().join("copy.glsave").try_exists().unwrap());
}

#[tokio::test(flavor = "current_thread")]
async fn экспорт_должен_разрешать_соседнюю_папку_с_похожим_именем() {
    let root = tempdir().unwrap();
    let selected = source(root.path()).await;
    let neighbor = root.path().join(format!("{ID}-copies"));
    fs::create_dir(&neighbor).unwrap();
    let path = neighbor.join("current.glsave");

    export_save(&selected, &path).await.unwrap();
    assert_eq!(fs::read(path).unwrap(), selected.snapshot().encode());
}
