use super::*;

mod batches;

fn change(s: State, at: u64, action: Action) -> State {
    s.apply_land(s.revision, at, action).unwrap().unwrap()
}

// Время моделируется только при подготовке контрольной кампании. Два
// спутника последовательно улучшают все участки. После отзыва запас постоянен.
fn ready() -> State {
    let mut s = initial();
    let guards = ["2", "3"].map(|id| companion(id).unwrap());
    for hero in guards {
        s = s
            .apply(s.revision, Command::Company(Change::Join(hero)))
            .unwrap()
            .unwrap();
    }
    for i in [0, 2, 4] {
        let start = 100 + i as u64 * 500;
        s = change(s, start, Action::Assign(i, guards[0]));
        s = change(s, start, Action::Assign(i + 1, guards[1]));
        for land in [i, i + 1] {
            s = change(s, start + 60, Action::Upgrade(land));
        }
        for land in [i, i + 1] {
            s = change(s, start + 800, Action::Recall(land));
        }
    }
    s
}

fn start(game: &mut Session) {
    let map = game.request(json!({"op":"map"}));
    let key = &map["view"]["routes"][0]["key"];
    let result =
        game.request(json!({"op":"depart","key":key,"slots":["1","","","",""],"background":true}));
    assert_eq!(result["ok"], true, "{}", result["error"]);
}

fn finish_room(game: &mut Session) {
    assert!((0..5000).any(|_| game.pulse(1).unwrap()["settle"] == true));
}

fn settle(game: &mut Session) -> Value {
    let reply = game.request(json!({"op":"settle"}));
    assert_eq!(reply["page"], "run_ack", "{}", reply["error"]);
    reply
}

fn fulfill(index: usize) -> Value {
    json!({"action":"fulfill","index":index})
}

#[test]
fn выплата_похода_должна_заменить_ключ_панели_и_отклонить_старое_подтверждение() {
    let (dir, mut game) = open(&ready());
    start(&mut game);
    for _ in 0..2 {
        finish_room(&mut game);
        settle(&mut game);
    }
    let old = panel(&mut game);
    finish_room(&mut game);
    let received = settle(&mut game);
    assert_eq!(game.state.treasury.wins(), 1);
    let saved = game.state.clone();
    let fresh = &received["home"]["lands"];
    assert_eq!(fresh["orders"][0]["can_fulfill"], true);
    assert_ne!(fresh["revision"], old["revision"]);
    assert_ne!(fresh["key"], old["key"]);
    let mut stale = command(&old, fulfill(1));
    stale["revision"] = fresh["revision"].clone();
    assert_eq!(game.request(stale)["ok"], false);
    assert_eq!(game.state, saved);
    assert_eq!(Session::open(dir.path()).unwrap().state, saved);
}

#[test]
fn карточка_должна_передать_все_суммы_без_округления() {
    let mut row = initial().guild_orders(100)[0];
    let large = (1_u64 << 53) + 1;
    row.cost = [u64::MAX; 6];
    row.deficit = [large; 6];
    row.gold = u64::MAX;
    row.metal = large;
    row.completed = large;
    let v = order(row);
    assert_eq!(v["index"], row.index);
    assert_eq!(v["name"], row.name);
    assert_eq!(v["cost"], json!(row.cost.map(|n| n.to_string())));
    assert_eq!(v["deficit"], json!(row.deficit.map(|n| n.to_string())));
    assert_eq!(v["gold"], u64::MAX.to_string());
    assert_eq!(v["metal"], large.to_string());
    assert_eq!(v["completed"], large.to_string());
}

#[test]
fn отказ_должен_совпасть_с_причиной_ядра_без_расхода() {
    for s in [initial(), ready()] {
        let (_dir, mut game) = open(&s);
        let v = panel(&mut game);
        let expected = s.guild_orders(v["now"].as_str().unwrap().parse().unwrap());
        assert_eq!(v["orders"], json!(expected.map(order)));
        assert!(!expected[0].can_fulfill);
        let denied = game.request(command(&v, fulfill(0)));
        assert_eq!(denied["ok"], false);
        assert_eq!(denied["error"], expected[0].reason);
        assert_eq!(game.store.read().unwrap(), Some(s));
    }
}

#[test]
fn одна_сдача_должна_оплатить_один_комплект_после_перезапуска() {
    let s = ready();
    let (dir, mut game) = open(&s);
    let view = panel(&mut game);
    let row = s.guild_orders(away::now().unwrap())[1];
    let call = command(&view, fulfill(row.index));
    let paid = game.request(call.clone());
    assert_eq!(paid["ok"], true, "{}", paid["error"]);
    let home = &paid["home"];
    assert_eq!(
        home["gold"],
        (s.treasury.balance().gold + row.gold).to_string()
    );
    assert_eq!(home["metal"], s.treasury.balance().metal.to_string());
    assert_eq!(home["lands"]["orders"][row.index]["completed"], "1");
    assert_eq!(home["lands"]["orders"][row.index]["can_fulfill"], true);
    let saved = game.state.clone();
    assert_eq!(saved.revision, s.revision + 1);
    let at = saved.trails.lands.through;
    let before = s.land_views(at);
    for p in saved.land_views(at) {
        assert_eq!(p.stock + row.cost[p.index], before[p.index].stock);
    }
    assert_eq!(game.request(call.clone())["ok"], false);
    let mut reopened = Session::open(dir.path()).unwrap();
    panel(&mut reopened);
    assert_eq!(reopened.request(call)["ok"], false);
    assert_eq!(reopened.store.read().unwrap(), Some(saved));
}

#[test]
fn клиент_не_должен_выбирать_награду_или_число_сдач() {
    let s = ready();
    let (_dir, mut game) = open(&s);
    for invalid in [
        json!({"action":"fulfill","index":1,"gold":"999"}),
        json!({"action":"fulfill","index":1,"count":2}),
        fulfill(usize::MAX),
    ] {
        let v = panel(&mut game);
        assert_eq!(game.request(command(&v, invalid))["ok"], false);
    }
    assert_eq!(game.store.read().unwrap(), Some(s));
}

#[test]
fn одновременная_сдача_двумя_сеансами_не_должна_давать_вторую_награду() {
    let (dir, mut first) = open(&ready());
    let mut second = Session::open(dir.path()).unwrap();
    let a = panel(&mut first);
    let b = panel(&mut second);
    let paid = send(&mut first, &a, fulfill(1));
    let denied = second.request(command(&b, fulfill(1)));
    assert_eq!(denied["ok"], false);
    assert_eq!(denied["home"]["lands"]["orders"], paid["orders"]);
    assert_eq!(second.store.read().unwrap(), Some(first.state));
}

#[test]
fn незаписанный_итог_не_должен_разрешать_сдачу_на_границе_похода() {
    let (_dir, mut game) = open(&ready());
    start(&mut game);
    for _ in 0..2 {
        finish_room(&mut game);
        settle(&mut game);
    }
    let old = panel(&mut game);
    let before = game.state.clone();
    finish_room(&mut game);
    let queued = command(&old, fulfill(1));
    let denied = game.request(queued.clone());
    assert_eq!(denied["ok"], false);
    assert_eq!(game.store.read().unwrap(), Some(before));
    let ack = settle(&mut game);
    let saved = game.state.clone();
    assert_eq!(saved.treasury.wins(), 1);
    assert_eq!(ack["home"]["lands"]["orders"][1]["completed"], "0");
    assert_eq!(game.request(queued)["ok"], false);
    settle(&mut game);
    assert_eq!(game.state, saved);
    let fresh = panel(&mut game);
    let metal = saved.guild_orders(away::now().unwrap())[0];
    let sent = game.request(command(&fresh, fulfill(0)));
    assert_eq!(sent["ok"], true, "{}", sent["error"]);
    assert_eq!(
        sent["home"]["metal"],
        (saved.treasury.balance().metal + metal.metal).to_string()
    );
    assert_eq!(
        sent["home"]["gold"],
        saved.treasury.balance().gold.to_string()
    );
    let paid = game.state.clone();
    settle(&mut game);
    assert_eq!(game.store.read().unwrap(), Some(paid));
}

#[test]
fn пауза_похода_должна_сохраниться_без_повторной_награды() {
    let (dir, mut game) = open(&ready());
    start(&mut game);
    let old = panel(&mut game);
    let run = game.request(json!({"op":"observe","run_id":"1"}));
    assert_eq!(run["page"], "fight");
    let paused =
        game.request(json!({"op":"set_run_tempo","key":run["key"],"speed":1,"paused":true}));
    assert_eq!(paused["ok"], true, "{}", paused["error"]);
    game.request(json!({"op":"home"}));
    assert_eq!(game.request(command(&old, fulfill(1)))["ok"], false);
    let v = panel(&mut game);
    let call = command(&v, fulfill(1));
    let result = game.request(call.clone());
    assert_eq!(result["ok"], true, "{}", result["error"]);
    let saved = game.state.clone();
    assert_eq!(game.request(call)["ok"], false);
    let reopened = Session::open(dir.path()).unwrap();
    assert_eq!(reopened.state, saved);
    assert!(reopened.state.playback().unwrap().paused);
    assert_eq!(saved.guild_orders(away::now().unwrap())[1].completed, 1);
}

#[test]
fn недоступная_запись_не_должна_подтверждать_сдачу() {
    let before = ready();
    let (dir, mut game) = open(&before);
    let shown = panel(&mut game);
    let call = command(&shown, fulfill(2));
    let peer = Library::open(dir.path()).unwrap().slot("next-1").unwrap();
    let (_, version) = peer.read_versioned().unwrap().unwrap();
    let denied = peer
        .with_source(&before, version, || Ok(game.request(call.clone())))
        .unwrap();
    assert_eq!(denied["ok"], false);
    assert_eq!(denied["page"], "saves");
    assert!(denied["home"].get("lands").is_none());
    assert_eq!(game.request(call)["ok"], false);
    assert_eq!(game.state, before);
    assert_eq!(game.store.read().unwrap(), Some(before));
}

#[test]
fn предел_ревизии_должен_совпасть_с_причиной_в_карточке() {
    let mut before = ready();
    before.revision = u64::MAX;
    let (_dir, mut game) = open(&before);
    let v = panel(&mut game);
    let response = game.request(command(&v, fulfill(1)));
    assert_eq!(response["ok"], false);
    assert_eq!(response["error"], v["orders"][1]["reason"]);
    assert_eq!(game.state, before);
}

#[test]
fn свежий_ключ_не_должен_подтвердить_чужую_ревизию() {
    let (_dir, mut game) = open(&ready());
    let old = panel(&mut game);
    let new = send(&mut game, &old, fulfill(2));
    let before = game.state.clone();
    let mut stale = command(&new, fulfill(2));
    stale["revision"] = old["revision"].clone();
    assert_eq!(game.request(stale)["ok"], false);
    assert_eq!(game.store.read().unwrap(), Some(before));
}

#[test]
fn награда_должна_остановить_повторы_при_достижении_цели_в_походе() {
    check_funded(fulfill(0), 1);
}

fn check_funded(order: Value, count: u64) {
    use crate::session::focus;
    use guild_systems::{campaign::series::Halt, skills::focus::Research, treasury::Amount};

    let (_source, mut game) = open(&ready());
    start(&mut game);
    for _ in 0..3 {
        finish_room(&mut game);
        settle(&mut game);
    }
    let goal = Research::Training;
    let mut s = game.state;
    s.treasury = s
        .treasury
        .pay(Amount {
            gold: 0,
            metal: count,
        })
        .unwrap();
    let s = focus::pin(s, goal.id()).unwrap().unwrap();
    assert!(!goal.status(&s).funded);
    let (dir, mut game) = open(&s);
    let map = game.request(json!({"op":"map"}));
    let started = game.request(json!({"op":"depart","key":map["view"]["routes"][0]["key"],
        "slots":["1","","","",""],"background":true,"repeat":true,"until_focus":goal.id()}));
    assert_eq!(started["ok"], true, "{}", started["error"]);
    let attempt = game.state.active.unwrap().attempt;
    assert_eq!(game.state.trails.company.series.orders[&attempt].halt, None);
    let shown = panel(&mut game);
    let call = command(&shown, order);
    let paid = game.request(call.clone());
    assert_eq!(paid["ok"], true, "{}", paid["error"]);
    assert_eq!(paid["home"]["focus"]["funded"], true);
    assert_eq!(game.request(call)["ok"], false);
    let saved = Session::open(dir.path()).unwrap().state;
    assert_eq!(
        saved.trails.company.series.orders[&attempt].halt,
        Some(Halt::Funded)
    );
    assert_eq!(saved.active.unwrap().attempt, attempt);
    assert_eq!(saved.guild_orders(away::now().unwrap())[0].completed, count);
}
