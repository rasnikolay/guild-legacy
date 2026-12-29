use super::*;
use crate::growth::PersonalChoice;
use crate::inventory::{ItemDef, ItemSpec, Quality, Source};

fn hero() -> HeroId {
    HeroId::new(1).unwrap()
}

fn plain(def: ItemDef, base: u32) -> ItemSpec {
    ItemSpec {
        def,
        base,
        quality: Quality::Gray,
        property: None,
    }
}

fn blade(property: Property) -> ItemSpec {
    let quality = match property {
        Property::Group(_) => Quality::Green,
        Property::Shield(_) => Quality::Blue,
    };
    ItemSpec {
        def: ItemDef::Blade,
        base: 8,
        quality,
        property: Some(property),
    }
}

fn wear(inventory: &mut Inventory, spec: ItemSpec) -> ItemId {
    let id = inventory.issue(spec).unwrap().id;
    inventory.equip(hero(), id).unwrap();
    id
}

fn current(inventory: &Inventory) -> Stats {
    stats(
        inventory.equipped(hero()).unwrap(),
        &PersonalProgress::default(),
    )
}

fn pair() -> (Inventory, ItemId, ItemId) {
    let mut inventory = Inventory::new(hero());
    let green = wear(&mut inventory, blade(Property::Group(3)));
    let blue = inventory.issue(blade(Property::Shield(4))).unwrap().id;
    (inventory, green, blue)
}

fn guild() -> Bonuses {
    Bonuses {
        attack: 2,
        health: 3,
        single: 5,
        group: 7,
        shield: 11,
        ..Default::default()
    }
}

#[test]
fn круг_должен_сложить_прибавки_по_цели_со_свойством_вещи() {
    let (inventory, _, _) = pair();
    let base = current(&inventory);
    let s = base.clone().with_guild(guild());
    assert_eq!(s.attack(), 10);
    assert_eq!(s.start_hp(30), base.start_hp(30) + 3);
    assert_eq!(s.basic(1, false), 15);
    assert_eq!(s.basic(2, false), 20);
    assert_eq!(s.basic(1, true), 26);
    assert_eq!(s.basic(5, true), 31);
}

#[test]
fn круг_должен_перестать_усиливать_удар_по_щиту_сразу_после_пробития() {
    let (inventory, _, blue) = pair();
    let s = current(&inventory)
        .compare_item(inventory.item(blue).unwrap())
        .unwrap()
        .after
        .with_guild(guild());
    let mut target = Target { hp: 50, shield: 30 };
    assert_eq!(s.basic_contact(1, &mut target).shield_loss, 30);
    assert_eq!(s.basic_contact(1, &mut target).hp_loss, 15);
}

#[test]
fn круг_должен_сохраниться_при_примерке_вещи_в_главе() {
    let (mut inventory, _, blue) = pair();
    let s = current(&inventory)
        .with_guild(guild())
        .for_chapter(4, [2, 1], true);
    let view = s.compare_item(inventory.item(blue).unwrap()).unwrap();
    inventory.equip(hero(), blue).unwrap();
    let equipped = current(&inventory)
        .for_chapter(4, [2, 1], true)
        .with_guild(guild());
    assert_eq!(view.after, equipped);
    assert_eq!(view.attack().after, 13);
    assert_eq!(view.basic(1, true).after, 33);
}

#[test]
fn круг_должен_учитываться_на_обеих_ступенях_прогноза_заточки() {
    let (inventory, _, blue) = pair();
    let base = current(&inventory);
    let item = inventory.item(blue).unwrap();
    let plain = base.preview_sharpen(item).unwrap();
    let preview = base.with_guild(guild()).preview_sharpen(item).unwrap();
    assert_eq!(preview.before, plain.before.with_guild(guild()));
    assert_eq!(preview.after, plain.after.with_guild(guild()));
}

#[test]
fn круг_не_должен_накапливать_прежние_прибавки_при_смене_после_насыщения() {
    let (inventory, _, _) = pair();
    let plain = current(&inventory);
    let capped = plain.clone().with_guild(Bonuses {
        attack: u32::MAX,
        health: u32::MAX,
        ..guild()
    });
    assert_eq!(capped.basic(2, true), u32::MAX);
    assert_eq!(capped.start_hp(30), u32::MAX);
    assert_eq!(capped.with_guild(Bonuses::default()), plain);
}

#[test]
fn атака_должна_учесть_клинок_перчатки_и_личный_выбор_один_раз() {
    let mut inventory = Inventory::new(hero());
    let blade = wear(&mut inventory, plain(ItemDef::Blade, 9));
    let gloves = wear(&mut inventory, plain(ItemDef::Gloves, 2));
    inventory.sharpen(blade).unwrap();
    inventory.sharpen(gloves).unwrap();
    wear(&mut inventory, plain(ItemDef::Chest, 4));
    let personal = PersonalProgress::restore(400, Some(PersonalChoice::Attack)).unwrap();
    let result = stats(inventory.equipped(hero()).unwrap(), &personal);
    assert_eq!(result.attack(), 10 + 3 + personal.bonuses().attack);
    assert_eq!(result.personal(), personal.bonuses());
}

#[test]
fn здоровье_должно_учесть_нагрудник_сапоги_и_выбор_при_каждом_старте() {
    let mut inventory = Inventory::new(hero());
    let chest = wear(&mut inventory, plain(ItemDef::Chest, 5));
    inventory.sharpen(chest).unwrap();
    wear(&mut inventory, plain(ItemDef::Boots, 2));
    wear(&mut inventory, plain(ItemDef::Gloves, 9));
    let personal = PersonalProgress::restore(400, Some(PersonalChoice::Health)).unwrap();
    for _ in 0..2 {
        let result = stats(inventory.equipped(hero()).unwrap(), &personal);
        assert_eq!(result.start_hp(30), 30 + 6 + 2 + personal.bonuses().health);
    }
}

#[test]
fn расчёт_не_должен_учитывать_склад_или_чужую_экипировку() {
    let mut inventory = Inventory::new(hero());
    let original = current(&inventory);
    let other = HeroId::new(2).unwrap();
    inventory.add_hero(other).unwrap();
    let gloves = inventory.issue(plain(ItemDef::Gloves, 9)).unwrap();
    inventory.equip(other, gloves.id).unwrap();
    inventory.issue(plain(ItemDef::Boots, 5)).unwrap();
    inventory.issue(blade(Property::Group(3))).unwrap();
    assert_eq!(current(&inventory), original);
}

#[test]
fn замена_должна_показать_условия_и_источники_без_изменения_постоянной_атаки() {
    let (inventory, green, blue) = pair();
    let view = compare(&inventory, hero(), &PersonalProgress::default(), blue).unwrap();
    assert_eq!(
        view.attack(),
        Change {
            before: 8,
            after: 8,
            delta: 0
        }
    );
    assert_eq!(
        view.basic(2, false),
        Change {
            before: 11,
            after: 8,
            delta: -3
        }
    );
    assert_eq!(
        view.basic(1, true),
        Change {
            before: 8,
            after: 12,
            delta: 4
        }
    );
    assert_eq!(view.basic(2, true).delta, 1);
    assert!(view.before.properties().eq([(green, Property::Group(3))]));
    assert!(view.after.properties().eq([(blue, Property::Shield(4))]));
    assert_eq!(
        view.after
            .equipment()
            .get(Slot::Blade)
            .unwrap()
            .issued()
            .source,
        Source::Route
    );
}

#[test]
fn прогноз_должен_совпасть_с_новой_встречей_и_сохранить_снимок_старой() {
    let (mut inventory, _, blue) = pair();
    wear(&mut inventory, plain(ItemDef::Gloves, 1));
    let personal = PersonalProgress::restore(400, Some(PersonalChoice::Attack)).unwrap();
    let started = stats(inventory.equipped(hero()).unwrap(), &personal);
    let view = started.compare_item(inventory.item(blue).unwrap()).unwrap();
    assert_eq!(
        view.before,
        stats(inventory.equipped(hero()).unwrap(), &personal)
    );
    inventory.equip(hero(), blue).unwrap();
    let next = stats(inventory.equipped(hero()).unwrap(), &personal);
    assert_eq!(view.after, next);
    let mut target = Target { shield: 24, hp: 21 };
    assert_eq!(
        next.basic_contact(1, &mut target).shield_loss,
        view.basic(1, true).after
    );
    assert_eq!(started.basic(2, false), 11 + 1 + personal.bonuses().attack);
}

#[test]
fn прогноз_замены_брони_должен_учесть_предел_стартового_здоровья() {
    let mut inventory = Inventory::new(hero());
    wear(&mut inventory, plain(ItemDef::Chest, 5));
    let chest = inventory.issue(plain(ItemDef::Chest, 1)).unwrap();
    let view = current(&inventory)
        .compare_item(inventory.item(chest.id).unwrap())
        .unwrap();
    assert_eq!(view.health_bonus().delta, -4);
    assert_eq!(
        view.start_hp(u32::MAX - 2),
        Change {
            before: u32::MAX,
            after: u32::MAX - 1,
            delta: -1
        }
    );
}

#[test]
fn сравнение_должно_отклонять_исчезнувшую_вещь() {
    let (mut inventory, _, blue) = pair();
    inventory.remove_from_storage(blue).unwrap();
    assert_eq!(
        compare(&inventory, hero(), &PersonalProgress::default(), blue),
        Err(InventoryError::UnknownItem)
    );
}

#[test]
fn прогноз_заточки_со_склада_должен_сравнивать_ступени_одной_вещи() {
    let (inventory, _, blue) = pair();
    let view = current(&inventory)
        .preview_sharpen(inventory.item(blue).unwrap())
        .unwrap();
    assert_eq!(
        view.basic(1, true),
        Change {
            before: 12,
            after: 13,
            delta: 1
        }
    );
    assert_eq!(inventory.item(blue).unwrap().level(), 0);
    assert_eq!(current(&inventory).basic(1, true), 8);
}

#[test]
fn прежний_клинок_должен_сохранить_предельный_урон_с_перчатками() {
    let mut inventory = Inventory::migrate(hero(), (1, u32::MAX), []).unwrap();
    let gloves = inventory.issue(plain(ItemDef::Gloves, 2)).unwrap();
    let view = current(&inventory)
        .compare_item(inventory.item(gloves.id).unwrap())
        .unwrap();
    assert_eq!(
        view.basic(1, false),
        Change {
            before: u32::MAX,
            after: u32::MAX,
            delta: 0
        }
    );
}

#[test]
fn прогноз_должен_пересчитать_атаку_после_замены_предельного_клинка() {
    let mut inventory = Inventory::migrate(hero(), (1, u32::MAX), [(2, 1)]).unwrap();
    wear(&mut inventory, plain(ItemDef::Gloves, 2));
    let view = current(&inventory)
        .compare_item(&inventory.storage()[0])
        .unwrap();
    assert_eq!(
        view.attack(),
        Change {
            before: u32::MAX,
            after: 3,
            delta: -4_294_967_292
        }
    );
}

#[test]
fn прогноз_заточки_должен_отклонить_переполнение_самой_вещи() {
    let inventory = Inventory::migrate(hero(), (1, u32::MAX), []).unwrap();
    let result = current(&inventory);
    let blade = result.equipment().get(Slot::Blade).unwrap();
    assert_eq!(
        result.preview_sharpen(blade),
        Err(InventoryError::ValueOverflow)
    );
}

#[test]
fn удар_должен_терять_прибавку_по_группе_когда_осталась_одна_цель() {
    let (inventory, _, _) = pair();
    let result = current(&inventory);
    let mut target = Target { shield: 0, hp: 30 };
    assert_eq!(result.basic_contact(2, &mut target).hp_loss, 11);
    assert_eq!(result.basic_contact(1, &mut target).hp_loss, 8);
}

#[test]
fn свойство_по_щиту_должно_ускорить_пробитие_и_отключиться_после_него() {
    let (inventory, _, blue) = pair();
    let view = compare(&inventory, hero(), &PersonalProgress::default(), blue).unwrap();
    for (stats, hits) in [(view.before, 3), (view.after, 2)] {
        let mut target = Target { shield: 24, hp: 21 };
        for _ in 0..hits {
            assert!(target.shield > 0);
            assert_eq!(stats.basic_contact(1, &mut target).hp_loss, 0);
        }
        assert_eq!(target.shield, 0);
        assert_eq!(stats.basic_contact(1, &mut target).hp_loss, 8);
    }
}

#[test]
fn остаток_удара_должен_снять_здоровье_в_контакте_пробития() {
    let mut target = Target { shield: 24, hp: 21 };
    target.hit(9);
    target.hit(9);
    let contact = target.hit(9);
    assert_eq!(
        contact,
        Contact {
            shield_loss: 6,
            hp_loss: 3,
            remaining: Target { shield: 0, hp: 18 }
        }
    );
    assert_eq!(target, contact.remaining);
}

#[test]
fn контакт_не_должен_списать_больше_остатка_здоровья() {
    let mut target = Target { shield: 1, hp: 5 };
    let contact = target.hit(u32::MAX);
    assert_eq!(contact.hp_loss, 5);
    assert_eq!(target.hp, 0);
}
