use super::{Action::*, *};
use crate::{campaign::Command, chapters::Stage, elapsed::LIMIT_SECS, roster::company::Change};
use std::num::NonZeroU128;

mod orders;
mod works;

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

fn producers() -> State {
    let s = step(&joined(), 100, Assign(0, id(2)));
    step(&s, 100, Assign(1, id(3)))
}

#[test]
fn улучшение_должно_списать_оба_материала_из_добычи_на_момент_заказа() {
    let s = producers();
    assert_eq!(s.land_views(130).map(|p| p.stock), [6, 4, 0, 0, 0, 0]);
    let paid = step(&s, 130, Action::Upgrade(0));
    assert_eq!(paid.land_views(130).map(|p| p.stock), [0; 6]);
    assert_eq!(paid.treasury, s.treasury);
}

#[test]
fn нехватка_камня_не_должна_привести_к_частичной_оплате() {
    let s = step(&joined(), 100, Assign(0, id(2)));
    let s = step(&s, 160, Settle);
    assert!(!s.land_views(160)[0].can_upgrade);
    assert!(s.apply_land(s.revision, 160, Action::Upgrade(0)).is_err());
    assert_eq!(s.land_views(160)[0].stock, 12);
}

#[test]
fn повтор_не_должен_списать_материалы_даже_при_достаточном_запасе() {
    let s = producers();
    let paid = step(&s, 160, Action::Upgrade(0));
    assert_eq!(
        paid.apply_land(s.revision, 160, Action::Upgrade(0)),
        Err(Error::StaleRevision)
    );
    for t in [160, 190, 250] {
        assert!(
            paid.apply_land(paid.revision, t, Action::Upgrade(0))
                .is_err()
        );
    }
}

#[test]
fn улучшение_должно_разделить_минуту_на_две_ставки() {
    let s = step(&producers(), 130, Action::Upgrade(0));
    let before = s.land_views(159)[0];
    assert_eq!(
        (before.remaining_secs, before.rate, before.stock),
        (1, 12, 5)
    );
    let at = s.land_views(160)[0];
    assert_eq!(
        (at.remaining_secs, at.rate, at.stock, at.level),
        (0, 18, 6, 1)
    );
    let done = step(&s, 190, Settle);
    assert_eq!(done.land_views(190)[0].stock, 15);
    assert_eq!(done.land_views(120)[0].stock, 15);
    let mut parts = s;
    for t in 131..=190 {
        parts = step(&parts, t, Settle);
    }
    assert_eq!(parts.trails.lands, done.trails.lands);
}

#[test]
fn два_заказа_должны_завершиться_на_одной_границе() {
    let s = step(&producers(), 160, Action::Upgrade(0));
    let s = step(&s, 160, Action::Upgrade(1));
    let s = step(&s, 220, Settle);
    assert_eq!(s.land_views(220).map(|p| p.stock), [15, 10, 0, 0, 0, 0]);
}

#[test]
fn местное_улучшение_должно_расходовать_свой_ресурс_и_увеличить_ставку() {
    for (i, key, price, rate) in [
        (2, "wheat", 5, 15),
        (3, "marble", 3, 9),
        (4, "silver_ore", 2, 6),
        (5, "gold_ore", 1, 3),
    ] {
        let s = step(&joined(), 100, Assign(i, id(2)));
        let p = s.land_views(130)[i];
        assert_eq!(
            (p.key, p.stock, p.cost[i], p.can_upgrade),
            (key, price, price, true)
        );
        let s = step(&s, 130, Action::Upgrade(i));
        assert_eq!(s.land_views(130).map(|p| p.stock), [0; 6]);
        let s = step(&s, 220, Settle);
        assert_eq!(s.land_views(220)[i].stock, price + rate);
    }
}

#[test]
fn без_караула_стройка_должна_закончиться_без_добычи() {
    let s = step(&joined(), 100, Assign(2, id(2)));
    let s = step(&s, 130, Recall(2));
    let s = step(&s, 130, Action::Upgrade(2));
    let s = step(&s, 160, Settle);
    let plot = s.land_views(110)[2];
    assert_eq!((plot.stock, plot.rate, plot.level), (0, 0, 1));
    assert_eq!(s.apply_land(s.revision, 160, Settle), Ok(None));
    let s = step(&s, 200, Assign(2, id(3)));
    assert_eq!(s.land_views(260)[2].stock, 15);
}

#[test]
fn длительный_перерыв_должен_применить_старую_ставку_к_началу_лимита() {
    let s = step(&producers(), 130, Action::Upgrade(0));
    let s = step(&s, 130 + LIMIT_SECS * 2, Settle);
    let expected = 6 + (LIMIT_SECS - 30) * 18 / 60;
    assert_eq!(s.land_views(130 + LIMIT_SECS * 2)[0].stock, expected);
    assert_eq!(s.land_views(190 + LIMIT_SECS * 2)[0].stock, expected + 18);
}

#[test]
fn непредставимый_срок_должен_отклонить_заказ() {
    let s = producers();
    assert!(!s.land_views(u64::MAX)[0].can_upgrade);
    assert_eq!(
        s.apply_land(s.revision, u64::MAX, Action::Upgrade(0)),
        Err(Error::Overflow)
    );
}

#[test]
fn последняя_ревизия_не_должна_разрешать_оплату() {
    let mut s = producers();
    s.revision = u64::MAX;
    assert_eq!(
        s.apply_land(s.revision, 130, Action::Upgrade(0)),
        Err(Error::Overflow)
    );
}
