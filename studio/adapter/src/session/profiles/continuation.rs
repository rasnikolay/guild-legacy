use super::*;
use crate::session::atlas;
use guild_systems::{campaign::Command, drops::atlas_data, ids::HeroId, roster::company::Change};
use tempfile::TempDir;

fn dispatch(game: &mut Session, r: u8, d: u8, ids: [&str; 5]) -> Value {
    let map = game.request(json!({"op":"map"}));
    assert_eq!(map["page"], "map", "{:?}", map["error"]);
    let key = atlas::offer(&game.state, &game.prefix, atlas_data::get(r, d).unwrap())
        .unwrap()
        .key;
    assert!(!key.is_empty());
    game.request(json!({"op":"depart","key":key,"slots":ids,"background":true}))
}

fn complete(game: &mut Session) {
    for _ in 0..5000 {
        if game.state.active.is_none() {
            return;
        }
        if game.pulse(1).unwrap()["settle"] == true {
            game.settle().unwrap();
        }
    }
    panic!("Поход не завершён")
}

// Условия допуска получаем только завершением обычных боёв.
fn ready() -> (TempDir, State, Session) {
    let tmp = tempfile::tempdir().unwrap();
    let library = Library::open(tmp.path()).unwrap();
    let mut s = State::new(NonZeroU128::MIN, "r02", "Тест", "А").unwrap();
    for n in [2, 3] {
        s = s
            .apply(
                s.revision,
                Command::Company(Change::Join(HeroId::new(n).unwrap())),
            )
            .unwrap()
            .unwrap();
    }
    let id = library.insert(&s).unwrap();
    library.select(&id).unwrap();
    let mut game = Session::open(tmp.path()).unwrap();
    for (r, d) in [(0, 0), (4, 0), (4, 1)] {
        assert!(!game.state.trails.unlocked(10, 0));
        let answer = dispatch(&mut game, r, d, ["1", "2", "3", "", ""]);
        assert_eq!(answer["page"], "home", "{:?}", answer["error"]);
        complete(&mut game);
        assert!(game.state.last.unwrap().reward.is_some(), "route {r} {d}");
        if r == 0 {
            game.commit(Command::Equip(game.state.last.unwrap().reward.unwrap().id))
                .unwrap();
        }
    }
    assert!(game.state.trails.unlocked(10, 0));
    (tmp, game.state.clone(), game)
}

fn preview(game: &mut Session) -> Value {
    let answer = dispatch(game, 10, 0, ["1", "2", "3", "", ""]);
    assert_eq!(answer["page"], "saves", "{:?}", answer["error"]);
    let key = answer["view"]["preview"]["key"].clone();
    assert!(key.is_string());
    json!({"op":"confirm_copy","key":key})
}

#[test]
fn отмена_должна_оставить_исходную_кампанию() {
    let (tmp, s, mut game) = ready();
    let old = preview(&mut game);
    assert_eq!(game.request(json!({"op":"cancel_copy"}))["ok"], true);
    assert_eq!(game.request(old)["ok"], false);
    assert_eq!(Session::open(tmp.path()).unwrap().state, s);
    assert!(!tmp.path().join("studio-selected-next").exists());
    assert!(!tmp.path().join("next-1").exists());
}

#[test]
fn выбор_при_изменённом_источнике_не_должен_создавать_продолжение() {
    let (tmp, _, mut game) = ready();
    let request = preview(&mut game);
    let mut other = Session::open(tmp.path()).unwrap();
    assert_eq!(
        dispatch(&mut other, 4, 0, ["1", "", "", "", ""])["ok"],
        true
    );
    let response = game.request(request);
    require_selection(&mut game, &response);
    assert_eq!(Session::open(tmp.path()).unwrap().state, other.state);
    assert!(!tmp.path().join("next-1").exists());
}

#[test]
fn занятое_имя_не_должно_подменять_копию() {
    let (tmp, s, mut game) = ready();
    let request = preview(&mut game);
    std::fs::create_dir(tmp.path().join("next-1")).unwrap();
    assert_eq!(game.request(request)["page"], "saves");
    assert_eq!(Session::open(tmp.path()).unwrap().state, s);
    assert!(!tmp.path().join("next-2").exists());
    assert_eq!(
        std::fs::read_dir(tmp.path().join("next-1"))
            .unwrap()
            .count(),
        0
    );
}

#[test]
fn соседний_поход_должен_продолжиться_без_копирования() {
    let (tmp, _, mut game) = ready();
    assert_eq!(dispatch(&mut game, 4, 0, ["1", "", "", "", ""])["ok"], true);
    let original = game.state.clone();
    let answer = dispatch(&mut game, 10, 0, ["2", "", "", "", ""]);
    assert_eq!(answer["ok"], false);
    assert!(answer["error"].as_str().unwrap().contains("возвращения"));
    assert_eq!(game.state, original);
    assert!(!tmp.path().join("next-1").exists());
    complete(&mut game);
}

#[test]
fn сохранение_связки_должно_спросить_до_первой_записи() {
    let (tmp, s, mut game) = ready();
    let map = game.request(json!({"op":"map"}));
    assert_eq!(map["page"], "map");
    let key = atlas::offer(&s, &game.prefix, atlas_data::get(10, 0).unwrap())
        .unwrap()
        .key;
    let answer=game.request(json!({"op":"preset_save","input":{"key":key,"slots":["1","","","",""],"choices":[{"hero_id":"1","choice":"first"}]}}));
    assert_eq!(answer["page"], "saves", "{:?}", answer["error"]);
    assert!(answer["view"]["preview"]["key"].is_string());
    assert_eq!(Session::open(tmp.path()).unwrap().state, s);
}

#[test]
fn продолжение_должно_выдать_одну_награду_после_входа() {
    let (tmp, s, mut game) = ready();
    let source = tmp.path().join("slot-1/studio-current.bin");
    let bytes = std::fs::read(&source).unwrap();
    let request = preview(&mut game);
    assert_eq!(game.request(request.clone())["page"], "home");
    assert_eq!(game.state, s);
    assert_eq!(game.request(request)["ok"], false);
    let mut game = Session::open(tmp.path()).unwrap();
    assert_eq!(game.profiles.selected, "next-1");
    assert_eq!(
        dispatch(&mut game, 10, 0, ["1", "2", "3", "", ""])["page"],
        "home"
    );
    game.pulse(1).unwrap();
    game.checkpoint().unwrap();
    let mut reopened = Session::open(tmp.path()).unwrap();
    assert_eq!(reopened.state, game.state);
    let key = reopened.state.trails.history.started.unwrap();
    assert_eq!((key.route, key.difficulty, key.version), (10, 0, 7));
    let mut invalid = reopened.state.clone();
    invalid.trails.rules = guild_systems::room::Rules::Scenario;
    invalid
        .trails
        .company
        .runs
        .get_mut(&invalid.active.unwrap().attempt)
        .unwrap()
        .focused_power = false;
    assert!(invalid.validate().is_err());
    let expected = reopened
        .state
        .run()
        .unwrap()
        .mission
        .as_ref()
        .unwrap()
        .departure
        .draw(s.campaign, reopened.state.active.unwrap().attempt)
        .unwrap();
    complete(&mut reopened);
    assert_eq!(reopened.state.last.unwrap().reward.unwrap().spec, expected);
    assert_eq!(
        reopened.state.treasury.balance().gold,
        s.treasury.balance().gold + 6
    );
    assert_eq!(reopened.state.trails.completed(10, 0), Some(1));
    let mut again = Session::open(tmp.path()).unwrap();
    again.settle().unwrap();
    assert_eq!(again.state, reopened.state);
    assert_eq!(
        std::fs::read_to_string(tmp.path().join("studio-selected")).unwrap(),
        "slot-1"
    );
    assert_eq!(std::fs::read(&source).unwrap(), bytes);
    assert_eq!(
        again
            .profiles
            .library
            .slot("slot-1")
            .unwrap()
            .read()
            .unwrap(),
        Some(s)
    );
}

fn require_selection(game: &mut Session, reply: &Value) {
    assert_eq!(reply["page"], "saves");
    assert_eq!(reply["view"]["requires_selection"], true);
    assert_eq!(reply["home"], json!({}));
    assert!(
        reply["view"]["rows"]
            .as_array()
            .unwrap()
            .iter()
            .all(|row| row["current"] == false)
    );
    assert_eq!(game.request(json!({"op":"map"}))["ok"], false);
    assert!(game.pulse(1).is_err());
    assert_eq!(game.request(json!({"op":"home"}))["page"], "saves");
}

#[test]
fn выбор_после_замены_должен_блокировать_возврат_при_ошибке_синхронизации() {
    let (tmp, s, mut game) = ready();
    let request = preview(&mut game);
    game.profiles
        .library
        .fail_selection_sync
        .store(true, Ordering::Relaxed);
    let response = game.request(request.clone());
    require_selection(&mut game, &response);
    assert_eq!(game.request(request)["ok"], false);
    let restored = Session::open(tmp.path()).unwrap();
    assert_eq!(restored.profiles.selected, "next-1");
    assert_eq!(restored.state, s);
    let key = game.request(json!({"op":"saves"}))["view"]["rows"]
        .as_array()
        .unwrap()
        .iter()
        .find(|row| row["number"] == "Продолжение №1")
        .unwrap()["key"]
        .clone();
    assert_eq!(game.request(json!({"op":"open","key":key}))["page"], "home");
    assert_eq!(game.profiles.selected, "next-1");
    assert!(!tmp.path().join("next-2").exists());
}

#[test]
fn выбор_при_отмене_должен_учитывать_изменение_источника() {
    let (tmp, _, mut game) = ready();
    let _ = preview(&mut game);
    let mut other = Session::open(tmp.path()).unwrap();
    assert_eq!(
        dispatch(&mut other, 4, 0, ["1", "", "", "", ""])["ok"],
        true
    );
    let response = game.request(json!({"op":"cancel_copy"}));
    require_selection(&mut game, &response);
    assert_eq!(Session::open(tmp.path()).unwrap().state, other.state);
}

#[test]
fn выбор_при_выходе_должен_учитывать_смену_указателя_после_отмены() {
    let (_tmp, s, mut game) = ready();
    let _ = preview(&mut game);
    assert_eq!(
        game.request(json!({"op":"cancel_copy"}))["view"]["requires_selection"],
        false
    );
    let id = game.profiles.library.insert(&s).unwrap();
    game.profiles.library.select(&id).unwrap();
    let response = game.request(json!({"op":"home"}));
    require_selection(&mut game, &response);
}

#[test]
fn повторная_смена_единственной_записи_должна_обновить_обязательный_выбор() {
    let (_, state, _) = ready();
    let tmp = tempfile::tempdir().unwrap();
    Store::open(tmp.path()).unwrap().initialize(&state).unwrap();
    let mut game = Session::open(tmp.path()).unwrap();
    let _ = preview(&mut game);
    let mut other = Session::open(tmp.path()).unwrap();
    assert_eq!(
        dispatch(&mut other, 4, 0, ["1", "", "", "", ""])["ok"],
        true
    );
    let first = game.request(json!({"op":"cancel_copy"}));
    assert_eq!(first["view"]["requires_selection"], true);
    let old = &first["view"]["rows"][0]["key"];
    complete(&mut other);
    let refreshed = game.request(json!({"op":"open","key":old}));
    assert_eq!(refreshed["page"], "saves");
    assert_eq!(refreshed["view"]["requires_selection"], true);
    assert_eq!(refreshed["view"]["message"], CHANGED);
    let rows = refreshed["view"]["rows"].as_array().unwrap();
    assert_eq!(rows.len(), 1);
    let key = &rows[0]["key"];
    assert_ne!(key, old);
    assert_eq!(game.request(json!({"op":"map"}))["ok"], false);
    assert_eq!(game.request(json!({"op":"open","key":key}))["page"], "home");
    assert_eq!(game.state, other.state);
}

#[test]
fn журнал_должен_сохранять_новые_отметки_только_в_отдельном_слоте() {
    let (tmp, original, mut game) = ready();
    let source = tmp.path().join("slot-1/studio-current.bin");
    let bytes = std::fs::read(&source).unwrap();
    let request = preview(&mut game);
    assert_eq!(game.request(request)["page"], "home");
    for r in [3, 4] {
        assert_eq!(
            dispatch(&mut game, r, 0, ["1", "2", "3", "", ""])["ok"],
            true
        );
        complete(&mut game);
    }
    let mut reopened = Session::open(tmp.path()).unwrap();
    let mut filtered = reopened.state.clone();
    crate::book::retain_legacy(&mut filtered);
    assert_ne!(filtered.journal, reopened.state.journal);
    let known = |s: &State| {
        s.journal
            .as_ref()
            .unwrap()
            .rows
            .iter()
            .find(|r| r.entry.get() == 4)
            .unwrap()
            .evidence
            .observations
            .len()
    };
    assert!(known(&reopened.state) >= 2);
    let before = reopened.state.clone();
    let mut stale = Session::open(tmp.path()).unwrap();
    assert_eq!(
        dispatch(&mut reopened, 0, 0, ["1", "", "", "", ""])["ok"],
        true
    );
    assert_eq!(
        dispatch(&mut stale, 4, 0, ["1", "", "", "", ""])["ok"],
        false
    );
    assert_eq!(stale.state, reopened.state);
    assert_eq!(known(&stale.state), known(&before));
    assert_eq!(std::fs::read(&source).unwrap(), bytes);
    assert_eq!(crate::wire::decode(&bytes).unwrap(), original);
    let mut compatible = original.clone();
    crate::book::retain_legacy(&mut compatible);
    assert_eq!(compatible, original);
}

fn archived_history() -> (TempDir, State, Session) {
    let (tmp, _, mut game) = ready();
    let request = preview(&mut game);
    assert_eq!(game.request(request)["page"], "home");
    for r in [3, 4, 0, 0, 0] {
        assert_eq!(
            dispatch(&mut game, r, 0, ["1", "2", "3", "", ""])["ok"],
            true
        );
        complete(&mut game);
    }
    let saved = game.state.clone();
    assert!(!needs_current(&saved).unwrap());
    let mut rebuilt = crate::book::restore(&saved, None);
    crate::book::observe(&saved, &mut rebuilt);
    assert!(!rebuilt.snapshot().rows.iter().any(|r| r.entry.get() == 4));
    let fact = saved
        .journal
        .as_ref()
        .unwrap()
        .rows
        .iter()
        .find(|r| r.entry.get() == 4)
        .unwrap();
    assert!(fact.evidence.observations.len() >= 2);
    (tmp, saved, game)
}

fn copy_with_history(backup: bool) {
    let (tmp, saved, mut game) = archived_history();
    let id = saved.last.unwrap().reward.unwrap().id;
    if backup {
        game.commit(Command::Pin(id, true)).unwrap();
    }
    let original = tmp.path().join("next-1/studio-current.bin");
    let bytes = std::fs::read(&original).unwrap();
    let list = game.request(json!({"op":"saves"}));
    let key = &list["view"]["rows"]
        .as_array()
        .unwrap()
        .iter()
        .find(|r| r["current"] == true)
        .unwrap()["key"];
    let show = if backup {
        game.request(json!({"op":"backup","key":key}))
    } else {
        let external = tempfile::tempdir().unwrap();
        let path = external.path().join("copy.glstudio");
        let out = game.request(json!({"op":"export","key":key,"path":path}));
        assert_eq!(out["ok"], true, "{:?}", out["error"]);
        game.request(json!({"op":"preview","path":path}))
    };
    let token = &show["view"]["preview"]["key"];
    assert!(token.is_string(), "{:?}", show["error"]);
    assert_eq!(
        game.request(json!({"op":"confirm_copy","key":token}))["page"],
        "home"
    );
    assert_eq!(game.state, saved);
    game.commit(Command::Pin(id, true)).unwrap();
    let again = Session::open(tmp.path()).unwrap();
    assert_eq!(again.state.journal, saved.journal);
    assert_eq!(again.profiles.selected, "next-2");
    assert!(!tmp.path().join("slot-2").exists());
    assert_eq!(std::fs::read(original).unwrap(), bytes);
}

#[test]
fn копия_с_историей_должна_сохранить_отметку_после_импорта() {
    copy_with_history(false);
}

#[test]
fn копия_с_историей_должна_сохранить_отметку_из_резерва() {
    copy_with_history(true);
}

#[test]
fn резерв_должен_обновить_выбор_после_внешнего_восстановления() {
    let tmp = tempfile::tempdir().unwrap();
    let current = tmp.path().join("studio-current.bin");
    let backup = tmp.path().join("studio-backup.bin");
    let restored = State::new(NonZeroU128::MIN, "r02", "Тест", "А").unwrap();
    let bytes = wire::encode(&restored).unwrap();
    std::fs::write(&backup, &bytes).unwrap();
    let mut game = Session::open(tmp.path()).unwrap();
    let before = game.request(json!({"op":"home"}));
    assert_eq!(before["view"]["requires_selection"], true);
    let row = &before["view"]["rows"][0];
    assert_eq!(row["valid"], false);
    std::fs::copy(&backup, &current).unwrap();
    let answer = game.request(json!({"op":"backup","key":row["key"]}));
    assert_eq!(answer["page"], "saves");
    assert_eq!(answer["view"]["requires_selection"], true);
    assert_eq!(answer["view"]["message"], CHANGED);
    assert_eq!(answer["view"]["preview"], json!({}));
    let fresh = &answer["view"]["rows"][0];
    assert_eq!(fresh["valid"], true);
    assert_eq!(fresh["current"], false);
    assert_ne!(fresh["key"], row["key"]);
    assert_eq!(
        game.request(json!({"op":"open","key":row["key"]}))["ok"],
        false
    );
    assert_eq!(
        game.request(json!({"op":"open","key":fresh["key"]}))["page"],
        "home"
    );
    assert_eq!(game.state, restored);
    assert_eq!(std::fs::read(current).unwrap(), bytes);
    assert_eq!(std::fs::read(backup).unwrap(), bytes);
}

#[test]
fn прежняя_копия_с_историей_должна_предложить_перенос_до_первой_записи() {
    let (tmp, saved, game) = archived_history();
    // Старый импорт выбирал обычный слот по версиям путей.
    let library = &game.profiles.library;
    let id = library.insert(&saved).unwrap();
    assert_eq!(id, "slot-2");
    library.select(&id).unwrap();
    let source = tmp.path().join(&id);
    let current = source.join("studio-current.bin");
    let bytes = std::fs::read(&current).unwrap();
    let mut reopened = Session::open(tmp.path()).unwrap();
    let first = |session: &mut Session| {
        let reply = dispatch(session, 0, 0, ["1", "", "", "", ""]);
        assert_eq!(reply["page"], "saves");
        let key = &reply["view"]["preview"]["key"];
        assert!(key.is_string());
        json!({"op":"confirm_copy","key":key})
    };
    let stale = first(&mut reopened);
    assert_eq!(reopened.request(json!({"op":"cancel_copy"}))["ok"], true);
    assert_eq!(reopened.request(stale)["ok"], false);
    assert_eq!(library.selected().unwrap(), id);
    assert!(!tmp.path().join("next-2").exists());
    let mut retry = Session::open(tmp.path()).unwrap();
    let confirm = first(&mut retry);
    assert_eq!(retry.request(confirm)["page"], "home");
    assert_eq!(retry.state, saved);
    assert_eq!(library.selected().unwrap(), "next-2");
    let reward = saved.last.unwrap().reward.unwrap().id;
    assert!(retry.commit(Command::Pin(reward, true)).unwrap());
    let again = Session::open(tmp.path()).unwrap();
    assert_eq!(again.state, retry.state);
    assert_eq!(again.state.journal, saved.journal);
    assert_eq!(std::fs::read(current).unwrap(), bytes);
    assert!(!source.join("studio-backup.bin").exists());
    for name in ["slot-2", "next-1"] {
        assert_eq!(library.slot(name).unwrap().read().unwrap().unwrap(), saved);
    }
}

#[test]
fn прежняя_активная_копия_должна_перенести_перерыв_до_расчёта() {
    let (tmp, saved, game) = archived_history();
    let library = &game.profiles.library;
    let key = atlas::offer(&saved, "p", atlas_data::get(0, 0).unwrap())
        .unwrap()
        .key;
    let command = atlas::depart(
        &saved,
        "p",
        &key,
        Some(["1", "", "", "", ""].map(String::from)),
    )
    .unwrap();
    let mut active = saved.apply(saved.revision, command).unwrap().unwrap();
    active.trails.playback = Some(crate::session::Playback::BACKGROUND);
    let at = crate::session::runs::away::now().unwrap() - 2;
    active.enable_series(Some(at)).unwrap();
    assert!(!needs_current(&active).unwrap());
    let id = library.insert(&active).unwrap();
    library.select(&id).unwrap();
    let source = tmp.path().join(&id).join("studio-current.bin");
    let bytes = std::fs::read(&source).unwrap();
    let mut session = Session::open(tmp.path()).unwrap();
    let home = json!({"op":"home"});
    let first = session.request(home.clone());
    assert_eq!(first["page"], "saves");
    assert_eq!(first["view"]["requires_selection"], true);
    assert!(first["view"]["preview"]["key"].is_string());
    assert!(session.pulse(1).is_err());
    let cancelled = session.request(json!({"op":"cancel_copy"}));
    assert_eq!(cancelled["view"]["requires_selection"], true);
    let list = session.request(home.clone());
    assert_eq!(list["page"], "saves");
    assert_eq!(list["view"]["requires_selection"], true);
    assert_eq!(library.selected().unwrap(), id);
    assert!(!tmp.path().join("next-2").exists());
    let row = list["view"]["rows"]
        .as_array()
        .unwrap()
        .iter()
        .find(|r| r["current"] == true)
        .unwrap();
    let again = session.request(json!({"op":"open","key":row["key"]}));
    assert_eq!(again["view"]["requires_selection"], true);
    let key = &again["view"]["preview"]["key"];
    assert!(key.is_string());
    let confirmed = session.request(json!({"op":"confirm_copy","key":key}));
    assert_eq!(confirmed["page"], "home");
    assert_eq!(confirmed["home"]["away_pending"], true);
    assert_eq!(session.state, active);
    assert_eq!(library.selected().unwrap(), "next-2");
    let result = session.request(json!({"op":"catch_up"}));
    assert_eq!(result["page"], "home");
    assert_eq!(result["ok"], true);
    assert!(session.state.revision > active.revision);
    assert_eq!(session.state.treasury, active.treasury);
    assert_eq!(session.state.journal, active.journal);
    let mut reopened = Session::open(tmp.path()).unwrap();
    assert_eq!(reopened.state, session.state);
    assert_eq!(reopened.request(home)["page"], "home");
    assert_eq!(std::fs::read(source).unwrap(), bytes);
}

#[test]
fn расширенный_склад_без_глав_должен_остаться_в_новой_копии_после_разбора() {
    let mut state = State::new(NonZeroU128::MIN, "test", "Г", "А").unwrap();
    assert!(!needs_current(&state).unwrap());
    let spec = guild_systems::chapters::Stage::new(10)
        .unwrap()
        .drops()
        .next()
        .unwrap()
        .spec;
    let id = state.inventory.issue(spec).unwrap().id;
    state.inventory.remove_from_storage(id).unwrap();
    let state = wire::decode(&wire::encode(&state).unwrap()).unwrap();
    assert!(needs_current(&state).unwrap());
}

mod lands {
    use super::*;
    use guild_systems::lands::Action;

    fn import(with_guard: bool) -> String {
        let tmp = tempfile::tempdir().unwrap();
        let path = tmp.path().join("copy.glstudio");
        let mut state = State::new(NonZeroU128::MIN, "test", "Г", "А").unwrap();
        let hero = HeroId::new(2).unwrap();
        state = state
            .apply(state.revision, Command::Company(Change::Join(hero)))
            .unwrap()
            .unwrap();
        if with_guard {
            state = state
                .apply_land(state.revision, 100, Action::Assign(0, hero))
                .unwrap()
                .unwrap();
        }
        transfer::export_new(&path, &state).unwrap();
        let mut game = Session::open(tmp.path()).unwrap();
        game.request(json!({"op":"saves"}));
        let show = game.request(json!({"op":"preview","path":path}));
        let token = &show["view"]["preview"]["key"];
        assert!(token.is_string(), "{:?}", show["error"]);
        assert_eq!(
            game.request(json!({"op":"confirm_copy","key":token}))["page"],
            "home"
        );
        let reopened = Session::open(tmp.path()).unwrap();
        assert_eq!(reopened.state, state);
        reopened.profiles.selected
    }

    #[test]
    fn импорт_земель_без_глав_должен_выбрать_новый_формат() {
        assert!(import(true).starts_with("next-"));
    }
    #[test]
    fn импорт_без_земель_должен_оставить_прежний_формат() {
        assert!(import(false).starts_with("slot-"));
    }
}

#[test]
fn сеанс_не_должен_затирать_равнозначную_байтовую_замену() {
    let dir = tempfile::tempdir().unwrap();
    let mut game = Session::open(dir.path()).unwrap();
    let path = dir.path().join("studio-current.bin");
    let mut bytes = std::fs::read(&path).unwrap();
    bytes.push(b'\n');
    std::fs::write(&path, &bytes).unwrap();
    let mut next = game.state.clone();
    next.revision += 1;
    assert!(game.persist(next).is_err());
    assert_eq!(std::fs::read(path).unwrap(), bytes);
}

#[test]
fn выбор_не_должен_публиковать_указатель_после_подмены_проверенного_слота() {
    let dir = tempfile::tempdir().unwrap();
    let mut game = Session::open(dir.path()).unwrap();
    game.profiles.library.insert(&game.state).unwrap();
    let list = game.request(json!({"op":"saves"}));
    let row = list["view"]["rows"]
        .as_array()
        .unwrap()
        .iter()
        .find(|r| r["current"] == false)
        .unwrap();
    let (id, state, version) = game.checked_entry(row["key"].as_str().unwrap()).unwrap();
    let path = dir.path().join(&id).join("studio-current.bin");
    let mut bytes = std::fs::read(&path).unwrap();
    bytes.push(b'\n');
    std::fs::write(&path, bytes).unwrap();
    assert!(game.select_copy(id, state, version).is_err());
    assert_eq!(game.profiles.library.selected().unwrap(), DEMO_ID);
    assert_eq!(
        game.request(json!({"op":"home"}))["view"]["requires_selection"],
        true
    );
}

#[test]
fn экспорт_не_должен_занимать_служебное_имя_в_каталоге() {
    let dir = tempfile::tempdir().unwrap();
    let mut game = Session::open(dir.path()).unwrap();
    let path = dir.path().join("studio-before-chapters.glstudio");
    let list = game.request(json!({"op":"saves"}));
    let answer =
        game.request(json!({"op":"export","key":list["view"]["rows"][0]["key"],"path":path}));
    assert_eq!(answer["ok"], false);
    assert!(!path.exists());
}
