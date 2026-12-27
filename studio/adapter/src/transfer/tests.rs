use super::*;
use std::num::NonZeroU128;
use tempfile::tempdir;

const V1: &[u8] = include_bytes!("../../tests/fixtures/v1.json");
const V2: &[u8] = include_bytes!("../../tests/fixtures/v2.json");
const V3: &[u8] = include_bytes!("../../tests/fixtures/equipped-v3.json");

fn sample() -> State {
    State::new(NonZeroU128::MIN, "test", "Тест", "Имя").unwrap()
}

#[test]
fn просмотр_должен_вернуть_перенесённую_копию_и_исходную_версию() {
    let dir = tempdir().unwrap();
    let path = dir.path().join("копия.glsave");
    for (version, bytes) in [(1, V1), (2, V2), (3, V3)] {
        fs::write(&path, bytes).unwrap();
        let expected = wire::migrate(&Snapshot::decode(bytes).unwrap()).unwrap();
        assert_eq!(preview(&path).unwrap(), (expected, version));
    }
}

#[test]
fn просмотр_не_должен_изменять_исходник_или_создавать_файлы() {
    let dir = tempdir().unwrap();
    let path = dir.path().join("копия.glsave");
    fs::write(&path, V1).unwrap();
    preview(&path).unwrap();
    assert_eq!(fs::read(&path).unwrap(), V1);
    assert_eq!(fs::read_dir(dir.path()).unwrap().count(), 1);
}

#[test]
fn экспорт_должен_сохранить_состояние_и_ревизию_в_формате_v7() {
    let dir = tempdir().unwrap();
    let path = dir.path().join("новая копия.glstudio");
    let state = wire::migrate(&Snapshot::decode(V3).unwrap()).unwrap();
    export_new(&path, &state).unwrap();
    assert_eq!(preview(&path).unwrap(), (state, 7));
}

#[test]
fn просмотр_должен_принять_снимок_ровно_на_пределе() {
    let dir = tempdir().unwrap();
    let path = dir.path().join("sample.glsave");
    let mut bytes = V2.to_vec();
    bytes.resize(MAX_BYTES, b' ');
    fs::write(&path, bytes).unwrap();
    assert_eq!(preview(&path).unwrap().1, 2);
}

#[test]
fn просмотр_должен_отклонить_превышение_до_разбора() {
    let dir = tempdir().unwrap();
    let path = dir.path().join("large.glstudio");
    File::create(&path)
        .unwrap()
        .set_len(MAX_BYTES as u64 + 1)
        .unwrap();
    assert_eq!(preview(&path).unwrap_err(), TOO_LARGE);
}

#[test]
fn просмотр_не_должен_принимать_чужой_формат_по_расширению() {
    let dir = tempdir().unwrap();
    let path = dir.path().join("sample.glstudio");
    fs::write(&path, V3).unwrap();
    assert!(preview(&path).is_err());
}

#[test]
fn просмотр_должен_сообщить_неподдерживаемую_версию() {
    let dir = tempdir().unwrap();
    let path = dir.path().join("sample.glstudio");
    fs::write(&path, br#"{"kind":"guild-r02-lab","format":260}"#).unwrap();
    assert!(preview(&path).unwrap_err().contains("260"));
}

#[test]
fn просмотр_должен_отклонить_неверную_контрольную_сумму_обоих_форматов() {
    let dir = tempdir().unwrap();
    for (name, bytes) in [
        ("a.glsave", V1.to_vec()),
        ("b.glstudio", wire::encode(&sample()).unwrap()),
    ] {
        let path = dir.path().join(name);
        let mut data: serde_json::Value = serde_json::from_slice(&bytes).unwrap();
        data["checksum"] = "0".repeat(64).into();
        fs::write(&path, serde_json::to_vec(&data).unwrap()).unwrap();
        assert!(preview(&path).unwrap_err().contains("Контрольная сумма"));
    }
}

#[test]
fn экспорт_не_должен_заменять_файл_или_оставлять_временную_копию_при_отказе() {
    let dir = tempdir().unwrap();
    let path = dir.path().join("existing.glstudio");
    fs::write(&path, b"saved").unwrap();
    assert!(export_new(&path, &sample()).is_err());
    assert_eq!(fs::read(&path).unwrap(), b"saved");
    assert_eq!(fs::read_dir(dir.path()).unwrap().count(), 1);
}

#[test]
fn одновременный_экспорт_должен_сохранить_только_один_полный_снимок() {
    let dir = tempdir().unwrap();
    let path = dir.path().join("copy.glstudio");
    let first = sample();
    let mut second = first.clone();
    second.guild = "Другая".into();
    let start = std::sync::Barrier::new(2);
    let (a, b) = std::thread::scope(|scope| {
        let worker = scope.spawn(|| {
            start.wait();
            export_new(&path, &first)
        });
        start.wait();
        let b = export_new(&path, &second);
        (worker.join().unwrap(), b)
    });
    assert_ne!(a.is_ok(), b.is_ok());
    let expected = if a.is_ok() { first } else { second };
    assert_eq!(preview(&path).unwrap().0, expected);
    assert_eq!(fs::read_dir(dir.path()).unwrap().count(), 1);
}

#[test]
fn экспорт_не_должен_создавать_папку() {
    let dir = tempdir().unwrap();
    let missing = dir.path().join("missing");
    assert!(export_new(&missing.join("copy.glstudio"), &sample()).is_err());
    assert!(!missing.exists());
}

#[test]
fn экспорт_не_должен_создавать_файл_для_неверного_состояния() {
    let dir = tempdir().unwrap();
    let mut invalid = sample();
    invalid.revision = 0;
    assert!(export_new(&dir.path().join("copy.glstudio"), &invalid).is_err());
    assert_eq!(fs::read_dir(dir.path()).unwrap().count(), 0);
}

#[test]
fn экспорт_не_должен_создавать_файл_другого_формата() {
    let dir = tempdir().unwrap();
    let path = dir.path().join("copy.glsave");
    assert!(export_new(&path, &sample()).is_err());
    assert!(!path.exists());
}

#[test]
fn экспорт_не_должен_превращать_путь_каталога_в_имя_файла() {
    let dir = tempdir().unwrap();
    let path = dir.path().join("copy.glstudio/");
    assert!(export_new(&path, &sample()).is_err());
    assert_eq!(fs::read_dir(dir.path()).unwrap().count(), 0);
}

#[test]
fn экспорт_не_должен_принимать_относительный_путь() {
    assert!(export_new(Path::new("copy.glstudio"), &sample()).is_err());
}

#[cfg(unix)]
mod unix {
    use super::*;
    use std::os::unix::{fs::symlink, net::UnixListener};

    #[test]
    fn просмотр_не_должен_следовать_по_ссылке_на_сохранение() {
        let dir = tempdir().unwrap();
        let file = dir.path().join("sample.glsave");
        let link = dir.path().join("link.glsave");
        fs::write(&file, V1).unwrap();
        symlink(file, &link).unwrap();
        assert!(preview(&link).is_err());
    }

    #[test]
    fn просмотр_должен_отклонить_сокет_до_открытия() {
        let dir = tempdir().unwrap();
        let path = dir.path().join("s.glsave");
        let _socket = UnixListener::bind(&path).unwrap();
        assert!(preview(&path).unwrap_err().contains("обычный файл"));
    }

    #[test]
    fn экспорт_не_должен_занимать_имя_оборванной_ссылки() {
        let dir = tempdir().unwrap();
        let missing = dir.path().join("missing");
        let link = dir.path().join("link.glstudio");
        symlink(&missing, &link).unwrap();
        assert!(export_new(&link, &sample()).is_err());
        assert_eq!(fs::read_link(&link).unwrap(), missing);
        assert!(!missing.exists());
    }

    #[test]
    fn экспорт_не_должен_проходить_через_ссылку_на_родительскую_папку() {
        let dir = tempdir().unwrap();
        let real = dir.path().join("real");
        let link = dir.path().join("link");
        fs::create_dir_all(real.join("sub")).unwrap();
        symlink(&real, &link).unwrap();
        assert!(export_new(&link.join("sub/copy.glstudio"), &sample()).is_err());
        assert_eq!(fs::read_dir(real.join("sub")).unwrap().count(), 0);
    }
}
