use guild_local::{LocalSlot, export_save, preview_import};
use guild_profiles::contract::{rename, sample};
use guild_profiles::{FormatError, MAX_BYTES, SlotId, StoreError, advance, insert, load};
use std::{fs, num::NonZeroU128, path::Path};
use tempfile::tempdir;

fn slot(root: &Path) -> LocalSlot {
    LocalSlot::new(root, SlotId(NonZeroU128::MIN))
}

#[tokio::test(flavor = "current_thread")]
async fn перенос_должен_сохранить_выбранную_ревизию_в_отдельном_профиле() {
    let dir = tempdir().unwrap();
    let mut a = slot(&dir.path().join("A"));
    let root_b = dir.path().join("B");
    let path = dir.path().join("Копия.glsave");
    let first = insert(&mut a, sample(1, "story")).await.unwrap();
    let selected = advance(&mut a, &first, rename("Клён")).await.unwrap();
    let latest = advance(&mut a, &selected, rename("Дуб")).await.unwrap();

    export_save(&selected, &path).await.unwrap();
    let preview = preview_import(&path).await.unwrap();
    assert_eq!(preview.snapshot(), selected.snapshot());
    assert!(!root_b.exists());

    preview.import_into(&mut slot(&root_b)).await.unwrap();
    assert_eq!(
        load(&mut slot(&root_b)).await.unwrap().unwrap().snapshot(),
        selected.snapshot()
    );
    assert_eq!(
        load(&mut a).await.unwrap().unwrap().snapshot(),
        latest.snapshot()
    );
}

#[tokio::test(flavor = "current_thread")]
async fn импорт_должен_использовать_просмотренный_снимок_после_замены_файла() {
    let dir = tempdir().unwrap();
    let path = dir.path().join("copy.glsave");
    let original = sample(1, "a");
    fs::write(&path, original.encode()).unwrap();
    let preview = preview_import(&path).await.unwrap();
    fs::write(&path, sample(2, "b").encode()).unwrap();

    let mut destination = slot(dir.path());
    preview.import_into(&mut destination).await.unwrap();
    assert_eq!(
        load(&mut destination).await.unwrap().unwrap().snapshot(),
        &original
    );
}

#[tokio::test(flavor = "current_thread")]
async fn импорт_не_должен_заменять_кампанию_в_занятом_слоте() {
    let dir = tempdir().unwrap();
    let path = dir.path().join("copy.glsave");
    fs::write(&path, sample(1, "a").encode()).unwrap();
    let preview = preview_import(&path).await.unwrap();
    let mut destination = slot(dir.path());
    let existing = insert(&mut destination, sample(2, "b")).await.unwrap();

    assert!(matches!(
        preview.import_into(&mut destination).await,
        Err(StoreError::Conflict)
    ));
    assert_eq!(
        load(&mut destination).await.unwrap().unwrap().snapshot(),
        existing.snapshot()
    );
}

#[tokio::test(flavor = "current_thread")]
async fn экспорт_не_должен_занимать_слот_с_единственным_резервом() {
    let dir = tempdir().unwrap();
    let selected = insert(&mut slot(dir.path()), sample(1, "a")).await.unwrap();
    let other = dir
        .path()
        .join("B")
        .join(SlotId(NonZeroU128::MIN).to_string());
    fs::create_dir_all(&other).unwrap();
    let backup = other.join("previous.glsave");
    let original = sample(2, "b").encode();
    fs::write(&backup, &original).unwrap();

    let current = other.join("current.glsave");
    assert!(export_save(&selected, &current).await.is_err());
    assert!(!current.exists());
    assert_eq!(fs::read(backup).unwrap(), original);
}

#[cfg(unix)]
#[tokio::test(flavor = "current_thread")]
async fn экспорт_не_должен_писать_через_ссылку_на_служебную_папку() {
    let dir = tempdir().unwrap();
    let selected = insert(&mut slot(dir.path()), sample(1, "a")).await.unwrap();
    let alias = dir.path().join("alias");
    std::os::unix::fs::symlink(
        dir.path().join(SlotId(NonZeroU128::MIN).to_string()),
        &alias,
    )
    .unwrap();
    let path = alias.join("previous.glsave");
    assert!(export_save(&selected, &path).await.is_err());
    assert!(!path.exists());
}

#[tokio::test(flavor = "current_thread")]
async fn экспорт_должен_разрешать_одноимённый_файл_вне_слота() {
    let dir = tempdir().unwrap();
    let selected = insert(&mut slot(dir.path()), sample(1, "a")).await.unwrap();
    let path = dir.path().join("current.glsave");
    export_save(&selected, &path).await.unwrap();
    assert_eq!(fs::read(path).unwrap(), selected.snapshot().encode());
}

#[tokio::test(flavor = "current_thread")]
async fn экспорт_не_должен_перезаписывать_существующий_файл() {
    let dir = tempdir().unwrap();
    let path = dir.path().join("copy.glsave");
    fs::write(&path, b"existing").unwrap();
    let selected = insert(&mut slot(dir.path()), sample(1, "a")).await.unwrap();

    assert!(matches!(export_save(&selected, &path).await,
        Err(StoreError::Storage(e)) if e.downcast_ref::<std::io::Error>().unwrap().kind() == std::io::ErrorKind::AlreadyExists));
    assert_eq!(fs::read(path).unwrap(), b"existing");
}

#[tokio::test(flavor = "current_thread")]
async fn предпросмотр_должен_отклонять_даже_один_лишний_байт() {
    let dir = tempdir().unwrap();
    let path = dir.path().join("copy.glsave");
    let mut bytes = sample(1, "a").encode();
    bytes.resize(MAX_BYTES + 1, b' ');
    fs::write(&path, bytes).unwrap();
    assert!(matches!(
        preview_import(path).await,
        Err(StoreError::Format(FormatError::TooLarge))
    ));
}

#[tokio::test(flavor = "current_thread")]
async fn экспорт_не_должен_создавать_файл_с_другим_расширением() {
    let dir = tempdir().unwrap();
    let path = dir.path().join("copy.txt");
    let selected = insert(&mut slot(dir.path()), sample(1, "a")).await.unwrap();
    assert!(export_save(&selected, &path).await.is_err());
    assert!(!path.exists());
}
