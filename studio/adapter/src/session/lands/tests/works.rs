use super::*;

fn change(s: State, at: u64, action: Action) -> State {
    s.apply_land(s.revision, at, action).unwrap().unwrap()
}

fn improved(at: u64, age: u64) -> State {
    let mut s = initial();
    for (i, id) in ["2", "3"].into_iter().enumerate() {
        let hero = companion(id).unwrap();
        s = s
            .apply(s.revision, Command::Company(Change::Join(hero)))
            .unwrap()
            .unwrap();
        s = change(s, at - age, Action::Assign(i, hero));
    }
    for i in [0, 1] {
        s = change(s, at - age + 60, Action::Upgrade(i));
    }
    change(s, at, Action::Settle)
}

// Граница тестовой записи впереди часов. Между нажатиями не накапливается
// добыча, поэтому можно точно проверить каждое списание и помощь на секунду.
fn ready() -> State {
    improved(away::now().unwrap() + 3600, 390)
}

fn build(index: usize) -> Value {
    json!({"action":"build","index":index})
}

fn assist(index: usize) -> Value {
    json!({"action":"assist","index":index})
}

fn stock(panel: &Value, index: usize) -> u64 {
    panel["plots"][index]["stock"]
        .as_str()
        .unwrap()
        .parse()
        .unwrap()
}

#[test]
fn отказ_должен_совпасть_с_условиями_стройки_и_не_списывать_материалы() {
    let at = away::now().unwrap() + 3600;
    let mut limit = ready();
    limit.revision = u64::MAX;
    for s in [initial(), improved(at, 90), limit] {
        let (_dir, mut game) = open(&s);
        let view = panel(&mut game);
        let rows = s.yard_works(at);
        assert_eq!(view["works"], json!(rows.map(work)));
        for row in rows {
            assert!(!row.can_build);
            assert!(!row.reason.is_empty());
            let fresh = panel(&mut game);
            let denied = game.request(command(&fresh, build(row.index)));
            assert_eq!(denied["ok"], false);
            assert_eq!(denied["error"], row.reason);
        }
        assert_eq!(game.store.read().unwrap(), Some(s));
    }
}

#[test]
fn карточка_стройки_должна_сохранить_единицы_и_точность() {
    let mut row = ready().yard_works(0)[0];
    let large = (1_u64 << 53) + 1;
    row.cost = [large; 6];
    row.deficit = [u64::MAX; 6];
    row.bonus_rate = large;
    row.rate = large;
    row.future_rate = u64::MAX;
    assert_eq!(
        work(row),
        json!({
            "index":row.index,"key":row.key,"name":row.name,"resource_index":row.resource_index,
            "cost":row.cost.map(|n| n.to_string()),"deficit":row.deficit.map(|n| n.to_string()),
            "duration_secs":row.duration_secs,"remaining_secs":0,"built":false,
            "can_build":true,"can_assist":false,"reason":"","bonus_rate":large.to_string(),
            "rate":large.to_string(),"future_rate":u64::MAX.to_string()
        })
    );
}

#[test]
fn две_стройки_должны_оплачиваться_по_одной_в_любом_порядке() {
    for i in [0, 1] {
        let s = ready();
        let (dir, mut game) = open(&s);
        let view = panel(&mut game);
        let row = s.yard_works(0)[i];
        let request = command(&view, build(i));
        let paid = send(&mut game, &view, build(i));
        let ordered = game.state.clone();
        assert_eq!(ordered.revision, s.revision + 1);
        for (j, cost) in row.cost.into_iter().enumerate() {
            assert_eq!(stock(&paid, j) + cost, stock(&view, j));
        }
        assert_eq!(paid["works"][i]["can_assist"], true);
        assert_eq!(paid["works"][i]["remaining_secs"], row.duration_secs);
        assert_eq!(paid["works"][1 - i]["can_build"], false);
        assert_eq!(game.request(request.clone())["ok"], false);
        let mut game = Session::open(dir.path()).unwrap();
        let mut current = panel(&mut game);
        assert_eq!(current["works"], paid["works"]);
        for invalid in [build(i), build(1 - i), assist(1 - i)] {
            let denied = game.request(command(&current, invalid));
            assert_eq!(denied["ok"], false);
            current = denied["home"]["lands"].clone();
        }
        assert_eq!(game.store.read().unwrap(), Some(ordered));
        for remaining in (0..row.duration_secs).rev() {
            let key = current["key"].clone();
            current = send(&mut game, &current, assist(i));
            assert_ne!(current["key"], key);
            assert_eq!(current["works"][i]["remaining_secs"], remaining);
        }
        assert_eq!(current["works"][i]["built"], true);
        assert_eq!(current["works"][i]["can_assist"], false);
        assert_eq!(current["plots"][i]["rate"], row.future_rate.to_string());
        assert_eq!(current["works"][1 - i]["can_build"], true);
        let second = send(&mut game, &current, build(1 - i));
        let both = game.state.clone();
        for (j, cost) in s.yard_works(0)[1 - i].cost.into_iter().enumerate() {
            assert_eq!(stock(&second, j) + cost, stock(&paid, j));
        }
        assert_eq!(game.request(request)["ok"], false);
        assert_eq!(Session::open(dir.path()).unwrap().state, both);
    }
}

#[test]
fn два_сеанса_должны_согласовать_единственную_оплату_и_её_остаток() {
    let s = ready();
    let (dir, mut first) = open(&s);
    let mut second = Session::open(dir.path()).unwrap();
    let a = panel(&mut first);
    let b = panel(&mut second);
    let ordered = send(&mut first, &a, build(0));
    let refused = second.request(command(&b, build(1)));
    assert_eq!(refused["ok"], false);
    let current = &refused["home"]["lands"];
    assert_eq!(current["works"], ordered["works"]);
    assert_eq!(current["plots"], ordered["plots"]);
    assert_eq!(second.store.read().unwrap(), Some(first.state));
    assert_eq!(second.store.backup().unwrap(), Some(s));
}

#[test]
fn повтор_последней_помощи_не_должен_начать_или_ускорить_соседнюю_работу() {
    let s = ready();
    let at = s.trails.lands.through;
    let mut s = change(s, at, Action::Build(0));
    for _ in 1..s.yard_works(at)[0].remaining_secs {
        s = change(s, at, Action::Assist(0));
    }
    let (_dir, mut game) = open(&s);
    let old = panel(&mut game);
    assert_eq!(old["works"][0]["remaining_secs"], 1);
    let mut duplicate = command(&old, assist(0));
    let done = send(&mut game, &old, assist(0));
    let saved = game.state.clone();
    assert_eq!(game.request(duplicate.clone())["ok"], false);
    let fresh = panel(&mut game);
    assert_eq!(fresh["works"], done["works"]);
    assert_eq!(game.request(command(&fresh, assist(0)))["ok"], false);
    assert_eq!(game.state, saved);
    let fresh = panel(&mut game);
    let second = send(&mut game, &fresh, build(1));
    duplicate["revision"] = second["revision"].clone();
    duplicate["order"] = assist(1);
    let before = game.state.clone();
    assert_eq!(game.request(duplicate)["ok"], false);
    assert_eq!(game.store.read().unwrap(), Some(before));
}

#[test]
fn истечение_без_караула_должно_закрепляться_один_раз_даже_без_добычи() {
    let at = away::now().unwrap() - 120;
    let mut s = change(improved(at, 390), at, Action::Build(1));
    for i in [0, 1] {
        s = change(s, at, Action::Recall(i));
    }
    let (dir, mut game) = open(&s);
    let view = panel(&mut game);
    assert_eq!(view["works"][1]["built"], true);
    assert_eq!(view["works"][1]["rate"], "0");
    assert_eq!(view["works"][1]["future_rate"], "0");
    assert_eq!(game.state, s);
    let done = send(&mut game, &view, json!({"action":"settle"}));
    let saved = game.state.clone();
    assert_eq!(saved.revision, s.revision + 1);
    assert_eq!(done["plots"], view["plots"]);
    send(&mut game, &done, json!({"action":"settle"}));
    assert_eq!(Session::open(dir.path()).unwrap().state, saved);
}

#[test]
fn клиент_не_должен_задавать_цену_срок_или_число_ускорений() {
    let (_dir, mut game) = open(&ready());
    for invalid in [
        build(2),
        json!({"action":"build","index":0,"cost":[]}),
        json!({"action":"build","index":0,"duration_secs":0}),
    ] {
        let view = panel(&mut game);
        assert_eq!(game.request(command(&view, invalid))["ok"], false);
    }
    let view = panel(&mut game);
    send(&mut game, &view, build(0));
    let before = game.state.clone();
    for invalid in [
        assist(usize::MAX),
        json!({"action":"assist","index":0,"count":3}),
        json!({"action":"assist","index":0,"now":"0"}),
    ] {
        let view = panel(&mut game);
        assert_eq!(game.request(command(&view, invalid))["ok"], false);
    }
    assert_eq!(game.store.read().unwrap(), Some(before));
}

fn last_room(game: &mut Session) {
    let map = game.request(json!({"op":"map"}));
    let reply = game.request(json!({"op":"depart","key":map["view"]["routes"][0]["key"],
        "slots":["1","","","",""],"background":true}));
    assert_eq!(reply["ok"], true, "{}", reply["error"]);
    for _ in 0..2 {
        finish(game);
        settle(game);
    }
}

fn finish(game: &mut Session) {
    assert!((0..5000).any(|_| game.pulse(1).unwrap()["settle"] == true));
}

fn settle(game: &mut Session) -> Value {
    let reply = game.request(json!({"op":"settle"}));
    assert_eq!(reply["page"], "run_ack", "{}", reply["error"]);
    reply["home"]["lands"].clone()
}

#[test]
fn неоплаченный_заказ_на_границе_похода_не_должен_записаться_вместе_с_итогом() {
    let (_dir, mut game) = open(&ready());
    last_room(&mut game);
    let old = panel(&mut game);
    let request = command(&old, build(0));
    let before = game.state.clone();
    finish(&mut game);
    assert_eq!(game.request(request.clone())["ok"], false);
    assert_eq!(game.store.read().unwrap().as_ref(), Some(&before));
    let ack = settle(&mut game);
    assert_eq!(ack["plots"], old["plots"]);
    assert_eq!(ack["works"], old["works"]);
    assert_eq!(game.state.revision, before.revision + 1);
    assert_eq!(game.state.treasury.wins(), 1);
    let paid = game.state.clone();
    assert_eq!(game.request(request)["ok"], false);
    settle(&mut game);
    assert_eq!(game.store.read().unwrap(), Some(paid));
}

#[test]
fn выплата_похода_должна_сохранить_стройку_и_погасить_ключ_ускорения() {
    let (dir, mut game) = open(&ready());
    last_room(&mut game);
    let view = panel(&mut game);
    let ordered = send(&mut game, &view, build(1));
    let mut stale = command(&ordered, assist(1));
    finish(&mut game);
    let ack = settle(&mut game);
    assert_ne!(ack["key"], ordered["key"]);
    assert_eq!(ack["works"], ordered["works"]);
    assert_eq!(ack["plots"], ordered["plots"]);
    let paid = game.state.clone();
    stale["revision"] = ack["revision"].clone();
    assert_eq!(game.request(stale)["ok"], false);
    assert_eq!(Session::open(dir.path()).unwrap().state, paid);
    let home = game.request(json!({"op":"home"}));
    let yard = &home["home"]["lands"];
    assert!(yard.get("key").is_none());
    assert_eq!(yard["works"], ack["works"]);
    assert_eq!(yard["plots"], ack["plots"]);
    let fresh = panel(&mut game);
    let helped = send(&mut game, &fresh, assist(1));
    assert_eq!(
        helped["works"][1]["remaining_secs"].as_u64().unwrap() + 1,
        ordered["works"][1]["remaining_secs"]
    );
    assert_eq!(helped["plots"], ordered["plots"]);
}

#[test]
fn завершение_при_отсутствии_должно_обновлять_ставки_и_запас_без_второго_платежа() {
    let at = away::now().unwrap() - 120;
    let before = improved(at, 390);
    let row = before.yard_works(at)[0];
    let saved = change(before, at, Action::Build(0));
    let (dir, mut game) = open(&saved);
    last_room(&mut game);
    panel(&mut game);
    finish(&mut game);
    let ack = settle(&mut game);
    let now = ack["now"].as_str().unwrap().parse().unwrap();
    assert_eq!(ack["works"][0]["built"], true);
    assert_eq!(ack["works"][0]["rate"], row.future_rate.to_string());
    for plot in saved.land_views(now) {
        assert_eq!(stock(&ack, plot.index), plot.stock);
        assert_eq!(ack["plots"][plot.index]["rate"], plot.rate.to_string());
    }
    let done = send(&mut game, &ack, json!({"action":"settle"}));
    let mut again = Session::open(dir.path()).unwrap();
    let home = again.request(json!({"op":"home"}));
    let yard = &home["home"]["lands"];
    assert_eq!(yard["works"], done["works"]);
    assert_eq!(yard["plots"][0]["rate"], row.future_rate.to_string());
    assert!(stock(yard, 0) >= stock(&done, 0));
    assert_eq!(again.state.trails.lands.works[0].unwrap().ordered_at, at);
}
