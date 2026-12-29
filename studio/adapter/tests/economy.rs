use guild_studio::{Legacy, arena::Arena, progress, smith, wire};
use guild_systems::{
    campaign::{Command, ENCOUNTERS, Error, FOUNDER, State},
    forge::{self, Action, ForgeError, Preview},
    growth::PersonalChoice,
    ids::ItemId,
    inventory::{Equipment, Item, Slot, Source},
    loadouts::{Plan, Preset},
    treasury::Amount,
};
use sha2::{Digest, Sha256};
use std::num::NonZeroU128;

fn fresh() -> State {
    State::new(NonZeroU128::MIN, "r02", "Тест", "Рен").unwrap()
}

fn reopen(s: &State) -> State {
    let restored = wire::decode(&wire::encode(s).unwrap()).unwrap();
    assert!(&restored == s, "Состояние изменилось при чтении");
    restored
}

fn save(s: &State, command: Command) -> State {
    reopen(&s.apply(s.revision, command).unwrap().unwrap())
}

fn migrate(bytes: &[u8]) -> State {
    reopen(&wire::migrate(&Legacy::decode(bytes).unwrap()).unwrap())
}

fn gear(s: &State) -> &Equipment {
    s.inventory.equipped(FOUNDER).unwrap()
}

fn blade(s: &State) -> &Item {
    gear(s).get(Slot::Blade).unwrap()
}

fn offer(s: &State, id: ItemId, action: Action) -> Result<Preview, ForgeError> {
    forge::preview(&s.inventory, &s.treasury, s.revision, id, action)
}

// Старый клинок остаётся защищённым, пока явно не обновили первый набор.
fn release_previous(s: &State, old: ItemId) -> State {
    let salvage = offer(s, old, Action::Salvage).unwrap();
    assert!(matches!(
        s.apply(s.revision, Command::Forge(Box::new(salvage))),
        Err(Error::Invalid(
            "Вещь нужна сохранённому набору. Сначала измените набор."
        ))
    ));
    let name = &s.loadouts[0].get(Preset::First).name;
    let update = Plan::new(s, FOUNDER, Preset::First, Some(name)).unwrap();
    save(s, Command::Loadout(Box::new(update)))
}

fn forge(s: &State, id: ItemId, action: Action) -> State {
    let offer = offer(s, id, action).unwrap();
    let after = save(s, Command::Forge(Box::new(offer)));
    assert_eq!(after.treasury.balance(), offer.balance_after().unwrap());
    after
}

fn expedition(s: &State, speed: u8, strike: bool) -> State {
    let mut next = save(s, Command::Begin);
    let mut total = 0;
    for encounter in 1..=ENCOUNTERS {
        let point = next.active.unwrap();
        assert_eq!(point.encounter, encounter);
        let mut arena = Arena::new(&next).unwrap();
        if strike {
            assert!(arena.strike_selected());
        }
        for _ in 0..2000 {
            arena.pulse(speed).unwrap();
            if arena.result().is_some() {
                break;
            }
        }
        let (won, steps) = arena.result().expect("Встреча не завершилась");
        total += steps;
        next = save(&next, Command::Finish { point, won, steps });
        if !won || encounter == ENCOUNTERS {
            assert!(next.active.is_none());
            let last = next.last.unwrap();
            assert_eq!(last.steps, total);
            assert_eq!(last.reward.is_some(), won);
            return next;
        }
    }
    unreachable!()
}

fn win(s: &State, speed: u8) -> State {
    let next = expedition(s, speed, false);
    assert_eq!(next.treasury.wins(), s.treasury.wins() + 1);
    next
}

// Оставляем первую добытую вещь каждого вида. Все остальные остаются на складе.
fn collect(s: &State, speed: u8) -> State {
    let next = win(s, speed);
    let reward = next.last.unwrap().reward.unwrap();
    match gear(&next).get(reward.spec.def.slot()) {
        Some(item) if item.issued().source == Source::Route => next,
        _ => save(&next, Command::Equip(reward.id)),
    }
}

#[test]
fn новый_герой_должен_заполнить_четыре_места_за_один_цикл() {
    let mut s = fresh();
    for _ in 0..6 {
        s = collect(&s, 4);
    }
    for slot in [Slot::Blade, Slot::Chest, Slot::Gloves, Slot::Boots] {
        assert_eq!(gear(&s).get(slot).unwrap().issued().source, Source::Route);
    }
    assert_eq!(win(&s, 4).treasury.wins(), 7);
}

#[test]
fn ускорение_не_должно_менять_итоги_походов_при_смене_снаряжения() {
    let mut normal = fresh();
    let mut fast = normal.clone();
    for attempt in 1..=6 {
        normal = collect(&normal, 1);
        fast = collect(&fast, 4);
        assert!(normal == fast, "Разные состояния после похода {attempt}");
    }
}

#[test]
fn разбор_запасов_должен_оплатить_три_ступени_и_сохранить_комплект_для_похода() {
    let mut s = fresh();
    for _ in 0..7 {
        s = collect(&s, 4);
    }
    let id = blade(&s).id();
    let before = s.last.unwrap().steps;
    let old = s.loadouts[0].get(Preset::First).slots[Slot::Blade as usize].unwrap();
    s = release_previous(&s, old);
    let spares: Vec<_> = s.inventory.storage().iter().map(Item::id).collect();
    for spare in spares {
        s = forge(&s, spare, Action::Salvage);
    }
    for _ in 0..3 {
        s = forge(&s, id, Action::Sharpen);
    }
    assert_eq!(s.treasury.balance(), Amount { gold: 23, metal: 0 });
    let next = win(&s, 4);
    assert_eq!((blade(&next).id(), blade(&next).level()), (id, 3));
    assert!(next.last.unwrap().steps < before);
    assert_eq!(gear(&next).items().count(), 4);
    assert_eq!(next.inventory.storage().len(), 1);
}

#[test]
fn серия_походов_должна_открыть_личный_выбор_на_пятом_уровне() {
    let mut s = fresh();
    for _ in 0..15 {
        s = collect(&s, 4);
    }
    let options = |s: &State| {
        progress::view(s, "test")["options"]
            .as_array()
            .unwrap()
            .len()
    };
    assert_eq!((s.progress.level(), options(&s)), (4, 0));
    let s = win(&s, 4);
    assert_eq!((s.progress.level(), options(&s)), (5, 2));

    let start_hp = |state: &State| {
        let arena = Arena::new(&save(state, Command::Begin)).unwrap();
        arena.view()["hero_hp"].as_u64().unwrap()
    };
    let chosen = save(&s, Command::Choose(PersonalChoice::Health));
    assert_eq!(start_hp(&chosen), start_hp(&s) + 5);
    assert_eq!(
        win(&chosen, 4).progress.choice(),
        Some(PersonalChoice::Health)
    );
}

#[test]
fn разбор_после_переноса_v3_должен_сохранить_последний_пригодный_клинок() {
    let start = migrate(include_bytes!("fixtures/equipped-v3.json"));
    let original = blade(&start).id();
    let s = win(&start, 4);
    let reward = s.last.unwrap().reward.unwrap().id;
    let weak = s
        .inventory
        .storage()
        .iter()
        .min_by_key(|i| i.value())
        .unwrap()
        .id();
    let s = save(&s, Command::Equip(weak));
    let s = release_previous(&s, original);
    let s = forge(&s, original, Action::Salvage);
    let s = forge(&s, reward, Action::Salvage);
    let lost = expedition(&s, 4, true);
    assert!(lost.last.unwrap().reward.is_none());

    let [last] = lost.inventory.storage() else {
        panic!("После разбора ожидалась одна запасная вещь");
    };
    let last = last.id();
    assert!(matches!(
        offer(&lost, last, Action::Salvage),
        Err(ForgeError::LastUsableBlade)
    ));
    let card = smith::view(&lost, last, "test").unwrap();
    assert_eq!(card["salvage"]["allowed"].as_bool(), Some(false));
    let rescued = save(&lost, Command::Equip(last));
    assert_eq!(win(&rescued, 4).treasury.wins(), 2);
}

// Порядок полей входит в контрольную сумму v2. Оба предела проходят штатный decode.
fn v2(damage: u32, experience: u32) -> State {
    let identity = format!(
        r#"{{"campaign_id":"ffffffffffffffffffffffffffffffff","story":"test","guild":"Тест","revision":{}}}"#,
        i64::MAX,
    );
    let equipped = format!(r#"{{"id":{},"damage":{damage}}}"#, u64::MAX);
    let body = format!(
        r#"{{"identity":{identity},"equipped":{equipped},"storage":[],"experience":{experience}}}"#
    );
    let checksum = Sha256::digest(body.as_bytes());
    let json =
        format!(r#"{{"kind":"guild-legacy","format":2,"body":{body},"checksum":"{checksum:x}"}}"#);
    migrate(json.as_bytes())
}

#[test]
fn перенос_v2_должен_позволить_играть_за_пределами_старых_счётчиков() {
    let start = v2(u32::MAX, u32::MAX);
    let s = expedition(&start, 4, true);
    assert_eq!(s.progress.total_experience(), u64::from(u32::MAX) + 25);
    assert!(s.revision > i64::MAX as u64);
    let id = s.last.unwrap().reward.unwrap().id;
    assert_eq!(id.get(), u128::from(u64::MAX) + 1);
    let equipped = save(&s, Command::Equip(id));
    let upgraded = forge(&equipped, id, Action::Sharpen);
    assert_eq!(blade(&win(&upgraded, 4)).level(), 1);
}

#[test]
fn перенос_v2_без_запасов_должен_оставить_путь_к_первой_победе() {
    let start = v2(1, 0);
    let original = blade(&start).id();
    let lost = expedition(&start, 4, true);
    assert!(lost.last.unwrap().reward.is_none());
    let [spare] = lost.inventory.storage() else {
        panic!("После переноса ожидалась одна запасная вещь");
    };
    let ready = save(&lost, Command::Equip(spare.id()));
    let won = win(&ready, 4);
    assert_eq!(won.inventory.item(original).unwrap().value(), 1);
    assert!(won.last.unwrap().reward.unwrap().id > spare.id());
}
