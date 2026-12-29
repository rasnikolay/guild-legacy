use super::*;
use crate::library::Library;
use guild_systems::{ids::ItemId, inventory::ItemDef};
use tempfile::TempDir;

mod farms;
mod mastery;
mod parallel;

fn farm(session: &mut Session, stage: u8, id: u64) -> u64 {
    order(
        session,
        json!({"kind":"farm","stage":stage,"slots":[id,0,0,0,0],"confirmed":false}),
    );
    session
        .state
        .trails
        .chapters
        .farms
        .last()
        .unwrap()
        .next_at_ms
}

fn stop(session: &mut Session, id: u64) {
    chapters_view(session);
    order(session, json!({"kind":"stop_farm","hero":id}));
}

// В этой кампании на этапе 10 победы 2…6 дают 1, 0, 3, 0, 0 предметов.
fn initial() -> State {
    State::new(135.try_into().unwrap(), "r02", "Гильдия", "Основатель").unwrap()
}

fn ready() -> State {
    let mut s = initial();
    for n in (1..=9).chain([9; 5]) {
        s.earn_road(Stage::new(n).unwrap()).unwrap();
    }
    s.train_road(0).unwrap();
    s.train_road(1).unwrap();
    s.finish_road_change().unwrap();
    s
}

fn open(s: &State) -> (TempDir, Session) {
    let dir = tempfile::tempdir().unwrap();
    let library = Library::open(dir.path()).unwrap();
    library.insert_next("next-1", s).unwrap();
    library.select("next-1").unwrap();
    let mut session = Session::open(dir.path()).unwrap();
    chapters_view(&mut session);
    (dir, session)
}

fn chapters_view(session: &mut Session) -> Value {
    let mut reply = session.request(json!({"op":"chapters"}));
    assert_eq!(reply["page"], "chapters", "{}", reply["error"]);
    reply["view"].take()
}

fn order(session: &mut Session, order: Value) -> Value {
    let mut reply = session.request(json!({"op":"chapter","key":session.prefix,"order":order}));
    assert_eq!(reply["page"], "chapters", "{}", reply["error"]);
    reply["view"]["receipt"].take()
}

fn first(session: &mut Session) -> Value {
    order(session, json!({"kind":"fight","stage":10}))
}

fn repeat(session: &mut Session, count: u8) -> Value {
    order(session, json!({"kind":"repeat","stage":10,"count":count}))
}

fn gear(session: &mut Session, id: &Value) -> Value {
    session.request(json!({"op":"chapter_gear", "key":session.prefix, "id":id}))
}

#[test]
fn устаревший_march_не_должен_начать_первый_бой_или_изменить_запись() {
    let before = initial();
    let (dir, mut s) = open(&before);
    let key = s.prefix.clone();
    let backup = s.store.backup().unwrap();
    let reply = s.request(json!({"op":"chapter","key":key,"order":{"kind":"march","stage":1}}));
    assert_eq!(reply["ok"], false);
    assert!(reply["error"].as_str().is_some_and(|text| !text.is_empty()));
    assert_eq!(s.prefix, key);
    assert_eq!(s.state, before);
    assert_eq!(s.store.backup().unwrap(), backup);
    assert_eq!(Session::open(dir.path()).unwrap().state, before);
}

#[test]
fn отказ_от_march_не_должен_заменять_последнюю_выдачу() {
    let (_dir, mut s) = open(&ready());
    let receipt = first(&mut s);
    let before = s.state.clone();
    let key = s.prefix.clone();
    let reply = s.request(json!({"op":"chapter","key":key,"order":{"kind":"march","stage":11}}));
    assert_eq!(reply["ok"], false);
    assert_eq!(s.state, before);
    assert_eq!(s.store.read().unwrap(), Some(before));
    assert_eq!(s.prefix, key);
    assert_eq!(gear(&mut s, &receipt["loot"][0]["item_id"])["page"], "gear");
}

#[test]
fn карта_должна_показывать_условия_выдачи_во_всех_пяти_главах() {
    let (_dir, mut s) = open(&initial());
    let view = chapters_view(&mut s);
    assert_eq!(view["entries"].as_array().unwrap().len(), END as usize);
    for n in 1..=END {
        let drops = &view["entries"][usize::from(n - 1)]["drops"];
        if n % 10 == 0 {
            let actual = drops.as_array().unwrap();
            assert_eq!(actual.len(), 3);
            for (row, (first, again)) in actual.iter().zip([(100, 15), (0, 30), (0, 20)]) {
                assert!(!row["title"].as_str().unwrap().is_empty());
                assert_eq!(row["first_pct"], first);
                assert_eq!(row["repeat_pct"], again);
            }
        } else {
            assert!(drops.is_null() || drops == &json!([]));
        }
    }
}

#[test]
fn прогноз_должен_описывать_каждую_вещь_по_каталогу_без_номера() {
    let (_dir, mut s) = open(&initial());
    let view = chapters_view(&mut s);
    let mut rings = 0;
    for n in (10..=END).step_by(10) {
        let rows = view["entries"][usize::from(n - 1)]["drops"]
            .as_array()
            .unwrap();
        let stage = Stage::new(n).unwrap();
        assert_eq!(rows.len(), stage.drops().count());
        for (row, drop) in rows.iter().zip(stage.drops()) {
            let spec = drop.spec;
            let slot = spec.def.slot();
            let item = &row["item"];
            assert!(row.get("item_id").is_none());
            assert_eq!(item["power"], spec.base);
            assert_eq!(item["slot"], slot as usize);
            let stat = if slot.is_attack() {
                "Атака"
            } else {
                "Здоровье"
            };
            assert_eq!(item["stat"], format!("{stat} +{}", spec.base));
            if spec.def == ItemDef::Ring {
                rings += 1;
                assert_eq!(row["title"], format!("Кольцо · Атака +{}", spec.base));
                assert_eq!(item["slot"], 12);
                assert_eq!(item["kind"], "Кольцо");
            } else {
                assert_eq!(item["kind"], crate::names::slot_name(slot));
            }
            if spec.property.is_none() {
                assert_eq!(row["name"], item["kind"]);
                assert_eq!(
                    row["title"],
                    format!("{} · {stat} +{}", drop_kind(slot), spec.base)
                );
                assert_eq!(item["shape"], "");
                assert_eq!(item["effective_trait"], "");
            }
            assert_eq!(item["color"], crate::gear::color(spec.quality));
            let quality = match spec.quality {
                Quality::Gray => "Обычная",
                Quality::Green => "Необычная",
                Quality::Blue => "Редкая",
            };
            assert_eq!(item["quality"], quality);
            assert_eq!(
                item["property"].as_str().unwrap().is_empty(),
                spec.property.is_none()
            );
        }
    }
    assert_eq!(rings, 6);
}

#[test]
fn прогноз_и_находка_должны_совпадать_со_сравнением_до_заточки() {
    let mut s = initial();
    let stats = guild_systems::stats::stats(s.inventory.equipped(FOUNDER).unwrap(), &s.progress);
    let mut slots = std::collections::BTreeSet::new();
    for n in (10..=END).step_by(10) {
        let stage = Stage::new(n).unwrap();
        let view = collections::entry(stage, &s.trails.chapters);
        for (i, drop) in stage.drops().enumerate() {
            let grant = s.inventory.issue(drop.spec).unwrap();
            let item = s.inventory.item(grant.id).unwrap();
            slots.insert(item.slot());
            let card = crate::gear::card(item, &stats, "", true, false);
            assert_eq!(card["rank"], "+0");
            assert_eq!(view["drops"][i]["item"]["stat"], card["stat"]);
            assert_eq!(loot_row(item, stage, 1)["item"]["stat"], card["stat"]);
        }
    }
    // У кольца один вид до выбора места.
    assert_eq!(slots.len(), Slot::COUNT - 1);
}

#[test]
fn прогноз_свойства_должен_совпасть_с_именем_рисунком_и_условием_выданной_вещи() {
    let mut s = initial();
    for n in (10..=END).step_by(10) {
        let stage = Stage::new(n).unwrap();
        for row in stage.drops().filter(|row| row.spec.property.is_some()) {
            let preview = forecast(row);
            let grant = s.inventory.issue(row.spec).unwrap();
            let item = s.inventory.item(grant.id).unwrap();
            let found = loot_row(item, stage, 2);
            let (key, shape, condition) = match row.spec.property.unwrap() {
                Property::Group(bonus) => ("group", "d", format!("Урон +{bonus} · Живы 2+ врага")),
                Property::Shield(bonus) => {
                    ("shield", "e", format!("Урон +{bonus} · У цели есть щит"))
                }
            };
            assert_eq!(preview["name"], found["title"]);
            assert_eq!(preview["item"], found["item"]);
            assert_eq!(preview["item"]["property"], condition);
            assert_eq!(preview["item"]["effective_trait"], key);
            assert_eq!(preview["item"]["shape"], shape);
            assert!(preview["title"].as_str().unwrap().contains(&condition));
        }
    }
}

#[test]
fn карточка_после_перековки_должна_показывать_текущее_свойство_и_силу() {
    let mut s = initial();
    let stage = Stage::new(130).unwrap();
    let grant = s
        .inventory
        .issue(stage.drops().next().unwrap().spec)
        .unwrap();
    let changed = Item::restore_with_reforge(grant, 1, false, true).unwrap();
    let row = loot_row(&changed, stage, 1);
    let stats = guild_systems::stats::stats(s.inventory.equipped(FOUNDER).unwrap(), &s.progress);
    let card = crate::gear::card(&changed, &stats, "", true, false);
    assert_eq!(row["title"], card["name"]);
    assert_eq!(row["item"]["shape"], card["shape"]);
    assert_eq!(row["item"]["stat"], card["stat"]);
    assert_eq!(row["item"]["effective_trait"], "shield");
    assert_eq!(row["item"]["property"], "Урон +4 · У цели есть щит");
}

#[test]
fn обычные_победы_и_поражение_на_рубеже_не_должны_дать_предметы() {
    let (_dir, mut s) = open(&initial());
    for stage in 1..=9 {
        let receipt = order(&mut s, json!({"kind":"fight","stage":stage}));
        assert_eq!(receipt["wins"], 1);
        assert_eq!(receipt["loot"], json!([]));
    }
    let before = s.state.clone();
    let loss = first(&mut s);
    assert_eq!(loss["wins"], 0);
    assert_eq!(loss["loot"], json!([]));
    assert_eq!(s.store.read().unwrap().unwrap(), before);
    assert_eq!(before.inventory, initial().inventory);
}

#[test]
fn повторный_просмотр_старая_команда_и_перезапуск_не_должны_добавить_вещь() {
    let (dir, mut s) = open(&ready());
    let old = s.prefix.clone();
    let reward = first(&mut s);
    let loot = &reward["loot"];
    assert_eq!(loot.as_array().unwrap().len(), 1);
    let item = &s.state.inventory.storage()[0];
    assert_eq!(
        loot[0],
        json!({"stage":10,"win":1,"item_id":item.id().get().to_string(),
        "title":crate::names::title(item),
        "item":{"slot":4,"kind":"Шлем","power":2,"stat":"Здоровье +2","quality":"Редкая",
            "color":"#96caff","shape":"","property":"","effective_trait":""}})
    );
    let saved = s.state.clone();
    assert_eq!(saved.revision, ready().revision + 1);
    assert!(chapters_view(&mut s)["receipt"].is_null());
    let stale = json!({"op":"chapter","key":old,"order":{"kind":"fight","stage":10}});
    assert_eq!(s.request(stale)["ok"], false);
    let mut reopened = Session::open(dir.path()).unwrap();
    chapters_view(&mut reopened);
    assert_eq!(gear(&mut reopened, &loot[0]["item_id"])["ok"], false);
    assert_eq!(reopened.state, saved);
}

#[test]
fn старая_команда_повтора_не_должна_засчитать_следующую_победу() {
    let (_dir, mut s) = open(&ready());
    first(&mut s);
    let command =
        json!({"op":"chapter","key":s.prefix,"order":{"kind":"repeat","stage":10,"count":1}});
    assert_eq!(s.request(command.clone())["view"]["receipt"]["wins"], 1);
    let saved = s.state.clone();
    assert_eq!(s.request(command)["ok"], false);
    assert_eq!(s.state, saved);
    assert_eq!(s.store.read().unwrap(), Some(saved));
}

#[test]
fn пять_минут_фарма_должны_дать_те_же_экземпляры_в_том_же_порядке_что_пять_боёв() {
    let (_dir, mut batch) = open(&ready());
    first(&mut batch);
    let before = batch.state.clone();
    let (_other, mut single) = open(&before);
    let due = farm(&mut batch, 10, 1);
    let at_start = batch.state.clone();
    assert!(batch.settle_farms(due + 240_000).unwrap());
    let mut rows = Vec::new();
    for n in [1, 0, 3, 0, 0] {
        let mut one = repeat(&mut single, 1);
        let items = one["loot"].as_array_mut().unwrap();
        assert_eq!(items.len(), n);
        rows.append(items);
    }
    assert_eq!(
        rows.iter()
            .map(|r| r["win"].as_u64().unwrap())
            .collect::<Vec<_>>(),
        [2, 4, 4, 4]
    );
    let active = &batch.state.trails.chapters.farms[0];
    assert_eq!((active.wins, active.items), (5, 4));
    assert_eq!(batch.state.revision, at_start.revision + 1);
    assert_eq!(batch.store.backup().unwrap(), Some(at_start));
    stop(&mut batch, 1);
    assert_eq!(batch.store.read().unwrap().unwrap(), batch.state);
    assert_eq!(batch.state.inventory, single.state.inventory);
    assert_eq!(batch.state.treasury, single.state.treasury);
    assert_eq!(batch.state.progress, single.state.progress);
    assert_eq!(batch.state.trails.chapters, single.state.trails.chapters);
    assert_eq!(batch.state.inventory.storage().len(), 5);
    for (row, item) in rows.iter().zip(&batch.state.inventory.storage()[1..]) {
        assert_eq!(row["item_id"], item.id().get().to_string());
        assert_eq!(row["title"], crate::names::title(item));
        assert_eq!(row["stage"], 10);
        assert_eq!(row["item"]["slot"], item.slot() as usize);
        assert_eq!(row["item"]["kind"], crate::names::slot_name(item.slot()));
        assert_eq!(row["item"]["power"], item.value());
        assert_eq!(
            row["item"]["color"],
            crate::gear::color(item.issued().spec.quality)
        );
        assert_eq!(row["item"]["shape"], crate::names::shape(item));
    }
}

#[test]
fn перенос_прежних_побед_без_вещей_должен_продолжить_нумерацию_с_четвёртой() {
    let mut old = ready();
    for _ in 0..3 {
        old.earn_road(Stage::new(10).unwrap()).unwrap();
    }
    // Снимок прежней Studio с теми же начислениями и только стартовой вещью.
    old.inventory = initial().inventory;
    old.finish_road_change().unwrap();
    let (_dir, mut s) = open(&old);
    assert_eq!(s.state, old);
    let receipt = repeat(&mut s, 1);
    let loot = receipt["loot"].as_array().unwrap();
    assert_eq!(loot.len(), 3);
    assert!(loot.iter().all(|r| r["win"] == 4));
    assert_eq!(s.state.inventory.storage().len(), 3);
}

#[test]
fn прежняя_вещь_должна_остаться_в_сумке_рядом_с_новой_после_повтора() {
    let mut old = ready();
    let stage = Stage::new(10).unwrap();
    for _ in 0..3 {
        old.earn_road(stage).unwrap();
    }
    // Свойства прежней выдачи сохранены в самой вещи. Текущий прогноз
    // не должен заново определять их при загрузке или следующей победе.
    let previous = old
        .inventory
        .issue(guild_systems::inventory::ItemSpec {
            def: ItemDef::Cloak,
            quality: Quality::Green,
            base: 1,
            property: None,
        })
        .unwrap();
    old.finish_road_change().unwrap();
    let (dir, mut session) = open(&old);
    let forecast = collections::entry(stage, &old.trails.chapters);
    let receipt = repeat(&mut session, 1);
    let new = &receipt["loot"][2];
    let mut back = Session::open(dir.path()).unwrap();
    let bag = back.request(json!({"op":"bag"}));
    let rows = bag["view"]["rows"].as_array().unwrap();
    let find = |id: &Value| rows.iter().find(|row| row["id"] == *id).unwrap();
    let saved = find(&json!(previous.id.get().to_string()));
    assert_eq!(saved["slot"], Slot::Cloak as usize);
    assert_eq!(saved["stat"], "Здоровье +1");
    assert_eq!(saved["color"], crate::gear::color(previous.spec.quality));
    let current = find(&new["item_id"]);
    assert_eq!(current["name"], new["title"]);
    assert_eq!(current["shape"], new["item"]["shape"]);
    assert_eq!(current["stat"], forecast["drops"][2]["item"]["stat"]);
    assert_eq!(current["slot"], forecast["drops"][2]["item"]["slot"]);
    assert_eq!(
        rows.len(),
        old.inventory.storage().len() + 1 + receipt["loot"].as_array().unwrap().len()
    );
}

#[test]
fn блокировка_записи_не_должна_разделять_выдачу_и_победу() {
    let before = ready();
    let (dir, mut s) = open(&before);
    let lock = std::fs::File::options()
        .read(true)
        .write(true)
        .open(dir.path().join("next-1/studio-write.lock"))
        .unwrap();
    lock.try_lock().unwrap();
    let failure =
        s.request(json!({"op":"chapter","key":s.prefix,"order":{"kind":"fight","stage":10}}));
    drop(lock);
    assert_eq!(failure["ok"], false);
    assert!(failure["view"]["receipt"].is_null());
    assert!(s.chapter_loot.is_empty());
    assert_eq!(s.store.read().unwrap(), Some(before));
    let mut back = Session::open(dir.path()).unwrap();
    chapters_view(&mut back);
    assert_eq!(first(&mut back)["loot"][0]["win"], 1);
    assert_eq!(back.state.inventory.storage().len(), 1);
}

#[test]
fn одноимённые_находки_должны_открываться_по_номеру_только_из_своего_итога() {
    let (_dir, mut s) = open(&ready());
    let previous = first(&mut s);
    // Два одинаковых названия в одном результате четвёртой победы.
    repeat(&mut s, 1);
    repeat(&mut s, 1);
    let loot = &repeat(&mut s, 1)["loot"];
    assert_eq!(loot[0]["title"], loot[1]["title"]);
    assert_ne!(loot[0]["item_id"], loot[1]["item_id"]);
    let before = s.state.clone();
    for wrong in [&previous["loot"][0]["item_id"], &json!("1"), &json!("03")] {
        assert_eq!(gear(&mut s, wrong)["ok"], false);
        assert!(s.page == Page::Chapters);
    }
    let old = s.prefix.clone();
    for i in [1, 0] {
        let id = &loot[i]["item_id"];
        let reply = gear(&mut s, id);
        assert_eq!(reply["page"], "gear");
        assert_eq!(&reply["view"]["focus_id"], id);
        assert_eq!(&reply["view"]["find_compare"]["focus_id"], id);
        assert_eq!(
            reply["view"]["find_compare"]["hero_id"],
            FOUNDER.get().to_string()
        );
        assert_eq!(gear(&mut s, id)["ok"], false);
        chapters_view(&mut s);
        let stale = json!({"op":"chapter_gear","key":old,"id":id});
        assert_eq!(s.request(stale)["ok"], false);
        assert!(s.page == Page::Chapters);
    }
    assert_eq!(s.store.read().unwrap().unwrap(), before);
}

fn with_companion() -> State {
    let state = ready();
    state
        .apply(
            state.revision,
            Command::Company(Change::Join(HeroId::new(2).unwrap())),
        )
        .unwrap()
        .unwrap()
}

#[test]
fn после_возврата_надетая_основателем_вещь_должна_открыться_как_надетая() {
    let (_dir, mut s) = open(&with_companion());
    s.selected_hero = HeroId::new(2).unwrap();
    let id = &first(&mut s)["loot"][0]["item_id"];
    let view = &gear(&mut s, id)["view"];
    assert_eq!(s.selected_hero, FOUNDER);
    let slot = guild_systems::inventory::Slot::Helm as usize;
    let card = &view["slots"][slot]["items"][0];
    assert_eq!(&card["id"], id);
    let answer = s.request(json!({"op":"equip","key":card["key"]}));
    assert_eq!(answer["ok"], true);
    chapters_view(&mut s);
    let worn = &gear(&mut s, id)["view"];
    assert_eq!(&worn["focus_id"], id);
    assert_eq!(&worn["find_compare"]["worn_id"], id);
    assert_eq!(&worn["slots"][slot]["worn"]["id"], id);
}

fn number(id: &Value) -> ItemId {
    ItemId::new(id.as_str().unwrap().parse().unwrap()).unwrap()
}

#[test]
fn вещь_другого_владельца_не_должна_заменяться_при_возврате() {
    let (_dir, mut s) = open(&with_companion());
    let id = &first(&mut s)["loot"][0]["item_id"];
    assert_eq!(gear(&mut s, id)["ok"], true);
    s.commit(Command::Company(Change::Equip(
        HeroId::new(2).unwrap(),
        number(id),
    )))
    .unwrap();
    chapters_view(&mut s);
    assert_eq!(gear(&mut s, id)["ok"], false);
    assert!(s.page == Page::Chapters);
}

#[test]
fn после_разбора_не_должна_открываться_другая_вещь_с_тем_же_названием() {
    // Разбор открывает победа в обычной вылазке. Сами главы его не открывают.
    let mut state = ready();
    state = state
        .apply(state.revision, Command::Begin)
        .unwrap()
        .unwrap();
    for _ in 0..guild_systems::campaign::ENCOUNTERS {
        let command = Command::Finish {
            point: state.active.unwrap(),
            won: true,
            steps: 50,
        };
        state = state.apply(state.revision, command).unwrap().unwrap();
    }
    let (_dir, mut s) = open(&state);
    first(&mut s);
    // Два одинаковых названия в одном результате четвёртой победы.
    repeat(&mut s, 1);
    repeat(&mut s, 1);
    let loot = &repeat(&mut s, 1)["loot"];
    assert_eq!(loot[0]["title"], loot[1]["title"]);
    assert_eq!(s.state.last, state.last);
    assert_eq!(s.state.treasury.wins(), state.treasury.wins());
    let id = &loot[0]["item_id"];
    assert_eq!(gear(&mut s, id)["ok"], true);
    let review = guild_systems::salvage::Review::new(&s.state, &[number(id)]).unwrap();
    s.commit(Command::Salvage(Box::new(review))).unwrap();
    chapters_view(&mut s);
    assert_eq!(gear(&mut s, id)["ok"], false);
    assert!(s.page == Page::Chapters);
    let other = &loot[1]["item_id"];
    assert_eq!(&gear(&mut s, other)["view"]["focus_id"], other);
}

#[test]
fn более_новая_ревизия_в_другом_окне_должна_остановить_переход() {
    let (dir, mut s) = open(&ready());
    let id = &first(&mut s)["loot"][0]["item_id"];
    let mut other = Session::open(dir.path()).unwrap();
    chapters_view(&mut other);
    repeat(&mut other, 1);
    assert_eq!(gear(&mut s, id)["ok"], false);
    assert!(s.page == Page::Chapters);
    assert_eq!(s.store.read().unwrap().unwrap(), other.state);
}
