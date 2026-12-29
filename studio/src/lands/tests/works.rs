use super::*;

fn pair() -> State {
    let s = step(&joined(), 0, Assign(0, id(2)));
    step(&s, 0, Assign(1, id(3)))
}

fn improved() -> State {
    let s = step(&pair(), 30, Upgrade(0));
    step(&s, 60, Upgrade(1))
}

fn unlocked() -> State {
    let mut s = improved();
    s = s.apply(s.revision, Command::Begin).unwrap().unwrap();
    while let Some(point) = s.active {
        s = s
            .apply(
                s.revision,
                Command::Finish {
                    point,
                    won: true,
                    steps: 50,
                },
            )
            .unwrap()
            .unwrap();
    }
    s
}

fn stock(s: &State, t: u64) -> [u64; 2] {
    let p = s.land_views(t);
    [p[0].stock, p[1].stock]
}

#[test]
fn двор_должен_дождаться_готовности_обоих_улучшений() {
    let s = step(&pair(), 150, Upgrade(0));
    let s = step(&s, 150, Upgrade(1));
    for (i, p) in s.yard_works(179).into_iter().enumerate() {
        assert_eq!(p.deficit, [0; 6]);
        assert!(!p.can_build);
        assert!(s.apply_land(s.revision, 179, Build(i)).is_err());
        assert!(s.yard_works(180)[i].can_build);
    }
}

#[test]
fn цена_и_нехватка_должны_совпасть_с_фактической_оплатой() {
    let s = improved();
    for (i, view) in s.yard_works(129).into_iter().enumerate() {
        assert_eq!(view.cost, [18, 12, 0, 0, 0, 0]);
        assert_eq!(view.deficit, [0, 1, 0, 0, 0, 0]);
        assert!(!view.can_build);
        assert!(s.apply_land(s.revision, 129, Build(i)).is_err());
        assert_eq!(stock(&s, 130), [21, 12]);
        let paid = step(&s, 130, Build(i));
        assert_eq!(stock(&paid, 130), [3, 0]);
        assert_eq!(paid.treasury, s.treasury);
        assert_eq!(paid.revision, s.revision + 1);
        assert_eq!(
            paid.apply_land(s.revision, 130, Build(i)),
            Err(Error::StaleRevision)
        );
    }
}

#[test]
fn стройка_должна_занять_общую_очередь_до_последней_секунды() {
    for (i, duration) in [30, 35].into_iter().enumerate() {
        let s = step(&improved(), 300, Build(i));
        let end = 300 + duration;
        let before = s.yard_works(end - 1);
        assert_eq!(before[i].remaining_secs, 1);
        assert!(!before[1 - i].can_build);
        assert!(s.apply_land(s.revision, end - 1, Build(1 - i)).is_err());
        let next = step(&s, end, Build(1 - i));
        assert!(next.yard_works(end)[i].built);
        assert!(next.apply_land(next.revision, 900, Build(i)).is_err());
    }
}

#[test]
fn помощь_должна_снять_ровно_секунду_без_повтора_и_перехода_на_другую_стройку() {
    let s = step(&improved(), 300, Build(0));
    assert!(s.apply_land(s.revision, 300, Assist(1)).is_err());
    let first = step(&s, 300, Assist(0));
    assert_eq!(first.yard_works(300)[0].remaining_secs, 29);
    assert_eq!(
        first.apply_land(s.revision, 300, Assist(0)),
        Err(Error::StaleRevision)
    );
    let end = step(&first, 328, Assist(0));
    assert!(end.yard_works(328)[0].built);
    assert_eq!(stock(&s, 328), stock(&end, 328));
    assert!(end.apply_land(end.revision, 328, Assist(0)).is_err());
    let other = step(&end, 328, Build(1));
    assert!(other.apply_land(other.revision, 328, Assist(0)).is_err());
    assert_eq!(other.yard_works(328)[1].remaining_secs, 35);
}

#[test]
fn отдельные_нажатия_должны_позволять_закончить_обе_работы_сразу() {
    let mut s = improved();
    for (i, duration) in [30, 35].into_iter().enumerate() {
        s = step(&s, 300, Build(i));
        for remaining in (1..=duration).rev() {
            assert_eq!(s.yard_works(300)[i].remaining_secs, remaining);
            s = step(&s, 300, Assist(i));
        }
        assert!(s.yard_works(300)[i].built);
        assert!(!s.yard_works(300)[i].can_assist);
    }
    assert_eq!(s.yard_works(300).map(|w| w.rate), [24, 16]);
}

#[test]
fn ставка_должна_смениться_в_момент_готовности_с_сохранением_долей() {
    for (i, end, rate, after) in [(0, 160, 18, 24), (1, 165, 12, 16)] {
        let s = step(&improved(), 130, Build(i));
        let before = s.yard_works(end - 1)[i];
        assert_eq!((before.rate, before.future_rate), (rate, after));
        assert_eq!(s.land_views(end - 1)[i].rate, rate);
        assert_eq!(s.land_views(end)[i].rate, after);
        let ready = s.yard_works(end)[i];
        assert_eq!((ready.rate, ready.future_rate), (after, after));
        assert_eq!(stock(&s, end)[i], [12, 7][i]);
        assert_eq!(stock(&s, end + 60)[i], [36, 23][i]);
        let mut split = s.clone();
        for t in 131..=end + 60 {
            split = step(&split, t, Settle);
        }
        assert_eq!(split.trails.lands, step(&s, end + 60, Settle).trails.lands);
        assert_eq!(stock(&s, end + [3, 4][i])[i], [13, 8][i]);
    }
}

#[test]
fn без_караула_стройка_должна_закончиться_один_раз_без_дохода() {
    let s = step(&step(&improved(), 130, Recall(0)), 130, Recall(1));
    let paid = step(&s, 130, Build(1));
    let row = paid.yard_works(150)[1];
    assert_eq!((row.rate, row.future_rate, row.bonus_rate), (0, 0, 4));
    let end = step(&paid, 165, Settle);
    assert!(end.yard_works(140)[1].built);
    assert_eq!(end.apply_land(end.revision, 900, Settle), Ok(None));
    let resumed = step(&end, 900, Assign(1, id(2)));
    assert_eq!(stock(&resumed, 900), [3, 0]);
    assert_eq!(stock(&resumed, 960), [3, 16]);
}

#[test]
fn лимит_должен_включать_время_до_готовности_и_отбрасывать_избыток() {
    let paid = step(&improved(), 130, Build(0));
    let exact = 130 + LIMIT_SECS;
    let late = step(&paid, exact + 3600, Settle);
    assert_eq!(stock(&late, exact), [11520, 5760]);
    assert_eq!(stock(&paid, exact), stock(&late, exact + 3600));
    assert_eq!(
        late.trails.lands.works[0].unwrap().guarded_secs,
        LIMIT_SECS - 30
    );
    assert_eq!(late.apply_land(late.revision, exact, Settle), Ok(None));
    assert_eq!(stock(&late, exact + 3660), [11544, 5772]);
}

#[test]
fn обе_постройки_должны_оставить_предел_партии_и_точную_цену_укрепления() {
    let s = unlocked();
    assert_eq!(s.guild_orders(900)[0].max_count, 2);
    let s = step(&step(&s, 130, Build(0)), 190, Build(1));
    assert_eq!(s.guild_orders(900)[0].max_count, 3);
    assert_eq!(stock(&s, 900), [290, 187]);
    let first = step(
        &s,
        LIMIT_SECS,
        FulfillBatch {
            index: 0,
            count: 96,
        },
    );
    assert_eq!(first.guild_orders(LIMIT_SECS)[0].max_count, 31);
    let end = step(
        &first,
        LIMIT_SECS,
        FulfillBatch {
            index: 0,
            count: 31,
        },
    );
    assert_eq!(stock(&end, LIMIT_SECS), [20, 7]);
    assert_eq!(
        end.treasury.balance().metal,
        s.treasury.balance().metal + 127
    );
    assert_eq!(end.trails.lands.order_commands, Some(2));
}

#[test]
fn стройка_не_должна_открыть_кузницу() {
    let s = step(&step(&improved(), 130, Build(1)), 184, Build(0));
    assert_eq!(stock(&s, 900), [284, 191]);
    assert!(!s.guild_orders(900)[0].can_fulfill);
    assert!(s.apply_land(s.revision, 900, Fulfill(0)).is_err());
}

#[test]
fn оплаченные_заказы_должны_уменьшать_запас_для_построек() {
    let s = step(&unlocked(), 670, FulfillBatch { index: 0, count: 2 });
    assert_eq!(stock(&s, 670), [3, 0]);
    assert!(!s.yard_works(729)[0].can_build);
    assert!(s.apply_land(s.revision, 729, Build(0)).is_err());
    let paid = step(&s, 730, Build(0));
    assert_eq!(stock(&paid, 730), [3, 0]);
}

#[test]
fn неверный_индекс_должен_отклоняться_без_записи() {
    let s = improved();
    for cmd in [Build(2), Assist(usize::MAX)] {
        assert!(s.apply_land(s.revision, 300, cmd).is_err());
    }
}

#[test]
fn границы_шкалы_и_записей_должны_исключать_недоступную_стройку() {
    let mut s = improved();
    assert!(!s.yard_works(u64::MAX - 29)[0].can_build);
    assert!(s.apply_land(s.revision, u64::MAX - 29, Build(0)).is_err());
    let end = step(&s, u64::MAX - 30, Build(0));
    assert!(end.yard_works(u64::MAX)[0].built);
    s.revision = u64::MAX;
    assert!(!s.yard_works(130)[0].can_build);
    assert_eq!(
        s.apply_land(s.revision, 130, Build(0)),
        Err(Error::Overflow)
    );
}

#[test]
fn будущая_добыча_не_должна_оправдывать_старую_оплату() {
    let mut s = step(&step(&improved(), 130, Build(0)), 900, Settle);
    let w = s.trails.lands.works[0].as_mut().unwrap();
    w.ordered_at = 129;
    w.guarded_secs += 1;
    assert!(s.validate().is_err());
}

#[test]
fn при_чтении_нельзя_подменять_время_караула_после_готовности() {
    let s = step(&step(&improved(), 130, Build(0)), 200, Settle);
    for secs in [39, 41, u64::MAX] {
        let mut bad = s.clone();
        bad.trails.lands.works[0].as_mut().unwrap().guarded_secs = secs;
        assert!(bad.validate().is_err());
    }
}

#[test]
fn перекрывающиеся_заказы_должны_отклоняться_при_чтении() {
    let mut s = step(&step(&improved(), 300, Build(0)), 330, Build(1));
    s.trails.lands.works[1].as_mut().unwrap().ordered_at = 329;
    assert!(s.validate().is_err());
}

#[test]
fn лишние_ускорения_должны_отклоняться_при_чтении() {
    let mut s = step(&improved(), 130, Build(0));
    s.trails.lands.works[0].as_mut().unwrap().assists = 31;
    s.revision = 100;
    assert!(s.validate().is_err());
}
