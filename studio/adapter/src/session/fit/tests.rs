use super::*;
use crate::library::Library;
use guild_systems::{
    campaign::FOUNDER,
    inventory::{ItemDef, ItemSpec, Property, Quality},
    roster::company::Change as Personal,
};
use tempfile::TempDir;

fn earned(count: u8) -> State {
    let mut s = State::new(135.try_into().unwrap(), "r02", "Тест", "Основатель").unwrap();
    for n in 1..=count {
        if n > 1 && (n - 1) % guild_systems::chapters::LENGTH == 0 {
            s.trails.chapters.advance().unwrap();
        }
        s.earn_road(Stage::new(n).unwrap()).unwrap();
    }
    s.finish_road_change().unwrap();
    s
}

fn session(state: &State) -> (TempDir, Session) {
    let dir = tempfile::tempdir().unwrap();
    let library = Library::open(dir.path()).unwrap();
    library.insert_next("next-1", state).unwrap();
    library.select("next-1").unwrap();
    let s = Session::open(dir.path()).unwrap();
    (dir, s)
}

#[track_caller]
fn request(s: &mut Session, data: Value) -> Value {
    let mut reply = s.request(data);
    assert_eq!(reply["ok"], true, "{}", reply["error"]);
    reply["view"].take()
}

fn preview(s: &mut Session, goal: &str, others: bool) -> Value {
    let gear = request(s, json!({"op":"gear"}));
    request(
        s,
        json!({"op":"fit_preview","key":gear["fit_key"],"goal":goal,"others":others}),
    )["fit_offer"]
        .take()
}

fn number(value: &Value) -> ItemId {
    ItemId::new(value.as_str().unwrap().parse().unwrap()).unwrap()
}

fn row(view: &Value, index: usize) -> &Value {
    view["rows"]
        .as_array()
        .unwrap()
        .iter()
        .find(|r| r["slot"] == index)
        .unwrap()
}

#[test]
fn подбор_и_отмена_должны_сохранить_победы_и_доход() {
    let state = earned(120);
    let (_dir, mut s) = session(&state);
    let offer = preview(&mut s, "single", false);
    assert_eq!(s.store.read().unwrap().unwrap(), state);
    let rows = offer["rows"].as_array().unwrap();
    let rings: Vec<_> = rows
        .iter()
        .filter(|r| r["slot"] == 12 || r["slot"] == 13)
        .collect();
    assert_eq!(rings.len(), 2);
    assert_ne!(rings[0]["after_id"], rings[1]["after_id"]);
    let apply = json!({"op":"confirm","key":offer["key"]});
    let view = request(&mut s, apply.clone());
    assert_eq!(s.state.revision, state.revision + 1);
    for r in rows {
        let slot = r["slot"].as_u64().unwrap() as usize;
        assert_eq!(view["slots"][slot]["worn"]["id"], r["after_id"]);
    }
    assert_eq!(s.request(apply)["ok"], false);
    let undo = json!({"op":"undo_fit","key":view["undo_fit_key"]});
    request(&mut s, undo.clone());
    assert_eq!(s.request(undo)["ok"], false);
    let restored = s.store.read().unwrap().unwrap();
    assert_eq!(restored.revision, state.revision + 2);
    assert_eq!(
        restored.inventory.equipped(FOUNDER),
        state.inventory.equipped(FOUNDER)
    );
    assert_eq!(restored.trails.chapters, state.trails.chapters);
    assert_eq!(restored.treasury, state.treasury);
    assert_eq!(restored.loadouts, state.loadouts);
}

#[test]
fn подтверждение_не_должно_заменять_вещи_после_изменения_условий() {
    let state = earned(10);
    let (_dir, mut s) = session(&state);
    let offer = preview(&mut s, "guard", false);
    assert_eq!(offer["rows"][0]["slot"], 4);
    let id = number(&offer["rows"][0]["after_id"]);
    s.state.inventory.set_pinned(id, true).unwrap();
    assert_eq!(
        s.request(json!({"op":"confirm","key":offer["key"]}))["ok"],
        false
    );
    assert_eq!(s.store.read().unwrap().unwrap(), state);
}

#[test]
fn выход_из_просмотра_должен_погасить_подтверждение() {
    let state = earned(10);
    let (_dir, mut s) = session(&state);
    let offer = preview(&mut s, "guard", false);
    assert!(offer["key"].as_str().is_some_and(|k| !k.is_empty()));
    request(&mut s, json!({"op":"gear"}));
    assert_eq!(
        s.request(json!({"op":"confirm","key":offer["key"]}))["ok"],
        false
    );
    assert_eq!(s.store.read().unwrap().unwrap(), state);
}

#[test]
fn кольцо_из_сумки_должно_сохранить_руку_после_примерки_и_снятия() {
    let state = earned(100);
    let (_dir, mut s) = session(&state);
    let bag = request(&mut s, json!({"op":"bag"}));
    let ring = row(&bag, 12);
    assert_eq!(ring["can_gear"], true);
    assert_eq!(ring["ring_comparisons"][1]["slot"], 13);
    let gear = request(&mut s, json!({"op":"bag_gear","key":ring["key"],"slot":13}));
    assert_eq!(gear["focus_slot"], 13);
    assert_eq!(gear["find_compare"]["slot"], 13);
    assert_eq!(gear["focus_id"], ring["id"]);
    let key = &row(&gear, 12)["key"];
    for op in ["trial", "equip"] {
        for invalid in [
            json!({"op":op,"key":key}),
            json!({"op":op,"key":key,"slot":null}),
            json!({"op":op,"key":key,"slot":15}),
        ] {
            assert_eq!(s.request(invalid)["ok"], false);
        }
    }
    let trial = request(&mut s, json!({"op":"trial","key":key,"slot":13}));
    assert_eq!(trial["candidate_id"], ring["id"]);
    let back = request(&mut s, json!({"op":"gear"}));
    assert_eq!(back["focus_slot"], 13);
    let worn = request(
        &mut s,
        json!({"op":"equip","key":row(&back,12)["key"],"slot":13}),
    );
    assert_eq!(worn["slots"][13]["worn"]["id"], ring["id"]);
    assert_eq!(worn["slots"][12]["worn"], json!({}));
    let other = row(&worn, 12);
    assert_eq!(other["ring_comparisons"][0]["worn_id"], "");
    assert_eq!(other["ring_comparisons"][1]["worn_id"], ring["id"]);
    assert_ne!(
        other["ring_comparisons"][0]["comparison"],
        other["ring_comparisons"][1]["comparison"]
    );
    let free = request(
        &mut s,
        json!({"op":"unequip","key":worn["slots"][13]["worn"]["key"]}),
    );
    assert_eq!(free["focus_slot"], 13);
    assert_eq!(free["focus_id"], ring["id"]);
    assert_eq!(free["slots"][13]["worn"], json!({}));
}

fn join(s: State, number: u64) -> State {
    s.apply(
        s.revision,
        Command::Company(Personal::Join(HeroId::new(number).unwrap())),
    )
    .unwrap()
    .unwrap()
}

#[test]
fn сумка_должна_сравнивать_с_выбранным_спутником_и_отклонять_чужую_вещь() {
    let state = join(earned(100), 2);
    let (_dir, mut s) = session(&state);
    let bag = request(&mut s, json!({"op":"select_hero","id":"2","page":"bag"}));
    let foreign = bag["rows"]
        .as_array()
        .unwrap()
        .iter()
        .find(|r| r["owner_id"] == "1")
        .unwrap();
    assert_eq!(foreign["can_gear"], false);
    assert_eq!(
        s.request(json!({"op":"bag_gear","key":foreign["key"]}))["ok"],
        false
    );
    let ring = row(&bag, 12);
    let gear = request(&mut s, json!({"op":"bag_gear","key":ring["key"],"slot":13}));
    assert_eq!(gear["hero_id"], "2");
    assert_eq!(gear["find_compare"]["hero_id"], "2");
    let equipped = request(
        &mut s,
        json!({"op":"equip","key":row(&gear,12)["key"],"slot":13}),
    );
    assert_eq!(equipped["slots"][13]["worn"]["id"], ring["id"]);
    let bag = request(&mut s, json!({"op":"bag"}));
    assert_eq!(row(&bag, 13)["owner_id"], "2");
}

#[test]
fn остальным_должен_брать_только_свободные_вещи_по_порядку_строя() {
    let mut state = join(join(earned(161), 2), 3);
    state.trails.chapters.line = vec![FOUNDER, HeroId::new(3).unwrap(), HeroId::new(2).unwrap()];
    let (_dir, mut s) = session(&state);
    let offer = preview(&mut s, "single", true);
    let rows = offer["rows"].as_array().unwrap();
    assert!(!rows.is_empty());
    assert_eq!(rows[0]["hero_id"], "3");
    assert!(
        rows.iter()
            .all(|r| r["hero_id"] == "3" || r["hero_id"] == "2")
    );
    let ids: BTreeSet<_> = rows.iter().map(|r| number(&r["after_id"])).collect();
    assert_eq!(ids.len(), rows.len());
    let chosen = request(&mut s, json!({"op":"confirm","key":offer["key"]}));
    assert_eq!(
        s.state.inventory.equipped(FOUNDER),
        state.inventory.equipped(FOUNDER)
    );
    request(
        &mut s,
        json!({"op":"undo_fit","key":chosen["undo_fit_key"]}),
    );
    assert_eq!(
        s.state.inventory.heroes().collect::<Vec<_>>(),
        state.inventory.heroes().collect::<Vec<_>>()
    );
}

fn issue(s: &mut State, def: ItemDef, base: u32, property: Option<Property>) -> ItemId {
    s.inventory
        .issue(ItemSpec {
            def,
            quality: Quality::Blue,
            base,
            property,
        })
        .unwrap()
        .id
}

#[test]
fn разные_цели_должны_учитывать_условие_клинка() {
    let mut s = earned(0);
    let group = issue(&mut s, ItemDef::Blade, 8, Some(Property::Group(3)));
    let single = issue(&mut s, ItemDef::Blade, 9, None);
    for (goal, id) in [(Goal::Group, group), (Goal::Single, single)] {
        let p = Plan::new(&s, FOUNDER, goal, false).unwrap();
        assert_eq!(p.changes[0].after[0], Some(id));
    }
}

#[test]
fn подбор_должен_сохранить_равное_и_закреплённое() {
    let mut s = earned(0);
    let first = issue(&mut s, ItemDef::Ring, 1, None);
    let second = issue(&mut s, ItemDef::Ring, 4, None);
    s.inventory.equip_at(FOUNDER, first, Slot::Ring1).unwrap();
    s.inventory.equip_at(FOUNDER, second, Slot::Ring2).unwrap();
    s.inventory.set_pinned(first, true).unwrap();
    issue(&mut s, ItemDef::Ring, 4, None);
    let pinned = issue(&mut s, ItemDef::Ring, 9, None);
    s.inventory.set_pinned(pinned, true).unwrap();
    assert!(
        Plan::new(&s, FOUNDER, Goal::Single, false)
            .unwrap()
            .changes
            .is_empty()
    );
}

#[test]
fn занятый_герой_не_должен_получить_подбор_или_ручную_замену() {
    let state = earned(120);
    let active = state
        .apply(state.revision, Command::Begin)
        .unwrap()
        .unwrap();
    let (_dir, mut s) = session(&active);
    let view = request(&mut s, json!({"op":"gear"}));
    let ring = row(&view, 12);
    assert_eq!(ring["can_equip"], false);
    assert!(!ring["busy_reason"].as_str().unwrap().is_empty());
    assert_eq!(
        s.request(json!({"op":"equip","slot":13,"key":ring["key"]}))["ok"],
        false
    );
    assert_eq!(
        s.request(json!({"op":"fit_preview","goal":"single","key":view["fit_key"]}))["ok"],
        false
    );
    assert_eq!(s.store.read().unwrap().unwrap(), active);
}

#[test]
fn резерв_должен_получать_вещи_только_при_отдельном_выборе() {
    let state = join(earned(100), 2);
    let (_dir, mut s) = session(&state);
    let none = preview(&mut s, "group", true);
    assert_eq!(none["rows"], json!([]));
    assert_eq!(none["key"], "");
    request(&mut s, json!({"op":"select_hero","id":"2","page":"gear"}));
    let own = preview(&mut s, "group", false);
    assert_eq!(own["rows"][0]["hero_id"], "2");
}

#[test]
fn набор_должен_вернуть_все_места_и_обе_руки_после_перезапуска() {
    let state = earned(160);
    let (dir, mut s) = session(&state);
    let mut gear = request(&mut s, json!({"op":"gear"}));
    // Целевые места передаём по порядку, без сортировки по ID.
    for slot in 0..16 {
        let item = &gear["slots"][slot]["items"][0];
        let key = &item["key"];
        let worn = request(&mut s, json!({"op":"equip","key":key,"slot":slot}));
        assert_eq!(worn["slots"][slot]["worn"]["id"], item["id"]);
        gear = worn;
    }
    let ids = s.state.inventory.equipped(FOUNDER).unwrap().ids();
    let save = request(
        &mut s,
        json!({"op":"loadout_preview","key":gear["loadouts"][1]["save_key"],"name":"Все места"}),
    );
    assert_eq!(save["loadout_offer"]["after"].as_array().unwrap().len(), 16);
    gear = request(
        &mut s,
        json!({"op":"confirm","key":save["loadout_offer"]["key"]}),
    );
    for slot in 1..16 {
        gear = request(
            &mut s,
            json!({"op":"unequip","key":gear["slots"][slot]["worn"]["key"]}),
        );
    }
    drop(s);
    let mut resumed = Session::open(dir.path()).unwrap();
    let gear = request(&mut resumed, json!({"op":"gear"}));
    let load = request(
        &mut resumed,
        json!({"op":"loadout_preview","key":gear["loadouts"][1]["apply_key"]}),
    );
    request(
        &mut resumed,
        json!({"op":"confirm","key":load["loadout_offer"]["key"]}),
    );
    assert_eq!(
        resumed.state.inventory.equipped(FOUNDER).unwrap().ids(),
        ids
    );
}

#[test]
fn общая_опись_должна_передавать_одну_строку_на_экземпляр_при_большом_складе() {
    let mut state = earned(0);
    for _ in 0..1024 {
        for def in [
            ItemDef::Blade,
            ItemDef::Helm,
            ItemDef::Gloves,
            ItemDef::Ring,
        ] {
            issue(&mut state, def, 8, None);
        }
    }
    let (_dir, mut s) = session(&state);
    for (op, count) in [("gear", 4096), ("bag", 4097)] {
        let reply = s.request(json!({"op":op}));
        let rows = reply["view"]["rows"].as_array().unwrap();
        assert_eq!(rows.len(), count);
        let bytes = serde_json::to_vec(&reply).unwrap().len();
        eprintln!("{op} rows={count} bytes={bytes}");
        // Контроль роста JSON для этой выборки, предел обмена здесь не задаётся.
        assert!(bytes < 8 * 1024 * 1024);
    }
    let offer = preview(&mut s, "single", false);
    assert!(offer["rows"].as_array().unwrap().len() <= Slot::COUNT);
}

#[test]
fn полный_склад_колец_должен_показать_две_руки_и_предложить_две_разные_вещи() {
    let mut state = earned(0);
    for i in 0..4096 {
        issue(&mut state, ItemDef::Ring, 1 + i % 9, None);
    }
    let (_dir, mut s) = session(&state);
    let mut bag = request(&mut s, json!({"op":"bag"}));
    let last = bag["rows"]
        .as_array_mut()
        .unwrap()
        .iter_mut()
        .rev()
        .find(|r| r["slot"] == 12)
        .unwrap()
        .take();
    drop(bag);
    let view = request(&mut s, json!({"op":"bag_gear","key":last["key"],"slot":13}));
    for index in [12, 13] {
        let group = &view["slots"][index];
        assert_eq!(group["total"], 4096);
        assert_eq!(
            group["items"].as_array().unwrap().last().unwrap()["id"],
            last["id"]
        );
    }
    let rows = view["rows"].as_array().unwrap();
    assert_eq!(rows.len(), 4096);
    assert!(
        rows.iter()
            .all(|r| r["ring_comparisons"].as_array().unwrap().len() == 2)
    );
    let cmd = json!({"op":"fit_preview","key":view["fit_key"],"goal":"single"});
    drop(view);
    let reply = request(&mut s, cmd);
    let rows = reply["fit_offer"]["rows"].as_array().unwrap();
    assert_eq!(rows.len(), 2);
    assert_ne!(rows[0]["after_id"], rows[1]["after_id"]);
    for row in rows {
        assert_eq!(
            s.state
                .inventory
                .item(number(&row["after_id"]))
                .unwrap()
                .value(),
            9
        );
    }
}

#[test]
fn отмена_не_должна_перезаписать_последующую_победу() {
    let (_dir, mut s) = session(&earned(10));
    let offer = preview(&mut s, "guard", false);
    let view = request(&mut s, json!({"op":"confirm","key":offer["key"]}));
    let mut newer = s.state.clone();
    newer.earn_road(Stage::new(11).unwrap()).unwrap();
    newer.finish_road_change().unwrap();
    s.persist(newer).unwrap();
    let snapshot = s.store.read().unwrap().unwrap();
    assert_eq!(
        s.request(json!({"op":"undo_fit","key":view["undo_fit_key"]}))["ok"],
        false
    );
    assert_eq!(s.store.read().unwrap().unwrap(), snapshot);
}

#[test]
fn находка_главы_должна_оставаться_новой_в_общей_описи_и_сумке() {
    let mut state = earned(89);
    let reward = state.earn_road_with_loot(Stage::new(90).unwrap()).unwrap();
    state.finish_road_change().unwrap();
    let (_dir, mut s) = session(&state);
    let chapters = request(&mut s, json!({"op":"chapters"}));
    let id = reward.items[0].id.get().to_string();
    s.chapter_loot = reward.items;
    let gear = request(
        &mut s,
        json!({"op":"chapter_gear","key":chapters["key"],"id":id}),
    );
    assert_eq!(gear["focus_id"], id);
    assert_eq!(gear["ring_find_compare"][1]["focus_id"], id);
    assert_eq!(row(&gear, 12)["new"], true);
    let bag = request(&mut s, json!({"op":"bag"}));
    assert_eq!(row(&bag, 12)["new"], true);
}

fn rings() -> (State, [ItemId; 3]) {
    use guild_systems::treasury::{Amount, Treasury};
    let mut s = earned(0);
    s = s.apply(s.revision, Command::Begin).unwrap().unwrap();
    for _ in 0..3 {
        s = s
            .apply(
                s.revision,
                Command::Finish {
                    point: s.active.unwrap(),
                    won: true,
                    steps: 30,
                },
            )
            .unwrap()
            .unwrap();
    }
    s.treasury = Treasury::from_validated(Amount { gold: 5, metal: 10 }, s.treasury.wins());
    s.trails.company.workshop.alloy = 2;
    let ids = [2, 5, 3].map(|value| issue(&mut s, ItemDef::Ring, value, None));
    s.inventory.equip_at(FOUNDER, ids[0], Slot::Ring1).unwrap();
    s.inventory.equip_at(FOUNDER, ids[1], Slot::Ring2).unwrap();
    (s, ids)
}

#[test]
fn прогноз_кузницы_должен_совпасть_с_выбранным_местом_и_вернуть_к_нему() {
    let (state, ids) = rings();
    for (index, total) in [(13usize, 8u64), (12, 11)] {
        for alloy in [false, true] {
            let (dir, mut game) = session(&state);
            let gear = request(&mut game, json!({"op":"gear"}));
            let key = &row(&gear, 12)["key"];
            let v = request(&mut game, json!({"op":"forge","key":key,"slot":index}));
            assert_eq!(v["slot"], index);
            let worn = format!("№{}", ids[index - 12].get());
            assert!(v["sharpen"]["worn"].as_str().unwrap().contains(&worn));
            assert_eq!(v["sharpen"]["stats"][2][1], total.to_string());
            assert_eq!(v["sharpen"]["stats"][2][2], (total + 1).to_string());
            let offer = &v["alloy_sharpen"];
            assert_eq!(offer["before"]["group"], total);
            assert_eq!(offer["after"]["group"], total + 1);
            let token = if alloy {
                let w = request(
                    &mut game,
                    json!({"op":"reforge_preview","key":offer["key"]}),
                );
                assert_eq!(w["reforge_offer"]["before"], offer["before"]);
                w["reforge_offer"]["key"].clone()
            } else {
                v["sharpen"]["token"].clone()
            };
            let payment = json!({"op":"confirm","key":token});
            let paid = request(&mut game, payment.clone());
            assert_eq!(paid["slot"], index);
            assert_eq!(game.request(payment)["ok"], false);
            let back = request(&mut game, json!({"op":"gear"}));
            assert_eq!(back["focus_slot"], index);
            assert_eq!(back["focus_id"], ids[2].get().to_string());
            let reopened = Session::open(dir.path()).unwrap();
            assert_eq!(reopened.state.inventory.item(ids[2]).unwrap().level(), 1);
            assert_eq!(reopened.state.treasury.balance().gold, 2);
            assert_eq!(
                reopened.state.treasury.balance().metal,
                8 + u64::from(alloy)
            );
            assert_eq!(
                reopened.state.trails.company.workshop.alloy,
                2 - u64::from(alloy)
            );
            assert_eq!(
                reopened.state.inventory.equipped(FOUNDER),
                state.inventory.equipped(FOUNDER)
            );
        }
    }
}

#[test]
fn кузница_должна_отвергать_чужое_место_и_пояснять_выбор_по_умолчанию() {
    let (state, _) = rings();
    let (_dir, mut game) = session(&state);
    let gear = request(&mut game, json!({"op":"gear"}));
    let key = &row(&gear, 12)["key"];
    for invalid in [json!(null), json!(15), json!(16)] {
        assert_eq!(
            game.request(json!({"op":"forge","key":key,"slot":invalid}))["ok"],
            false
        );
    }
    let worn = &gear["slots"][13]["worn"]["key"];
    assert_eq!(
        game.request(json!({"op":"forge","key":worn,"slot":12}))["ok"],
        false
    );
    let v = request(&mut game, json!({"op":"forge","key":key}));
    assert_eq!(v["slot"], 12);
    assert!(v["details"].as_str().unwrap().contains("Кольцо 1"));
    assert_eq!(game.state, state);
}
