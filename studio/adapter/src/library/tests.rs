use super::*;
use guild_systems::campaign::Command;
use std::num::NonZeroU128;
use tempfile::{TempDir, tempdir};

fn empty() -> (TempDir, Library) {
    let dir = tempdir().unwrap();
    let library = Library::open(&dir.path().join("r02-studio-v4")).unwrap();
    (dir, library)
}

fn initial() -> State {
    State::new(NonZeroU128::MAX, "test", "Тест", "Имя").unwrap()
}

fn step(state: &State, command: Command) -> State {
    state.apply(state.revision, command).unwrap().unwrap()
}

#[test]
fn первый_запуск_должен_предложить_демо_без_создания_снимка() {
    let (_dir, library) = empty();
    assert_eq!(library.selected().unwrap(), DEMO);
    assert_eq!(library.list().unwrap(), [DEMO]);
    assert_eq!(library.slot(DEMO).unwrap().read().unwrap(), None);
}

#[test]
fn демо_должно_открываться_на_прежнем_месте() {
    let (_dir, library) = empty();
    let base = initial();
    Store::open(&library.root)
        .unwrap()
        .initialize(&base)
        .unwrap();
    let id = library.insert(&base).unwrap();
    library.select(&id).unwrap();
    library.select(DEMO).unwrap();
    let reopened = Library::open(&library.root).unwrap();
    assert_eq!(reopened.selected().unwrap(), DEMO);
    assert_eq!(reopened.slot(DEMO).unwrap().read().unwrap(), Some(base));
}

#[test]
fn две_вставки_одной_кампании_должны_сохранить_независимые_изменения() {
    let (_dir, library) = empty();
    let base = initial();
    let a = library.insert(&base).unwrap();
    let b = library.insert(&base).unwrap();
    let next = step(&base, Command::Begin);
    library.slot(&a).unwrap().commit(&base, &next).unwrap();
    library.select(&b).unwrap();
    let reopened = Library::open(&library.root).unwrap();
    assert_eq!(reopened.list().unwrap(), [DEMO, a.as_str(), b.as_str()]);
    assert_eq!(reopened.selected().unwrap(), b);
    assert_eq!(reopened.slot(&a).unwrap().read().unwrap(), Some(next));
    assert_eq!(reopened.slot(&b).unwrap().read().unwrap(), Some(base));
}

#[test]
fn одновременные_вставки_должны_занять_разные_папки() {
    let (_dir, library) = empty();
    let start = std::sync::Barrier::new(2);
    let insert = || {
        start.wait();
        library.insert(&initial()).unwrap()
    };
    let (a, b) = std::thread::scope(|scope| {
        let other = scope.spawn(insert);
        (insert(), other.join().unwrap())
    });
    assert_ne!(a, b);
    for id in [a, b] {
        assert_eq!(library.slot(&id).unwrap().read().unwrap(), Some(initial()));
    }
}

#[test]
fn повторный_выбор_не_должен_менять_итог_или_резерв() {
    let (_dir, library) = empty();
    let mut state = step(&initial(), Command::Begin);
    while let Some(point) = state.active {
        state = step(
            &state,
            Command::Finish {
                point,
                won: true,
                steps: 1,
            },
        );
    }
    assert!(state.last.unwrap().reward.is_some());
    let id = library.insert(&state).unwrap();
    let store = library.slot(&id).unwrap();
    let next = step(&state, Command::Begin);
    store.commit(&state, &next).unwrap();
    library.select(&id).unwrap();
    library.select(&id).unwrap();
    assert_eq!(store.read().unwrap(), Some(next));
    assert_eq!(store.backup().unwrap(), Some(state));
}

#[test]
fn повреждённая_копия_не_должна_блокировать_соседнюю() {
    let (_dir, library) = empty();
    let broken = library.insert(&initial()).unwrap();
    fs::write(library.root.join(&broken).join("studio-current.bin"), b"?").unwrap();
    let good = library.insert(&initial()).unwrap();
    library.select(&good).unwrap();
    assert!(library.select(&broken).is_err());
    assert_eq!(library.selected().unwrap(), good);
    assert_eq!(
        library.list().unwrap(),
        [DEMO, broken.as_str(), good.as_str()]
    );
}

#[test]
fn единственный_резерв_должен_остаться_в_каталоге() {
    let (_dir, library) = empty();
    let id = library.insert(&initial()).unwrap();
    let slot = library.root.join(&id);
    fs::rename(
        slot.join("studio-current.bin"),
        slot.join("studio-backup.bin"),
    )
    .unwrap();
    assert_ne!(library.insert(&initial()).unwrap(), id);
    assert!(library.list().unwrap().contains(&id));
    assert_eq!(
        library.slot(&id).unwrap().backup().unwrap(),
        Some(initial())
    );
    assert!(library.select(&id).is_err());
}

#[test]
fn ошибочная_вставка_не_должна_публиковать_пустую_копию() {
    let (_dir, library) = empty();
    let mut invalid = initial();
    invalid.revision = 0;
    assert!(library.insert(&invalid).is_err());
    assert_eq!(library.list().unwrap(), [DEMO]);
}

#[test]
fn сбой_выбора_не_должен_скрывать_новую_копию() {
    let (_dir, library) = empty();
    let first = library.insert(&initial()).unwrap();
    library.select(&first).unwrap();
    let _lock = library.lock().unwrap();
    let other = Library::open(&library.root).unwrap();
    let second = other.insert(&initial()).unwrap();
    assert!(other.select(&second).is_err());
    assert_eq!(other.selected().unwrap(), first);
    assert_eq!(
        other.list().unwrap(),
        [DEMO, first.as_str(), second.as_str()]
    );
}

#[test]
fn испорченную_настройку_должен_исправлять_явный_выбор() {
    let (_dir, library) = empty();
    fs::write(library.root.join(SELECTED), b"../demo").unwrap();
    let reopened = Library::open(&library.root).unwrap();
    assert!(reopened.selected().is_err());
    let id = reopened.insert(&initial()).unwrap();
    assert_eq!(reopened.list().unwrap(), [DEMO, id.as_str()]);
    reopened.select(&id).unwrap();
    assert_eq!(reopened.selected().unwrap(), id);
}

#[test]
fn открытие_не_должно_создавать_слот_или_принимать_путь() {
    let (_dir, library) = empty();
    let id = library.insert(&initial()).unwrap();
    for invalid in [
        "",
        ".",
        "..",
        "DEMO",
        "slot-0",
        "slot-01",
        "slot-+1",
        "slot-1/",
        "../slot-1",
        "slot-1\\..",
        "slot-2",
    ] {
        assert!(library.slot(invalid).is_err());
    }
    assert!(
        library
            .slot(library.root.join(id).to_str().unwrap())
            .is_err()
    );
    assert!(!library.root.join("slot-2").exists());
}

#[cfg(unix)]
mod links {
    use super::*;
    use std::os::unix::fs::symlink;

    #[test]
    fn каталог_не_должен_принимать_подмену_корня_после_открытия() {
        let (dir, library) = empty();
        let original = dir.path().join("original");
        fs::rename(&library.root, &original).unwrap();
        symlink(&original, &library.root).unwrap();
        assert!(Library::open(&library.root).is_err());
        assert!(library.list().is_err());
        assert!(library.insert(&initial()).is_err());
        assert!(library.slot(DEMO).is_err());
        assert!(library.selected().is_err());
    }

    #[test]
    fn ссылка_на_папку_не_должна_становиться_вторым_слотом() {
        let (_dir, library) = empty();
        let id = library.insert(&initial()).unwrap();
        symlink(library.root.join(&id), library.root.join("slot-2")).unwrap();
        assert!(library.slot("slot-2").is_err());
        assert_eq!(library.list().unwrap(), [DEMO, id.as_str()]);
        assert_eq!(library.insert(&initial()).unwrap(), "slot-3");
    }

    #[test]
    fn выбор_не_должен_читать_или_заменять_ссылку() {
        let (dir, library) = empty();
        let id = library.insert(&initial()).unwrap();
        let target = dir.path().join("other");
        fs::write(&target, DEMO).unwrap();
        let link = library.root.join(SELECTED);
        symlink(&target, &link).unwrap();
        assert!(library.selected().is_err());
        assert!(library.select(&id).is_err());
        assert_eq!(fs::read_link(link).unwrap(), target);
        assert!(library.list().unwrap().contains(&id));
    }

    #[test]
    fn блокировка_не_должна_следовать_битой_ссылке() {
        let (dir, library) = empty();
        let id = library.insert(&initial()).unwrap();
        let target = dir.path().join("other");
        symlink(&target, library.root.join(LOCK)).unwrap();
        assert!(library.select(&id).is_err());
        assert!(!target.exists());
    }
}
