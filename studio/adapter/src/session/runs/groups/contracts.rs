use super::*;
use crate::{
    arena::Order,
    session::{atlas, orders},
};
fn copy(s: &State) -> State {
    decode(&encode(s).unwrap()).unwrap()
}
fn add(s: State, hero: u64, kind: &str, repeat: bool) -> State {
    let route = if kind == "escort" { 7 } else { 4 };
    let map = atlas::view(&s, "map").unwrap();
    let row = map["routes"]
        .as_array()
        .unwrap()
        .iter()
        .find(|r| r["id"] == route && r["difficulty"] == 0)
        .unwrap();
    let slots = [hero.to_string(), "".into(), "".into(), "".into(), "".into()];
    let cmd = atlas::depart(&s, "map", row["key"].as_str().unwrap(), Some(slots)).unwrap();
    let (o, f) = orders::options(&s, "map", &cmd).unwrap();
    let choices = orders::rows(&o, &f, repeat, false);
    let key = choices
        .as_array()
        .unwrap()
        .iter()
        .find(|v| v["id"] == kind)
        .unwrap()["key"]
        .as_str()
        .unwrap();
    let choice = orders::select(&s, "map", &cmd, repeat, false, key).unwrap();
    assert!(orders::select(&s, "map", &cmd, !repeat, false, key).is_err());
    let mut next = s.apply(s.revision, cmd).unwrap().unwrap();
    if repeat {
        next.enable_series(None).unwrap();
    }
    orders::begin(&mut next, choice).unwrap();
    copy(&next)
}
fn settle(s: &State) -> State {
    copy(&results(s).settle(s).unwrap())
}
#[test]
fn два_заказа_должны_сохранить_обе_выплаты_один_раз() {
    let s = add(add(recruited(), 1, "mining", false), 2, "mining", false);
    let mut s = settle(&settle(&s));
    let before = copy(&s);
    let mut stale = results(&s);
    let draft = settle(&s);
    crate::session::recover_write(&mut s, &draft, copy(&before));
    assert_eq!(s, before);
    crate::session::recover_write(&mut s, &draft, copy(&draft));
    assert_eq!(s.trails.company.workshop.alloy, 2);
    assert_eq!(s.treasury.wins(), before.treasury.wins() + 2);
    assert!(stale.settle(&s).is_err());
    assert!(reports(&s).iter().take(2).all(|r| r["alloy"] == "1"));
}
#[test]
fn повтор_должен_завести_новый_этап_и_сохранить_номер_назначения() {
    let s = add(recruited(), 1, "mining", false);
    let s = settle(&settle(&settle(&s)));
    let mut s = add(s, 1, "mining", true);
    let id = s.active.unwrap().attempt;
    for _ in 0..3 {
        s = settle(&s);
    }
    let n = s.attempt_for(id).unwrap();
    assert_ne!(id, n);
    assert_eq!(s.cycle(n), 2);
    assert_eq!(orders::choice(&s, n), Ok(Some(Order::Mining)));
    assert_eq!(s.trails.company.workshop.alloy, 2);
}
#[test]
fn свободное_место_должно_учитывать_все_ожидающие_заказы() {
    let mut s = add(add(recruited(), 1, "mining", false), 2, "mining", false);
    s.trails.company.workshop.alloy = u64::MAX - 1;
    assert!(encode(&s).is_err());
}
fn route(s: State, route: u8, pair: bool) -> State {
    let map = atlas::view(&s, "map").unwrap();
    let row = map["routes"]
        .as_array()
        .unwrap()
        .iter()
        .find(|r| r["id"] == route && r["difficulty"] == 0)
        .unwrap();
    let slots = ["1", if pair { "2" } else { "" }, "", "", ""].map(str::to_owned);
    let cmd = atlas::depart(&s, "map", row["key"].as_str().unwrap(), Some(slots)).unwrap();
    s.apply(s.revision, cmd).unwrap().unwrap()
}
fn cleared(s: State) -> State {
    settle(&settle(&settle(&s)))
}
#[test]
fn потеря_охраны_должна_остановить_серию_после_обычной_выдачи() {
    let s = cleared(route(recruited(), 1, false));
    let s = cleared(add(s, 1, "escort", false));
    assert!(s.trails.company.workshop.plan_escort);
    let wins = s.treasury.wins();
    let mut s = route(s, 7, true);
    s.enable_series(None).unwrap();
    orders::begin(
        &mut s,
        Order::Escort {
            hero: HeroId::new(2).unwrap(),
            failed: false,
        },
    )
    .unwrap();
    for i in 0..3 {
        let mut live = results(&s);
        let row = &mut live.pending[0];
        let mut other = row.member_reports[0].clone();
        other.hero_id = HeroId::new(2).unwrap();
        if i == 0 {
            other.hero_hp = 0;
            other.damage_taken = 25;
        }
        row.member_reports.push(other);
        row.threats.push(row.threats[0].clone());
        if i == 0 {
            row.threats[1].pressure.contacts = 1;
            row.threats[1].pressure.hp_loss = 25;
            row.threats[1].fatal = Some(guild_systems::room::Fatal {
                actor_id: 1,
                action_id: 1,
                tick: 14,
                threat: "pressure".into(),
                phase: "opening".into(),
            });
        }
        s = copy(&live.settle(&s).unwrap());
    }
    assert!(s.active.is_none());
    assert_eq!(s.treasury.wins(), wins + 1);
    assert_eq!(s.trails.company.workshop.alloy, 1);
    assert_eq!(reports(&s)[0]["escort_failed"], true);
}
