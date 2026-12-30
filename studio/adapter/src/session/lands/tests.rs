use super::*;
use crate::library::Library;
use tempfile::TempDir;

fn initial() -> State {
    State::new(1.try_into().unwrap(), "r02", "Гильдия", "Основатель").unwrap()
}

fn open(state: &State) -> (TempDir, Session) {
    let dir = tempfile::tempdir().unwrap();
    let library = Library::open(dir.path()).unwrap();
    library.insert_next("next-1", state).unwrap();
    library.select("next-1").unwrap();
    let game = Session::open(dir.path()).unwrap();
    (dir, game)
}

fn panel(game: &mut Session) -> Value {
    let mut reply = game.request(json!({"op":"lands"}));
    assert_eq!(reply["page"], "home");
    assert_eq!(reply["ok"], true, "{}", reply["error"]);
    reply["home"]["lands"].take()
}

fn command(view: &Value, order: Value) -> Value {
    json!({"op":"land","key":view["key"],"revision":view["revision"],"order":order})
}

fn send(game: &mut Session, view: &Value, order: Value) -> Value {
    let mut reply = game.request(command(view, order));
    assert_eq!(reply["ok"], true, "{}", reply["error"]);
    assert_eq!(reply["page"], "home");
    assert_eq!(
        reply["home"]["revision"],
        reply["home"]["lands"]["revision"]
    );
    reply["home"]["lands"].take()
}

fn joined(game: &mut Session) -> Value {
    let v = panel(game);
    send(
        game,
        &v,
        json!({"action":"join","id":v["recruits"][0]["id"]}),
    )
}

fn guarded(game: &mut Session) -> Value {
    let v = joined(game);
    send(
        game,
        &v,
        json!({"action":"assign","index":0,"id":v["candidates"][0]["id"]}),
    )
}

#[test]
fn просмотр_должен_показать_доход_без_записи_даже_после_перезапуска() {
    let s = with_income(0);
    let (dir, mut game) = open(&s);
    for _ in 0..2 {
        let v = panel(&mut game);
        let now = v["now"].as_str().unwrap().parse().unwrap();
        let p = s.land_views(now)[0];
        assert!(p.stock > 0);
        assert_eq!(v["plots"][0]["stock"], p.stock.to_string());
        assert_eq!(game.state, s);
        game = Session::open(dir.path()).unwrap();
        assert_eq!(game.state, s);
    }
}

#[test]
fn смена_должна_освободить_предыдущего_спутника_и_обновить_двор() {
    let (dir, mut game) = open(&initial());
    let first = guarded(&mut game);
    let joined = send(&mut game, &first, json!({"action":"join","id":"3"}));
    let changed = send(
        &mut game,
        &joined,
        json!({"action":"assign","index":0,"id":"3"}),
    );
    assert_eq!(changed["plots"][0]["guard"], "3");
    assert_eq!(
        changed["plots"][0]["guard_name"],
        joined["candidates"][1]["name"]
    );
    assert_eq!(changed["candidates"][0]["free"], true);
    assert_eq!(changed["candidates"][1]["on_guard"], true);
    let mut again = Session::open(dir.path()).unwrap();
    let reply = again.request(json!({"op":"home"}));
    assert_eq!(reply["home"]["lands"]["plots"][0]["guard"], "3");
    let heroes = reply["home"]["yard"]["heroes"].as_array().unwrap();
    assert_eq!(
        heroes.iter().find(|h| h["hero_id"] == "3").unwrap()["free"],
        false
    );
}

#[test]
fn повторный_просмотр_должен_аннулировать_ключ_при_той_же_ревизии() {
    let (_dir, mut game) = open(&initial());
    let old = panel(&mut game);
    let new = panel(&mut game);
    assert_eq!(old["revision"], new["revision"]);
    let reply = game.request(command(&old, json!({"action":"join","id":"2"})));
    assert_eq!(reply["ok"], false);
    assert_eq!(game.state, initial());
}

#[test]
fn устаревшая_ревизия_не_должна_разрешать_отзыв_даже_со_свежим_ключом() {
    let (_dir, mut game) = open(&initial());
    let view = guarded(&mut game);
    let mut call = command(&view, json!({"action":"recall","index":0}));
    call["revision"] = initial().revision.to_string().into();
    let reply = game.request(call);
    assert_eq!(reply["ok"], false);
    assert_eq!(reply["home"]["lands"]["plots"][0]["guard"], "2");
}

#[test]
fn клиент_не_должен_назначать_своё_время_расчёта() {
    let (_dir, mut game) = open(&initial());
    let view = guarded(&mut game);
    let before = game.state.clone();
    let reply = game.request(command(&view, json!({"action":"settle","now":u64::MAX})));
    assert_eq!(reply["ok"], false);
    assert_eq!(game.state, before);
}

fn depart(game: &mut Session) -> Value {
    let map = game.request(json!({"op":"map"}));
    assert_eq!(map["page"], "map", "{}", map["error"]);
    let key = &map["view"]["routes"][0]["key"];
    assert!(!key.as_str().unwrap().is_empty());
    game.request(json!({"op":"depart","key":key,"slots":["2","","","",""],"background":true}))
}

#[test]
fn караул_должен_блокировать_поход_до_отзыва() {
    let (_dir, mut game) = open(&initial());
    guarded(&mut game);
    let denied = depart(&mut game);
    assert_eq!(denied["ok"], false);
    assert!(game.state.active.is_none());
    assert_eq!(game.request(json!({"op":"home"}))["ok"], true);
    let view = panel(&mut game);
    let released = send(&mut game, &view, json!({"action":"recall","index":0}));
    assert_eq!(released["plots"][0]["owned"], true);
    assert_eq!(released["plots"][0]["rate"], "0");
    let started = depart(&mut game);
    assert_eq!(started["ok"], true, "{}", started["error"]);
    assert!(game.state.active.is_some());
}

#[test]
fn спутник_в_походе_не_должен_принимать_караул() {
    let (_dir, mut game) = open(&initial());
    joined(&mut game);
    let started = depart(&mut game);
    assert_eq!(started["ok"], true, "{}", started["error"]);
    let v = panel(&mut game);
    assert_eq!(v["candidates"][0]["free"], false);
    assert_eq!(v["candidates"][0]["on_guard"], false);
    assert!(!v["candidates"][0]["reason"].as_str().unwrap().is_empty());
    let before = game.state.clone();
    let denied = game.request(command(&v, json!({"action":"assign","index":0,"id":"2"})));
    assert_eq!(denied["ok"], false);
    assert_eq!(game.state, before);
}

fn with_income(index: usize) -> State {
    let hero = companion("2").unwrap();
    let mut s = initial();
    s = s
        .apply(s.revision, Command::Company(Change::Join(hero)))
        .unwrap()
        .unwrap();
    s.apply_land(
        s.revision,
        away::now().unwrap() - 120,
        Action::Assign(index, hero),
    )
    .unwrap()
    .unwrap()
}

#[test]
fn нехватка_одного_ресурса_не_должна_списывать_другой() {
    let s = with_income(0);
    let (_dir, mut game) = open(&s);
    let v = panel(&mut game);
    let plot = &v["plots"][0];
    assert_eq!(plot["can_upgrade"], false);
    assert_eq!(plot["deficit"][0], "0");
    assert_ne!(plot["cost"][1], "0");
    assert_eq!(plot["deficit"][1], plot["cost"][1]);
    let denied = game.request(command(&v, json!({"action":"upgrade","index":0})));
    assert_eq!(denied["ok"], false);
    assert_eq!(game.store.read().unwrap(), Some(s));
}

#[test]
fn повтор_заказа_не_должен_списать_оплату_снова_даже_после_загрузки() {
    let s = with_income(2);
    let (dir, mut game) = open(&s);
    let v = panel(&mut game);
    let order = json!({"action":"upgrade","index":2});
    assert_eq!(v["plots"][2]["can_upgrade"], true);
    let paid = send(&mut game, &v, order.clone());
    let saved = game.state.clone();
    let at = saved.trails.lands.through;
    let before = s.land_views(at)[2];
    let after = saved.land_views(at)[2];
    assert_eq!(before.stock - after.stock, before.cost[2]);
    assert!(after.remaining_secs > 0);
    assert_eq!(paid["plots"][2]["duration_secs"], before.duration_secs);
    assert_eq!(
        paid["plots"][2]["upgraded_rate"],
        before.upgraded_rate.to_string()
    );
    assert_eq!(paid["plots"][2]["can_upgrade"], false);
    assert_eq!(game.request(command(&v, order.clone()))["ok"], false);
    let mut again = Session::open(dir.path()).unwrap();
    let refreshed = panel(&mut again);
    assert_eq!(again.request(command(&refreshed, order))["ok"], false);
    assert_eq!(again.store.read().unwrap(), Some(saved));
}

#[test]
fn подтверждение_дохода_должно_сохранить_только_один_интервал() {
    let s = with_income(2);
    let (dir, mut game) = open(&s);
    let v = panel(&mut game);
    let settle = json!({"action":"settle"});
    let paid = send(&mut game, &v, settle.clone());
    assert_ne!(v["revision"], paid["revision"]);
    assert_eq!(game.request(command(&v, settle))["ok"], false);
    let again = Session::open(dir.path()).unwrap();
    let at = again.state.trails.lands.through;
    assert_eq!(
        again.state,
        s.apply_land(s.revision, at, Action::Settle)
            .unwrap()
            .unwrap()
    );
}

#[test]
fn первый_караул_в_старом_слоте_должен_запросить_копию_до_записи() {
    let dir = tempfile::tempdir().unwrap();
    let library = Library::open(dir.path()).unwrap();
    let id = library.insert(&initial()).unwrap();
    library.select(&id).unwrap();
    let mut game = Session::open(dir.path()).unwrap();
    let view = joined(&mut game);
    let before = game.state.clone();
    let assign = json!({"action":"assign","index":0,"id":"2"});
    let request = command(&view, assign.clone());
    let reply = game.request(request.clone());
    assert_eq!(reply["page"], "saves");
    let key = &reply["view"]["preview"]["key"];
    assert!(key.is_string());
    let confirmed = game.request(json!({"op":"confirm_copy","key":key}));
    assert_eq!(confirmed["page"], "home");
    assert_eq!(game.request(request)["ok"], false);
    assert_eq!(game.state, before);
    let v = panel(&mut game);
    let saved = send(&mut game, &v, assign);
    assert_eq!(saved["plots"][0]["guard"], "2");
    assert_eq!(library.slot(&id).unwrap().read().unwrap(), Some(before));
}

#[test]
fn конфликт_двух_сеансов_должен_оставить_первую_оплату_и_обновить_второй_снимок() {
    let (dir, mut first) = open(&with_income(2));
    let mut second = Session::open(dir.path()).unwrap();
    let a = panel(&mut first);
    let b = panel(&mut second);
    let upgrade = json!({"action":"upgrade","index":2});
    let paid = send(&mut first, &a, upgrade.clone());
    let conflict = second.request(command(&b, upgrade));
    assert_eq!(conflict["ok"], false);
    assert_eq!(conflict["home"]["lands"]["revision"], paid["revision"]);
    assert!(conflict["home"]["lands"]["key"].is_string());
    assert_ne!(conflict["home"]["lands"]["key"], b["key"]);
    assert_eq!(conflict["home"]["lands"]["plots"][2]["can_upgrade"], false);
    assert_eq!(second.state, first.state);
    assert_eq!(second.store.read().unwrap(), Some(first.state));
}

fn by_id<'a>(rows: &'a Value, id: &str) -> &'a Value {
    rows.as_array()
        .unwrap()
        .iter()
        .find(|r| r["id"] == id)
        .unwrap()
}

#[test]
fn караул_должен_совпасть_в_карте_и_личной_карточке() {
    let (dir, mut game) = open(&with_income(4));
    let before = game.state.clone();
    let map = game.request(json!({"op":"map"}));
    assert_eq!(map["ok"], true, "{}", map["error"]);
    let hero = by_id(&map["home"]["heroes"], "2");
    let member = by_id(&map["view"]["company"]["heroes"], "2");
    assert_eq!(hero["busy_reason"], "Караул · Серебряный рудник");
    assert_eq!(member["reason"], hero["busy_reason"]);
    for row in [hero, member] {
        assert_eq!(row["on_guard"], true);
        assert_eq!(row["guard_land"], map["home"]["lands"]["plots"][4]["name"]);
    }
    assert_eq!(member["sets"][0]["reason"], hero["busy_reason"]);
    assert_eq!(member["sets"][0]["key"], "");
    assert_eq!(game.state, before);
    assert_eq!(Session::open(dir.path()).unwrap().state, before);
}

#[test]
fn замена_и_отзыв_должны_сразу_обновлять_причину_по_номеру() {
    let (dir, mut game) = open(&with_income(1));
    let before = panel(&mut game);
    let joined = send(&mut game, &before, json!({"action":"join","id":"3"}));
    let changed = game.request(command(
        &joined,
        json!({"action":"assign","index":1,"id":"3"}),
    ));
    assert_eq!(changed["ok"], true);
    let heroes = &changed["home"]["heroes"];
    assert_eq!(by_id(heroes, "2")["busy_reason"], "");
    assert_eq!(by_id(heroes, "2")["on_guard"], false);
    assert_eq!(by_id(heroes, "3")["busy_reason"], "Караул · Каменоломня");
    let mut again = Session::open(dir.path()).unwrap();
    let saved = again.request(json!({"op":"lands"}));
    assert_eq!(saved["home"]["heroes"], *heroes);
    let recalled = again.request(command(
        &saved["home"]["lands"],
        json!({"action":"recall","index":1}),
    ));
    assert_eq!(recalled["ok"], true);
    let hero = by_id(&recalled["home"]["heroes"], "3");
    assert_eq!(hero["busy_reason"], "");
    assert_eq!(hero["on_guard"], false);
    assert_eq!(hero["guard_land"], "");
}

#[test]
fn карточки_снаряжения_и_сумки_должны_показывать_участок_без_изменения_прав() {
    let mut s = with_income(3);
    s.earn_road(guild_systems::chapters::Stage::new(1).unwrap())
        .unwrap();
    s.finish_road_change().unwrap();
    let (_dir, mut game) = open(&s);
    for page in ["gear", "bag", "progress"] {
        let reply = game.request(json!({"op":"select_hero","id":"2","page":page}));
        assert_eq!(reply["ok"], true, "{}", reply["error"]);
        let v = &reply["view"];
        assert_eq!(v["busy_reason"], "Караул · Мраморный карьер");
        if page == "progress" {
            assert_eq!(v["hint"], v["busy_reason"]);
            continue;
        }
        let worn = if page == "gear" {
            &v["slots"][0]["worn"]
        } else {
            v["rows"]
                .as_array()
                .unwrap()
                .iter()
                .find(|row| row["owner_id"] == "2")
                .unwrap()
        };
        assert_eq!(worn["busy_reason"], v["busy_reason"]);
        assert_eq!(worn["can_equip"], false);
        if page == "gear" {
            assert_eq!(worn["can_pin"], false);
            assert_eq!(worn["can_unequip"], false);
        }
        for item in v["rows"].as_array().unwrap() {
            assert_eq!(item["busy_reason"], v["busy_reason"]);
            assert_eq!(item["can_equip"], false);
        }
    }
    assert_eq!(game.state, s);
    assert_eq!(game.store.read().unwrap(), Some(s));
}

#[test]
fn один_снимок_должен_различать_отряд_и_караул() {
    let s = with_income(5);
    let s = s
        .apply(
            s.revision,
            Command::Company(Change::Join(companion("3").unwrap())),
        )
        .unwrap()
        .unwrap();
    let s = s
        .apply(
            s.revision,
            Command::SendParty(0, [1, 0, 3, 0, 0].map(HeroId::new)),
        )
        .unwrap()
        .unwrap();
    let (_dir, mut game) = open(&s);
    let home = game.request(json!({"op":"home"}));
    let heroes = &home["home"]["heroes"];
    for id in ["1", "3"] {
        let row = by_id(heroes, id);
        assert_eq!(row["busy_reason"], "Герой уже в походе.");
        assert_eq!(row["on_guard"], false);
        assert_eq!(row["guard_land"], "");
    }
    let guard = by_id(heroes, "2");
    assert_eq!(guard["busy_reason"], "Караул · Золотой рудник");
    assert_eq!(guard["on_guard"], true);
    assert_eq!(
        crate::progress::view_for(&s, companion("2").unwrap(), "p").unwrap()["hint"],
        guard["busy_reason"]
    );
    assert_eq!(game.state, s);
}

mod orders;
mod works;

// Проверяем отдельно разрешение на действие с вещью и примерку выбранному герою.
fn funded_stock() -> State {
    use guild_systems::treasury::{Amount, Treasury};
    let mut s = initial();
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
    s.treasury = Treasury::from_validated(Amount { gold: 5, metal: 4 }, s.treasury.wins());
    s.trails.company.workshop.alloy = 2;
    s.apply(
        s.revision,
        Command::Company(Change::Join(companion("2").unwrap())),
    )
    .unwrap()
    .unwrap()
}

fn inspect_item(game: &mut Session, page: &str, hero: &str, owner: &str) -> (Value, Value) {
    let shown = game.request(json!({"op":"select_hero","id":hero,"page":page}));
    assert_eq!(shown["ok"], true);
    let view = &shown["view"];
    let item = if page == "gear" && !owner.is_empty() {
        &view["slots"][0]["worn"]
    } else {
        view["rows"]
            .as_array()
            .unwrap()
            .iter()
            .find(|row| page == "gear" || row["owner_id"] == owner)
            .unwrap()
    };
    let offer = game.request(json!({"op":"forge","key":item["key"]}));
    assert_eq!(offer["ok"], true);
    (item.clone(), offer["view"].clone())
}

fn stock_states() -> [State; 3] {
    let base = funded_stock();
    let owner = companion("2").unwrap();
    let now = away::now().unwrap();
    let active = base
        .apply_land(base.revision, now, Action::Assign(3, owner))
        .unwrap()
        .unwrap();
    let back = active
        .apply_land(active.revision, now, Action::Recall(3))
        .unwrap()
        .unwrap();
    [base, active, back]
}

#[test]
fn цены_должны_сохранить_свои_условия_при_смене_занятости_владельца() {
    use guild_systems::inventory::Slot;
    let [base, active, back] = stock_states();
    let owner = companion("2").unwrap();
    let worn = base
        .inventory
        .equipped(owner)
        .unwrap()
        .get(Slot::Blade)
        .unwrap()
        .id();
    for s in [&base, &active, &back] {
        let locks = s.locks().unwrap();
        for (page, hero) in [("gear", "2"), ("bag", "2"), ("bag", "1")] {
            let (_dir, mut game) = open(s);
            let (item, v) = inspect_item(&mut game, page, hero, "2");
            assert_eq!(item["id"], worn.get().to_string());
            let item_free = locks.guard(&s.inventory, None, &[worn]).is_ok();
            let owner_free = locks.guard(&s.inventory, Some(owner), &[worn]).is_ok();
            assert_eq!(
                item["can_forge"],
                if page == "gear" {
                    owner_free
                } else {
                    item_free
                }
            );
            assert_eq!(v["sharpen"]["allowed"], item_free);
            assert_eq!(v["alloy_sharpen"]["allowed"], owner_free);
            assert_eq!(v["sharpen"]["resources"][0][2], "3");
            assert_eq!(v["sharpen"]["resources"][1][2], "2");
            if owner_free {
                assert_eq!(v["alloy_sharpen"]["metal"], 1);
                assert_eq!(v["alloy_sharpen"]["alloy_cost"], 1);
            }
            assert!(item.get("can_forge_from_stock").is_none());
            assert!(game.store.read().unwrap().as_ref() == Some(s));
        }
    }
}

#[test]
fn занятый_выбор_не_должен_скрывать_цену_свободной_вещи() {
    for s in &stock_states() {
        let stock = s.last.unwrap().reward.unwrap().id;
        let locks = s.locks().unwrap();
        for (page, hero) in [("gear", "1"), ("bag", "1"), ("gear", "2"), ("bag", "2")] {
            let (_dir, mut game) = open(s);
            let (row, v) = inspect_item(&mut game, page, hero, "");
            assert_eq!(row["id"], stock.get().to_string());
            assert_eq!(row["can_forge"], true);
            if hero == "2" && locks.busy_reason(companion(hero).unwrap()).is_some() {
                assert_eq!(row["can_equip"], false);
                assert_eq!(row["can_forge_from_stock"], true);
            }
            assert_eq!(v["sharpen"]["allowed"], true);
            assert_eq!(v["alloy_sharpen"]["allowed"], true);
            assert_eq!(v["sharpen"]["resources"][1][2], "2");
            assert_eq!(v["alloy_sharpen"]["metal"], 1);
            assert_eq!(game.store.read().unwrap().as_ref(), Some(s));
        }
    }
}

#[test]
fn смена_занятости_между_предложением_и_оплатой_должна_отменить_старый_ключ() {
    for special in [false, true] {
        let (dir, mut first) = open(&funded_stock());
        let (_, v) = inspect_item(&mut first, "bag", "1", "2");
        let key = if special {
            let preview =
                first.request(json!({"op":"reforge_preview","key":v["alloy_sharpen"]["key"]}));
            preview["view"]["reforge_offer"]["key"].clone()
        } else {
            v["sharpen"]["token"].clone()
        };
        assert!(key.is_string());
        let mut second = Session::open(dir.path()).unwrap();
        let data = panel(&mut second);
        send(
            &mut second,
            &data,
            json!({"action":"assign","index":3,"id":"2"}),
        );
        let confirm = json!({"op":"confirm","key":key});
        assert_eq!(first.request(confirm.clone())["ok"], false);
        assert_eq!(first.request(confirm)["ok"], false);
        assert!(first.store.read().unwrap().as_ref() == Some(&second.state));
    }
}
