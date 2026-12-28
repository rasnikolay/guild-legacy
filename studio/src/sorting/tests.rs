use super::*;
use crate::ids::HeroId;
use crate::inventory::{ItemDef, ItemSpec};

fn issue(inventory: &mut Inventory, quality: Quality) -> ItemId {
    inventory
        .issue(ItemSpec {
            def: ItemDef::Boots,
            base: 2,
            quality,
            property: None,
        })
        .unwrap()
        .id
}

fn ordinary() -> Facts {
    Facts {
        permission: Permission::Allowed(NonZeroU64::MIN),
        part: Part::Ordinary,
        unique: false,
        target: false,
        returning: false,
        excluded: false,
    }
}

fn batch(facts: &BTreeMap<ItemId, Facts>) -> Batch<'_> {
    Batch {
        scope: Scope::All,
        rules: Rules {
            automatic: true,
            gray: Rule::Salvage,
            green: Rule::SalvageUnlessSet,
            blue: Rule::Keep,
        },
        facts,
    }
}

fn stock(inventory: &Inventory, metal: u64) -> Stock<'_> {
    Stock {
        inventory,
        revision: 5,
        last_attempt: 2,
        metal,
    }
}

fn single() -> (Inventory, ItemId, BTreeMap<ItemId, Facts>) {
    let mut inventory = Inventory::new(HeroId::FIRST);
    let id = issue(&mut inventory, Quality::Gray);
    inventory.sharpen(id).unwrap();
    let facts = Facts {
        permission: Permission::Allowed(NonZeroU64::new(3).unwrap()),
        ..ordinary()
    };
    (inventory, id, BTreeMap::from([(id, facts)]))
}

fn plan(history: &History, inventory: &Inventory, facts: &BTreeMap<ItemId, Facts>) -> Plan {
    let before = stock(inventory, 0);
    let preview = history.preview(before, batch(facts)).unwrap();
    history.prepare(before, batch(facts), &preview).unwrap()
}

fn salvaged() -> (History, Inventory, Item) {
    let (mut inventory, id, facts) = single();
    let mut history = History::new(2);
    let plan = plan(&history, &inventory, &facts);
    let item = inventory.remove_from_storage(id).unwrap();
    plan.finish(&mut history, stock(&inventory, 3)).unwrap();
    (history, inventory, item)
}

fn insert(inventory: &Inventory, item: Item) -> Inventory {
    let mut storage = inventory.storage().to_vec();
    storage.push(item);
    Inventory::restore(
        inventory.last_item_id(),
        inventory.heroes().map(|(hero, gear)| (hero, gear.clone())),
        storage,
    )
    .unwrap()
}

#[test]
fn новая_партия_должна_дать_показанный_выход_и_сохранить_старую_вещь() {
    let mut inventory = Inventory::new(HeroId::FIRST);
    let old = issue(&mut inventory, Quality::Gray);
    let after = inventory.last_item_id();
    let gray = issue(&mut inventory, Quality::Gray);
    let green = issue(&mut inventory, Quality::Green);
    let set = issue(&mut inventory, Quality::Green);
    let pinned = issue(&mut inventory, Quality::Gray);
    let blue = issue(&mut inventory, Quality::Blue);
    inventory.set_pinned(pinned, true).unwrap();
    let mut facts: BTreeMap<_, _> = inventory
        .storage()
        .iter()
        .map(|item| (item.id(), ordinary()))
        .collect();
    facts.get_mut(&set).unwrap().part = Part::Repeat;
    let input = Batch {
        scope: Scope::Arrivals { after },
        ..batch(&facts)
    };
    let mut history = History::new(2);
    let before = stock(&inventory, 6);
    let preview = history.preview(before, input).unwrap();
    assert_eq!(
        preview.summary(),
        Summary {
            kept: 3,
            salvaged: 2,
            metal: 2
        }
    );
    assert_eq!(
        preview
            .rows()
            .iter()
            .map(|row| (row.item.id(), row.decision))
            .collect::<Vec<_>>(),
        [
            (gray, Decision::ByQuality(NonZeroU64::MIN)),
            (green, Decision::ByQuality(NonZeroU64::MIN)),
            (set, Decision::Keep(Keep::SetException)),
            (pinned, Decision::Keep(Keep::Pinned)),
            (blue, Decision::Keep(Keep::Quality)),
        ]
    );
    let plan = history.prepare(before, input, &preview).unwrap();
    let Action::Salvage(receipts) = plan.action() else {
        panic!()
    };
    for receipt in receipts {
        assert_eq!(
            inventory.remove_from_storage(receipt.item.id()).unwrap(),
            receipt.item
        );
    }
    assert_eq!(plan.metal_after(), 8);
    plan.finish(&mut history, stock(&inventory, 8)).unwrap();
    assert_eq!(
        inventory.storage().iter().map(Item::id).collect::<Vec<_>>(),
        [old, set, pinned, blue]
    );
}

#[test]
fn фильтр_не_должен_работать_без_явного_включения() {
    let (inventory, _, facts) = single();
    let input = Batch {
        scope: Scope::Arrivals {
            after: ItemId::new(1).unwrap(),
        },
        rules: Rules {
            gray: Rule::Salvage,
            ..Rules::default()
        },
        facts: &facts,
    };
    let preview = History::new(2)
        .preview(stock(&inventory, 0), input)
        .unwrap();
    assert_eq!(preview.rows()[0].decision, Decision::Keep(Keep::Disabled));
}

#[test]
fn автоматическая_команда_не_должна_подтверждать_просмотр_всего_склада() {
    let (inventory, _, facts) = single();
    let before = stock(&inventory, 0);
    let history = History::new(2);
    let preview = history.preview(before, batch(&facts)).unwrap();
    let arrivals = Batch {
        scope: Scope::Arrivals {
            after: ItemId::new(1).unwrap(),
        },
        ..batch(&facts)
    };
    assert_eq!(
        history.prepare(before, arrivals, &preview),
        Err(Error::Stale)
    );
}

#[test]
fn защита_должна_иметь_приоритет_над_исключением_и_качеством() {
    let (inventory, id, _) = single();
    let excluded = Facts {
        excluded: true,
        ..ordinary()
    };
    for (facts, reason) in [
        (
            Facts {
                unique: true,
                ..excluded
            },
            Keep::Unique,
        ),
        (
            Facts {
                target: true,
                ..excluded
            },
            Keep::Target,
        ),
        (
            Facts {
                returning: true,
                ..excluded
            },
            Keep::Returning,
        ),
        (
            Facts {
                part: Part::First,
                ..excluded
            },
            Keep::FirstPart,
        ),
        (
            Facts {
                permission: Permission::Forbidden,
                ..excluded
            },
            Keep::Forbidden,
        ),
        (excluded, Keep::Excluded),
    ] {
        let map = BTreeMap::from([(id, facts)]);
        let preview = History::new(2)
            .preview(stock(&inventory, 0), batch(&map))
            .unwrap();
        assert_eq!(preview.rows()[1].decision, Decision::Keep(reason));
    }
}

#[test]
fn неизвестность_должна_сохранить_вещь() {
    let (inventory, _, _) = single();
    let preview = History::new(2)
        .preview(stock(&inventory, 0), batch(&BTreeMap::new()))
        .unwrap();
    assert_eq!(preview.rows()[1].decision, Decision::Keep(Keep::Unknown));
}

#[test]
fn надетая_вещь_не_должна_попадать_под_разбор() {
    let (mut inventory, id, facts) = single();
    inventory.equip(HeroId::FIRST, id).unwrap();
    let preview = History::new(2)
        .preview(stock(&inventory, 0), batch(&facts))
        .unwrap();
    assert_eq!(preview.rows()[1].decision, Decision::Keep(Keep::Equipped));
}

#[test]
fn партия_должна_сохранить_последний_пригодный_клинок_с_учётом_заточки() {
    let mut inventory =
        Inventory::migrate(HeroId::FIRST, (1, 1), [(2, 4), (3, 2), (4, 1)]).unwrap();
    inventory.sharpen(ItemId::new(3).unwrap()).unwrap();
    let facts = inventory
        .storage()
        .iter()
        .map(|item| (item.id(), ordinary()))
        .collect();
    let preview = History::new(2)
        .preview(stock(&inventory, 0), batch(&facts))
        .unwrap();
    assert_eq!(
        preview.rows()[2].decision,
        Decision::Keep(Keep::LastUsableBlade)
    );
    assert_eq!(preview.summary().salvaged, 2);
}

#[test]
fn закрепление_после_просмотра_должно_отменить_план() {
    let (mut inventory, id, facts) = single();
    let history = History::new(2);
    let preview = history
        .preview(stock(&inventory, 0), batch(&facts))
        .unwrap();
    inventory.set_pinned(id, true).unwrap();
    assert_eq!(
        history.prepare(stock(&inventory, 0), batch(&facts), &preview),
        Err(Error::Stale)
    );
}

#[test]
fn смена_ревизии_должна_отменить_план_при_тех_же_вещах() {
    let (inventory, _, facts) = single();
    let history = History::new(2);
    let before = stock(&inventory, 0);
    let preview = history.preview(before, batch(&facts)).unwrap();
    assert_eq!(
        history.prepare(
            Stock {
                revision: 6,
                ..before
            },
            batch(&facts),
            &preview
        ),
        Err(Error::Stale)
    );
}

#[test]
fn сумма_партии_не_должна_переполняться() {
    let (mut inventory, _, mut facts) = single();
    let id = issue(&mut inventory, Quality::Gray);
    facts.insert(
        id,
        Facts {
            permission: Permission::Allowed(NonZeroU64::MAX),
            ..ordinary()
        },
    );
    assert_eq!(
        History::new(2).preview(stock(&inventory, 0), batch(&facts)),
        Err(Error::MetalOverflow)
    );
}

#[test]
fn переполнение_остатка_не_должно_разрешать_разбор() {
    let (inventory, _, facts) = single();
    let history = History::new(2);
    let before = stock(&inventory, u64::MAX);
    let preview = history.preview(before, batch(&facts)).unwrap();
    assert_eq!(
        history.prepare(before, batch(&facts), &preview),
        Err(Error::MetalOverflow)
    );
}

#[test]
fn сохранённая_вещь_не_должна_открывать_возврат() {
    let (inventory, _, facts) = single();
    let mut history = History::new(2);
    let plan = plan(&history, &inventory, &facts);
    assert_eq!(
        plan.finish(&mut history, stock(&inventory, 3)),
        Err(Error::WrongOwnership)
    );
    assert_eq!(history, History::new(2));
}

#[test]
fn удаление_другого_экземпляра_не_должно_открывать_возврат() {
    let (mut inventory, _, facts) = single();
    let other = issue(&mut inventory, Quality::Gray);
    let mut history = History::new(2);
    let plan = plan(&history, &inventory, &facts);
    inventory.remove_from_storage(other).unwrap();
    assert_eq!(
        plan.finish(&mut history, stock(&inventory, 3)),
        Err(Error::WrongOwnership)
    );
}

#[test]
fn нехватка_должна_показать_исходную_цену_и_разрешить_новую_попытку() {
    let (history, inventory, item) = salvaged();
    assert_eq!(
        history.offer(stock(&inventory, 2), item.id()),
        Err(Error::InsufficientMetal {
            price: 3,
            available: 2
        })
    );
    assert_eq!(
        history
            .offer(stock(&inventory, 3), item.id())
            .unwrap()
            .receipt()
            .metal
            .get(),
        3
    );
}

#[test]
fn повторное_владение_у_героя_должно_запретить_возврат() {
    let (history, inventory, item) = salvaged();
    let mut restored = insert(&inventory, item);
    restored.equip(HeroId::FIRST, item.id()).unwrap();
    assert_eq!(
        history.offer(stock(&restored, 3), item.id()),
        Err(Error::AlreadyOwned)
    );
}

#[test]
fn отправление_должно_закрыть_уже_показанное_предложение() {
    let (history, inventory, item) = salvaged();
    let before = stock(&inventory, 3);
    let offer = history.offer(before, item.id()).unwrap();
    assert_eq!(
        history.prepare_return(
            Stock {
                last_attempt: 3,
                ..before
            },
            &offer
        ),
        Err(Error::Stale)
    );
}

#[test]
fn неполная_оплата_не_должна_погашать_возврат() {
    let (mut history, inventory, item) = salvaged();
    let before = stock(&inventory, 3);
    let offer = history.offer(before, item.id()).unwrap();
    let plan = history.prepare_return(before, &offer).unwrap();
    let restored = insert(&inventory, item);
    assert_eq!(
        plan.finish(&mut history, stock(&restored, 1)),
        Err(Error::WrongBalance)
    );
    assert_eq!(history.offer(before, item.id()), Ok(offer));
}

#[test]
fn возврат_не_должен_принимать_подмену_заточки() {
    let (mut history, inventory, item) = salvaged();
    let before = stock(&inventory, 3);
    let offer = history.offer(before, item.id()).unwrap();
    let plan = history.prepare_return(before, &offer).unwrap();
    let changed = insert(&inventory, item.sharpened().unwrap());
    assert_eq!(
        plan.finish(&mut history, stock(&changed, 0)),
        Err(Error::WrongOwnership)
    );
}

#[test]
fn оплаченный_возврат_должен_погаситься_один_раз_и_после_загрузки() {
    let (mut history, inventory, item) = salvaged();
    let before = stock(&inventory, 7);
    let offer = history.offer(before, item.id()).unwrap();
    let plan = history.prepare_return(before, &offer).unwrap();
    let Action::Return(receipt) = plan.action() else {
        panic!()
    };
    assert_eq!(receipt.item, item);
    assert_eq!(plan.metal_after(), 4);
    let restored = insert(&inventory, receipt.item);
    plan.finish(&mut history, stock(&restored, 4)).unwrap();
    let loaded = History::restore(2, &restored, history.snapshot()).unwrap();
    assert_eq!(
        loaded.prepare_return(before, &offer),
        Err(Error::AlreadyReturned)
    );
    let facts = BTreeMap::from([(item.id(), ordinary())]);
    let preview = loaded.preview(stock(&restored, 4), batch(&facts)).unwrap();
    assert_eq!(preview.rows()[1].decision, Decision::Keep(Keep::Returning));
}

#[test]
fn загрузка_должна_сохранить_снимок_вещи_и_цену_до_возврата() {
    let (history, inventory, item) = salvaged();
    let loaded = History::restore(2, &inventory, history.snapshot()).unwrap();
    let offer = loaded.offer(stock(&inventory, 3), item.id()).unwrap();
    assert_eq!(
        offer.receipt(),
        Receipt {
            item,
            metal: NonZeroU64::new(3).unwrap()
        }
    );
}

#[test]
fn загрузка_не_должна_возобновлять_просроченный_возврат() {
    let (history, inventory, _) = salvaged();
    assert_eq!(
        History::restore(3, &inventory, history.snapshot()),
        Err(Error::Stale)
    );
}

#[test]
fn отчёт_с_повтором_номера_не_должен_загружаться() {
    let (history, inventory, _) = salvaged();
    let mut snapshot = history.snapshot();
    snapshot.entries.push(snapshot.entries[0]);
    assert_eq!(
        History::restore(2, &inventory, snapshot),
        Err(Error::WrongOwnership)
    );
}

#[test]
fn статус_должен_брать_цену_из_квитанции_до_следующей_отправки() {
    let (history, inventory, item) = salvaged();
    let entry = history.entry(item.id()).unwrap();
    let before = stock(&inventory, 3);
    assert_eq!(
        history.return_status(stock(&inventory, 1), entry),
        ReturnStatus::Missing(2)
    );
    assert_eq!(
        history.return_status(before, entry),
        ReturnStatus::Available
    );
    let shown = history.offer(before, item.id()).unwrap();
    let after = Stock {
        last_attempt: 3,
        ..before
    };
    let next = History::new(3);
    assert_eq!(next.return_status(after, entry), ReturnStatus::Expired);
    assert_eq!(next.prepare_return(after, &shown), Err(Error::Unavailable));
    assert!(next.snapshot().entries.is_empty());
}
