//! Повторы в кампании №1. Проверяем выход через обычное начисление и склад.
use guild_systems::{
    campaign::{Command, FOUNDER, State},
    chapters::{LENGTH, Stage},
    inventory::{Inventory, Item, Slot},
    skills::{Secondary, Selection},
    stats::stats,
};
use std::num::NonZeroU128;

fn stage(n: u8) -> Stage {
    Stage::new(n).unwrap()
}

fn cleared(end: u8) -> State {
    let mut s = State::new(NonZeroU128::MIN, "r02", "Гильдия", "Основатель").unwrap();
    for n in 1..=end {
        if stage(n).local() == 1 && n > 1 {
            s.trails.chapters.advance().unwrap();
        }
        s.earn_road(stage(n)).unwrap();
    }
    s.finish_road_change().unwrap();
    s
}

#[test]
fn повторы_трёх_глав_должны_восстановить_все_места_старой_кампании() {
    let mut s = cleared(3 * LENGTH);
    // В прежней кампании засчитаны победы, но нет ни одной награды глав.
    s.inventory = Inventory::new(FOUNDER);
    for n in (10..=3 * LENGTH).step_by(10) {
        for _ in 0..10 {
            s.earn_road(stage(n)).unwrap();
        }
    }
    for slot in Slot::ALL {
        let id = s
            .inventory
            .storage()
            .iter()
            .find(|i| i.fits(slot))
            .unwrap()
            .id();
        s.inventory.equip_at(FOUNDER, id, slot).unwrap();
    }
    s.finish_road_change().unwrap();
    let gear = s.inventory.equipped(FOUNDER).unwrap();
    assert!(gear.items().all(|i| i.id().get() > 1));
    assert_eq!(gear.items().count(), Slot::COUNT);
}

#[test]
fn две_находки_должны_менять_выбор_оружия_в_зависимости_от_цели() {
    let mut s = cleared(30);
    // Первые срабатывания третьей строки при неизменных ключах бросков.
    let [group, shield] = [(20, 4), (30, 2)].map(|(n, win)| {
        let stage = stage(n);
        for _ in 2..win {
            s.earn_road(stage).unwrap();
        }
        let reward = s.earn_road_with_loot(stage).unwrap();
        let item = *reward.items.last().unwrap();
        assert_eq!(item.spec, stage.drops().nth(2).unwrap().spec);
        let gear = s.inventory.equipped(FOUNDER).unwrap();
        stats(gear, &s.progress)
            .compare_item(s.inventory.item(item.id).unwrap())
            .unwrap()
            .after
    });
    assert!(group.basic(2, false) > shield.basic(2, false));
    assert!(group.basic(1, true) < shield.basic(1, true));
    assert_eq!(group.basic(2, false) - group.basic(1, false), 3);
    assert_eq!(shield.basic(1, true) - shield.basic(1, false), 4);
}

#[test]
fn восстановление_склада_не_должно_переиграть_выдачу_или_изменить_свойство() {
    let mut s = cleared(30);
    s.earn_road(stage(30)).unwrap();
    s.finish_road_change().unwrap();
    let mut loaded = s.clone();
    let bag = &s.inventory;
    let storage = bag
        .storage()
        .iter()
        .map(|i| Item::restore(i.issued(), i.level(), i.pinned()).unwrap())
        .collect();
    loaded.inventory = Inventory::restore(
        bag.last_item_id(),
        bag.heroes().map(|(id, gear)| (id, gear.clone())),
        storage,
    )
    .unwrap();
    assert_eq!(loaded, s);
    for win in 3..=6 {
        let next = loaded.earn_road_with_loot(stage(30)).unwrap();
        assert_eq!(next.win, win);
        assert_eq!(next.items, s.earn_road_with_loot(stage(30)).unwrap().items);
    }
    assert_eq!(loaded, s);
}

#[test]
fn занятый_герой_не_должен_получить_награду_за_повтор() {
    let s = cleared(30);
    let mut busy = s.apply(s.revision, Command::Begin).unwrap().unwrap();
    let before = busy.clone();
    assert!(busy.earn_road_with_loot(stage(30)).is_err());
    assert_eq!(busy, before);
}

#[test]
fn одинаковая_база_во_второй_главе_должна_оставить_выбор_под_цель() {
    let mut s = cleared(50);
    let [shield, group] = [30, 50].map(|n| {
        let spec = stage(n).drops().nth(2).unwrap().spec;
        let item = s.inventory.issue(spec).unwrap();
        s.inventory.equip(FOUNDER, item.id).unwrap();
        stats(s.inventory.equipped(FOUNDER).unwrap(), &s.progress)
    });
    let skill = Selection {
        secondary: Some(Secondary::Sweep),
        ..Selection::default()
    };
    assert_eq!(group.attack(), shield.attack());
    assert!(skill.sweep_damage(&group).1 > skill.sweep_damage(&shield).1);
    assert!(shield.basic(1, true) > group.basic(1, true));
}
