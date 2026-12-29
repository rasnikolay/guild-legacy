use super::*;
use guild_systems::{
    bestiary::{Code, Confirmed, Evidence, Snapshot},
    campaign::{FOUNDER, State},
    formation::{Actor, Selection},
};
use std::{fs, num::NonZeroU128};
use tempfile::{TempDir, tempdir};

fn empty() -> (TempDir, TeamStore) {
    let dir = tempdir().unwrap();
    let store = TeamStore::open(dir.path()).unwrap();
    (dir, store)
}

fn source() -> State {
    State::new(NonZeroU128::MAX, "test", "Гильдия", "Участник").unwrap()
}

fn copy(state: &State) -> Campaign {
    Campaign::migrate(state, 2).unwrap()
}

fn saved() -> (TempDir, TeamStore, Campaign) {
    let (dir, store) = empty();
    let base = copy(&source());
    store.initialize(&base).unwrap();
    (dir, store, base)
}

fn moved(base: &Campaign) -> Campaign {
    let mut next = base.clone();
    let saved = base.party.snapshot();
    next.party
        .select(
            saved.version,
            Selection {
                actor: Actor::Player,
                expected: saved.formation.slots(),
                proposed: [None, None, None, None, Some(FOUNDER)],
            },
        )
        .unwrap();
    next
}

fn files(dir: &TempDir) -> [Option<Vec<u8>>; 2] {
    [CURRENT, BACKUP].map(|name| {
        let path = dir.path().join(name);
        path.try_exists().unwrap().then(|| fs::read(path).unwrap())
    })
}

fn rejected(dir: &TempDir, store: &TeamStore, base: &Campaign, next: &Campaign) {
    let before = files(dir);
    assert!(store.commit(base, next).is_err());
    assert_eq!(files(dir), before);
}

fn solo_step(
    store: &TeamStore,
    base: &Campaign,
    cmd: guild_systems::campaign::Command,
) -> Campaign {
    let s = base.solo().unwrap();
    let next = s.apply(s.revision, cmd).unwrap().unwrap();
    let updated = base.advance_solo(&next).unwrap();
    store.commit(base, &updated).unwrap();
    store
        .read(base.party.snapshot().version.generation + 1)
        .unwrap()
        .unwrap()
}

fn return_to_position(won: bool) {
    use guild_systems::campaign::Command;
    let (_directory, store, base) = saved();
    let moved = moved(&base);
    store.commit(&base, &moved).unwrap();
    let mut current = solo_step(&store, &moved, Command::Begin);
    while let Some(point) = current.party.snapshot().continuation {
        current = solo_step(
            &store,
            &current,
            Command::Finish {
                point,
                won,
                steps: 120,
            },
        );
    }
    assert_eq!(
        current.party.snapshot().formation,
        moved.party.snapshot().formation
    );
    assert_eq!(current.last().unwrap().reward.is_some(), won);
}

#[test]
fn одиночное_поражение_не_должно_сбрасывать_выбранное_место() {
    return_to_position(false);
}

#[test]
fn одиночная_победа_не_должна_сбрасывать_выбранное_место() {
    return_to_position(true);
}

#[test]
fn бой_отряда_не_должен_закрывать_точку_одиночной_вылазки_без_итога() {
    use guild_systems::campaign::Command;
    let (dir, store, mut base) = saved();
    for _ in 0..2 {
        let mut next = base.clone();
        let battle = next.party.begin(next.party.snapshot().version).unwrap();
        store.commit(&base, &next).unwrap();
        base = next.clone();
        base.party.finish(battle.ticket, false).unwrap();
        store.commit(&next, &base).unwrap();
    }
    let mut solo = solo_step(&store, &base, Command::Begin);
    let point = solo.party.snapshot().continuation.unwrap();
    // Воспроизводим ошибку маршрутизации в хосте в обход запрета из Duel.
    let mut wrong = solo.clone();
    let battle = wrong.party.begin(wrong.party.snapshot().version).unwrap();
    wrong.party.finish(battle.ticket, false).unwrap();
    rejected(&dir, &store, &solo, &wrong);
    solo = store.read(9).unwrap().unwrap();
    assert_eq!(solo.party.snapshot().continuation, Some(point));
    let mut done = solo_step(
        &store,
        &solo,
        Command::Finish {
            point,
            won: false,
            steps: 120,
        },
    );
    done.party.begin(done.party.snapshot().version).unwrap();
    assert!(done.party.snapshot().assignments.last_attempt > 2);
}

#[test]
fn пустой_слот_должен_принимать_только_первую_копию() {
    let (dir, first) = empty();
    let second = TeamStore::open(dir.path()).unwrap();
    assert_eq!(first.read(2).unwrap(), None);
    assert_eq!(second.read(3).unwrap(), None);
    let base = copy(&source());
    first.initialize(&base).unwrap();
    assert!(second.initialize(&moved(&base)).is_err());
    assert_eq!(files(&dir), [Some(base.encode().unwrap()), None]);
}

#[test]
fn одновременное_создание_должно_сохранить_только_один_отряд() {
    let (dir, first) = empty();
    let second = TeamStore::open(dir.path()).unwrap();
    let base = copy(&source());
    let other = moved(&base);
    let start = std::sync::Barrier::new(2);
    let winner = std::thread::scope(|scope| {
        let a = scope.spawn(|| {
            start.wait();
            first.initialize(&base)
        });
        start.wait();
        let b = second.initialize(&other);
        match (a.join().unwrap(), b) {
            (Ok(()), Err(_)) => &base,
            (Err(_), Ok(())) => &other,
            _ => panic!("Только один сеанс должен занять слот"),
        }
    });
    assert_eq!(files(&dir), [Some(winner.encode().unwrap()), None]);
}

#[test]
fn отряд_должен_использовать_общий_замок_папки() {
    let (dir, team, base) = saved();
    let other = Store::open(dir.path()).unwrap();
    let lock = other.lock().unwrap();
    rejected(&dir, &team, &base, &moved(&base));
    assert!(team.read(3).is_err());
    assert!(team.backup(4).is_err());
    drop(lock);
    assert_eq!(
        team.read(5).unwrap().unwrap().encode().unwrap(),
        base.encode().unwrap()
    );
}

#[test]
fn свой_слот_не_должен_трогать_файлы_v4() {
    let (dir, store) = empty();
    let other = [super::super::CURRENT, super::super::BACKUP].map(|name| dir.path().join(name));
    for path in &other {
        fs::write(path, b"other").unwrap();
    }
    assert_eq!(store.read(2).unwrap(), None);
    let base = copy(&source());
    store.initialize(&base).unwrap();
    store.commit(&base, &moved(&base)).unwrap();
    for path in other {
        assert_eq!(fs::read(path).unwrap(), b"other");
    }
}

#[test]
fn чтение_не_должно_переносить_v4_под_именем_отряда() {
    let (dir, store) = empty();
    let bytes = crate::wire::encode(&source()).unwrap();
    fs::write(dir.path().join(CURRENT), &bytes).unwrap();
    assert!(store.read(2).is_err());
    assert_eq!(files(&dir), [Some(bytes), None]);
}

#[test]
fn второй_сеанс_не_должен_перезаписать_первый() {
    let (dir, first, base) = saved();
    let second = TeamStore::open(dir.path()).unwrap();
    let stale = second.read(3).unwrap().unwrap();
    first.commit(&base, &moved(&base)).unwrap();
    let mut competing = stale.clone();
    competing
        .party
        .begin(stale.party.snapshot().version)
        .unwrap();
    rejected(&dir, &second, &stale, &competing);
}

#[test]
fn повтор_после_потери_ответа_не_должен_сдвинуть_резерв() {
    let (dir, store, base) = saved();
    let next = moved(&base);
    store.commit(&base, &next).unwrap();
    let reopened = TeamStore::open(dir.path()).unwrap();
    rejected(&dir, &reopened, &base, &next);
}

#[test]
fn прерванная_замена_должна_допускать_повтор_после_чтения() {
    let (dir, store, base) = saved();
    fs::copy(dir.path().join(CURRENT), dir.path().join(BACKUP)).unwrap();
    let current = store.read(3).unwrap().unwrap();
    let next = moved(&current);
    store.commit(&current, &next).unwrap();
    assert_eq!(
        files(&dir),
        [Some(next.encode().unwrap()), Some(base.encode().unwrap())]
    );
}

#[test]
fn последующая_запись_не_должна_зависеть_от_билета_боя() {
    let (dir, store, base) = saved();
    let mut active = base.clone();
    let battle = active.party.begin(base.party.snapshot().version).unwrap();
    store.commit(&base, &active).unwrap();
    let mut result = active.clone();
    result.party.finish(battle.ticket, false).unwrap();
    store.commit(&active, &result).unwrap();
    assert_eq!(
        files(&dir),
        [
            Some(result.encode().unwrap()),
            Some(active.encode().unwrap())
        ]
    );
}

#[test]
fn чтение_в_новом_поколении_должно_сохранять_расстановку() {
    let (dir, store, base) = saved();
    let next = moved(&base);
    store.commit(&base, &next).unwrap();
    let reopened = TeamStore::open(dir.path()).unwrap();
    let current = reopened.read(10).unwrap().unwrap();
    let backup = reopened.backup(11).unwrap().unwrap();
    assert_eq!(current.party.snapshot().version.generation, 10);
    assert_eq!(backup.party.snapshot().version.generation, 11);
    assert_eq!(current.encode().unwrap(), next.encode().unwrap());
    assert_eq!(backup.encode().unwrap(), base.encode().unwrap());
}

#[test]
fn сравнение_должно_принимать_различия_оформления_и_сохранять_исходные_байты() {
    let (dir, store, base) = saved();
    let mut original = base.encode().unwrap();
    original.extend_from_slice(b"\n");
    fs::write(dir.path().join(CURRENT), &original).unwrap();
    fs::write(dir.path().join(BACKUP), base.encode().unwrap()).unwrap();
    store.commit(&base, &moved(&base)).unwrap();
    assert_eq!(fs::read(dir.path().join(BACKUP)).unwrap(), original);
}

fn with_journal() -> Campaign {
    let mut state = source();
    let campaign = state.campaign;
    state.journal = Some(Snapshot {
        campaign,
        rows: vec![Confirmed {
            campaign,
            entry: Code::MAX,
            evidence: Evidence {
                body: Some(Code::MAX),
                ..Evidence::default()
            },
        }],
    });
    copy(&state)
}

#[test]
fn запись_должна_сохранить_неизвестный_код_журнала() {
    let (dir, store) = empty();
    let first = with_journal();
    store.initialize(&first).unwrap();
    let base = store.read(3).unwrap().unwrap();
    store.commit(&base, &moved(&base)).unwrap();
    assert_eq!(
        files(&dir),
        [
            Some(moved(&first).encode().unwrap()),
            Some(first.encode().unwrap())
        ]
    );
}

#[test]
fn сравнение_базы_должно_учитывать_даже_неизвестный_код_журнала() {
    let (dir, store, _) = saved();
    let other = with_journal();
    rejected(&dir, &store, &other, &moved(&other));
}

#[test]
fn запись_не_должна_менять_прохождение() {
    let (dir, store, base) = saved();
    let mut other = source();
    other.campaign = NonZeroU128::MIN;
    rejected(&dir, &store, &base, &moved(&copy(&other)));
}

#[test]
fn запись_не_должна_менять_сценарий() {
    let (dir, store, base) = saved();
    let mut other = source();
    other.story = "other".into();
    rejected(&dir, &store, &base, &moved(&copy(&other)));
}

#[test]
fn запись_не_должна_пропускать_ревизию() {
    let (dir, store, base) = saved();
    let mut next = source();
    next.revision += 2;
    rejected(&dir, &store, &base, &copy(&next));
}

#[test]
fn последняя_ревизия_не_должна_переходить_к_первой() {
    let (dir, store) = empty();
    let mut state = source();
    state.revision = u64::MAX - 1;
    let base = copy(&state);
    store.initialize(&base).unwrap();
    let last = moved(&base);
    store.commit(&base, &last).unwrap();
    rejected(&dir, &store, &last, &copy(&source()));
}

#[test]
fn после_ошибки_запись_должна_дождаться_чтения_основной_копии() {
    let (dir, store, base) = saved();
    rejected(&dir, &store, &base, &base);
    assert_eq!(store.backup(3).unwrap(), None);
    rejected(&dir, &store, &base, &moved(&base));
    let current = store.read(4).unwrap().unwrap();
    store.commit(&current, &moved(&current)).unwrap();
}

#[test]
fn повреждённая_копия_должна_оставить_резерв_доступным() {
    let (dir, store, base) = saved();
    let current = moved(&base);
    store.commit(&base, &current).unwrap();
    let mut broken: serde_json::Value = serde_json::from_slice(&current.encode().unwrap()).unwrap();
    broken["checksum"] = "broken".into();
    let bytes = serde_json::to_vec(&broken).unwrap();
    fs::write(dir.path().join(CURRENT), &bytes).unwrap();
    let mut next = current.clone();
    next.party.begin(current.party.snapshot().version).unwrap();
    rejected(&dir, &store, &current, &next);
    assert!(store.read(3).is_err());
    assert_eq!(
        store.backup(4).unwrap().unwrap().encode().unwrap(),
        base.encode().unwrap()
    );
    assert_eq!(fs::read(dir.path().join(CURRENT)).unwrap(), bytes);
}

#[test]
fn один_резерв_не_должен_считаться_пустым_слотом() {
    let (dir, store) = empty();
    let base = copy(&source());
    fs::write(dir.path().join(BACKUP), base.encode().unwrap()).unwrap();
    assert!(store.initialize(&base).is_err());
    assert!(store.read(3).is_err());
    assert_eq!(
        store.backup(4).unwrap().unwrap().encode().unwrap(),
        base.encode().unwrap()
    );
    assert_eq!(files(&dir), [None, Some(base.encode().unwrap())]);
}

#[test]
fn запись_не_должна_заменять_повреждённый_резерв() {
    let (dir, store, base) = saved();
    fs::write(dir.path().join(BACKUP), b"broken").unwrap();
    rejected(&dir, &store, &base, &moved(&base));
    assert!(store.backup(3).is_err());
    assert_eq!(
        store.read(4).unwrap().unwrap().encode().unwrap(),
        base.encode().unwrap()
    );
}

#[test]
fn запись_не_должна_заменять_другую_копию_той_же_ревизии_в_резерве() {
    let (dir, store, base) = saved();
    fs::write(dir.path().join(BACKUP), with_journal().encode().unwrap()).unwrap();
    rejected(&dir, &store, &base, &moved(&base));
}

#[test]
fn запись_не_должна_заменять_резерв_другой_кампании_предыдущей_ревизии() {
    let (dir, store, base) = saved();
    let current = moved(&base);
    store.commit(&base, &current).unwrap();
    let mut other = source();
    other.campaign = NonZeroU128::MIN;
    fs::write(dir.path().join(BACKUP), copy(&other).encode().unwrap()).unwrap();
    let mut next = current.clone();
    next.party.begin(current.party.snapshot().version).unwrap();
    rejected(&dir, &store, &current, &next);
}

#[test]
fn пропуск_ревизии_в_резерве_должен_остановить_запись() {
    let (dir, store) = empty();
    let mut state = source();
    state.revision += 2;
    let current = copy(&state);
    store.initialize(&current).unwrap();
    fs::write(dir.path().join(BACKUP), copy(&source()).encode().unwrap()).unwrap();
    rejected(&dir, &store, &current, &moved(&current));
}

#[cfg(unix)]
#[test]
fn запись_не_должна_заменять_битую_ссылку_на_резерв() {
    let (dir, store, base) = saved();
    let link = dir.path().join(BACKUP);
    let target = dir.path().join("missing");
    std::os::unix::fs::symlink(&target, &link).unwrap();
    rejected(&dir, &store, &base, &moved(&base));
    assert_eq!(fs::read_link(link).unwrap(), target);
}
