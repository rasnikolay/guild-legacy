use super::*;
use crate::{library::Library, session::Session, transfer};
use serde_json::{Value, json};

// Прежняя Studio уже записала главы и расширение снаряжения.
// Последняя совместимая ревизия новее обоих исходных резервов.
fn old_slot() -> (TempDir, Store, State) {
    let dir = tempdir().unwrap();
    let library = Library::open(dir.path()).unwrap();
    let base = initial();
    library.insert_next("next-1", &base).unwrap();
    library.select("next-1").unwrap();
    let store = Store::open(&dir.path().join("next-1")).unwrap();
    let old = first_extended(&base);
    store.commit(&base, &old).unwrap();
    assert!(!store.root.join(BEFORE_CHAPTER_BATTLES).exists());
    (dir, store, old)
}

fn repeat(dir: &TempDir) -> Value {
    let mut session = Session::open(dir.path()).unwrap();
    let view = session.request(json!({"op":"chapters"}));
    assert_eq!(view["page"], "chapters");
    session.request(json!({"op":"chapter","key":view["view"]["key"],
        "order":{"kind":"repeat","stage":1,"count":1}}))
}

#[test]
fn первый_зачёт_должен_сохранить_последние_прежние_байты_после_двух_побед() {
    let (dir, store, old) = old_slot();
    // Убедимся, что сохранены исходные байты, включая пробелы вне тела.
    let mut bytes = fs::read(store.root.join(CURRENT)).unwrap();
    bytes.push(b'\n');
    fs::write(store.root.join(CURRENT), &bytes).unwrap();
    let original = store.root.join("studio-before-chapters.glstudio");
    let orders = store.root.join("studio-before-orders.glstudio");
    let early = fs::read(&original).unwrap();
    assert_ne!(early, bytes);
    fs::write(&orders, &early).unwrap();
    assert_eq!(repeat(&dir)["view"]["receipt"]["wins"], 1);
    let first = store.read().unwrap().unwrap();
    assert_eq!(first.skills.chapter_battles[&FOUNDER], 1);
    assert_eq!(repeat(&dir)["view"]["receipt"]["wins"], 1);
    assert_eq!(store.backup().unwrap(), Some(first));
    let reserve = store.root.join("studio-before-chapter-battles.glstudio");
    assert_eq!(fs::read(&reserve).unwrap(), bytes);
    assert_eq!(transfer::preview(&reserve).unwrap().0, old);
    assert_eq!(fs::read(original).unwrap(), early);
    assert_eq!(fs::read(orders).unwrap(), early);
}

#[test]
fn занятый_резерв_должен_отменить_награду_и_зачёт_владения() {
    let (dir, store, old) = old_slot();
    let reserve = store.root.join(BEFORE_CHAPTER_BATTLES);
    let current = fs::read(store.root.join(CURRENT)).unwrap();
    let backup = fs::read(store.root.join(BACKUP)).unwrap();
    // Даже читаемая ревизия той же кампании может отставать от текущей.
    fs::write(&reserve, &backup).unwrap();
    let reply = repeat(&dir);
    assert_eq!(reply["ok"], false);
    assert!(reply["view"]["receipt"].is_null());
    assert_eq!(fs::read(&reserve).unwrap(), backup);
    assert_eq!(fs::read(store.root.join(BACKUP)).unwrap(), backup);
    assert_eq!(fs::read(store.root.join(CURRENT)).unwrap(), current);
    assert_eq!(store.read().unwrap(), Some(old));
}

#[test]
fn пересоздание_после_прерывания_должно_зачесть_победу_один_раз() {
    let (dir, store, old) = old_slot();
    let reserve = store.root.join(BEFORE_CHAPTER_BATTLES);
    let bytes = fs::read(store.root.join(CURRENT)).unwrap();
    // Остановка после создания отдельной копии и до замены основных файлов.
    fs::write(&reserve, &bytes).unwrap();
    drop(store);
    assert_eq!(repeat(&dir)["view"]["receipt"]["wins"], 1);
    let reopened = Store::open(&dir.path().join("next-1")).unwrap();
    let saved = reopened.read().unwrap().unwrap();
    assert_eq!(saved.skills.chapter_battles[&FOUNDER], 1);
    assert_eq!(
        saved.trails.chapters.wins[0],
        old.trails.chapters.wins[0] + 1
    );
    assert!(reopened.commit(&old, &saved).is_err());
    assert_eq!(reopened.read().unwrap(), Some(saved));
    assert_eq!(fs::read(reserve).unwrap(), bytes);
}

#[test]
fn восстановленная_копия_должна_создать_свой_резерв_без_зачёта_прежних_побед() {
    let (dir, store, old) = old_slot();
    assert_eq!(repeat(&dir)["view"]["receipt"]["wins"], 1);
    let source = store.root.join(BEFORE_CHAPTER_BATTLES);
    let restored = transfer::preview(&source).unwrap().0;
    assert_eq!(restored, old);
    let library = Library::open(dir.path()).unwrap();
    library.insert_next("next-2", &restored).unwrap();
    library.select("next-2").unwrap();
    let copy = Store::open(&dir.path().join("next-2")).unwrap();
    assert_eq!(copy.read().unwrap(), Some(old));
    assert!(!copy.root.join(BEFORE_CHAPTER_BATTLES).exists());
    assert_eq!(repeat(&dir)["view"]["receipt"]["wins"], 1);
    assert_eq!(copy.read().unwrap(), store.read().unwrap());
    assert_eq!(
        fs::read(copy.root.join(BEFORE_CHAPTER_BATTLES)).unwrap(),
        fs::read(source).unwrap()
    );
}

#[test]
fn импорт_с_владением_не_должен_создавать_ложную_совместимую_копию() {
    let (dir, store, _) = old_slot();
    assert_eq!(repeat(&dir)["view"]["receipt"]["wins"], 1);
    let credited = store.read().unwrap().unwrap();
    let (_other, imported) = empty();
    imported.initialize(&credited).unwrap();
    imported.commit(&credited, &pin(&credited)).unwrap();
    assert!(!imported.root.join(BEFORE_CHAPTER_BATTLES).exists());
    assert_eq!(imported.backup().unwrap(), Some(credited));
}

// Контрольный экспорт v7 с готовыми материалами и одним завершённым походом.
// Сохраняем исходную контрольную сумму независимо от текущего кодировщика.
const V7: &str = concat!(
    r#"{"kind":"guild-r02-lab","format":7,"body":{"id":"1","story":"r02","guild":"Гильдия","founder":"Основатель","#,
    r#""revision":25,"funds":[5,2,1],"growth":[25,null],"counter":"4","gear":[[["1","StarterBlade",3,"Gray",null,"#,
    r#""Starter"],0]],"storage":[[["4","Blade",8,"Green",{"Group":3},"Route"],0]],"route":[null,[1,3,1851,["4","#,
    r#""Blade",8,"Green",{"Group":3},"Route"],false]],"journal":["1",[[1,1,[{"n":1},{"n":2}],[],null],[2,null,[],[1],"#,
    r#"null]]],"lands":[1,2900,[[100,null,800,[160,710]],[100,null,800,[160,710]],[1100,null,800,[1160,710]],[1100,"#,
    r#"null,800,[1160,710]],[2100,null,800,[2160,710]],[2100,null,800,[2160,710]]]],"loadouts":[[1,[["Первый",["1","#,
    r#"null,null,null]],["Второй",[null,null,null,null]]]],[2,[["Первый",["2",null,null,null]],["Второй",[null,null,"#,
    r#"null,null]]]],[3,[["Первый",["3",null,null,null]],["Второй",[null,null,null,null]]]]],"grants":[[[[0,0,1],1]],"#,
    r#"null,[[0,0,1],25,5,2,"4"]],"skills":[false,false,[[1,[[9,9,0,0],[1,3]],[[0,0,0],[0,0,0],[0,0,0]]],[2,null,[[0,"#,
    r#"0,0],[0,0,0],[0,0,0]]],[3,null,[[0,0,0],[0,0,0],[0,0,0]]]]],"companions":[[2,"Спутник 1",0,null,[[["2","#,
    r#""StarterBlade",3,"Gray",null,"Starter"],0]]],[3,"Спутник 2",0,null,[[["3","StarterBlade",3,"Gray",null,"#,
    r#""Starter"],0]]]],"team":["0",[],[[1,0,0,0,0],[[13,17,3,0,1,[7,4,0,0]]]]],"atlas":[0,0,[[0,0,1851]],null],"#,
    r#""plans":[null,[0,0,1,0,null]],"threats":[{"pressure":{"contacts":4,"hp_loss":8,"blocked":0,"interrupted":0},"#,
    r#""flank":{"contacts":0,"hp_loss":0,"blocked":0,"interrupted":0},"heavy":{"contacts":3,"hp_loss":9,"blocked":3,"#,
    r#""interrupted":1},"fatal":null}],"runs":[1,[]],"decisions":[[1,[{"hp_dealt":21,"shield_removed":24,"#,
    r#""shield_contacts":6,"shield_break":{"tick":316,"action_id":10,"victim_id":1,"hp":21},"#,
    r#""heavy_stagger":{"victim_id":"1","tick":16,"contact_tick":28,"action_id":1,"by_action_id":2,"#,
    r#""by_attack":"power_strike"},"simultaneous_loss":0,"rear_loss":0,"shielded_followups":3,"shield_left":0,"#,
    r#""guard_equipped":false,"sunder_equipped":false}]]],"volleys":[[1,{"room":3,"actors":[0],"remaining":[[1,21,"#,
    r#"18]],"hits":[[16,2,0,1,0,21,6,18]],"after":[[1,21,18]]}]],"moments":[[1,[6,617,{"hero_id":"1","tick":104,"#,
    r#""action_id":4,"actor_id":1,"victim_id":0,"attack":"counter","threat":"heavy","damage":3,"blocked":1,"hp":27,"#,
    r#""shield_loss":0,"shield":0},true]]],"samples":[{"id":1,"window":1,"grant":[0,0,1],"key":[166,132,189,172,41,"#,
    r#"253,121,254,6,8,232,250,47,243,14,146,146,203,121,59,225,209,158,179,130,148,196,8,9,209,255,53],"slots":[1,0,"#,
    r#"0,0,0],"time":[3704,3702,1851],"paused":0,"totals":[1,0,5,2,25],"members":[[[9,9,0,0,0,0,0],[0,0,0,0,0,0,0]]],"#,
    r#""rooms":0,"pending_ticks":0}]},"checksum":"2aa51254233b2c46b0e36702b795bbdee6ff5e2b066e195ce0c7ac5a5fd542d9"}"#,
);

#[derive(Clone, Copy, PartialEq, Eq)]
enum Change {
    Delivery,
    Battle,
}

impl Change {
    fn reserve(self) -> &'static str {
        match self {
            Self::Delivery => "studio-before-orders.glstudio",
            Self::Battle => BEFORE_CHAPTER_BATTLES,
        }
    }

    fn perform(self, dir: &TempDir) -> Value {
        let mut game = Session::open(dir.path()).unwrap();
        self.send(&mut game)
    }
    fn send(self, game: &mut Session) -> Value {
        match self {
            Self::Delivery => {
                let panel = game.request(json!({"op":"lands"}));
                let view = &panel["home"]["lands"];
                game.request(
                    json!({"op":"land","key":view["key"],"revision":view["revision"],
                    "order":{"action":"fulfill","index":1}}),
                )
            }
            Self::Battle => {
                let panel = game.request(json!({"op":"chapters"}));
                game.request(json!({"op":"chapter","key":panel["view"]["key"],
                    "order":{"kind":"fight","stage":1}}))
            }
        }
    }
}

fn import(file: &Path) -> (TempDir, Store) {
    let dir = tempdir().unwrap();
    let mut game = Session::open(dir.path()).unwrap();
    game.request(json!({"op":"saves"}));
    let preview = game.request(json!({"op":"preview","path":file}));
    assert_eq!(preview["ok"], true, "{}", preview["error"]);
    let key = &preview["view"]["preview"]["key"];
    let copied = game.request(json!({"op":"confirm_copy","key":key}));
    assert_eq!(copied["page"], "home", "{}", copied["error"]);
    let library = Library::open(dir.path()).unwrap();
    let store = library.slot(&library.selected().unwrap()).unwrap();
    (dir, store)
}

fn legacy() -> (TempDir, Store) {
    let src = tempdir().unwrap();
    let path = src.path().join("orders.glstudio");
    fs::write(&path, V7).unwrap();
    let pair = import(&path);
    assert_eq!(fs::read(pair.1.root.join(CURRENT)).unwrap(), V7.as_bytes());
    pair
}

fn check_totals(s: &State, changes: &[Change]) {
    let delivery = u64::from(changes.contains(&Change::Delivery));
    let battle = u64::from(changes.contains(&Change::Battle));
    assert_eq!(s.revision, 25 + delivery + battle);
    let balance = s.treasury.balance();
    assert_eq!(
        (balance.gold, balance.metal),
        (5 + 6 * delivery + 3 * battle, 2)
    );
    assert_eq!(s.trails.lands.completed, [0, delivery, 0, 0]);
    assert_eq!(
        s.land_views(s.trails.lands.through).map(|p| p.stock),
        [219 - 90 * delivery, 146, 187 - 75 * delivery, 112, 75, 37]
    );
    assert_eq!(s.progress.total_experience(), 25 + 8 * battle);
    assert_eq!(s.trails.chapters.wins, vec![1; battle as usize]);
    assert_eq!(
        s.skills
            .chapter_battles
            .get(&FOUNDER)
            .copied()
            .unwrap_or_default(),
        battle
    );
    let hero = s.skills.record(FOUNDER);
    assert_eq!(hero.last, Some((1, 3)));
    assert_eq!(hero.mastery, [9 + 2 * battle, 9 + battle, 0, 0]);
}

fn boundaries(first: Change, second: Change) {
    let (dir, store) = legacy();
    let old = store.read().unwrap().unwrap();
    check_totals(&old, &[]);
    assert_eq!(first.perform(&dir)["ok"], true);
    let middle = store.read().unwrap().unwrap();
    check_totals(&middle, &[first]);
    let bytes = fs::read(store.root.join(CURRENT)).unwrap();
    let first_copy = store.root.join(first.reserve());
    let second_copy = store.root.join(second.reserve());
    assert!(!second_copy.exists());
    assert_eq!(second.perform(&dir)["ok"], true);
    let final_state = Store::open(&store.root).unwrap().read().unwrap().unwrap();
    check_totals(&final_state, &[first, second]);
    assert_eq!(store.backup().unwrap(), Some(middle.clone()));
    assert_eq!(fs::read(&first_copy).unwrap(), V7.as_bytes());
    assert_eq!(fs::read(&second_copy).unwrap(), bytes);
    assert_eq!(transfer::preview(&first_copy).unwrap().0, old);
    let (restored_dir, restored) = import(&second_copy);
    assert_eq!(restored.read().unwrap(), Some(middle));
    assert!(!restored.root.join(first.reserve()).exists());
    assert_eq!(second.perform(&restored_dir)["ok"], true);
    check_totals(&restored.read().unwrap().unwrap(), &[first, second]);
    assert_eq!(store.read().unwrap().unwrap(), final_state);
}

#[test]
fn сдача_до_победы_должна_оставить_отдельные_копии_до_и_после_выплаты() {
    boundaries(Change::Delivery, Change::Battle);
}

#[test]
fn победа_до_сдачи_должна_оставить_отдельные_копии_до_и_после_зачёта() {
    boundaries(Change::Battle, Change::Delivery);
}

// До прерванной записи могла сохраниться совместимая копия. Если игрок
// сделал другое действие, даже та же кампания в ней уже на шаг позади.
fn stale_reserve(first: Change, second: Change) {
    let (dir, store) = legacy();
    let reserve = store.root.join(second.reserve());
    fs::write(&reserve, V7).unwrap();
    assert_eq!(first.perform(&dir)["ok"], true);
    let current = fs::read(store.root.join(CURRENT)).unwrap();
    let backup = fs::read(store.root.join(BACKUP)).unwrap();
    let refused = second.perform(&dir);
    assert_eq!(refused["ok"], false);
    assert!(refused["view"]["receipt"].is_null());
    assert_eq!(fs::read(reserve).unwrap(), V7.as_bytes());
    assert_eq!(fs::read(store.root.join(CURRENT)).unwrap(), current);
    assert_eq!(fs::read(store.root.join(BACKUP)).unwrap(), backup);
    assert_eq!(
        fs::read(store.root.join(first.reserve())).unwrap(),
        V7.as_bytes()
    );
    check_totals(&store.read().unwrap().unwrap(), &[first]);
}

#[test]
fn старый_резерв_после_победы_должен_остановить_сдачу_без_расхода() {
    stale_reserve(Change::Battle, Change::Delivery);
}

#[test]
fn старый_резерв_после_сдачи_должен_остановить_победу_без_зачёта() {
    stale_reserve(Change::Delivery, Change::Battle);
}

fn exact_reserve(first: Change, second: Change) {
    let (dir, store) = legacy();
    assert_eq!(first.perform(&dir)["ok"], true);
    let middle = fs::read(store.root.join(CURRENT)).unwrap();
    let reserve = store.root.join(second.reserve());
    fs::write(&reserve, &middle).unwrap();
    assert_eq!(second.perform(&dir)["ok"], true);
    assert_eq!(fs::read(reserve).unwrap(), middle);
    assert_eq!(fs::read(store.root.join(BACKUP)).unwrap(), middle);
    assert_eq!(
        fs::read(store.root.join(first.reserve())).unwrap(),
        V7.as_bytes()
    );
    check_totals(&store.read().unwrap().unwrap(), &[first, second]);
}

#[test]
fn точный_резерв_после_победы_должен_разрешать_повтор_прерванной_сдачи() {
    exact_reserve(Change::Battle, Change::Delivery);
}

#[test]
fn точный_резерв_после_сдачи_должен_разрешать_повтор_прерванной_победы() {
    exact_reserve(Change::Delivery, Change::Battle);
}

fn interrupted() -> (TempDir, Store) {
    let (dir, store) = legacy();
    STOP_AFTER.set(Some(Change::Delivery.reserve()));
    assert_eq!(Change::Delivery.perform(&dir)["ok"], false);
    assert_eq!(STOP_AFTER.get(), None);
    for name in [CURRENT, Change::Delivery.reserve()] {
        assert_eq!(fs::read(store.root.join(name)).unwrap(), V7.as_bytes());
    }
    (dir, store)
}

#[test]
fn прерывание_должно_допустить_немедленный_повтор() {
    let (dir, store) = interrupted();
    assert_eq!(Change::Delivery.perform(&dir)["ok"], true);
    check_totals(&store.read().unwrap().unwrap(), &[Change::Delivery]);
}

#[test]
fn конфликт_должен_предложить_отдельное_продолжение_последней_ревизии() {
    let (dir, store) = interrupted();
    assert_eq!(Change::Battle.perform(&dir)["ok"], true);
    let current = store.read().unwrap().unwrap();
    let bytes = || {
        [
            CURRENT,
            BACKUP,
            Change::Delivery.reserve(),
            Change::Battle.reserve(),
        ]
        .map(|n| fs::read(store.root.join(n)).unwrap())
    };
    let before = bytes();
    let mut game = Session::open(dir.path()).unwrap();
    let reply = Change::Delivery.send(&mut game);
    assert_eq!(reply["code"], "reserve_conflict");
    let key = &reply["view"]["preview"]["key"];
    let copy = game.request(json!({"op":"confirm_copy","key":key}));
    assert_eq!(copy["page"], "home");
    let library = Library::open(dir.path()).unwrap();
    let target = library.slot(&library.selected().unwrap()).unwrap();
    assert_ne!(target.root, store.root);
    assert_eq!(target.read().unwrap().unwrap(), current);
    assert_eq!(Change::Delivery.perform(&dir)["ok"], true);
    check_totals(
        &target.read().unwrap().unwrap(),
        &[Change::Battle, Change::Delivery],
    );
    assert_eq!(before, bytes());
}

#[test]
fn отмена_после_конфликта_не_должна_создавать_слот() {
    let (dir, store) = interrupted();
    assert_eq!(Change::Battle.perform(&dir)["ok"], true);
    let library = Library::open(dir.path()).unwrap();
    let slots = library.list().unwrap();
    let mut game = Session::open(dir.path()).unwrap();
    assert_eq!(Change::Delivery.send(&mut game)["code"], "reserve_conflict");
    assert_eq!(game.request(json!({"op":"cancel_copy"}))["ok"], true);
    assert_eq!(library.list().unwrap(), slots);
    check_totals(&store.read().unwrap().unwrap(), &[Change::Battle]);
}

#[test]
fn перенос_после_конфликта_должен_открывать_актуальную_запись() {
    let (dir, store) = interrupted();
    assert_eq!(Change::Battle.perform(&dir)["ok"], true);
    assert_eq!(Change::Delivery.perform(&dir)["ok"], false);
    let mut game = Session::open(dir.path()).unwrap();
    let list = game.request(json!({"op":"saves"}));
    let row = list["view"]["rows"]
        .as_array()
        .unwrap()
        .iter()
        .find(|r| r["current"] == true)
        .unwrap();
    let external = tempdir().unwrap();
    let path = external.path().join(Change::Delivery.reserve());
    assert_eq!(
        game.request(json!({"op":"export","path":path,"key":row["key"]}))["ok"],
        true
    );
    let (other, copy) = import(&path);
    assert_eq!(store.read().unwrap(), copy.read().unwrap());
    assert_eq!(Change::Delivery.perform(&other)["ok"], true);
    check_totals(
        &copy.read().unwrap().unwrap(),
        &[Change::Battle, Change::Delivery],
    );
}

#[test]
fn отказ_после_замены_основы_должен_показать_применённый_результат() {
    let (dir, store) = legacy();
    STOP_AFTER.set(Some(CURRENT));
    let reply = Change::Delivery.perform(&dir);
    assert_eq!(reply["write_status"], "applied");
    check_totals(&store.read().unwrap().unwrap(), &[Change::Delivery]);
}
#[test]
fn отказ_после_замены_резерва_должен_оставить_основу_без_изменения() {
    let (dir, store) = legacy();
    STOP_AFTER.set(Some(BACKUP));
    let reply = Change::Delivery.perform(&dir);
    assert_eq!(reply["write_status"], "unchanged");
    check_totals(&store.read().unwrap().unwrap(), &[]);
}

#[test]
fn конфликт_срока_должен_дать_продолжение_с_одним_начислением() {
    use guild_systems::chapters::{FARM_INTERVAL_MS, Farm, Stage};
    use std::time::{SystemTime, UNIX_EPOCH};
    let (dir, store, old) = old_slot();
    let mut due = old.clone();
    let now = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap()
        .as_millis() as u64;
    due.trails.chapters.farms.push(
        Farm::new(
            Stage::new(1).unwrap(),
            [Some(FOUNDER), None, None, None, None],
            now - FARM_INTERVAL_MS,
        )
        .unwrap(),
    );
    due.finish_road_change().unwrap();
    store.commit(&old, &due).unwrap();
    let reserve = store.root.join(BEFORE_CHAPTER_BATTLES);
    let backup = fs::read(store.root.join(BACKUP)).unwrap();
    fs::write(&reserve, &backup).unwrap();
    let mut game = Session::open(dir.path()).unwrap();
    let response = game.request(json!({"op":"settle"}));
    assert_eq!(
        response["code"], "reserve_conflict",
        "{}",
        response["error"]
    );
    assert_eq!(response["view"]["requires_selection"], false);
    assert_eq!(game.request(json!({"op":"cancel_copy"}))["ok"], true);
    drop(game);
    let mut game = Session::open(dir.path()).unwrap();
    let conflict = game.request(json!({"op":"settle"}));
    let key = &conflict["view"]["preview"]["key"];
    assert_eq!(
        game.request(json!({"op":"confirm_copy","key":key}))["page"],
        "home"
    );
    assert_eq!(game.request(json!({"op":"settle"}))["page"], "run_ack");
    drop(game);
    let mut reopened = Session::open(dir.path()).unwrap();
    assert_eq!(reopened.request(json!({"op":"settle"}))["page"], "run_ack");
    let library = Library::open(dir.path()).unwrap();
    let saved = library
        .slot(&library.selected().unwrap())
        .unwrap()
        .read()
        .unwrap()
        .unwrap();
    assert_eq!(saved.trails.chapters.farms[0].attempts, 1);
    assert_eq!(saved.trails.chapters.farms[0].wins, 1);
    assert_eq!(saved.skills.chapter_battles[&FOUNDER], 1);
    assert_eq!(store.read().unwrap(), Some(due));
    assert_eq!(fs::read(reserve).unwrap(), backup);
}
