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
