use super::*;
use scenario_tests::{plan_for, rules, starter};

// Два условных снимка, подготовленных владельцем экипировки до и после выбора.
// Проверяем именно вход арены, без изменения вещи и без списаний.
fn set(property: Property) -> (Stats, Build) {
    let mut s = state(1);
    equip(&mut s, ItemDef::Blade, 9, Some(property));
    (
        stats(s.inventory.equipped(FOUNDER).unwrap(), &s.progress),
        starter(1).1,
    )
}

#[test]
fn сравнение_должно_совпасть_с_контактом_на_паре_и_щите() {
    for (property, group, shielded) in [(Property::Group(3), 12, 9), (Property::Shield(4), 9, 13)] {
        let gear = set(property);
        let preview = strike_preview(&gear.0, gear.1);
        assert_eq!(preview, StrikePreview { group, shielded });
        for (room, expected) in [(1, preview.group), (3, preview.shielded)] {
            let p = plan_for(rules(5, 0).with_tactics(), room, vec![gear.clone()]);
            let a = advance(&p, p.start().unwrap(), 77).unwrap();
            let hit = a
                .events
                .iter()
                .find(|e| e["attack"] == "basic" && e["kind"] == "contact")
                .unwrap();
            assert_eq!(
                hit["damage"].as_u64().unwrap() + hit["shield_loss"].as_u64().unwrap(),
                u64::from(expected)
            );
        }
    }
}

#[test]
fn смена_свойства_союзника_не_должна_подменять_начатую_добавку() {
    let make = |property| {
        plan_for(
            rules(4, 0).with_tactics(),
            3,
            vec![starter(2), set(property)],
        )
        .with_order(Order::Blueprint)
        .unwrap()
        .bonus()
        .unwrap()
    };
    let old = make(Property::Group(3));
    let next = make(Property::Shield(4));
    let mut a = old.start().unwrap();
    a.run(12, None);
    let point = a.checkpoint();
    assert!(next.restore(&point).is_err());
    assert_eq!(old.restore(&point).unwrap().view(), a.view());
}

pub(super) fn early(id: u64, sweep: bool) -> (Stats, Build) {
    let mut s = state(1);
    equip(&mut s, ItemDef::Blade, 8, Some(Property::Group(3)));
    let mut b = starter(id).1;
    (b.secondary, b.passive) = if sweep {
        (Some(Secondary::Sweep), Some(Passive::Momentum))
    } else {
        (Some(Secondary::BraceHit), Some(Passive::Vigor))
    };
    (
        stats(s.inventory.equipped(FOUNDER).unwrap(), &s.progress),
        b,
    )
}

pub(super) fn example(room: u8, members: Vec<(Stats, Build)>) -> Plan {
    let key = guild_systems::grants::Key {
        route: 6,
        difficulty: 0,
        version: 3,
    };
    plan_for(
        Scenario::new(key, 12, 6, 6, "Пример").unwrap(),
        room,
        members,
    )
}

#[test]
fn сравнение_двух_наборов_должно_совпасть_с_контактами_до_86() {
    for (sweep, damage, hp, max_hp, blocked) in
        [(true, [12, 6], 27, 30, 1), (false, [11, 0], 34, 35, 3)]
    {
        let p = example(1, vec![early(1, sweep)]);
        let preview = p.comparison(FOUNDER).unwrap();
        let exchange = preview.exchange.unwrap();
        assert_eq!(
            (
                exchange.hp_after_volley,
                exchange.damage,
                exchange.hp_after_pair,
                preview.max_hp,
                exchange.blocked
            ),
            (24, damage, hp, max_hp, blocked)
        );
        let mut a = p.start().unwrap();
        a.run(87, None);
        let h = &a.visible.heroes[0];
        assert_eq!((h.hero.hp, h.hero_max, h.blocked), (hp, max_hp, blocked));
        assert_eq!(
            a.visible
                .targets
                .iter()
                .map(|f| 24 - f.health.hp)
                .collect::<Vec<_>>(),
            damage
        );
    }
}

#[test]
fn ранний_исход_не_должен_обещать_второй_приём() {
    let p = example(1, (1..=3).map(|i| early(i, i == 1)).collect());
    let preview = p.comparison(FOUNDER).unwrap();
    assert_eq!((preview.early_win, preview.exchange), (Some(true), None));
    let mut a = p.start().unwrap();
    a.run(25, None);
    assert_eq!(a.result(), Some((true, 25)));
    assert!(
        a.member_reports()
            .iter()
            .all(|r| r.useful.sweep == 0 && r.useful.brace_hit == 0)
    );
}

#[test]
fn смена_фазы_должна_исключать_прогноз_парного_контакта() {
    let p = example(1, vec![approach_tests::member(1, 12)]);
    let row = p.comparison(FOUNDER).unwrap();
    assert_eq!((row.early_win, row.exchange), (Some(false), None));
}
