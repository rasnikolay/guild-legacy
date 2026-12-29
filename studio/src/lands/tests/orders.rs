use super::*;
use crate::treasury::{Amount, Treasury};
use crate::{
    campaign::{mission::Mission, series::Halt},
    drops::atlas_data::Departure,
    skills::focus::Research,
};

mod batches;

fn pair(s: &State, now: u64, a: usize, b: usize) -> State {
    let s = step(s, now, Assign(a, id(2)));
    step(&s, now, Assign(b, id(3)))
}

// Два спутника по очереди улучшают все участки. В момент 150 запас пуст.
fn estate() -> State {
    let mut s = joined();
    for (a, b, start, end) in [(0, 1, 0, 60), (2, 3, 60, 90), (4, 5, 90, 120)] {
        s = pair(&s, start, a, b);
        for i in [a, b] {
            s = step(&s, end, Upgrade(i));
            s = step(&s, end, Recall(i));
        }
    }
    step(&s, 150, Settle)
}

fn with_forge(s: &State) -> State {
    let mut s = s.apply(s.revision, Command::Begin).unwrap().unwrap();
    while let Some(point) = s.active {
        let command = Command::Finish {
            point,
            won: true,
            steps: 50,
        };
        s = s.apply(s.revision, command).unwrap().unwrap();
    }
    s
}

#[test]
fn два_караула_должны_собрать_каждый_заказ_за_пять_минут() {
    let base = with_forge(&estate());
    for (i, a, b) in [(0, 0, 1), (1, 0, 2), (2, 3, 4), (3, 3, 5)] {
        let s = pair(&base, 150, a, b);
        assert!(!s.guild_orders(449)[i].can_fulfill);
        assert!(s.apply_land(s.revision, 449, Fulfill(i)).is_err());
        let view = s.guild_orders(450)[i];
        assert!(view.can_fulfill && view.reason.is_empty());
        assert_eq!(view.cost, s.land_views(450).map(|p| p.stock));
        let paid = step(&s, 450, Fulfill(i));
        assert_eq!(paid.land_views(450).map(|p| p.stock), [0; 6]);
        assert_eq!(paid.guild_orders(450)[i].completed, 1);
        let before = s.treasury.balance();
        let after = paid.treasury.balance();
        assert_eq!(
            (after.gold - before.gold, after.metal - before.metal),
            if i == 0 { (0, 1) } else { (6, 0) }
        );
        assert_eq!(paid.treasury.wins(), s.treasury.wins());
    }
}

#[test]
fn сдача_должна_дождаться_только_двух_нужных_улучшений() {
    let s = pair(&joined(), 0, 3, 4);
    let s = step(&s, 480, Upgrade(3));
    let s = step(&s, 481, Upgrade(4));
    let order = s.guild_orders(510)[2];
    assert_eq!(order.deficit, [0; 6]);
    assert!(!order.can_fulfill && !order.reason.is_empty());
    assert!(s.apply_land(s.revision, 510, Fulfill(2)).is_err());
    let paid = step(&s, 511, Fulfill(2));
    assert_eq!(paid.treasury.balance(), Amount { gold: 6, metal: 0 });
    assert!(!paid.treasury.progress().forge_unlocked());
}

#[test]
fn один_страж_должен_последовательно_собрать_комплект() {
    let s = step(&estate(), 150, Assign(3, id(2)));
    let s = step(&s, 450, Recall(3));
    let s = step(&s, 450, Assign(4, id(2)));
    assert_eq!(s.guild_orders(450)[2].deficit, [0, 0, 0, 0, 30, 0]);
    let paid = step(&s, 750, Fulfill(2));
    assert_eq!(paid.land_views(750).map(|p| p.stock), [0; 6]);
}

#[test]
fn счётчик_не_должен_подтверждать_сдачу_во_время_стройки() {
    let s = pair(&joined(), 0, 3, 4);
    let s = step(&s, 480, Upgrade(3));
    let mut s = step(&s, 480, Upgrade(4));
    assert_eq!(s.guild_orders(480)[2].deficit, [0; 6]);
    s.trails.lands.completed[2] = 1;
    assert!(s.validate().is_err());
}

#[test]
fn заказ_металла_не_должен_открывать_кузницу() {
    let s = pair(&estate(), 150, 0, 1);
    let order = s.guild_orders(450)[0];
    assert_eq!(order.deficit, [0; 6]);
    assert!(!order.can_fulfill && order.reason.contains("кузниц"));
    assert!(s.apply_land(s.revision, 450, Fulfill(0)).is_err());
    let mut invalid = step(&s, 450, Settle);
    invalid.trails.lands.completed[0] = 1;
    assert!(invalid.validate().is_err());
}

#[test]
fn возврат_должен_дать_три_или_двенадцать_ручных_сдач_без_автовыплаты() {
    for (minutes, count) in [(15, 3), (60, 12)] {
        let s = pair(&estate(), 150, 0, 2);
        let now = 150 + minutes * 60;
        let mut current = step(&s, now, Settle);
        assert_eq!(current.treasury, s.treasury);
        for _ in 0..count {
            current = step(&current, now, Fulfill(1));
        }
        assert_eq!(current.treasury.balance().gold, 6 * count);
        assert_eq!(current.guild_orders(now)[1].completed, count);
        assert!(
            current
                .apply_land(current.revision, now, Fulfill(1))
                .is_err()
        );
    }
}

#[test]
fn повтор_старой_ревизии_не_должен_потратить_второй_комплект() {
    let s = pair(&estate(), 150, 3, 5);
    let paid = step(&s, 750, Fulfill(3));
    assert!(paid.guild_orders(750)[3].can_fulfill);
    assert_eq!(
        paid.apply_land(s.revision, 750, Fulfill(3)),
        Err(Error::StaleRevision)
    );
}

#[test]
fn простой_после_отзыва_не_должен_восполнить_дефицит() {
    let s = pair(&estate(), 150, 3, 4);
    let s = step(&s, 449, Recall(4));
    let order = s.guild_orders(4050)[2];
    assert_eq!(order.deficit, [0, 0, 0, 0, 1, 0]);
    assert!(s.apply_land(s.revision, 4050, Fulfill(2)).is_err());
}

#[test]
fn сдача_не_должна_повторно_зачесть_излишек_после_лимита_и_отката_часов() {
    let s = pair(&estate(), 150, 3, 5);
    let now = 150 + 2 * LIMIT_SECS;
    let paid = step(&s, now, Fulfill(3));
    let expected = [
        0,
        0,
        0,
        9 * (LIMIT_SECS / 60 - 5),
        0,
        3 * (LIMIT_SECS / 60 - 5),
    ];
    for at in [now, 150, now] {
        assert_eq!(paid.land_views(at).map(|p| p.stock), expected);
        assert_eq!(paid.apply_land(paid.revision, at, Settle), Ok(None));
    }
}

#[test]
fn общая_цена_двух_заказов_не_должна_превысить_запас_мрамора() {
    let s = pair(&estate(), 150, 3, 4);
    let s = step(&s, 450, Recall(3));
    let s = step(&s, 450, Assign(5, id(2)));
    let paid = step(&s, 750, Fulfill(2));
    assert_eq!(paid.guild_orders(750)[3].deficit, [0, 0, 0, 45, 0, 0]);
    assert!(paid.apply_land(paid.revision, 750, Fulfill(3)).is_err());
    let mut invalid = paid;
    invalid.trails.lands.completed[3] = 1;
    assert!(invalid.validate().is_err());
}

#[test]
fn улучшение_должно_учесть_ранее_потраченную_древесину() {
    let s = pair(&joined(), 0, 0, 1);
    let s = step(&s, 60, Upgrade(0));
    let s = step(&s, 60, Recall(1));
    let s = step(&s, 60, Assign(2, id(3)));
    let s = step(&s, 60, Recall(0));
    let s = step(&s, 90, Upgrade(2));
    let s = step(&s, 120, Assign(0, id(2)));
    let paid = step(&s, 400, Fulfill(1));
    assert!(!paid.land_views(400)[1].can_upgrade);
    assert!(paid.apply_land(paid.revision, 400, Upgrade(1)).is_err());
    assert!(paid.land_views(420)[1].can_upgrade);
    step(&paid, 420, Upgrade(1));
}

#[test]
fn золото_заказов_должно_оплачивать_обучение_без_побед() {
    let mut s = pair(&estate(), 150, 0, 2);
    for _ in 0..3 {
        s = step(&s, 1050, Fulfill(1));
    }
    s.train_road(0).unwrap();
    s.finish_road_change().unwrap();
    assert_eq!(s.treasury.balance(), Amount::default());
}

#[test]
fn переполнение_казны_не_должно_списать_ресурсы() {
    let mut s = pair(&with_forge(&estate()), 150, 0, 1);
    let mut balance = s.treasury.balance();
    balance.metal = u64::MAX;
    s.treasury = Treasury::from_validated(balance, s.treasury.wins());
    assert!(!s.guild_orders(450)[0].can_fulfill);
    assert_eq!(
        s.apply_land(s.revision, 450, Fulfill(0)),
        Err(Error::Overflow)
    );
}

#[test]
fn оплата_должна_остановить_повторы_при_достижении_цели() {
    let mut s = pair(&with_forge(&estate()), 150, 3, 5);
    s.treasury = s.treasury.pay(Amount { gold: 5, metal: 0 }).unwrap();
    let route = Departure {
        key: s.trails.last_key().unwrap(),
        completed: 1,
        goal: None,
    };
    let cmd = Command::Dispatch(
        Mission::new(route).unwrap(),
        [Some(FOUNDER), None, None, None, None],
    );
    let mut s = s.apply(s.revision, cmd).unwrap().unwrap();
    s.enable_series(None).unwrap();
    let attempt = s.active.unwrap().attempt;
    let goal = Research::Training;
    assert!(!goal.status(&s).funded);
    s.trails
        .company
        .series
        .orders
        .get_mut(&attempt)
        .unwrap()
        .until_focus = Some(goal);
    let paid = step(&s, 450, Fulfill(3));
    assert_eq!(
        paid.trails.company.series.orders[&attempt].halt,
        Some(Halt::Funded)
    );
}
