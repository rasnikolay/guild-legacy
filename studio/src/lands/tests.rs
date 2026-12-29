use super::{Action::*, *};
use crate::{campaign::Command, chapters::Stage, elapsed::LIMIT_SECS, roster::company::Change};
use std::num::NonZeroU128;

fn id(n: u64) -> HeroId {
    HeroId::new(n).unwrap()
}
fn joined() -> State {
    let mut s = State::new(NonZeroU128::MIN, "test", "А", "Б").unwrap();
    for n in [2, 3] {
        s = s
            .apply(s.revision, Command::Company(Change::Join(id(n))))
            .unwrap()
            .unwrap();
    }
    s
}
fn step(s: &State, now: u64, action: Action) -> State {
    s.apply_land(s.revision, now, action).unwrap().unwrap()
}
fn depart() -> Command {
    Command::SendParty(0, [Some(id(2)), None, None, None, None])
}

#[test]
fn новая_кампания_не_должна_получать_земли_за_вход() {
    let s = joined();
    assert!(s.land_views(999).iter().all(|p| !p.owned && p.stock == 0));
    assert_eq!(s.apply_land(s.revision, 999, Settle), Ok(None));
}

#[test]
fn назначение_должно_требовать_свободного_спутника() {
    let s = step(&joined(), 100, Assign(0, id(2)));
    for hero in [FOUNDER, id(2), id(99)] {
        assert!(s.apply_land(s.revision, 110, Assign(1, hero)).is_err());
    }
}

#[test]
fn смена_должна_сохранить_доли_и_одну_ставку() {
    let mut s = step(&joined(), 100, Assign(0, id(2)));
    for t in 101..=160 {
        s = step(&s, t, Assign(0, id(2 + t % 2)));
    }
    assert_eq!(s.land_views(160)[0].stock, 12);
    assert!(!s.locks().unwrap().busy().heroes.contains(&id(3)));
}

#[test]
fn отзыв_должен_сохранить_землю_и_добычу_без_начислений_за_простой() {
    let s = step(&joined(), 100, Assign(1, id(2)));
    let s = step(&s, 111, Recall(1));
    let p = s.land_views(500)[1];
    assert_eq!((p.owned, p.guard, p.rate, p.stock), (true, None, 0, 1));
    let s = step(&s, 500, Assign(1, id(3)));
    assert_eq!(s.land_views(504)[1].stock, 2);
}

#[test]
fn откат_часов_не_должен_повторить_зачтённое_после_смены() {
    let s = step(&joined(), 100, Assign(0, id(2)));
    let s = step(&s, 160, Settle);
    let s = step(&s, 90, Assign(0, id(3)));
    for t in [90, 150, 160] {
        assert_eq!(s.land_views(t)[0].stock, 12);
        assert_eq!(s.apply_land(s.revision, t, Settle), Ok(None));
    }
    assert_eq!(s.land_views(165)[0].stock, 13);
}

#[test]
fn скачок_часов_должен_учесть_не_больше_лимита_один_раз() {
    let s = step(&joined(), 0, Assign(0, id(2)));
    let s = step(&s, u64::MAX, Settle);
    assert_eq!(s.land_views(u64::MAX)[0].stock, LIMIT_SECS * 12 / 60);
    assert_eq!(s.apply_land(s.revision, u64::MAX, Settle), Ok(None));
}

#[test]
fn караул_должен_исключать_поход_до_отзыва() {
    let s = step(&joined(), 100, Assign(0, id(2)));
    assert!(s.apply(s.revision, depart()).is_err());
    let s = step(&s, 101, Recall(0));
    assert!(s.apply(s.revision, depart()).unwrap().is_some());
}

#[test]
fn участник_похода_не_должен_встать_в_караул() {
    let s = joined();
    let s = s.apply(s.revision, depart()).unwrap().unwrap();
    assert!(s.apply_land(s.revision, 100, Assign(0, id(2))).is_err());
    let guarded = step(&s, 100, Assign(0, id(3)));
    assert_eq!(guarded.active, s.active);
}

#[test]
fn караул_должен_оставить_основателю_одиночную_главу() {
    let mut s = step(&joined(), 100, Assign(0, id(2)));
    s.earn_road(Stage::new(1).unwrap()).unwrap();
    s.finish_road_change().unwrap();
    assert_eq!(s.trails.chapters.cleared(), 1);
    assert_eq!(s.land_views(160)[0].stock, 12);
}

#[test]
fn назначение_должно_освободить_место_в_линии() {
    let mut s = joined();
    for n in 1..=120 {
        s.earn_road(Stage::new(n).unwrap()).unwrap();
        if n % 40 == 0 {
            s.trails.chapters.advance().unwrap();
        }
    }
    s.trails.chapters.line = vec![id(2), FOUNDER];
    s.finish_road_change().unwrap();
    let s = step(&s, 100, Assign(0, id(2)));
    assert_eq!(s.trails.chapters.line, [FOUNDER]);
    assert!(s.road_formation(Stage::new(121).unwrap()).is_ok());
}
