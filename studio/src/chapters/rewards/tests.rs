use super::*;
use crate::{
    campaign::{FOUNDER, State},
    chapters::{END, LENGTH},
    ids::ItemId,
};

fn initial() -> State {
    State::new(
        NonZeroU128::new(135).unwrap(),
        "r02",
        "Гильдия",
        "Основатель",
    )
    .unwrap()
}

#[test]
fn первая_победа_должна_дать_по_одной_сильной_вещи_на_всех_рубежах() {
    let mut state = initial();
    let mut unique = Vec::new();
    for n in 1..=END {
        let stage = Stage::new(n).unwrap();
        let reward = state.earn_road_with_loot(stage).unwrap();
        assert_eq!((reward.gold, reward.xp), stage.prize(true));
        assert_eq!(reward.win, 1);
        if n % 10 == 0 {
            let rows = table(stage);
            assert_eq!(rows.map(|r| r.first_pct), [100, 0, 0]);
            assert_eq!(rows.map(|r| r.repeat_pct), [15, 30, 20]);
            let [main, spare, _] = rows.map(|r| r.spec);
            assert_eq!(main.def, spare.def);
            assert!(main.base > spare.base);
            assert!(!unique.contains(&main));
            unique.push(main);
            assert_eq!(reward.items.len(), 1);
            let item = reward.items[0];
            assert_eq!(item.spec, main);
            assert_eq!(state.inventory.item(item.id).unwrap().issued(), item);
        } else {
            assert!(reward.items.is_empty());
            assert!(stage.drops().all(|row| row.first_pct == 0));
        }
        if n % u16::from(LENGTH) == 0 && n < END {
            state.trails.chapters.advance().unwrap();
        }
    }
    state.finish_road_change().unwrap();
    assert_eq!(state.inventory.storage().len(), 20);
    assert_eq!(state.treasury.wins(), 0);
    assert_eq!(
        state.treasury.balance().metal,
        initial().treasury.balance().metal
    );
}

#[test]
fn каждая_строка_повтора_должна_подходить_для_выдачи() {
    let mut bag = Inventory::new(FOUNDER);
    for n in 1..=END {
        for row in Stage::new(n).unwrap().drops() {
            let item = bag.issue_from(row.spec, row.source).unwrap();
            assert_eq!((item.spec, item.source), (row.spec, row.source));
        }
    }
}

#[test]
fn перестановка_и_изменение_шанса_соседа_не_должны_менять_бросок() {
    let stage = Stage::new(10).unwrap();
    let campaign = initial().campaign;
    let rows = table(stage);
    let mut seen = std::collections::BTreeSet::new();
    for win in 2..=1025 {
        let roll = |r: Drop| r.awarded(campaign, stage, win);
        let drawn = rows.map(roll);
        seen.insert(drawn);
        let [a, b, mut c] = rows;
        c.repeat_pct = 0;
        assert_eq!([c, a, b].map(roll), [false, drawn[0], drawn[1]]);
    }
    assert_eq!(seen.len(), 8);
}

#[test]
fn бросок_должен_учитывать_обе_половины_номера_кампании_и_сквозной_этап() {
    let results = |campaign, n| {
        let stage = Stage::new(n).unwrap();
        (2..=32)
            .map(|w| table(stage).map(|r| r.awarded(campaign, stage, w)))
            .collect::<Vec<_>>()
    };
    let a = results(NonZeroU128::MIN, 10);
    assert_ne!(a, results(NonZeroU128::MIN, 50));
    for id in [2, (1 << 64) + 1] {
        assert_ne!(a, results(NonZeroU128::new(id).unwrap(), 10));
    }
}

#[test]
fn нехватка_номеров_на_три_вещи_не_должна_частично_начислить_награду() {
    let mut state = initial();
    let stage = Stage::new(10).unwrap();
    for n in 1..=10 {
        state.earn_road(Stage::new(n).unwrap()).unwrap();
    }
    for _ in 2..=3 {
        state.earn_road(stage).unwrap();
    }
    assert!(stage.drops().all(|d| d.awarded(state.campaign, stage, 4)));
    let bag = &state.inventory;
    state.inventory = Inventory::restore(
        ItemId::new(u128::MAX - 2).unwrap(),
        bag.heroes().map(|(hero, gear)| (hero, gear.clone())),
        bag.storage().to_vec(),
    )
    .unwrap();
    let before = state.clone();
    assert!(state.earn_road(stage).is_err());
    assert_eq!(state, before);
}

#[test]
fn замена_находок_должна_сохранить_срабатывания_строк_первой_главы() {
    // Контроль до замены, кампании 1–8, по двадцать повторов каждого рубежа.
    for (n, expected) in [
        (10, [19, 51, 30]),
        (20, [31, 40, 32]),
        (30, [16, 58, 28]),
        (40, [31, 45, 35]),
    ] {
        let stage = Stage::new(n).unwrap();
        let counts = table(stage).map(|row| {
            (1..=8)
                .map(|id| {
                    let campaign = NonZeroU128::new(id).unwrap();
                    (2..=21)
                        .filter(|&win| row.awarded(campaign, stage, win))
                        .count()
                })
                .sum::<usize>()
        });
        assert_eq!(counts, expected);
    }
}

#[test]
fn новые_строки_должны_сохранить_ключ_и_число_срабатываний() {
    // Кампании 1..=1024, по двадцать повторов каждого из четырёх этапов.
    for (n, chance, expected) in [
        (85, 20, 4027),
        (95, 20, 4110),
        (105, 20, 4038),
        (115, 20, 4160),
    ] {
        let stage = Stage::new(n).unwrap();
        let mut rows = stage.drops();
        let row = rows.next().unwrap();
        assert!(rows.next().is_none());
        assert_eq!(row.line as u8, 4);
        assert_eq!((row.first_pct, row.repeat_pct), (0, chance));
        let count = (1..=1024)
            .map(|id| {
                let campaign = NonZeroU128::new(id).unwrap();
                (2..=21)
                    .filter(|&win| row.awarded(campaign, stage, win))
                    .count()
            })
            .sum::<usize>();
        assert_eq!(count, expected);
    }
}

#[test]
fn парные_строки_должны_сохранить_свои_броски_и_допуск_при_переносе() {
    // Кампании 1–1024. Считаем обе выдачи и число одновременных за 20 повторов.
    for (n, chance, expected) in [
        (128, 10, [2013, 1981, 180]),
        (136, 8, [1663, 1722, 154]),
        (144, 8, [1582, 1586, 124]),
        (152, 10, [2114, 2013, 205]),
        (158, 10, [2060, 2014, 213]),
        (163, 8, [1674, 1713, 146]),
        (166, 8, [1581, 1708, 135]),
        (169, 8, [1609, 1637, 125]),
        (172, 10, [2123, 1978, 213]),
        (175, 10, [2019, 1993, 196]),
        (178, 10, [2071, 2035, 213]),
        (181, 8, [1676, 1693, 126]),
        (184, 8, [1676, 1614, 151]),
        (187, 8, [1648, 1648, 137]),
        (191, 8, [1625, 1616, 135]),
        (193, 8, [1561, 1651, 104]),
        (195, 10, [2082, 2030, 207]),
        (196, 8, [1632, 1575, 122]),
        (198, 10, [2022, 2068, 203]),
        (199, 8, [1688, 1660, 144]),
    ] {
        let stage = Stage::new(n).unwrap();
        let mut rows = stage.drops();
        let pair = [rows.next().unwrap(), rows.next().unwrap()];
        assert!(rows.next().is_none());
        assert_eq!(pair.map(|r| r.line as u8), [5, 6]);
        for row in pair {
            assert_eq!((row.first_pct, row.repeat_pct), (0, chance));
            assert_eq!(
                row.spec.quality,
                if n <= 160 {
                    Quality::Green
                } else {
                    Quality::Blue
                }
            );
        }
        let mut counts = [0; 3];
        for id in 1..=1024 {
            let campaign = NonZeroU128::new(id).unwrap();
            let mut hits = [0; 2];
            for win in 2..=21 {
                let [a, b] = pair.map(|r| r.awarded(campaign, stage, win));
                hits[0] += usize::from(a);
                hits[1] += usize::from(b);
                counts[2] += usize::from(a && b);
            }
            for (i, row) in pair.iter().enumerate() {
                counts[i] += hits[i];
                let part = row.source.part().unwrap();
                assert_eq!(stage.part_draws(part, campaign, 21, 20), hits[i]);
            }
        }
        assert_eq!(counts, expected, "Этап {n}");
    }
}

#[test]
fn прежний_шанс_должен_действовать_только_при_проверке_истории_115() {
    for n in 85..=END {
        let stage = Stage::new(n).unwrap();
        for row in stage.drops() {
            let Some(part) = row.source.part() else {
                continue;
            };
            let history = if n == 115 { 30 } else { row.repeat_pct };
            for id in 1..=1024 {
                let campaign = NonZeroU128::new(id).unwrap();
                // Одна повторная победа, нельзя объяснить лишнюю часть
                // срабатыванием в другой победе или в соседней строке.
                let allowed = repeat_awarded(campaign, stage, 2, row.line, history);
                assert_eq!(stage.part_draws(part, campaign, 2, 1), usize::from(allowed));
                if n == 115 {
                    assert_eq!(
                        row.awarded(campaign, stage, 2),
                        repeat_awarded(campaign, stage, 2, Line::Collection, 20)
                    );
                }
            }
        }
    }
}
