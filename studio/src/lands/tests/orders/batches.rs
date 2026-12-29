use super::*;

fn batch(index: usize, count: u8) -> Action {
    FulfillBatch { index, count }
}

#[test]
fn за_восемь_часов_каждая_пара_должна_дать_96_комплектов_за_одну_запись() {
    let base = with_forge(&estate());
    let end = 150 + LIMIT_SECS;
    for (i, a, b) in [(0, 0, 1), (1, 0, 2), (2, 3, 4), (3, 3, 5)] {
        let s = pair(&base, 150, a, b);
        assert_eq!(s.guild_orders(end - 1)[i].max_count, 95);
        assert_eq!(s.guild_orders(end)[i].max_count, 96);
        let paid = step(&s, end, batch(i, 96));
        assert_eq!(paid.revision, s.revision + 1);
        assert_eq!(paid.trails.lands.order_commands, Some(1));
        assert_eq!(paid.guild_orders(end)[i].completed, 96);
        assert_eq!(paid.land_views(end).map(|p| p.stock), [0; 6]);
        let before = s.treasury.balance();
        let after = paid.treasury.balance();
        assert_eq!(
            (after.gold - before.gold, after.metal - before.metal),
            if i == 0 { (0, 96) } else { (576, 0) }
        );
        assert_eq!(paid.treasury.wins(), s.treasury.wins());
    }
}

#[test]
fn партия_должна_сохранить_доли_и_остатки_как_одиночные_сдачи() {
    let s = pair(&estate(), 150, 0, 2);
    let first = step(&s, 1053, Fulfill(1));
    let together = step(&first, 1053, batch(1, 2));
    let singles = step(&step(&first, 1053, Fulfill(1)), 1053, Fulfill(1));
    assert_eq!(together.treasury, singles.treasury);
    assert_eq!(together.land_views(1054), singles.land_views(1054));
    assert_eq!(singles.trails.lands.order_commands, None);
    assert_eq!(together.trails.lands.order_commands, Some(2));
    let next = step(&together, 1350, Fulfill(1));
    assert_eq!(next.trails.lands.order_commands, Some(3));
    assert_eq!(next.trails.lands.completed[1], 4);
}

#[test]
fn при_избытке_партия_не_должна_превышать_96_комплектов() {
    let s = pair(&estate(), 150, 3, 4);
    let s = step(&s, 150 + LIMIT_SECS, Settle);
    let now = 150 + 2 * LIMIT_SECS;
    assert_eq!(s.guild_orders(now)[2].max_count, 96);
    for count in [0, 1, 97, u8::MAX] {
        assert!(s.apply_land(s.revision, now, batch(2, count)).is_err());
    }
    let paid = step(&s, now, batch(2, 96));
    assert_eq!(paid.guild_orders(now)[2].max_count, 96);
    assert_eq!(
        paid.apply_land(s.revision, now, batch(2, 96)),
        Err(Error::StaleRevision)
    );
}

#[test]
fn при_нехватке_одного_материала_партия_не_должна_уменьшаться_автоматически() {
    let s = pair(&estate(), 150, 3, 4);
    let s = step(&s, 749, Recall(4));
    assert_eq!(s.guild_orders(1050)[2].max_count, 1);
    assert!(s.apply_land(s.revision, 1050, batch(2, 2)).is_err());
    assert_eq!(step(&s, 1050, Fulfill(2)).land_views(1050)[4].stock, 29);
}

#[test]
fn предел_казны_должен_ограничить_партию_до_подтверждения() {
    let mut s = pair(&with_forge(&estate()), 150, 0, 1);
    let mut balance = s.treasury.balance();
    balance.metal = u64::MAX - 2;
    s.treasury = Treasury::from_validated(balance, s.treasury.wins());
    assert_eq!(s.guild_orders(1050)[0].max_count, 2);
    assert!(s.apply_land(s.revision, 1050, batch(0, 3)).is_err());
    let paid = step(&s, 1050, batch(0, 2));
    assert_eq!(paid.treasury.balance().metal, u64::MAX);
    assert_eq!(paid.guild_orders(1050)[0].max_count, 0);
}

#[test]
fn партия_не_должна_обходить_условия_кузницы() {
    let s = pair(&estate(), 150, 0, 1);
    assert_eq!(s.guild_orders(750)[0].max_count, 0);
    assert!(s.apply_land(s.revision, 750, batch(0, 2)).is_err());
}

#[test]
fn партия_должна_оставить_место_для_итогов_вылазки() {
    let s = pair(&estate(), 150, 3, 5);
    let mut s = s.apply(s.revision, Command::Begin).unwrap().unwrap();
    s.revision = u64::MAX - s.active.unwrap().remaining_writes().unwrap();
    assert_eq!(s.guild_orders(750)[3].max_count, 0);
    assert_eq!(
        s.apply_land(s.revision, 750, batch(3, 2)),
        Err(Error::Overflow)
    );
}

#[test]
fn разделённые_рецепты_должны_требовать_отдельных_команд() {
    let s = pair(&estate(), 150, 3, 4);
    let s = step(&s, 750, batch(2, 2));
    let s = step(&s, 750, Recall(4));
    let s = step(&s, 750, Assign(5, id(3)));
    let mut s = step(&s, 1350, batch(3, 2));
    s.trails.lands.order_commands = Some(1);
    assert!(s.validate().is_err());
}
