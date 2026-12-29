//! Состояние боя и отчёт создаёт сеанс. В профиле заранее открыты только нужные умения.
#![cfg(test)]

use super::{Session, State, Value, json};
use crate::{library::Library, wire};
use guild_systems::{
    campaign::{Command, ENCOUNTERS, FOUNDER},
    ids::HeroId,
    roster::company::Change,
};
use tempfile::TempDir;

const MIXED: [u8; 5] = [7, 2, 8, 3, 5];
const SOLO: [&str; 5] = ["1", "", "", "", ""];

fn request(game: &mut Session, command: Value) -> Value {
    let reply = game.request(command);
    assert_eq!(reply["ok"], true, "{}", reply["error"]);
    reply
}

fn select(game: &mut Session, slots: [&str; 5]) {
    let page = request(game, json!({"op":"progress"}));
    let key = &page["view"]["battle_set"]["key"];
    request(game, json!({"op":"battle_set", "key":key, "slots":slots}));
    request(game, json!({"op":"home"}));
}

fn profile(with_ally: bool) -> (TempDir, Session) {
    let mut state = State::new(1.try_into().unwrap(), "test", "Г", "А").unwrap();
    state.skills.training = true;
    state.skills.schools.nodes[1] = true;
    if with_ally {
        let join = Command::Company(Change::Join(HeroId::new(2).unwrap()));
        state = state.apply(state.revision, join).unwrap().unwrap();
    }
    let dir = tempfile::tempdir().unwrap();
    let library = Library::open(dir.path()).unwrap();
    library.insert_next("next-1", &state).unwrap();
    library.select("next-1").unwrap();
    let mut game = Session::open(dir.path()).unwrap();
    select(
        &mut game,
        ["momentum", "sweep", "vigor", "brace_hit", "sunder"],
    );
    (dir, game)
}

fn depart(game: &mut Session, slots: [&str; 5]) -> u64 {
    let map = request(game, json!({"op":"map"}));
    let key = &map["view"]["routes"][0]["key"];
    request(
        game,
        json!({"op":"depart", "key":key, "slots":slots, "background":true}),
    );
    game.state.active.unwrap().attempt
}

fn finish(game: &mut Session) {
    for _ in 0..ENCOUNTERS {
        if game.state.active.is_none() {
            break;
        }
        assert!((0..5000).any(|_| game.pulse(1).unwrap()["settle"] == true));
        request(game, json!({"op":"settle"}));
    }
    assert!(game.state.active.is_none());
}

fn learn(game: &mut Session, node: u16, count: u8) {
    request(game, json!({"op":"progress"}));
    let c = request(game, json!({"op":"guild_circle"}));
    let key = &c["view"]["circle"]["key"];
    request(
        game,
        json!({"op":"circle_learn","key":key,"path":[node],"quantity":count}),
    );
    request(game, json!({"op":"home"}));
}

#[test]
fn отряд_должен_продолжить_бой_с_общим_усилением_и_личным_набором() {
    let (dir, mut game) = profile(true);
    learn(&mut game, 146, 2);
    let id = depart(&mut game, ["2", "", "1", "", ""]);
    game.pulse(1).unwrap();
    request(&mut game, json!({"op":"home"}));
    let mut game = Session::open(dir.path()).unwrap();
    let allies =
        crate::company::guild_members(&game.state, &game.state.run().unwrap().formation).unwrap();
    let mut without = game.state.clone();
    without.circle = Default::default();
    let base = crate::company::guild_members(&without, &without.run().unwrap().formation).unwrap();
    for (a, b) in allies.iter().zip(base) {
        assert_eq!(a.0.start_hp(30), b.0.start_hp(30) + 5);
    }
    finish(&mut game);
    let saved = Session::open(dir.path()).unwrap();
    let facts = wire::decisions::read(&saved.state, id).unwrap();
    assert_eq!(facts[1].belt, Some(MIXED));
    assert_eq!(saved.state.circle.attuned(), 2);
}

#[test]
fn отчёт_должен_сохранить_реальный_доход_от_круга_после_сброса() {
    let (dir, mut game) = profile(false);
    learn(&mut game, 178, 4);
    for _ in 0..4 {
        depart(&mut game, SOLO);
        finish(&mut game);
        request(&mut game, json!({"op":"home"}));
    }
    assert_eq!(game.state.circle.metal_parts(), 80);
    let before = game.state.treasury.balance().metal;
    let n = depart(&mut game, SOLO);
    finish(&mut game);
    assert_eq!(game.state.treasury.balance().metal, before + 1);
    request(&mut game, json!({"op":"home"}));
    request(&mut game, json!({"op":"progress"}));
    let c = request(&mut game, json!({"op":"guild_circle"}));
    request(
        &mut game,
        json!({"op":"circle_reset","key":c["view"]["circle"]["key"]}),
    );
    let mut game = Session::open(dir.path()).unwrap();
    assert_eq!(game.state.circle.attuned(), 0);
    let report = request(&mut game, json!({"op":"report","run_id":n.to_string()}));
    let v = &report["view"];
    assert_eq!(v["metal"], "+1 металла");
    assert_eq!(v["circle_metal"], "1");
    // Сверка дохода должна пропустить фактическую сумму в наблюдение за циклом.
    assert_eq!(game.state.trails.company.samples[&n].metal, 1);
    assert_eq!(v["timing"]["cycles"], "1");
    assert_eq!(game.state.treasury.balance().metal, before + 1);
}

#[test]
fn повтор_должен_суммировать_добычу_круга_один_раз_на_всю_серию() {
    let (dir, mut game) = profile(false);
    // Повтор открывается первой ручной победой на том же маршруте.
    depart(&mut game, SOLO);
    finish(&mut game);
    request(&mut game, json!({"op":"home"}));
    let before = game.state.treasury.balance().metal;
    learn(&mut game, 178, 4);
    let map = request(&mut game, json!({"op":"map"}));
    let key = &map["view"]["routes"][0]["key"];
    request(
        &mut game,
        json!({"op":"depart","key":key,"slots":SOLO,"background":true,"repeat":true}),
    );
    let id = game.state.active.unwrap().attempt;
    for room in 0..5 * ENCOUNTERS {
        assert!((0..5000).any(|_| game.pulse(1).unwrap()["settle"] == true));
        request(&mut game, json!({"op":"settle"}));
        assert!(
            game.state.trails.company.samples.contains_key(&id),
            "Наблюдение прервалось в зале {} на уровне круга {}",
            room + 1,
            game.state.circle.attuned()
        );
    }
    assert_eq!(game.state.treasury.wins(), 6);
    assert_eq!(game.state.circle.series_income(id), 1);
    assert_eq!(game.state.circle.attuned(), 2);
    let mut game = Session::open(dir.path()).unwrap();
    request(
        &mut game,
        json!({"op":"stop_repeat","run_id":id.to_string()}),
    );
    finish(&mut game);
    let mut game = Session::open(dir.path()).unwrap();
    let report = request(&mut game, json!({"op":"report","run_id":id.to_string()}));
    let v = &report["view"];
    let balance = game.state.treasury.balance();
    assert_eq!(v["income"]["circle_metal"], "1");
    assert_eq!(v["income"]["metal"], (balance.metal - before).to_string());
    assert_eq!(v["timing"]["cycles"], "6");
    assert_eq!(game.state.circle.metal_parts(), 20);
    assert_eq!(game.state.circle.attuned(), 3);
}

#[test]
fn продолжение_должно_применить_три_приёма_из_сохранённых_мест_без_усиления() {
    let (dir, mut game) = profile(false);
    let n = depart(&mut game, SOLO);
    game.pulse(1).unwrap();
    request(&mut game, json!({"op":"home"}));
    let mut game = Session::open(dir.path()).unwrap();
    assert!(game.state.run().unwrap().tick > 0);
    assert_eq!(game.state.trails.company.belts[&(n, FOUNDER)], MIXED);

    finish(&mut game);
    let [_, power, sweep, brace] = game.state.skills.record(FOUNDER).mastery;
    assert_eq!(power, 0);
    assert!(sweep > 0 && brace > 0);
    let report = request(&mut game, json!({"op":"report", "run_id":n.to_string()}));
    let hero = &report["view"]["members"][0];
    assert_eq!(hero["facts"]["belt"], json!(MIXED));
    // В последнем зале одна цель. Первый групповой приём уступает двум следующим.
    assert!(hero["useful"]["brace_hit"].as_u64().unwrap() > 0);
    assert!(hero["useful"]["sunder"].as_u64().unwrap() > 0);
    assert!(hero["shield_bonus"].as_u64().unwrap() > 0);
}

#[test]
fn архив_должен_сохранить_боевые_факты_после_смены_набора_и_новой_вылазки() {
    let (dir, mut game) = profile(false);
    let n = depart(&mut game, SOLO);
    finish(&mut game);
    let facts = wire::decisions::read(&game.state, n).unwrap();
    assert_eq!(facts[0].belt, Some(MIXED));

    let mut game = Session::open(dir.path()).unwrap();
    assert_eq!(wire::decisions::read(&game.state, n).unwrap(), facts);
    select(&mut game, ["power_strike", "", "", "", ""]);
    let next = depart(&mut game, SOLO);
    finish(&mut game);

    let mut game = Session::open(dir.path()).unwrap();
    assert_eq!(game.state.loadouts[0].selection().belt, None);
    assert_eq!(
        wire::decisions::read(&game.state, next).unwrap()[0].belt,
        None
    );
    assert_eq!(game.state.trails.company.belts[&(n, FOUNDER)], MIXED);
    let old = request(&mut game, json!({"op":"report", "run_id":n.to_string()}));
    assert_eq!(old["view"]["members"][0]["facts"], json!(facts[0]));
}

#[test]
fn факты_должны_следовать_порядку_участников_с_пропуском_в_строю() {
    let (dir, mut game) = profile(true);
    let n = depart(&mut game, ["2", "", "1", "", ""]);
    finish(&mut game);
    let game = Session::open(dir.path()).unwrap();
    let facts = wire::decisions::read(&game.state, n).unwrap();
    assert_eq!(
        facts.iter().map(|f| f.belt).collect::<Vec<_>>(),
        [None, Some(MIXED)]
    );
}

#[test]
fn чтение_фактов_должно_отклонить_несовпадение_порядка_пассивных_мест() {
    let (_dir, mut game) = profile(false);
    let n = depart(&mut game, SOLO);
    finish(&mut game);
    let mut state = game.store.read().unwrap().unwrap();
    assert_eq!(
        wire::decisions::read(&state, n).unwrap()[0].belt,
        Some(MIXED)
    );
    // Состав и все применения остаются допустимыми. Расходится только порядок мест.
    state
        .trails
        .company
        .belts
        .get_mut(&(n, FOUNDER))
        .unwrap()
        .swap(0, 2);
    state.validate().unwrap();
    assert!(wire::decisions::read(&state, n).is_err());
    assert!(wire::encode(&state).is_err());
}
