use super::*;
use guild_systems::{campaign::Command, chapters::Stage};
use std::fs;
use tempfile::tempdir;

const DATES: &str = "studio-dates.json";

fn row(game: &mut Session, id: &str) -> Value {
    let list = game.request(json!({"op":"saves"}));
    assert_eq!(list["page"], "saves");
    let i = game
        .profiles
        .entries
        .iter()
        .position(|e| e.id == id)
        .unwrap();
    list["view"]["rows"][i].clone()
}

// Различимые прошлые отметки без ожидания смены секунды на машине.
fn earlier(dir: &Path) -> Vec<u8> {
    let path = dir.join(DATES);
    let mut dates: Value = serde_json::from_slice(&fs::read(&path).unwrap()).unwrap();
    dates["created_at"] = 100.into();
    dates["last_played_at"] = 200.into();
    let data = serde_json::to_vec(&dates).unwrap();
    fs::write(path, &data).unwrap();
    data
}

fn now() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap()
        .as_secs()
}

fn recent(meta: &Value, since: u64) {
    for name in ["created_at", "last_played_at"] {
        assert!(
            (since..=now()).contains(&meta[name].as_u64().unwrap()),
            "{name}"
        );
    }
}

#[test]
fn новая_кампания_должна_получить_отдельные_даты_и_уровни_своего_основателя_и_гильдии() {
    let tmp = tempdir().unwrap();
    let mut game = Session::open(tmp.path()).unwrap();
    let source = earlier(tmp.path());
    row(&mut game, DEMO_ID);
    let since = now();
    let created = game.request(json!({"op":"create","guild":"Север","founder":"Рен"}));
    assert_eq!(created["page"], "home");
    let meta = &row(&mut game, "slot-1")["meta"];
    assert_eq!(meta["founder"], "Рен");
    assert_eq!(meta["founder_level"], 1);
    assert_eq!(meta["guild_level"], 1);
    recent(meta, since);
    assert_eq!(fs::read(tmp.path().join(DATES)).unwrap(), source);
}

#[test]
fn старый_снимок_должен_получить_только_дату_первого_успешного_входа() {
    let tmp = tempdir().unwrap();
    let mut old = demo().unwrap();
    old.progress.gain_experience(400).unwrap();
    if old.active.is_none() {
        old = old.apply(old.revision, Command::Begin).unwrap().unwrap();
    }
    while let Some(point) = old.active {
        old = old
            .apply(
                old.revision,
                Command::Finish {
                    point,
                    won: true,
                    steps: 1,
                },
            )
            .unwrap()
            .unwrap();
    }
    assert!(old.progress.level() > 2);
    assert_eq!(old.treasury.progress().level(), 2);
    Store::open(tmp.path()).unwrap().initialize(&old).unwrap();
    let snapshot = tmp.path().join("studio-current.bin");
    let bytes = fs::read(&snapshot).unwrap();
    let mut reader = Session::open(tmp.path()).unwrap();
    let before = row(&mut reader, DEMO_ID);
    assert_eq!(
        before["meta"],
        json!({
            "created_at":null, "last_played_at":null, "founder":old.founder,
            "founder_level":old.progress.level(), "guild_level":old.treasury.progress().level()
        })
    );
    assert!(!tmp.path().join(DATES).exists());
    let mut restart = Session::open(tmp.path()).unwrap();
    let since = now();
    assert_eq!(restart.request(json!({"op":"home"}))["page"], "home");
    let after = row(&mut restart, DEMO_ID);
    assert!(after["meta"]["created_at"].is_null());
    assert!((since..=now()).contains(&after["meta"]["last_played_at"].as_u64().unwrap()));
    assert_eq!(fs::read(snapshot).unwrap(), bytes);
    assert!(restart.store.backup().unwrap().is_none());
}

#[test]
fn повторный_вход_должен_обновлять_только_выбранный_слот_одной_кампании() {
    let tmp = tempdir().unwrap();
    let mut game = Session::open(tmp.path()).unwrap();
    let original = earlier(tmp.path());
    let preview = game.preview_continuation().unwrap();
    let preview = &preview["view"]["preview"];
    assert_eq!(preview["meta"]["created_at"], 100);
    assert_eq!(preview["meta"]["last_played_at"], 200);
    let since = now();
    let reply = game.request(json!({"op":"confirm_copy","key":preview["key"]}));
    assert_eq!(reply["page"], "home");
    recent(&row(&mut game, "next-1")["meta"], since);
    assert_eq!(fs::read(tmp.path().join(DATES)).unwrap(), original);
    let copy = tmp.path().join("next-1");
    let unchanged = earlier(&copy);
    let source = row(&mut game, DEMO_ID);
    let since = now();
    let opened = game.request(json!({"op":"open","key":source["key"]}));
    assert_eq!(opened["page"], "home");
    let meta = &row(&mut game, DEMO_ID)["meta"];
    assert_eq!(meta["created_at"], 100);
    assert!((since..=now()).contains(&meta["last_played_at"].as_u64().unwrap()));
    assert_eq!(fs::read(copy.join(DATES)).unwrap(), unchanged);
}

#[test]
fn запись_и_просмотр_резерва_не_должны_менять_даты_или_смешивать_имена() {
    let tmp = tempdir().unwrap();
    let mut game = Session::open(tmp.path()).unwrap();
    let old = game.state.founder.clone();
    let dates = earlier(tmp.path());
    assert!(
        game.commit(Command::RenameFounder("Новое имя".into()))
            .unwrap()
    );
    assert_eq!(game.request(json!({"op":"saves"}))["page"], "saves");
    assert_eq!(game.request(json!({"op":"home"}))["page"], "home");
    let source = row(&mut game, DEMO_ID);
    assert_eq!(source["meta"]["founder"], "Новое имя");
    let reply = game.request(json!({"op":"backup","key":source["key"]}));
    let preview = &reply["view"]["preview"];
    let mut expected = source["meta"].clone();
    expected["founder"] = old.into();
    assert_eq!(preview["meta"], expected);
    let since = now();
    let restored = game.request(json!({"op":"confirm_copy","key":preview["key"]}));
    assert_eq!(restored["page"], "home");
    recent(&row(&mut game, "slot-1")["meta"], since);
    assert_eq!(fs::read(tmp.path().join(DATES)).unwrap(), dates);
}

#[test]
fn перенос_должен_оставить_локальные_даты_вне_файла_и_начать_их_после_подтверждения() {
    let tmp = tempdir().unwrap();
    let mut game = Session::open(tmp.path()).unwrap();
    let dates = earlier(tmp.path());
    let source = row(&mut game, DEMO_ID);
    let external = tempfile::tempdir().unwrap();
    let path = external.path().join("copy.glstudio");
    let export = game.request(json!({"op":"export","key":source["key"],"path":path}));
    assert_eq!(export["ok"], true);
    assert_eq!(fs::read(&path).unwrap(), wire::encode(&game.state).unwrap());
    let preview = game.request(json!({"op":"preview","path":path}));
    let preview = &preview["view"]["preview"];
    let mut expected = source["meta"].clone();
    expected["created_at"] = Value::Null;
    expected["last_played_at"] = Value::Null;
    assert_eq!(preview["meta"], expected);
    let since = now();
    let copied = game.request(json!({"op":"confirm_copy","key":preview["key"]}));
    assert_eq!(copied["page"], "home");
    recent(&row(&mut game, "slot-1")["meta"], since);
    assert_eq!(fs::read(tmp.path().join(DATES)).unwrap(), dates);
}

#[test]
fn неподтверждённый_выбор_созданного_слота_не_должен_считаться_входом() {
    let tmp = tempdir().unwrap();
    let mut game = Session::open(tmp.path()).unwrap();
    let source = earlier(tmp.path());
    row(&mut game, DEMO_ID);
    game.profiles
        .library
        .fail_selection_sync
        .store(true, Ordering::Relaxed);
    let since = now();
    let failed = game.request(json!({"op":"create","guild":"Север","founder":"Рен"}));
    assert_eq!(failed["page"], "saves");
    let new = row(&mut game, "slot-1");
    assert!((since..=now()).contains(&new["meta"]["created_at"].as_u64().unwrap()));
    assert_eq!(new["meta"]["last_played_at"], Value::Null);
    assert_eq!(fs::read(tmp.path().join(DATES)).unwrap(), source);
}

#[test]
fn фоновая_выплата_не_должна_помечать_вход() {
    let tmp = tempdir().unwrap();
    let mut game = Session::open(tmp.path()).unwrap();
    let mut state = State::new(NonZeroU128::MIN, "r02", "Север", "Рен").unwrap();
    state.earn_road(Stage::new(1).unwrap()).unwrap();
    state.finish_road_change().unwrap();
    assert_eq!(game.insert_copy(state).unwrap()["page"], "home");
    let dir = tmp.path().join("next-1");
    let dates = earlier(&dir);
    assert_eq!(game.request(json!({"op":"chapters"}))["page"], "chapters");
    let answer = game.request(json!({"op":"chapter","key":game.prefix,
        "order":{"kind":"farm","stage":1,"slots":[1,0,0,0,0],"confirmed":false}}));
    assert_eq!(answer["ok"], true);
    let due = game.state.trails.chapters.farms[0].next_at_ms;
    assert!(game.settle_farms(due).unwrap());
    assert_eq!(game.state.trails.chapters.farms[0].wins, 1);
    assert_eq!(fs::read(dir.join(DATES)).unwrap(), dates);
}

#[test]
fn ошибка_выбора_существующей_кампании_не_должна_заменять_предыдущий_вход() {
    let tmp = tempdir().unwrap();
    let mut game = Session::open(tmp.path()).unwrap();
    let dates = earlier(tmp.path());
    let source = row(&mut game, DEMO_ID);
    game.profiles
        .library
        .fail_selection_sync
        .store(true, Ordering::Relaxed);
    let response = game.request(json!({"op":"open","key":source["key"]}));
    assert_eq!(response["page"], "saves");
    assert_eq!(fs::read(tmp.path().join(DATES)).unwrap(), dates);
}

#[test]
fn повреждённые_даты_не_должны_закрывать_кампанию_или_менять_её_снимок() {
    let tmp = tempdir().unwrap();
    let path = tmp.path().join(DATES);
    let state = demo().unwrap();
    Store::open(tmp.path()).unwrap().initialize(&state).unwrap();
    let broken = b"{";
    fs::write(&path, broken).unwrap();
    let mut game = Session::open(tmp.path()).unwrap();
    assert_eq!(game.request(json!({"op":"home"}))["page"], "home");
    let source = row(&mut game, DEMO_ID);
    assert_eq!(source["meta"], meta(&state, Dates::default()));
    assert_eq!(
        game.request(json!({"op":"open","key":source["key"]}))["page"],
        "home"
    );
    assert!(game.store.read().unwrap() == Some(state));
    assert_eq!(fs::read(path).unwrap(), broken);
}

#[cfg(unix)]
#[test]
fn ссылка_на_даты_не_должна_читаться_или_заменяться_при_входе() {
    let tmp = tempdir().unwrap();
    let mut game = Session::open(tmp.path()).unwrap();
    let expected = earlier(tmp.path());
    let file = tmp.path().join(DATES);
    let outside = tmp.path().join("other.json");
    fs::rename(&file, &outside).unwrap();
    std::os::unix::fs::symlink(&outside, &file).unwrap();
    assert_eq!(game.request(json!({"op":"home"}))["page"], "home");
    let source = row(&mut game, DEMO_ID);
    assert_eq!(source["meta"], meta(&game.state, Dates::default()));
    assert!(file.is_symlink());
    assert_eq!(fs::read(outside).unwrap(), expected);
}

#[cfg(unix)]
#[test]
fn ссылка_вместо_замка_дат_не_должна_создавать_файл_по_её_адресу() {
    let tmp = tempdir().unwrap();
    let target = tmp.path().join("missing");
    std::os::unix::fs::symlink(&target, tmp.path().join("studio-dates.lock")).unwrap();
    let mut game = Session::open(tmp.path()).unwrap();
    assert_eq!(game.request(json!({"op":"home"}))["page"], "home");
    assert!(!target.exists());
    assert!(!tmp.path().join(DATES).exists());
    assert_eq!(row(&mut game, DEMO_ID)["valid"], true);
}

#[test]
fn чужие_даты_не_должны_применяться_по_одному_совпадению_слота_или_кампании() {
    let tmp = tempdir().unwrap();
    let mut game = Session::open(tmp.path()).unwrap();
    let dates = earlier(tmp.path());
    let path = tmp.path().join(DATES);
    for field in ["slot", "campaign"] {
        let mut foreign: Value = serde_json::from_slice(&dates).unwrap();
        foreign[field] = if field == "slot" { "slot-1" } else { "9999999" }.into();
        fs::write(&path, serde_json::to_vec(&foreign).unwrap()).unwrap();
        let source = row(&mut game, DEMO_ID);
        assert_eq!(source["meta"]["created_at"], Value::Null);
        assert_eq!(source["meta"]["last_played_at"], Value::Null);
        assert_eq!(source["valid"], true);
    }
}
