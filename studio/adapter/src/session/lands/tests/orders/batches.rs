use super::*;

fn batch(index: usize, count: u8) -> Value {
    json!({"action":"fulfill_batch", "index":index, "count":count})
}

#[test]
fn два_комплекта_должны_пополнить_казну_одной_записью() {
    let before = ready();
    let (dir, mut game) = open(&before);
    let view = panel(&mut game);
    assert_eq!(view["orders"][1]["max_count"], 2);
    let request = command(&view, batch(1, 2));
    let reply = game.request(request.clone());
    assert_eq!(reply["ok"], true);
    let home = &reply["home"];
    assert_eq!(home["gold"], "12");
    let order = &home["lands"]["orders"][1];
    assert_eq!(order["completed"], "2");
    assert_eq!(order["max_count"], 0);
    assert_eq!(order["can_fulfill"], false);
    let paid = game.state.clone();
    assert_eq!(paid.revision, before.revision + 1);
    assert_eq!(game.store.backup().unwrap(), Some(before));
    let mut again = Session::open(dir.path()).unwrap();
    panel(&mut again);
    assert_eq!(again.request(request)["ok"], false);
    assert_eq!(again.store.read().unwrap(), Some(paid));
}

#[test]
fn отказ_должен_вернуть_доступное_количество_без_частичной_сдачи() {
    let before = ready();
    let (_dir, mut game) = open(&before);
    let view = panel(&mut game);
    let denied = game.request(command(&view, batch(1, 3)));
    assert_eq!(denied["ok"], false);
    let refreshed = &denied["home"]["lands"];
    assert_eq!(refreshed["orders"][1]["max_count"], 2);
    assert_eq!(refreshed["orders"][1]["can_fulfill"], true);
    assert_ne!(refreshed["key"], view["key"]);
    assert_eq!(game.store.read().unwrap(), Some(before));
    assert_eq!(
        send(&mut game, refreshed, batch(1, 2))["orders"][1]["completed"],
        "2"
    );
}

#[test]
fn конфликт_двух_сеансов_должен_обновить_остаток_партии() {
    let (dir, mut first) = open(&ready());
    let mut second = Session::open(dir.path()).unwrap();
    let a = panel(&mut first);
    let b = panel(&mut second);
    let paid = send(&mut first, &a, fulfill(1));
    let denied = second.request(command(&b, batch(1, 2)));
    assert_eq!(denied["ok"], false);
    assert_eq!(denied["home"]["lands"]["orders"], paid["orders"]);
    assert_eq!(paid["orders"][1]["max_count"], 1);
    assert_eq!(second.store.read().unwrap(), Some(first.state));
}

#[test]
fn отказ_из_за_занятого_резерва_должен_сохранить_суммы_и_предложение() {
    use std::fs;

    for (single, name) in [
        (false, "studio-before-orders.glstudio"),
        (true, "studio-before-batch.glstudio"),
    ] {
        let (dir, mut game) = open(&ready());
        let mut view = panel(&mut game);
        if single {
            view = send(&mut game, &view, fulfill(3));
        }
        let slot = dir.path().join("next-1");
        let file = slot.join(name);
        let before = game.state.clone();
        let raw = fs::read(slot.join("studio-current.bin")).unwrap();
        let mut different = raw.clone();
        different.push(b'\n');
        fs::write(&file, &different).unwrap();
        let denied = game.request(command(&view, batch(1, 2)));
        assert_eq!(denied["ok"], false);
        assert!(
            denied["error"]
                .as_str()
                .unwrap()
                .contains("Место для копии до обновления занято")
        );
        let fresh = &denied["home"]["lands"];
        assert_eq!(fresh["orders"], view["orders"]);
        assert_eq!(game.store.read().unwrap(), Some(before));
        assert_eq!(fs::read(&file).unwrap(), different);
        assert_eq!(denied["code"], "reserve_conflict");
        assert_eq!(game.request(json!({"op":"cancel_copy"}))["ok"], true);
        assert_eq!(game.request(json!({"op":"home"}))["page"], "home");
        fs::write(&file, &raw).unwrap();
        let fresh = panel(&mut game);
        let paid = send(&mut game, &fresh, batch(1, 2));
        assert_eq!(paid["orders"][1]["completed"], "2");
        assert_eq!(fs::read(file).unwrap(), raw);
    }
}

#[test]
fn партия_должна_отвергать_подмену_цены_и_неверный_формат_количества() {
    let before = ready();
    let (_dir, mut game) = open(&before);
    for request in [
        batch(1, 0),
        batch(1, 1),
        batch(1, 97),
        batch(usize::MAX, 2),
        json!({"action":"fulfill_batch","index":1}),
        json!({"action":"fulfill_batch","index":1,"count":2,"gold":"600"}),
        json!({"action":"fulfill_batch","index":1,"count":2.5}),
        json!({"action":"fulfill_batch","index":1,"count":"2"}),
        json!({"action":"fulfill_batch","index":1,"count":-1}),
    ] {
        let view = panel(&mut game);
        let denied = game.request(command(&view, request));
        assert_eq!(denied["ok"], false);
        assert_eq!(denied["home"]["lands"]["orders"][1]["max_count"], 2);
    }
    assert_eq!(game.store.read().unwrap(), Some(before));
}

#[test]
fn итог_вылазки_не_должен_подтверждать_партию_вместо_игрока() {
    let (_dir, mut game) = open(&ready());
    start(&mut game);
    for _ in 0..2 {
        finish_room(&mut game);
        settle(&mut game);
    }
    let old = panel(&mut game);
    assert_eq!(old["orders"][0]["max_count"], 0);
    let before = game.state.clone();
    let queued = command(&old, batch(1, 2));
    finish_room(&mut game);
    assert_eq!(game.request(queued.clone())["ok"], false);
    assert_eq!(game.store.read().unwrap(), Some(before));
    let ack = settle(&mut game);
    let fresh = &ack["home"]["lands"];
    assert_eq!(fresh["orders"][0]["max_count"], 2);
    assert_eq!(game.request(queued)["ok"], false);
    assert_eq!(game.state.trails.lands.order_commands, None);
    let view = panel(&mut game);
    send(&mut game, &view, batch(0, 2));
    let paid = game.state.clone();
    assert_eq!(paid.treasury.balance().metal, 4);
    settle(&mut game);
    assert_eq!(game.store.read().unwrap(), Some(paid));
}

#[test]
fn одна_партия_должна_остановить_повторы_при_достижении_цели() {
    check_funded(batch(0, 2), 2);
}
