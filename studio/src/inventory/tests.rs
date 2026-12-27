use super::*;
use InventoryError::*;

#[test]
fn перенос_должен_сохранить_слабый_клинок_на_герое_и_добавить_ровно_один_запасной() {
    let mut inv = Inventory::migrate(hero(1), (u64::MAX, 1), [(5, 2)]).unwrap();
    assert!(inv.ensure_starter_blade().unwrap().is_some());
    assert_eq!(inv.ensure_starter_blade().unwrap(), None);
    let worn = inv.equipped(hero(1)).unwrap().get(Slot::Blade).unwrap();
    assert_eq!((worn.id(), worn.value()), (id(u64::MAX.into()), 1));
    let [old, spare] = inv.storage() else {
        panic!("Ожидается прежняя вещь и один запасной клинок")
    };
    assert_eq!((old.id(), old.value()), (id(5), 2));
    assert_eq!(spare.issued().source, Source::Starter);
    assert_eq!(spare.id(), id(u128::from(u64::MAX) + 1));
    assert!(spare.usable_blade());
}

#[test]
fn перенос_не_должен_дарить_клинок_если_пригодный_уже_на_складе() {
    let mut inv = Inventory::migrate(hero(1), (1, 1), [(4, 3)]).unwrap();
    assert_eq!(inv.ensure_starter_blade().unwrap(), None);
    assert_eq!(inv.storage().len(), 1);
    assert_eq!(inv.last_item_id(), id(4));
}

fn hero(n: u64) -> HeroId {
    HeroId::new(n).unwrap()
}

fn id(n: u128) -> ItemId {
    ItemId::new(n).unwrap()
}

fn spec(def: ItemDef) -> ItemSpec {
    ItemSpec {
        def,
        base: 9,
        quality: Quality::Gray,
        property: None,
    }
}

fn blade(quality: Quality, property: Property) -> ItemSpec {
    ItemSpec {
        def: ItemDef::Blade,
        base: 8,
        quality,
        property: Some(property),
    }
}

fn pair() -> Inventory {
    let mut inventory = Inventory::new(hero(1));
    inventory.add_hero(hero(2)).unwrap();
    inventory
}

fn reload(inventory: &Inventory, last: ItemId) -> Result<Inventory, InventoryError> {
    let restored = |item: &Item| Item::restore(item.issued(), item.level(), item.pinned()).unwrap();
    let heroes = inventory.heroes().map(|(owner, gear)| {
        let entries = gear.items().map(|item| (item.slot(), restored(item)));
        (hero(owner.get()), Equipment::restore(entries).unwrap())
    });
    Inventory::restore(
        last,
        heroes,
        inventory.storage().iter().map(restored).collect(),
    )
}

fn stored(inventory: &Inventory) -> Vec<ItemId> {
    inventory.storage().iter().map(Item::id).collect()
}

#[test]
fn перенос_должен_сохранить_места_порядок_и_весь_диапазон_урона() {
    let inventory = Inventory::migrate(hero(17), (7, u32::MAX), [(u64::MAX, 1), (2, 34)]).unwrap();
    let gear = inventory.equipped(hero(17)).unwrap();
    assert_eq!(gear.items().count(), 1);
    let equipped = gear.get(Slot::Blade).unwrap();
    assert_eq!((equipped.id(), equipped.value()), (id(7), u32::MAX));
    let values: Vec<_> = inventory
        .storage()
        .iter()
        .map(|item| (item.id(), item.value()))
        .collect();
    assert_eq!(values, [(id(u64::MAX.into()), 1), (id(2), 34)]);
    for item in inventory.items() {
        assert_eq!(item.issued().source, Source::Legacy);
        assert_eq!(item.issued().spec.quality, Quality::Gray);
        assert_eq!(item.issued().spec.property, None);
        assert_eq!(item.level(), 0);
        assert!(!item.pinned());
    }
}

#[test]
fn перенос_должен_отметить_только_подтверждённую_награду_без_повторной_выдачи() {
    let inventory = Inventory::migrate_with_reward(hero(1), (8, 5), [(7, 5)], 8).unwrap();
    assert_eq!(inventory.items().count(), 2);
    assert_eq!(
        inventory.item(id(8)).unwrap().issued().source,
        Source::Route
    );
    assert_eq!(
        inventory.item(id(7)).unwrap().issued().source,
        Source::Legacy
    );
}

#[test]
fn перенос_не_должен_создавать_отсутствующую_награду() {
    assert_eq!(
        Inventory::migrate_with_reward(hero(1), (1, 3), [], 2),
        Err(UnknownItem)
    );
}

#[test]
fn перенос_не_должен_принимать_нулевой_номер() {
    assert_eq!(
        Inventory::migrate(hero(1), (1, 3), [(0, 7)]),
        Err(InvalidItem)
    );
}

#[test]
fn перенос_не_должен_принимать_нулевой_урон() {
    assert_eq!(Inventory::migrate(hero(1), (1, 0), []), Err(InvalidItem));
}

#[test]
fn выдача_должна_продолжить_нумерацию_после_предельного_старого_номера() {
    let mut inventory = Inventory::migrate(hero(1), (1, 3), [(u64::MAX, 7)]).unwrap();
    let issued = inventory.issue(spec(ItemDef::Blade)).unwrap();
    assert_eq!(issued.id.get(), u128::from(u64::MAX) + 1);
    assert_eq!(inventory.last_item_id(), issued.id);
}

#[test]
fn разбор_не_должен_освобождать_номер_даже_после_загрузки() {
    let mut inventory = Inventory::migrate(hero(1), (90, 8), [(3, 5)]).unwrap();
    let last = inventory.issue(spec(ItemDef::Gloves)).unwrap();
    assert_eq!(
        inventory.remove_from_storage(last.id).unwrap().issued(),
        last
    );
    let mut loaded = reload(&inventory, inventory.last_item_id()).unwrap();
    assert_eq!(loaded.location(last.id), None);
    assert_eq!(loaded.issue(spec(ItemDef::Gloves)).unwrap().id, id(92));
}

#[test]
fn выдача_не_должна_пропускать_или_переиспользовать_последний_номер() {
    let mut inventory = reload(&pair(), id(u128::MAX - 1)).unwrap();
    let last = inventory.issue(spec(ItemDef::Blade)).unwrap();
    assert_eq!(last.id.get(), u128::MAX);
    inventory.remove_from_storage(last.id).unwrap();
    let before = inventory.clone();
    assert_eq!(inventory.issue(spec(ItemDef::Chest)), Err(IdExhausted));
    assert_eq!(inventory, before);
}

#[test]
fn приём_героя_не_должен_оставить_его_без_оружия_при_переполнении() {
    let mut inventory = reload(&pair(), id(u128::MAX)).unwrap();
    let before = inventory.clone();
    assert_eq!(inventory.add_hero(hero(3)), Err(IdExhausted));
    assert_eq!(inventory, before);
}

#[test]
fn повторный_приём_героя_не_должен_выдавать_новый_клинок() {
    let mut inventory = pair();
    let before = inventory.clone();
    assert_eq!(inventory.add_hero(hero(1)), Err(DuplicateHero));
    assert_eq!(inventory, before);
}

#[test]
fn восстановление_не_должно_принимать_пустой_список_героев() {
    assert_eq!(Inventory::restore(id(1), [], vec![]), Err(NoHeroes));
}

#[test]
fn восстановление_не_должно_допустить_повтор_героя() {
    let inventory = pair();
    let heroes = inventory.heroes().map(|(_, gear)| (hero(1), gear.clone()));
    assert_eq!(
        Inventory::restore(id(2), heroes, vec![]),
        Err(DuplicateHero)
    );
}

#[test]
fn восстановление_не_должно_оставлять_героя_без_клинка() {
    assert_eq!(Equipment::restore([]), Err(MissingBlade));
}

#[test]
fn восстановление_не_должно_заменять_клинок_вторым_в_той_же_позиции() {
    let inventory = pair();
    let entries = inventory.items().map(|item| (item.slot(), *item));
    assert_eq!(Equipment::restore(entries), Err(DuplicateSlot));
}

#[test]
fn восстановление_не_должно_принимать_предмет_не_в_своём_слоте() {
    let inventory = pair();
    let entries = [
        (Slot::Blade, *inventory.item(id(1)).unwrap()),
        (Slot::Boots, *inventory.item(id(2)).unwrap()),
    ];
    assert_eq!(Equipment::restore(entries), Err(WrongSlot));
}

#[test]
fn восстановление_не_должно_делить_один_экземпляр_между_героями() {
    let gear = pair().equipped(hero(1)).unwrap().clone();
    assert_eq!(
        Inventory::restore(id(2), [(hero(1), gear.clone()), (hero(2), gear)], vec![]),
        Err(DuplicateItem)
    );
}

#[test]
fn восстановление_не_должно_повторять_надетую_вещь_на_складе() {
    assert_eq!(
        Inventory::migrate(hero(1), (1, 3), [(1, 4)]),
        Err(DuplicateItem)
    );
}

#[test]
fn восстановление_не_должно_принимать_номер_выше_счётчика() {
    assert_eq!(reload(&pair(), id(1)), Err(IdAboveCounter));
}

#[test]
fn восстановление_не_должно_принимать_подмену_источника() {
    let mut issued = pair().item(id(1)).unwrap().issued();
    issued.source = Source::Route;
    assert_eq!(Item::restore(issued, 0, false), Err(InvalidItem));
}

#[test]
fn выдача_должна_сохранить_базу_и_условное_свойство_без_пересчёта_урона() {
    let mut inventory = Inventory::new(hero(1));
    for spec in [
        spec(ItemDef::Blade),
        blade(Quality::Green, Property::Group(3)),
        blade(Quality::Blue, Property::Group(3)),
        blade(Quality::Blue, Property::Shield(4)),
    ] {
        let issued = inventory.issue(spec).unwrap();
        let item = inventory.item(issued.id).unwrap();
        assert_eq!(item.value(), spec.base);
        assert_eq!(item.issued().spec, spec);
        assert_eq!(item.issued(), issued);
    }
}

#[test]
fn выдача_не_должна_расходовать_номер_за_недопустимую_базу() {
    let mut inventory = pair();
    let before = inventory.clone();
    let invalid = ItemSpec {
        base: 7,
        ..blade(Quality::Blue, Property::Shield(4))
    };
    assert_eq!(inventory.issue(invalid), Err(InvalidItem));
    assert_eq!(inventory, before);
}

#[test]
fn выдача_не_должна_подменять_таблицу_старым_описанием() {
    let mut inventory = pair();
    assert_eq!(
        inventory.issue(spec(ItemDef::LegacyBlade)),
        Err(InvalidItem)
    );
}

#[test]
fn выдача_не_должна_давать_свойство_другого_качества() {
    let mut inventory = pair();
    assert_eq!(
        inventory.issue(blade(Quality::Green, Property::Shield(4))),
        Err(InvalidItem)
    );
}

#[test]
fn выдача_не_должна_принимать_неверную_величину_свойства() {
    let mut inventory = pair();
    assert_eq!(
        inventory.issue(blade(Quality::Green, Property::Group(4))),
        Err(InvalidItem)
    );
}

#[test]
fn замена_должна_сохранить_строку_склада_и_все_данные_обоих_клинков() {
    let mut inventory = pair();
    inventory.issue(spec(ItemDef::Boots)).unwrap();
    let selected = inventory
        .issue(blade(Quality::Blue, Property::Shield(4)))
        .unwrap();
    let last = inventory.issue(spec(ItemDef::Chest)).unwrap();
    inventory.set_pinned(id(1), true).unwrap();
    inventory.sharpen(id(1)).unwrap();
    let before = inventory.clone();
    inventory.equip(hero(1), selected.id).unwrap();
    assert_eq!(stored(&inventory), [id(3), id(1), last.id]);
    assert_eq!(
        inventory.location(selected.id),
        Some(Location::Equipped(hero(1), Slot::Blade))
    );
    assert_eq!(inventory.location(id(1)), Some(Location::Storage));
    let mut loaded = reload(&inventory, inventory.last_item_id()).unwrap();
    loaded.equip(hero(1), id(1)).unwrap();
    assert_eq!(loaded, before);
}

#[test]
fn надевание_в_пустые_места_и_снятие_должны_сохранить_порядок_остальных_строк() {
    let mut inventory = pair();
    let definitions = [ItemDef::Chest, ItemDef::Gloves, ItemDef::Boots];
    let items = definitions.map(|def| inventory.issue(spec(def)).unwrap());
    for issued in items {
        inventory.equip(hero(2), issued.id).unwrap();
        assert_eq!(
            inventory.location(issued.id),
            Some(Location::Equipped(hero(2), issued.spec.def.slot()))
        );
    }
    assert!(inventory.storage().is_empty());
    let retained = inventory.issue(spec(ItemDef::Blade)).unwrap();
    inventory.unequip(hero(2), items[1].id).unwrap();
    assert_eq!(stored(&inventory), [retained.id, items[1].id]);
    let gear = inventory.equipped(hero(2)).unwrap();
    assert_eq!(gear.get(Slot::Gloves), None);
    assert_eq!(
        gear.items().map(Item::id).collect::<Vec<_>>(),
        [id(2), id(3), id(5)]
    );
}

#[test]
fn надевание_в_пустое_место_должно_сдвинуть_строки_без_перестановок() {
    let mut inventory = pair();
    let selected = inventory.issue(spec(ItemDef::Chest)).unwrap();
    let first = inventory.issue(spec(ItemDef::Gloves)).unwrap();
    let second = inventory.issue(spec(ItemDef::Boots)).unwrap();
    inventory.equip(hero(1), selected.id).unwrap();
    assert_eq!(stored(&inventory), [first.id, second.id]);
}

#[test]
fn снятие_не_должно_оставить_героя_без_клинка() {
    let mut inventory = pair();
    let before = inventory.clone();
    assert_eq!(inventory.unequip(hero(1), id(1)), Err(BladeRequired));
    assert_eq!(inventory, before);
}

#[test]
fn надевание_со_склада_не_должно_забирать_вещь_у_другого_героя() {
    let mut inventory = pair();
    let before = inventory.clone();
    assert_eq!(inventory.equip(hero(2), id(1)), Err(NotInStorage));
    assert_eq!(inventory, before);
}

#[test]
fn обмен_должен_переместить_клинки_вместе_с_заточкой_и_закреплением() {
    let mut inventory = pair();
    inventory.sharpen(id(2)).unwrap();
    inventory.set_pinned(id(2), true).unwrap();
    let before = inventory.clone();
    inventory
        .exchange(hero(2), hero(1), id(2), Some(id(1)))
        .unwrap();
    for (owner, item) in [(hero(1), id(2)), (hero(2), id(1))] {
        assert_eq!(
            inventory.equipped(owner).unwrap().get(Slot::Blade),
            before.item(item)
        );
    }
    assert_eq!(inventory.items().count(), 2);
}

#[test]
fn обмен_должен_передать_вещь_в_пустую_необязательную_позицию() {
    let mut inventory = pair();
    let issued = inventory.issue(spec(ItemDef::Gloves)).unwrap();
    inventory.equip(hero(1), issued.id).unwrap();
    inventory
        .exchange(hero(1), hero(2), issued.id, None)
        .unwrap();
    assert_eq!(inventory.equipped(hero(1)).unwrap().get(Slot::Gloves), None);
    assert_eq!(
        inventory.location(issued.id),
        Some(Location::Equipped(hero(2), Slot::Gloves))
    );
    assert!(inventory.storage().is_empty());
}

#[test]
fn обмен_не_должен_затронуть_новую_вещь_получателя() {
    let mut inventory = pair();
    let replacement = inventory.issue(spec(ItemDef::Blade)).unwrap();
    inventory.equip(hero(2), replacement.id).unwrap();
    let before = inventory.clone();
    assert_eq!(
        inventory.exchange(hero(1), hero(2), id(1), Some(id(2))),
        Err(StaleExchange)
    );
    assert_eq!(inventory, before);
}

#[test]
fn обмен_не_должен_забирать_вещь_у_нового_владельца() {
    let mut inventory = pair();
    inventory
        .exchange(hero(1), hero(2), id(1), Some(id(2)))
        .unwrap();
    let before = inventory.clone();
    assert_eq!(
        inventory.exchange(hero(1), hero(2), id(1), Some(id(2))),
        Err(NotEquipped)
    );
    assert_eq!(inventory, before);
}

#[test]
fn закрепление_не_должно_переключаться_при_повторе_того_же_значения() {
    let mut inventory = pair();
    inventory.set_pinned(id(2), true).unwrap();
    assert_eq!(inventory.set_pinned(id(2), true), Err(PinUnchanged));
    assert!(inventory.item(id(2)).unwrap().pinned());
}

#[test]
fn заточка_должна_совпасть_с_прогнозом_и_остановиться_на_третьей_ступени() {
    let mut inventory = pair();
    let issued = inventory
        .issue(blade(Quality::Green, Property::Group(3)))
        .unwrap();
    inventory.set_pinned(issued.id, true).unwrap();
    for level in 1..=3 {
        let preview = inventory.item(issued.id).unwrap().sharpened().unwrap();
        inventory.sharpen(issued.id).unwrap();
        let item = inventory.item(issued.id).unwrap();
        assert_eq!(item, &preview);
        assert_eq!(item.level(), level);
        assert_eq!(item.value(), 8 + u32::from(level));
        assert_eq!(item.issued(), issued);
        assert!(item.pinned());
    }
    let before = inventory.clone();
    assert_eq!(inventory.sharpen(issued.id), Err(LevelLimit));
    assert_eq!(inventory, before);
}

#[test]
fn заточка_не_должна_переполнить_параметр_старого_оружия() {
    let mut inventory = Inventory::migrate(hero(1), (1, u32::MAX - 1), []).unwrap();
    inventory.sharpen(id(1)).unwrap();
    let before = inventory.clone();
    assert_eq!(inventory.sharpen(id(1)), Err(ValueOverflow));
    assert_eq!(inventory, before);
}

#[test]
fn восстановление_не_должно_принимать_заточку_с_переполнением() {
    let inventory = Inventory::migrate(hero(1), (1, u32::MAX), []).unwrap();
    assert_eq!(
        Item::restore(inventory.item(id(1)).unwrap().issued(), 1, true),
        Err(ValueOverflow)
    );
}

#[test]
fn разбор_не_должен_удалить_надетую_вещь() {
    let mut inventory = pair();
    let before = inventory.clone();
    assert_eq!(inventory.remove_from_storage(id(1)), Err(NotInStorage));
    assert_eq!(inventory, before);
}

#[test]
fn разбор_должен_дождаться_явного_открепления_и_удалить_только_выбранную_вещь() {
    let mut inventory = pair();
    let target = inventory.issue(spec(ItemDef::Gloves)).unwrap();
    let other = inventory.issue(spec(ItemDef::Gloves)).unwrap();
    inventory.set_pinned(target.id, true).unwrap();
    let before = inventory.clone();
    assert_eq!(inventory.remove_from_storage(target.id), Err(Pinned));
    assert_eq!(inventory, before);
    inventory.set_pinned(target.id, false).unwrap();
    assert_eq!(
        inventory.remove_from_storage(target.id).unwrap().issued(),
        target
    );
    assert_eq!(stored(&inventory), [other.id]);
    assert_eq!(inventory.remove_from_storage(target.id), Err(NotInStorage));
}
