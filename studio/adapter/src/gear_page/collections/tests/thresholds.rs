use super::*;

#[test]
fn прогноз_вне_рубежа_должен_появляться_только_при_открытии_этапа() {
    let stages = [(85, 3), (95, 4), (105, 11), (115, 12)];
    for (goal, _) in stages {
        let s = cleared(goal - 1);
        let (dir, mut game) = open(&s);
        let v = request(&mut game, json!({"op":"chapters"}));
        for (n, code) in stages {
            let entry = &v["entries"][usize::from(n - 1)];
            if n > goal {
                assert!(entry.get("drops").is_none());
                continue;
            }
            let rows = entry["drops"].as_array().unwrap();
            assert_eq!(rows.len(), 1);
            let row = &rows[0];
            let drop = stage(n).drops().next().unwrap();
            assert_eq!(row["first_pct"], drop.first_pct);
            assert_eq!(row["repeat_pct"], drop.repeat_pct);
            assert!(row.get("item_id").is_none());
            let part = Part::new(code).unwrap();
            assert_eq!(row["item"]["part"], gear::part_view(part));
            assert_eq!(row["item"]["pair_bonus"], bonus(part.pair_bonus().unwrap()));
            let available = u8::try_from(part.active_family().count()).unwrap();
            let expected: Vec<_> = (1..=available)
                .filter_map(|count| {
                    let extra = part.threshold_bonus(count)?;
                    Some(json!({"count":count, "bonus":bonus(extra)}))
                })
                .collect();
            assert_eq!(row["item"]["thresholds"], json!(expected));
        }
        let store = Library::open(dir.path()).unwrap().slot("next-1").unwrap();
        assert_eq!(store.read().unwrap(), Some(s));
    }
}

#[test]
fn серия_вне_рубежа_должна_возвращать_выданные_экземпляры_по_прогнозу() {
    let s = cleared(120);
    // В этой кампании первые выдачи приходятся на победы 18, 9, 4 и 7.
    for (n, repeats) in [(85, 15), (95, 5), (105, 0), (115, 5)] {
        let mut start = s.clone();
        for _ in 0..repeats {
            start.earn_road(stage(n)).unwrap();
        }
        assert!(check_series(start, n) > 0, "Этап {n}");
    }
}

#[test]
fn пустая_серия_вне_рубежа_не_должна_выдавать_предмет_из_прогноза() {
    assert_eq!(check_series(cleared(120), 85), 0);
}

#[test]
fn любые_две_разные_части_семьи_должны_давать_первый_порог() {
    let start = cleared(120);
    for stages in [[50, 60, 85, 95], [70, 80, 105, 115]] {
        for (i, &first) in stages.iter().enumerate() {
            for &second in &stages[i + 1..] {
                let mut s = start.clone();
                equip_part(&mut s, first);
                equip_part(&mut s, second);
                let stats = current(&s);
                let view = view(FOUNDER, &stats, &s.trails.chapters);
                let family = &view["families"][0];
                let part = stage(first).drops().find_map(|d| d.source.part()).unwrap();
                assert_eq!(family["count"], 2);
                assert_eq!(family["bonus"], bonus(part.pair_bonus().unwrap()));
                assert_eq!(family["next_threshold"], 4);
                let remaining: Vec<_> = stages
                    .into_iter()
                    .filter(|&n| n != first && n != second)
                    .collect();
                let shown: Vec<_> = family["missing"]
                    .as_array()
                    .unwrap()
                    .iter()
                    .map(|p| &p["stage"])
                    .collect();
                assert_eq!(json!(shown), json!(remaining));
            }
        }
    }
}

#[test]
fn подсказка_должна_различать_надетые_части_и_прибавку_следующего_порога() {
    for stages in [[85, 95, 50, 60], [115, 105, 80, 70]] {
        let mut s = cleared(120);
        for (i, n) in stages.into_iter().enumerate() {
            equip_part(&mut s, n);
            let view = gear_page::view(&s, "view", None, None).unwrap();
            let family = &view["collection"]["families"][0];
            assert_eq!(family["count"], i + 1);
            let part = stage(n).drops().find_map(|d| d.source.part()).unwrap();
            let missing: Vec<_> = part
                .active_family()
                .filter(|p| stages[i + 1..].iter().any(|&v| u16::from(v) == p.stage()))
                .map(expected_source)
                .collect();
            assert_eq!(family["missing"], json!(missing));
            assert_eq!(
                view["collection"]["bonus"],
                bonus(current(&s).collection().bonus)
            );
            let maximum = part.thresholds().last().unwrap().0;
            assert_eq!(family["max_threshold"], maximum);
            if let Some((threshold, extra)) =
                part.thresholds().find(|&(n, _)| usize::from(n) > i + 1)
            {
                assert_eq!(family["next_threshold"], threshold);
                assert_eq!(family["next_bonus"], bonus(extra));
            } else {
                assert!(family.get("next_threshold").is_none());
                assert!(family.get("next_bonus").is_none());
            }
        }
    }
}

fn preview(s: &State, id: ItemId) -> Value {
    let (_dir, mut game) = open(s);
    let gear = request(&mut game, json!({"op":"gear"}));
    let bag = request(&mut game, json!({"op":"bag"}));
    let change = &row(&gear["rows"], id)["collection_change"];
    assert_eq!(change, &row(&bag["rows"], id)["collection_change"]);
    assert_eq!(change["before"]["families"], gear["collection"]["families"]);
    change.clone()
}

fn check_swap(other_parts: &[u8]) {
    let mut s = cleared(120);
    // Вторая семья остаётся надетой при обеих примерках клинка.
    for &n in [70, 105].iter().chain(other_parts) {
        equip_part(&mut s, n);
    }
    let blade = receive(&mut s, 85);
    let before = current(&s);
    let original = before.equipment().get(Slot::Blade).unwrap().id();
    let add = preview(&s, blade);
    s.inventory.equip(FOUNDER, blade).unwrap();
    let after = current(&s);
    let remove = preview(&s, original);
    assert_eq!(remove["before"], add["after"]);
    assert_eq!(remove["after"], add["before"]);
    assert_ne!(before.collection().bonus, after.collection().bonus);
    for (key, stats) in [("before", &before), ("after", &after)] {
        let side = &add[key];
        let summary = stats.collection();
        assert_eq!(side["bonus"], bonus(summary.bonus));
        for (index, family) in [(0, 1), (1, 2)] {
            assert_eq!(
                side["families"][index]["bonus"],
                bonus(summary.family_bonus(family))
            );
        }
        assert_eq!(
            side["stats"],
            json!({"single":stats.basic(1,false),
            "group":stats.basic(2,false),"health":stats.start_hp(30)})
        );
    }
    s.inventory.equip(FOUNDER, original).unwrap();
    assert_eq!(current(&s), before);
}

#[test]
fn примерка_и_снятие_второй_части_должны_совпасть_с_фактической_заменой() {
    check_swap(&[95]);
}

#[test]
fn примерка_и_снятие_четвёртой_части_должны_совпасть_с_фактической_заменой() {
    check_swap(&[95, 50, 60]);
}
