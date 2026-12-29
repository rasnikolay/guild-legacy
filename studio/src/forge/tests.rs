use super::*;
use crate::ids::HeroId;
use crate::inventory::{ItemDef, ItemSpec, Quality, Slot};
use Action::{Salvage, Sharpen};

fn hero() -> HeroId {
    HeroId::new(1).unwrap()
}

fn target() -> ItemId {
    ItemId::new(2).unwrap()
}

fn blades(worn: u32, stored: u32) -> Inventory {
    Inventory::migrate(hero(), (1, worn), [(2, stored)]).unwrap()
}

fn amount(gold: u64, metal: u64) -> Amount {
    Amount { gold, metal }
}

fn funds(gold: u64, metal: u64) -> Treasury {
    Treasury::from_validated(amount(gold, metal), 1)
}

fn offer(inventory: &Inventory, treasury: &Treasury, action: Action) -> Preview {
    preview(inventory, treasury, 41, target(), action).unwrap()
}

fn assert_rejected(
    inventory: &mut Inventory,
    treasury: &mut Treasury,
    revision: u64,
    expected: &Preview,
    error: ForgeError,
) {
    let before = (inventory.clone(), *treasury);
    assert_eq!(confirm(inventory, treasury, revision, expected), Err(error));
    assert_eq!((&*inventory, *treasury), (&before.0, before.1));
}

#[test]
fn просмотр_должен_показать_один_шаг_и_остатки_без_записи() {
    let inventory = blades(3, 5);
    let treasury = funds(10, 6);
    let view = offer(&inventory, &treasury, Sharpen);
    assert_eq!(view.expected_revision(), 41);
    assert_eq!(view.location(), Location::Storage);
    assert_eq!(view.item(), *inventory.item(target()).unwrap());
    assert_eq!((view.item().level(), view.item().value()), (0, 5));
    let Change::Sharpen { after, cost, limit } = view.change() else {
        panic!()
    };
    assert_eq!((after.level(), after.value(), limit), (1, 6, 3));
    assert_eq!(cost, amount(3, 2));
    assert_eq!(view.balance_before(), amount(10, 6));
    assert_eq!(view.balance_after(), Ok(amount(7, 4)));
}

#[test]
fn повтор_не_должен_оплатить_вторую_ступень_даже_при_достаточном_остатке() {
    let mut inventory = blades(3, 5);
    let mut treasury = funds(10, 6);
    let first = offer(&inventory, &treasury, Sharpen);
    confirm(&mut inventory, &mut treasury, 41, &first).unwrap();
    assert_rejected(
        &mut inventory,
        &mut treasury,
        42,
        &first,
        ForgeError::StalePreview,
    );
    assert_eq!(inventory.item(target()).unwrap().level(), 1);
    assert_eq!(treasury, funds(7, 4));
    let second = preview(&inventory, &treasury, 42, target(), Sharpen).unwrap();
    confirm(&mut inventory, &mut treasury, 42, &second).unwrap();
    assert_eq!(inventory.item(target()).unwrap().level(), 2);
    assert_eq!(treasury, funds(3, 2));
}

#[test]
fn подтверждение_должно_сверять_ревизию_при_тех_же_условиях() {
    let mut inventory = blades(3, 5);
    let mut treasury = funds(10, 6);
    let view = offer(&inventory, &treasury, Sharpen);
    assert_rejected(
        &mut inventory,
        &mut treasury,
        42,
        &view,
        ForgeError::StalePreview,
    );
}

#[test]
fn подтверждение_должно_сверять_ступень_даже_без_смены_ревизии() {
    let mut inventory = blades(3, 5);
    let mut treasury = funds(10, 6);
    let view = offer(&inventory, &treasury, Sharpen);
    inventory.sharpen(target()).unwrap();
    assert_rejected(
        &mut inventory,
        &mut treasury,
        41,
        &view,
        ForgeError::StalePreview,
    );
}

#[test]
fn заточка_должна_запросить_новый_просмотр_после_смены_места() {
    let mut inventory = blades(3, 5);
    let mut treasury = funds(10, 6);
    let view = offer(&inventory, &treasury, Sharpen);
    inventory.equip(hero(), target()).unwrap();
    assert_rejected(
        &mut inventory,
        &mut treasury,
        41,
        &view,
        ForgeError::StalePreview,
    );
}

#[test]
fn подтверждение_должно_сверять_показанную_цену_при_той_же_ревизии() {
    let mut inventory = blades(3, 5);
    let mut treasury = funds(10, 6);
    let mut view = offer(&inventory, &treasury, Sharpen);
    let Change::Sharpen { cost, .. } = &mut view.change else {
        panic!()
    };
    cost.gold = 4;
    assert_rejected(
        &mut inventory,
        &mut treasury,
        41,
        &view,
        ForgeError::StalePreview,
    );
}

#[test]
fn подтверждение_должно_сверять_остатки_даже_когда_денег_хватает() {
    let mut inventory = blades(3, 5);
    let mut treasury = funds(12, 6);
    let view = offer(&inventory, &funds(10, 6), Sharpen);
    assert_rejected(
        &mut inventory,
        &mut treasury,
        41,
        &view,
        ForgeError::StalePreview,
    );
}

#[test]
fn заточка_должна_сохранить_закрепление_и_владельца_на_всех_ступенях() {
    let mut inventory = blades(3, 5);
    inventory.equip(hero(), target()).unwrap();
    inventory.set_pinned(target(), true).unwrap();
    let original = inventory.item(target()).unwrap().issued();
    let mut treasury = funds(12, 6);
    for (revision, level, remaining) in [
        (41, 1, funds(9, 4)),
        (42, 2, funds(5, 2)),
        (43, 3, funds(0, 0)),
    ] {
        let view = preview(&inventory, &treasury, revision, target(), Sharpen).unwrap();
        confirm(&mut inventory, &mut treasury, revision, &view).unwrap();
        let item = inventory
            .equipped(hero())
            .unwrap()
            .get(Slot::Blade)
            .unwrap();
        assert_eq!(item.issued(), original);
        assert!(item.pinned());
        assert_eq!(item.level(), level);
        assert_eq!(treasury, remaining);
    }
}

#[test]
fn заточка_не_должна_превышать_третью_ступень() {
    let mut inventory = blades(3, 5);
    let mut treasury = funds(12, 6);
    for _ in 0..3 {
        inventory.sharpen(target()).unwrap();
    }
    let view = offer(&blades(3, 5), &treasury, Sharpen);
    assert_rejected(
        &mut inventory,
        &mut treasury,
        41,
        &view,
        ForgeError::Inventory(InventoryError::LevelLimit),
    );
}

#[test]
fn заточка_не_должна_списывать_цену_при_переполнении_параметра() {
    let mut inventory = blades(3, u32::MAX);
    let mut treasury = funds(10, 6);
    let view = offer(&blades(3, 5), &treasury, Sharpen);
    assert_rejected(
        &mut inventory,
        &mut treasury,
        41,
        &view,
        ForgeError::Inventory(InventoryError::ValueOverflow),
    );
}

#[test]
fn дефицит_должен_сохранить_прогноз_и_исключить_частичную_оплату() {
    let mut inventory = blades(3, 5);
    let mut treasury = funds(1, 1);
    let view = offer(&inventory, &treasury, Sharpen);
    let error = TreasuryError::InsufficientFunds {
        missing: amount(2, 1),
    };
    assert_eq!(view.balance_after(), Err(error));
    assert!(matches!(view.change(), Change::Sharpen { cost, .. } if cost == amount(3, 2)));
    assert_rejected(
        &mut inventory,
        &mut treasury,
        41,
        &view,
        ForgeError::Treasury(error),
    );
}

#[test]
fn кузница_должна_проверять_доступ_для_обеих_операций() {
    let mut inventory = blades(3, 5);
    let mut treasury = Treasury::from_validated(amount(10, 6), 0);
    for action in [Sharpen, Salvage] {
        let view = offer(&inventory, &funds(10, 6), action);
        assert_rejected(
            &mut inventory,
            &mut treasury,
            41,
            &view,
            ForgeError::Treasury(TreasuryError::ForgeLocked),
        );
    }
}

#[test]
fn разбор_должен_вернуть_один_металл_один_раз_и_сохранить_номер_выдачи() {
    let mut inventory = blades(3, 5);
    inventory.sharpen(target()).unwrap();
    let mut treasury = funds(7, 4);
    let view = offer(&inventory, &treasury, Salvage);
    assert_eq!(view.change(), Change::Salvage { metal_yield: 1 });
    assert_eq!(view.balance_after(), Ok(amount(7, 5)));
    confirm(&mut inventory, &mut treasury, 41, &view).unwrap();
    assert_eq!(inventory.item(target()), None);
    assert_eq!(inventory.last_item_id(), target());
    assert_eq!(treasury, funds(7, 5));
    assert_rejected(
        &mut inventory,
        &mut treasury,
        41,
        &view,
        ForgeError::Inventory(InventoryError::UnknownItem),
    );
}

#[test]
fn разбор_не_должен_удалить_вещь_при_переполнении_металла() {
    let mut inventory = blades(3, 5);
    let mut treasury = funds(7, u64::MAX);
    let view = offer(&inventory, &treasury, Salvage);
    assert_eq!(view.balance_after(), Err(TreasuryError::MetalOverflow));
    assert_rejected(
        &mut inventory,
        &mut treasury,
        41,
        &view,
        ForgeError::Treasury(TreasuryError::MetalOverflow),
    );
}

#[test]
fn разбор_должен_повторно_проверить_закрепление() {
    let mut inventory = blades(3, 5);
    let mut treasury = funds(2, 0);
    let view = offer(&inventory, &treasury, Salvage);
    inventory.set_pinned(target(), true).unwrap();
    assert_rejected(
        &mut inventory,
        &mut treasury,
        41,
        &view,
        ForgeError::Inventory(InventoryError::Pinned),
    );
}

#[test]
fn разбор_не_должен_удалить_вещь_надетую_после_просмотра() {
    let mut inventory = blades(3, 5);
    let mut treasury = funds(2, 0);
    let view = offer(&inventory, &treasury, Salvage);
    inventory.equip(hero(), target()).unwrap();
    assert_rejected(
        &mut inventory,
        &mut treasury,
        41,
        &view,
        ForgeError::Inventory(InventoryError::NotInStorage),
    );
}

#[test]
fn разбор_должен_защитить_последний_клинок_на_пороге_с_учётом_заточки() {
    let mut inventory = blades(1, 2);
    inventory.sharpen(target()).unwrap();
    inventory
        .issue(ItemSpec {
            def: ItemDef::Chest,
            base: 9,
            quality: Quality::Gray,
            property: None,
        })
        .unwrap();
    let mut treasury = funds(2, 0);
    let mut previous = blades(3, 2);
    previous.sharpen(target()).unwrap();
    let view = offer(&previous, &treasury, Salvage);
    assert_rejected(
        &mut inventory,
        &mut treasury,
        41,
        &view,
        ForgeError::LastUsableBlade,
    );
}

#[test]
fn разбор_должен_учесть_другой_подходящий_клинок_на_складе() {
    let mut inventory = Inventory::migrate(hero(), (1, 1), [(2, 5), (3, 3)]).unwrap();
    let mut treasury = funds(2, 0);
    let view = offer(&inventory, &treasury, Salvage);
    confirm(&mut inventory, &mut treasury, 41, &view).unwrap();
    assert_eq!(inventory.storage().len(), 1);
    assert_eq!(inventory.storage()[0].id().get(), 3);
    assert_eq!(treasury, funds(2, 1));
}

#[test]
fn защита_не_должна_запрещать_разбор_слабого_клинка() {
    let mut inventory = blades(1, 2);
    let mut treasury = funds(2, 0);
    let view = offer(&inventory, &treasury, Salvage);
    confirm(&mut inventory, &mut treasury, 41, &view).unwrap();
    assert!(inventory.storage().is_empty());
}
