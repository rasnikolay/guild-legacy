use super::*;
use crate::inventory::{ItemDef, ItemSpec, Quality};
use Preset::{First, Second};

const OWNER: HeroId = HeroId::FIRST;

fn other() -> HeroId {
    HeroId::new(2).unwrap()
}

fn context() -> Context<'static> {
    Context {
        hero: OWNER,
        generation: 1,
        revision: 42,
        busy_heroes: &[],
        busy_items: &[],
    }
}

fn issue(inventory: &mut Inventory, def: ItemDef) -> ItemId {
    inventory
        .issue(ItemSpec {
            def,
            base: 8,
            quality: Quality::Gray,
            property: None,
        })
        .unwrap()
        .id
}

fn fixture() -> (Inventory, Loadouts, ItemId, ItemId) {
    let mut inventory = Inventory::new(OWNER);
    let mut sets = Loadouts::migrate(OWNER, &inventory).unwrap();
    let blade = issue(&mut inventory, ItemDef::Blade);
    let boots = issue(&mut inventory, ItemDef::Boots);
    let mut set = Loadout::empty("Запасной");
    set.slots[Slot::Blade as usize] = Some(blade);
    set.slots[Slot::Boots as usize] = Some(boots);
    sets.save(Second, set, &inventory).unwrap();
    (inventory, sets, blade, boots)
}

#[test]
fn перенос_должен_запомнить_текущее_снаряжение_только_в_первом_наборе() {
    let mut inventory = Inventory::migrate(OWNER, (u64::MAX, 7), [(2, 6)]).unwrap();
    let chest = issue(&mut inventory, ItemDef::Chest);
    inventory.equip(OWNER, chest).unwrap();
    inventory.sharpen(chest).unwrap();
    let before = inventory.clone();
    let sets = Loadouts::migrate(OWNER, &inventory).unwrap();
    assert_eq!(
        sets.get(First).slots[..4],
        [ItemId::new(u64::MAX.into()), Some(chest), None, None]
    );
    assert!(sets.get(First).slots[4..].iter().all(Option::is_none));
    assert_eq!(sets.get(Second).slots, [None; Slot::COUNT]);
    let preview = sets.preview(First, &inventory, context()).unwrap();
    assert!(!sets.confirm(preview, &mut inventory, context()).unwrap());
    assert_eq!(inventory, before);
}

#[test]
fn пустой_набор_не_должен_снимать_снаряжение() {
    let inventory = Inventory::new(OWNER);
    let sets = Loadouts::migrate(OWNER, &inventory).unwrap();
    assert_eq!(
        sets.preview(Second, &inventory, context()),
        Err(LoadoutError::Empty)
    );
}

#[test]
fn смена_должна_переместить_вещи_без_выдачи_новых_и_вернуть_прежние() {
    let (mut inventory, sets, blade, boots) = fixture();
    inventory.set_pinned(blade, true).unwrap();
    let before = inventory.clone();
    let preview = sets.preview(Second, &inventory, context()).unwrap();
    assert_eq!(inventory, before);
    assert!(sets.confirm(preview, &mut inventory, context()).unwrap());
    assert_eq!(
        inventory.location(blade),
        Some(Location::Equipped(OWNER, Slot::Blade))
    );
    assert_eq!(
        inventory.location(boots),
        Some(Location::Equipped(OWNER, Slot::Boots))
    );
    assert_eq!(
        inventory.storage(),
        &[*before.equipped(OWNER).unwrap().get(Slot::Blade).unwrap()]
    );
    assert_eq!(inventory.last_item_id(), before.last_item_id());
    let now = Context {
        revision: 43,
        ..context()
    };
    let preview = sets.preview(First, &inventory, now).unwrap();
    assert!(sets.confirm(preview, &mut inventory, now).unwrap());
    assert_eq!(inventory, before);
}

#[test]
fn набор_без_ссылки_на_оружие_должен_сохранить_текущий_клинок() {
    let (mut inventory, mut sets, _, _) = fixture();
    let mut set = sets.get(Second).clone();
    set.slots[Slot::Blade as usize] = None;
    sets.save(Second, set, &inventory).unwrap();
    let blade = sets.get(First).slots[Slot::Blade as usize].unwrap();
    let preview = sets.preview(Second, &inventory, context()).unwrap();
    sets.confirm(preview, &mut inventory, context()).unwrap();
    assert_eq!(
        inventory.location(blade),
        Some(Location::Equipped(OWNER, Slot::Blade))
    );
}

#[test]
fn заточка_должна_быть_видна_в_обоих_наборах_по_одному_id() {
    let (mut inventory, mut sets, blade, _) = fixture();
    let mut set = sets.get(First).clone();
    set.slots[Slot::Blade as usize] = Some(blade);
    sets.save(First, set, &inventory).unwrap();
    inventory.sharpen(blade).unwrap();
    for preset in [First, Second] {
        let view = sets.preview(preset, &inventory, context()).unwrap();
        assert_eq!(
            view.slot(Slot::Blade).after,
            Some(ItemView {
                id: blade,
                level: 1,
                value: 9,
                property: None,
            })
        );
    }
    assert_eq!(
        inventory.items().filter(|item| item.id() == blade).count(),
        1
    );
}

#[test]
fn загрузка_должна_позволить_заменить_потерянную_ссылку_без_восстановления_вещи() {
    let (mut inventory, sets, _, boots) = fixture();
    inventory.remove_from_storage(boots).unwrap();
    let mut restored = Loadouts::restore(
        OWNER,
        [sets.get(First).clone(), sets.get(Second).clone()],
        &inventory,
    )
    .unwrap();
    assert_eq!(
        restored.get(Second).missing(&inventory).collect::<Vec<_>>(),
        [(Slot::Boots, boots)]
    );
    assert_eq!(
        restored.preview(Second, &inventory, context()),
        Err(LoadoutError::Missing {
            slot: Slot::Boots,
            id: boots
        })
    );
    let replacement = issue(&mut inventory, ItemDef::Boots);
    let mut fixed = restored.get(Second).clone();
    fixed.slots[Slot::Boots as usize] = Some(replacement);
    restored.save(Second, fixed, &inventory).unwrap();
    let preview = restored.preview(Second, &inventory, context()).unwrap();
    restored
        .confirm(preview, &mut inventory, context())
        .unwrap();
    assert_eq!(
        inventory.location(replacement),
        Some(Location::Equipped(OWNER, Slot::Boots))
    );
    assert_eq!(inventory.item(boots), None);
}

#[test]
fn сохранение_не_должно_принимать_повтор_одного_id_в_двух_местах() {
    let (inventory, mut sets, blade, _) = fixture();
    let mut set = sets.get(Second).clone();
    set.slots[Slot::Gloves as usize] = Some(blade);
    assert_eq!(
        sets.save(Second, set, &inventory),
        Err(LoadoutError::DuplicateItem(blade))
    );
}

#[test]
fn сохранение_не_должно_заменять_набор_при_ошибке_места() {
    let (inventory, mut sets, _, boots) = fixture();
    let before = sets.clone();
    let mut set = sets.get(Second).clone();
    set.slots.swap(Slot::Chest as usize, Slot::Boots as usize);
    assert_eq!(
        sets.save(Second, set, &inventory),
        Err(LoadoutError::WrongSlot {
            slot: Slot::Chest,
            id: boots
        })
    );
    assert_eq!(sets, before);
}

#[test]
fn загрузка_не_должна_связывать_набор_с_будущей_выдачей() {
    let (inventory, sets, _, _) = fixture();
    let mut set = sets.get(Second).clone();
    let future = ItemId::new(inventory.last_item_id().get() + 1).unwrap();
    set.slots[Slot::Boots as usize] = Some(future);
    assert_eq!(
        Loadouts::restore(OWNER, [sets.get(First).clone(), set], &inventory),
        Err(LoadoutError::Unissued(future))
    );
}

#[test]
fn сохранение_не_должно_принимать_пустое_имя() {
    let (inventory, mut sets, _, _) = fixture();
    assert_eq!(
        sets.save(Second, Loadout::empty("  "), &inventory),
        Err(LoadoutError::InvalidName)
    );
}

#[test]
fn сохранение_не_должно_принимать_одинаковые_имена() {
    let (inventory, mut sets, _, _) = fixture();
    assert_eq!(
        sets.save(Second, Loadout::empty(" Первый "), &inventory),
        Err(LoadoutError::DuplicateName)
    );
}

#[test]
fn перенос_не_должен_создавать_наборы_несуществующего_героя() {
    let inventory = Inventory::new(OWNER);
    assert_eq!(
        Loadouts::migrate(other(), &inventory),
        Err(LoadoutError::UnknownHero(other()))
    );
}

#[test]
fn просмотр_не_должен_принимать_набор_другого_героя() {
    let (mut inventory, sets, _, _) = fixture();
    inventory.add_hero(other()).unwrap();
    let now = Context {
        hero: other(),
        ..context()
    };
    assert_eq!(
        sets.preview(Second, &inventory, now),
        Err(LoadoutError::WrongOwner)
    );
}

fn assert_rejected(
    sets: &Loadouts,
    inventory: &mut Inventory,
    preview: Preview,
    now: Context<'_>,
    error: LoadoutError,
) {
    let before = inventory.clone();
    assert_eq!(sets.confirm(preview, inventory, now), Err(error));
    assert_eq!(*inventory, before);
}

#[test]
fn подтверждение_не_должно_забирать_вещь_у_нового_владельца() {
    let (mut inventory, sets, _, boots) = fixture();
    inventory.add_hero(other()).unwrap();
    let preview = sets.preview(Second, &inventory, context()).unwrap();
    inventory.equip(other(), boots).unwrap();
    assert_rejected(
        &sets,
        &mut inventory,
        preview,
        context(),
        LoadoutError::Occupied {
            id: boots,
            hero: other(),
        },
    );
}

#[test]
fn подтверждение_не_должно_менять_оружие_при_потере_последней_вещи() {
    let (mut inventory, sets, _, boots) = fixture();
    let preview = sets.preview(Second, &inventory, context()).unwrap();
    inventory.remove_from_storage(boots).unwrap();
    assert_rejected(
        &sets,
        &mut inventory,
        preview,
        context(),
        LoadoutError::Missing {
            slot: Slot::Boots,
            id: boots,
        },
    );
}

#[test]
fn подтверждение_не_должно_менять_снаряжение_героя_в_походе() {
    let (mut inventory, sets, _, _) = fixture();
    let preview = sets.preview(Second, &inventory, context()).unwrap();
    let now = Context {
        busy_heroes: &[OWNER],
        ..context()
    };
    assert_rejected(
        &sets,
        &mut inventory,
        preview,
        now,
        LoadoutError::HeroAway(OWNER),
    );
}

#[test]
fn подтверждение_не_должно_надевать_вещь_из_другого_похода() {
    let (mut inventory, sets, _, boots) = fixture();
    let preview = sets.preview(Second, &inventory, context()).unwrap();
    let now = Context {
        busy_items: &[boots],
        ..context()
    };
    assert_rejected(
        &sets,
        &mut inventory,
        preview,
        now,
        LoadoutError::ItemAway(boots),
    );
}

#[test]
fn подтверждение_не_должно_снимать_зарезервированную_вещь() {
    let (mut inventory, sets, _, _) = fixture();
    let gloves = issue(&mut inventory, ItemDef::Gloves);
    inventory.equip(OWNER, gloves).unwrap();
    let preview = sets.preview(Second, &inventory, context()).unwrap();
    let now = Context {
        busy_items: &[gloves],
        ..context()
    };
    assert_rejected(
        &sets,
        &mut inventory,
        preview,
        now,
        LoadoutError::ItemAway(gloves),
    );
}

#[test]
fn подтверждение_не_должно_принимать_старую_ревизию() {
    let (mut inventory, sets, _, _) = fixture();
    let preview = sets.preview(Second, &inventory, context()).unwrap();
    let now = Context {
        revision: 43,
        ..context()
    };
    assert_rejected(
        &sets,
        &mut inventory,
        preview,
        now,
        LoadoutError::StalePreview,
    );
}

#[test]
fn подтверждение_не_должно_принимать_просмотр_предыдущего_сеанса() {
    let (mut inventory, sets, _, _) = fixture();
    let preview = sets.preview(Second, &inventory, context()).unwrap();
    let now = Context {
        generation: 2,
        ..context()
    };
    assert_rejected(
        &sets,
        &mut inventory,
        preview,
        now,
        LoadoutError::StalePreview,
    );
}

#[test]
fn подтверждение_не_должно_принимать_изменённый_набор() {
    let (mut inventory, mut sets, _, _) = fixture();
    let preview = sets.preview(Second, &inventory, context()).unwrap();
    let mut set = sets.get(Second).clone();
    set.slots[Slot::Boots as usize] = None;
    sets.save(Second, set, &inventory).unwrap();
    assert_rejected(
        &sets,
        &mut inventory,
        preview,
        context(),
        LoadoutError::StalePreview,
    );
}

#[test]
fn подтверждение_не_должно_принимать_изменившуюся_заточку() {
    let (mut inventory, sets, blade, _) = fixture();
    let preview = sets.preview(Second, &inventory, context()).unwrap();
    inventory.sharpen(blade).unwrap();
    assert_rejected(
        &sets,
        &mut inventory,
        preview,
        context(),
        LoadoutError::StalePreview,
    );
}

#[test]
fn поход_другого_героя_не_должен_мешать_смене_свободного_снаряжения() {
    let (mut inventory, sets, _, _) = fixture();
    let away = inventory.add_hero(other()).unwrap();
    let now = Context {
        busy_heroes: &[other()],
        busy_items: &[away.id],
        ..context()
    };
    let preview = sets.preview(Second, &inventory, now).unwrap();
    assert!(sets.confirm(preview, &mut inventory, now).unwrap());
    assert_eq!(
        inventory.location(away.id),
        Some(Location::Equipped(other(), Slot::Blade))
    );
}

mod campaign_sets {
    use super::*;
    use crate::campaign::Command;
    use std::num::NonZeroU128;

    fn hero() -> State {
        let mut state = State::new(NonZeroU128::MIN, "test", "Г", "А").unwrap();
        let blade = issue(&mut state.inventory, ItemDef::Blade);
        state.inventory.equip(OWNER, blade).unwrap();
        state
    }

    fn commit(state: &State, plan: Plan) -> State {
        state
            .apply(state.revision, Command::Loadout(Box::new(plan)))
            .unwrap()
            .unwrap()
    }

    #[test]
    fn смена_между_двумя_наборами_должна_вернуть_точные_экземпляры_без_новой_выдачи() {
        let state = hero();
        let plan = Plan::new(&state, OWNER, Second, Some("  Второй клинок ")).unwrap();
        let saved = commit(&state, plan);
        assert_eq!(saved.loadouts[0].get(Second).name, "Второй клинок");
        let first = commit(&saved, Plan::new(&saved, OWNER, First, None).unwrap());
        assert_ne!(first.inventory, state.inventory);
        let second = commit(&first, Plan::new(&first, OWNER, Second, None).unwrap());
        assert_eq!(second.inventory, state.inventory);
    }

    #[test]
    fn повторное_подтверждение_не_должно_заменить_набор() {
        let state = hero();
        let plan = Plan::new(&state, OWNER, Second, Some("Запас")).unwrap();
        let mut updated = commit(&state, plan.clone());
        assert_eq!(
            plan.apply(&mut updated),
            Err(message(LoadoutError::StalePreview))
        );
    }

    #[test]
    fn имя_длиннее_сорока_символов_не_должно_попадать_в_набор() {
        let state = hero();
        assert_eq!(
            Plan::new(&state, OWNER, Second, Some(&"Я".repeat(41))),
            Err(message(LoadoutError::InvalidName))
        );
    }

    #[test]
    fn одинаковые_владельцы_не_должны_заменить_наборы_другого_героя() {
        let mut state = hero();
        state.inventory.add_hero(other()).unwrap();
        state.loadouts.push(state.loadouts[0].clone());
        assert!(validate_all(&state.loadouts, &state.inventory).is_err());
    }
}

#[test]
fn снятие_одной_ссылки_должно_сохранить_защиту_второго_набора() {
    let owner = crate::campaign::FOUNDER;
    let inventory = Inventory::new(owner);
    let mut pair = Loadouts::migrate(owner, &inventory).unwrap();
    let mut copy = pair.get(Preset::First).clone();
    let id = copy.slots[Slot::Blade as usize].unwrap();
    copy.name = "Запас".into();
    pair.save(Preset::Second, copy, &inventory).unwrap();
    let mut all = [pair];
    assert_eq!(
        references(&all, id).collect::<Vec<_>>(),
        [
            (owner, Preset::First, "Первый"),
            (owner, Preset::Second, "Запас")
        ]
    );
    all[0]
        .save(Preset::First, Loadout::empty("Первый"), &inventory)
        .unwrap();
    assert_eq!(protected_by(&all, id), Some("Запас"));
    assert!(check_salvage(&all, id).is_err());
}

#[test]
fn индекс_должен_сохранить_состав_и_порядок_ссылок_при_росте_списка() {
    let pairs: Vec<_> = (1..=80)
        .map(|n| {
            let owner = HeroId::new(n).unwrap();
            let mut pair = Loadouts::migrate(owner, &Inventory::new(owner)).unwrap();
            for (i, set) in pair.sets.iter_mut().enumerate() {
                for (j, slot) in set.slots.iter_mut().enumerate() {
                    *slot = ItemId::new((n as u128 * 7 + (j + i) as u128) % 700 + 1);
                }
            }
            pair
        })
        .collect();
    let index = references_by_item(&pairs);
    for id in (1..=1000).filter_map(ItemId::new) {
        let old: Vec<_> = references(&pairs, id).collect();
        assert_eq!(index.get(&id).map(Vec::as_slice).unwrap_or_default(), old);
    }
}
