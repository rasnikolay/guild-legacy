use super::*;
use guild_systems::lands::Action;

fn send(game: &mut Session, cmd: Value) -> Value {
    game.request(json!({"op":"chapter","key":game.prefix,"order":cmd}))
}

#[test]
fn фарм_не_должен_запустить_новый_уровень_или_мгновенный_пакет() {
    let (dir, mut game) = open(&ready());
    let saved = game.state.clone();
    for stage in [10, 11, 41] {
        let reply = send(
            &mut game,
            json!({"kind":"farm","stage":stage,"slots":[1,0,0,0,0],"confirmed":false}),
        );
        assert_eq!(reply["ok"], false);
    }
    for cmd in [
        json!({"kind":"repeat","stage":1,"count":5}),
        json!({"kind":"farm","stage":1,"slots":[1,0,0,0,0],"confirmed":false,"now":100}),
        json!({"kind":"farm","stage":1,"slots":[0,0,0,0,0],"confirmed":false}),
        json!({"kind":"farm","stage":1,"slots":[1,2,0,0,0],"confirmed":false}),
        json!({"kind":"deploy","stage":10,"slots":[2,0,0,0,0],"confirmed":false}),
    ] {
        assert_eq!(send(&mut game, cmd)["ok"], false);
    }
    assert_eq!(game.state, saved);
    assert_eq!(Session::open(dir.path()).unwrap().state, saved);
}

#[test]
fn первая_выплата_должна_дождаться_минуты_и_пережить_перезапуск_без_дубля() {
    let (dir, mut game) = open(&ready());
    let old = game.state.clone();
    let due = farm(&mut game, 1, 1);
    let at = &game.state.trails.chapters.farms[0];
    assert_eq!(due - at.started_at_ms, 60_000);
    assert_eq!(game.state.treasury, old.treasury);
    assert!(!game.settle_farms(due - 1).unwrap());
    assert_eq!(game.state.trails.chapters.wins, old.trails.chapters.wins);
    assert!(game.settle_farms(due).unwrap());
    let mut resumed = Session::open(dir.path()).unwrap();
    assert_eq!(resumed.state, game.state);
    assert!(!resumed.settle_farms(due).unwrap());
    assert_eq!(resumed.state.trails.chapters.wins[0], 2);
    assert_eq!(resumed.state.trails.chapters.cleared(), 9);
    assert!(resumed.settle_farms(due + 60_000).unwrap());
    assert_eq!(resumed.state.trails.chapters.wins[0], 3);
    stop(&mut resumed, 1);
    assert!(!resumed.settle_farms(due + 120_000).unwrap());
    assert!(resumed.state.locks().unwrap().busy().heroes.is_empty());
}

#[test]
fn свободные_отряды_должны_фармить_свои_уровни_без_основателя_и_пересечений() {
    let (dir, mut game) = open(&with_companion());
    let before = game.state.clone();
    let left = farm(&mut game, 1, 2);
    let duplicate = send(
        &mut game,
        json!({"kind":"farm","stage":3,"slots":[0,2,0,0,0],"confirmed":false}),
    );
    assert_eq!(duplicate["ok"], false);
    assert!(game.settle_farms(left).unwrap());
    assert_eq!(game.state.progress, before.progress);
    assert_eq!(
        game.state.trails.company.companions[0]
            .progress
            .total_experience(),
        before.trails.company.companions[0]
            .progress
            .total_experience()
            + 2
    );
    chapters_view(&mut game);
    let right = farm(&mut game, 2, 1);
    assert_eq!(game.state.trails.chapters.farms.len(), 2);
    assert!(game.settle_farms(left.max(right) + 60_000).unwrap());
    let road = &game.state.trails.chapters;
    assert_eq!(&road.wins[..3], &[3, 3, 1]);
    assert!(road.farms.iter().all(|f| f.attempts == 2 && f.wins == 2));
    assert_eq!(Session::open(dir.path()).unwrap().state, game.state);
    stop(&mut game, 2);
    assert_eq!(game.state.trails.chapters.farms.len(), 1);
    assert!(game.settle_farms(left.max(right) + 120_000).unwrap());
    assert_eq!(&game.state.trails.chapters.wins[..3], &[3, 4, 1]);
}

#[test]
fn новый_бой_должен_отозвать_героя_только_после_подтверждения_по_этому_ключу() {
    let (dir, mut game) = open(&ready());
    farm(&mut game, 1, 1);
    let saved = game.state.clone();
    let mut request = json!({"kind":"deploy","stage":10,"slots":[0,0,0,1,0],"confirmed":false});
    assert_eq!(send(&mut game, request.clone())["ok"], false);
    assert_eq!(game.state, saved);
    request["confirmed"] = true.into();
    let key = game.prefix.clone();
    let result = send(&mut game, request.clone());
    assert_eq!(result["view"]["receipt"]["slots"], json!([0, 0, 0, 1, 0]));
    assert_eq!(game.state.revision, saved.revision + 1);
    assert!(game.state.trails.chapters.farms.is_empty());
    assert_eq!(
        game.request(json!({"op":"chapter","key":key,"order":request}))["ok"],
        false
    );
    assert_eq!(Session::open(dir.path()).unwrap().state, game.state);
}

#[test]
fn неподходящий_состав_не_должен_снять_караул_даже_при_согласии() {
    let hero = HeroId::new(2).unwrap();
    let now = crate::session::runs::away::now().unwrap();
    let state = with_companion();
    let state = state
        .apply_land(state.revision, now, Action::Assign(0, hero))
        .unwrap()
        .unwrap();
    let (_dir, mut game) = open(&state);
    let cmd = json!({"kind":"deploy","stage":10,"slots":[0,2,0,0,0],"confirmed":true});
    assert_eq!(send(&mut game, cmd)["ok"], false);
    assert_eq!(game.state, state);
    let receipt = order(
        &mut game,
        json!({"kind":"deploy","stage":1,"slots":[0,2,0,0,0],"confirmed":true}),
    );
    assert_eq!(receipt["wins"], 1);
    assert!(!game.state.on_guard(hero));
    assert_eq!(game.state.progress, state.progress);
}

#[test]
fn прерванная_вылазка_не_должна_начислить_награду_или_оставить_живую_арену() {
    let state = ready();
    let state = state
        .apply(state.revision, Command::Begin)
        .unwrap()
        .unwrap();
    let (_dir, mut game) = open(&state);
    for _ in 0..3 {
        game.pulse(1).unwrap();
    }
    let mut cmd = json!({"kind":"deploy","stage":1,"slots":[1,0,0,0,0],"confirmed":false});
    assert_eq!(send(&mut game, cmd.clone())["ok"], false);
    assert_eq!(game.state, state);
    cmd["confirmed"] = true.into();
    let outcome = order(&mut game, cmd);
    assert_eq!(outcome["wins"], 1);
    assert!(game.state.active.is_none());
    assert_eq!(game.state.treasury.wins(), state.treasury.wins());
    assert_eq!(
        game.state.treasury.balance().gold,
        state.treasury.balance().gold + Stage::new(1).unwrap().prize(false).0
    );
    assert!(game.pulse(1).is_ok());
}

#[test]
fn нехватка_места_должна_отложить_попытку_до_разгрузки_без_потери_минуты() {
    use guild_systems::salvage::Review;
    let mut s = ready();
    s = s.apply(s.revision, Command::Begin).unwrap().unwrap();
    for _ in 0..guild_systems::campaign::ENCOUNTERS {
        s = s
            .apply(
                s.revision,
                Command::Finish {
                    point: s.active.unwrap(),
                    won: true,
                    steps: 50,
                },
            )
            .unwrap()
            .unwrap();
    }
    super::super::farms::start(
        &mut s,
        Stage::new(1).unwrap(),
        [Some(FOUNDER), None, None, None, None],
        100,
    )
    .unwrap();
    let due = s.trails.chapters.farms[0].next_at_ms;
    let old = fill_to_limit(&mut s);
    let (dir, mut game) = open(&s);
    assert!(!game.settle_farms(due).unwrap());
    assert_eq!(game.state, s);
    assert_eq!(
        game.request(json!({"op":"chapters"}))["home"]["farm_hold"],
        true
    );
    assert_eq!(Session::open(dir.path()).unwrap().state, s);
    assert_eq!(
        send(&mut game, json!({"kind":"stop_farm","hero":1}))["ok"],
        false
    );
    assert_eq!(game.state, s);
    let ids = old.storage()[..128]
        .iter()
        .map(|i| i.id())
        .collect::<Vec<_>>();
    let review = Review::new(&s, &ids).unwrap();
    let freed = s
        .apply(s.revision, Command::Salvage(Box::new(review)))
        .unwrap()
        .unwrap();
    game.persist(freed).unwrap();
    assert!(game.settle_farms(due).unwrap());
    assert_eq!(game.state.trails.chapters.farms[0].attempts, 1);
    assert!(!game.settle_farms(due).unwrap());
    assert_eq!(Session::open(dir.path()).unwrap().state, game.state);
}

// При открытии сохранения пересчёт идёт порциями. Между двумя порциями
// можно успеть отозвать бойца или назначить его на другое дело.
fn after_break() -> (TempDir, Session) {
    use guild_systems::chapters::FARM_INTERVAL_MS;
    let mut s = ready();
    let now = super::super::farms::clock_ms().unwrap();
    super::super::farms::start(
        &mut s,
        Stage::new(1).unwrap(),
        [Some(FOUNDER), None, None, None, None],
        now - 13 * FARM_INTERVAL_MS,
    )
    .unwrap();
    let (dir, mut game) = open(&s);
    assert!(game.settle_farms(now).unwrap());
    assert_eq!(game.state.trails.chapters.farms[0].attempts, 12);
    chapters_view(&mut game);
    (dir, game)
}

#[test]
fn отзыв_между_порциями_не_должен_списать_ещё_не_оплаченную_минуту() {
    let (dir, mut game) = after_break();
    let state = game.state.clone();
    let reply = send(&mut game, json!({"kind":"stop_farm","hero":1}));
    assert_eq!(reply["ok"], false);
    assert_eq!(game.state, state);
    let next = state.trails.chapters.farms[0].next_at_ms;
    assert!(game.settle_farms(next).unwrap());
    stop(&mut game, 1);
    assert!(game.state.trails.chapters.farms.is_empty());
    assert_eq!(game.state.trails.chapters.wins[0], 14);
    assert_eq!(Session::open(dir.path()).unwrap().state, game.state);
}

#[test]
fn вызов_занятого_героя_должен_дождаться_последней_выплаты() {
    let (_dir, mut game) = after_break();
    let state = game.state.clone();
    for kind in ["deploy", "farm"] {
        let reply = send(
            &mut game,
            json!({"kind":kind,"stage":2,"slots":[1,0,0,0,0],"confirmed":true}),
        );
        assert_eq!(reply["ok"], false);
        assert_eq!(game.state, state);
    }
    let next = state.trails.chapters.farms[0].next_at_ms;
    assert!(game.settle_farms(next).unwrap());
    chapters_view(&mut game);
    let result = order(
        &mut game,
        json!({"kind":"deploy","stage":2,"slots":[1,0,0,0,0],"confirmed":true}),
    );
    assert_eq!(result["wins"], 1);
    assert_eq!(&game.state.trails.chapters.wins[..2], &[14, 2]);
}

#[test]
fn отзыв_в_момент_срока_должен_дождаться_оплаты() {
    use super::super::farms::{check_recall, start};
    let mut s = ready();
    start(
        &mut s,
        Stage::new(1).unwrap(),
        [Some(FOUNDER), None, None, None, None],
        0,
    )
    .unwrap();
    assert!(check_recall(&s, &[FOUNDER], 59999).is_ok());
    assert!(check_recall(&s, &[FOUNDER], 60000).is_err());
}

#[test]
fn повторный_вход_должен_оплатить_тринадцатую_попытку_один_раз() {
    let (dir, game) = after_break();
    let due = game.state.trails.chapters.farms[0].next_at_ms;
    let mut game = Session::open(dir.path()).unwrap();
    assert!(game.settle_farms(due).unwrap());
    assert!(!game.settle_farms(due - 1).unwrap());
    assert!(!game.settle_farms(due).unwrap());
    assert_eq!(game.state.trails.chapters.farms[0].attempts, 13);
}

fn fill_to_limit(s: &mut State) -> guild_systems::inventory::Inventory {
    fill_with_margin(s, 1024)
}

fn fill_with_margin(s: &mut State, margin: usize) -> guild_systems::inventory::Inventory {
    use guild_systems::inventory::Inventory;
    let count = (guild_profiles::MAX_BYTES
        - crate::wire::encode(s).unwrap().len()
        - margin
        - (u64::MAX.to_string().len() - s.inventory.last_item_id().get().to_string().len()))
        / 32;
    let old = Inventory::migrate(
        FOUNDER,
        (1, 3),
        (0..count as u64).map(|i| (u64::MAX - i, u32::MAX)),
    )
    .unwrap();
    let mut stock = s.inventory.storage().to_vec();
    stock.extend_from_slice(old.storage());
    s.inventory = Inventory::restore(
        old.last_item_id(),
        s.inventory.heroes().map(|(h, e)| (h, e.clone())),
        stock,
    )
    .unwrap();

    old
}

#[test]
fn заполненный_профиль_без_разбора_не_должен_принимать_назначение() {
    let mut s = ready();
    fill_to_limit(&mut s);
    assert!(!s.treasury.progress().forge_unlocked());
    let (dir, mut game) = open(&s);
    let response = send(
        &mut game,
        json!({"kind":"farm","stage":1,"slots":[1,0,0,0,0],"confirmed":false}),
    );
    assert_eq!(response["ok"], false);
    assert!(game.state.trails.chapters.farms.is_empty());
    assert_eq!(Session::open(dir.path()).unwrap().state, s);
}

#[test]
fn прежняя_заполненная_запись_не_должна_терять_наступивший_срок() {
    let mut s = ready();
    super::super::farms::start(
        &mut s,
        Stage::new(1).unwrap(),
        [Some(FOUNDER), None, None, None, None],
        100,
    )
    .unwrap();
    let due = s.trails.chapters.farms[0].next_at_ms;
    let old = fill_to_limit(&mut s);
    let bytes = crate::wire::encode(&s).unwrap();
    let folder = tempfile::tempdir().unwrap();
    let path = folder.path().join("old.glstudio");
    crate::transfer::export_new(&path, &s).unwrap();
    let (imported, _) = crate::transfer::preview(&path).unwrap();
    let (dir, mut game) = open(&imported);
    assert!(!game.settle_farms(due).unwrap());
    assert_eq!(
        game.request(json!({"op":"home"}))["home"]["farm_hold_reason"],
        "space"
    );
    assert!(!game.settle_farms(due).unwrap());
    assert_eq!(std::fs::read(path).unwrap(), bytes);
    assert!(guild_systems::salvage::Review::new(&game.state, &[old.storage()[0].id()]).is_err());
    assert_eq!(
        send(&mut game, json!({"kind":"stop_farm","hero":1}))["ok"],
        false
    );
    assert_eq!(
        crate::wire::encode(&Session::open(dir.path()).unwrap().state).unwrap(),
        bytes
    );
}

fn near_start(margin: usize) -> State {
    let mut s = ready();
    super::super::farms::start(
        &mut s,
        Stage::new(1).unwrap(),
        [Some(FOUNDER), None, None, None, None],
        super::super::farms::clock_ms().unwrap(),
    )
    .unwrap();
    fill_with_margin(&mut s, margin);
    let room = guild_profiles::MAX_BYTES - crate::wire::encode(&s).unwrap().len();
    assert!((margin..margin + 32).contains(&room), "{room}");
    s.trails.chapters.farms.clear();
    s
}

#[test]
fn назначение_должно_оставить_место_на_оплату_сроков() {
    let s = near_start(2048);
    let (dir, mut game) = open(&s);
    let reply = send(
        &mut game,
        json!({"kind":"farm","stage":1,"slots":[1,0,0,0,0],"confirmed":false}),
    );
    assert_eq!(reply["ok"], false);
    assert_eq!(reply["error"], crate::store::NO_SPACE);
    assert_eq!(Session::open(dir.path()).unwrap().state, s);
}

#[test]
fn назначение_с_запасом_должно_оплатить_порцию_и_допустить_отзыв() {
    let s = near_start(8192);
    let (dir, mut game) = open(&s);
    let due = farm(&mut game, 1, 1);
    assert_eq!(game.state.treasury, s.treasury);
    assert!(game.settle_farms(due + 11 * 60_000).unwrap());
    let mut game = Session::open(dir.path()).unwrap();
    assert_eq!(game.state.trails.chapters.farms[0].attempts, 12);
    assert!(!game.settle_farms(due + 11 * 60_000).unwrap());
    assert!(game.settle_farms(due + 12 * 60_000).unwrap());
    stop(&mut game, 1);
    assert!(game.state.trails.chapters.farms.is_empty());
    assert_eq!(Session::open(dir.path()).unwrap().state, game.state);
}

#[test]
fn изменение_профиля_не_должно_занять_резерв_действующего_назначения() {
    let mut s = near_start(2048);
    super::super::farms::start(
        &mut s,
        Stage::new(1).unwrap(),
        [Some(FOUNDER), None, None, None, None],
        super::super::farms::clock_ms().unwrap(),
    )
    .unwrap();
    let (dir, mut game) = open(&s);
    assert_eq!(
        game.commit(Command::RenameFounder(format!("{}А", s.founder))),
        Err(crate::store::NO_SPACE.into())
    );
    assert_eq!(Session::open(dir.path()).unwrap().state, s);
    stop(&mut game, 1);
    assert!(game.state.trails.chapters.farms.is_empty());
}

fn overdue(periods: u64) -> (State, u64) {
    use guild_systems::chapters::FARM_INTERVAL_MS;
    let now = super::super::farms::clock_ms().unwrap();
    let mut s = ready();
    super::super::farms::start(
        &mut s,
        Stage::new(1).unwrap(),
        [Some(FOUNDER), None, None, None, None],
        now - periods * FARM_INTERVAL_MS,
    )
    .unwrap();
    (s, now)
}

#[test]
fn прежний_долг_должен_погаситься_при_отзыве_без_роста_записи() {
    for (periods, margin) in [(1, 1024), (12, 2048)] {
        let (mut s, now) = overdue(periods);
        let (_control, mut normal) = open(&s);
        assert!(normal.settle_farms(now).unwrap());
        assert_eq!(normal.state.trails.chapters.farms[0].attempts, periods);
        stop(&mut normal, 1);
        let mut expected = normal.state.clone();
        fill_with_margin(&mut s, margin);
        expected.inventory = s.inventory.clone();
        expected.revision = s.revision + 1;
        let size = crate::wire::encode(&s).unwrap().len();
        let wanted = crate::wire::encode(&expected).unwrap().len();
        assert!(wanted <= size);
        let (dir, mut game) = open(&s);
        assert!(!game.settle_farms(now).unwrap());
        let until = game.request(json!({"op":"chapters"}))["home"]["farm_recall_before_ms"]
            .as_u64()
            .unwrap();
        assert_eq!(
            until,
            now + (13 - periods) * guild_systems::chapters::FARM_INTERVAL_MS
        );
        let reply = send(&mut game, json!({"kind":"stop_farm","hero":1}));
        assert_eq!(reply["ok"], true);
        assert!(game.state == expected);
        assert!(game.store.backup().unwrap().unwrap() == s);
        let mut opened = Session::open(dir.path()).unwrap();
        assert!(opened.state == expected);
        assert!(!opened.settle_farms(now).unwrap());
    }
}

#[test]
fn прежний_долг_сверх_порции_не_должен_списываться_частично() {
    let (mut s, now) = overdue(13);
    fill_to_limit(&mut s);
    let (dir, mut game) = open(&s);
    assert!(!game.settle_farms(now).unwrap());
    assert_eq!(game.recall_deadline(), Some(now));
    assert_eq!(
        send(&mut game, json!({"kind":"stop_farm","hero":1}))["ok"],
        false
    );
    check_held(&s, &game, dir.path());
}

fn check_held(s: &State, game: &Session, root: &std::path::Path) {
    assert!(&game.state == s);
    let restored = Session::open(root).unwrap();
    assert!(&restored.state == s);
    let folder = tempfile::tempdir().unwrap();
    let path = folder.path().join("held.glstudio");
    crate::transfer::export_new(&path, &restored.state).unwrap();
    assert!(&crate::transfer::preview(&path).unwrap().0 == s);
}

#[test]
fn прежний_долг_с_ростом_итога_должен_сохраниться_для_экспорта() {
    let mut s = ready();
    let stage = Stage::new(10).unwrap();
    s.earn_road(stage).unwrap();
    let now = super::super::farms::clock_ms().unwrap();
    super::super::farms::start(
        &mut s,
        stage,
        [Some(FOUNDER), None, None, None, None],
        now - 4 * guild_systems::chapters::FARM_INTERVAL_MS,
    )
    .unwrap();
    fill_to_limit(&mut s);
    let (dir, mut game) = open(&s);
    assert!(!game.settle_farms(now).unwrap());
    assert!(game.recall_deadline().unwrap() > now);
    let answer = send(&mut game, json!({"kind":"stop_farm","hero":1}));
    assert_eq!(answer["ok"], false);
    assert_eq!(answer["error"], crate::store::NO_SPACE);
    check_held(&s, &game, dir.path());
}

#[test]
fn прежний_долг_не_должен_перезаписать_сменившееся_основание() {
    let (mut s, now) = overdue(1);
    fill_to_limit(&mut s);
    let (dir, mut game) = open(&s);
    assert!(!game.settle_farms(now).unwrap());
    let mut other = s.clone();
    other.finish_batch().unwrap();
    game.store.commit(&s, &other).unwrap();
    assert_eq!(
        send(&mut game, json!({"kind":"stop_farm","hero":1}))["ok"],
        false
    );
    assert!(Session::open(dir.path()).unwrap().state == other);
}
