use super::*;
use crate::{library::Library, session::Session, store::Store, transfer};
use guild_systems::{
    campaign::Command,
    chapters::Stage,
    ids::HeroId,
    loadouts::{Loadouts, Plan, Preset},
    roster::company::Change,
};

// Исходные байты v7 заданы независимо от нового сериализатора.
fn legacy_bytes() -> Vec<u8> {
    let b = concat!(
        r#"{"id":"135","story":"test","guild":"A","founder":"B","revision":8,"#,
        r#""funds":[0,0,0],"growth":[400,"Attack"],"counter":"4","#,
        r#""gear":[[["1","Blade",8,"Green",{"Group":3},"Route"],5],"#,
        r#"[["2","Chest",4,"Blue",null,"Route"],0],"#,
        r#"[["3","Gloves",2,"Gray",null,"Route"],1],"#,
        r#"[["4","Boots",3,"Green",null,"Route"],0]],"storage":[],"route":[null,null],"#,
        r#""loadouts":[[1,[["A",["1","2","3","4"]],["B",["1",null,null,"4"]]]]],"#,
        r#""grants":[[],null,null],"atlas":[0,0,[],null]}"#
    );
    let checksum = Sha256::digest(b.as_bytes());
    format!(r#"{{"kind":"guild-r02-lab","format":7,"body":{b},"checksum":"{checksum:x}"}}"#)
        .into_bytes()
}

fn step(s: &State, cmd: Command) -> State {
    s.apply(s.revision, cmd).unwrap().unwrap()
}

fn full() -> State {
    let mut s = decode(&legacy_bytes()).unwrap();
    for n in 1u16..=120 {
        let reward = s.earn_road_with_loot(Stage::new(n).unwrap()).unwrap();
        if n % 10 == 0 {
            let slot = Slot::ALL[usize::from(n / 10) + 3];
            s.inventory
                .equip_at(FOUNDER, reward.items[0].id, slot)
                .unwrap();
        }
        if n == 40 || n == 80 {
            s.trails.chapters.advance().unwrap();
        }
    }
    s.finish_road_change().unwrap();
    let plan = Plan::new(&s, FOUNDER, Preset::Second, Some("Все места")).unwrap();
    step(&s, Command::Loadout(Box::new(plan)))
}

#[test]
fn четыре_места_v7_должны_сохранить_свои_байты_и_добавить_двенадцать_пустых() {
    let bytes = legacy_bytes();
    let s = decode(&bytes).unwrap();
    assert_eq!(encode(&s).unwrap(), bytes);
    let gear = s.inventory.equipped(FOUNDER).unwrap();
    for (i, slot) in Slot::ALL.into_iter().enumerate() {
        assert_eq!(
            gear.get(slot).map(Item::id),
            (i < 4).then(|| ItemId::new(i as u128 + 1).unwrap())
        );
    }
    for p in [Preset::First, Preset::Second] {
        assert!(s.loadouts[0].get(p).slots[4..].iter().all(Option::is_none));
    }
    let blade = gear.get(Slot::Blade).unwrap();
    assert_eq!(blade.level(), 1);
    assert!(blade.pinned());
    assert_eq!(blade.effective_property(), Some(Property::Group(3)));
}

#[test]
fn перенос_между_каталогами_должен_сохранить_кольца_наборы_и_начатую_встречу() {
    let source = tempfile::tempdir().unwrap();
    let target = tempfile::tempdir().unwrap();
    let store = Store::open(source.path()).unwrap();
    let old = decode(&legacy_bytes()).unwrap();
    store.initialize(&old).unwrap();
    let mut state = full();
    for item in old.inventory.items() {
        assert_eq!(state.inventory.item(item.id()), Some(item));
    }
    let ring = state
        .inventory
        .equipped(FOUNDER)
        .unwrap()
        .get(Slot::Ring2)
        .unwrap()
        .id();
    state.inventory.sharpen(ring).unwrap();
    state.inventory.set_pinned(ring, true).unwrap();
    state = step(&state, Command::Begin);
    state = step(
        &state,
        Command::SaveRoom {
            point: state.active.unwrap(),
            tick: 3,
            playback: state.playback().unwrap(),
        },
    );
    let path = source.path().join("equipment.glstudio");
    transfer::export_new(&path, &state).unwrap();
    let (copy, version) = transfer::preview(&path).unwrap();
    assert_eq!(version, 8);
    assert_eq!(copy, state);
    let library = Library::open(target.path()).unwrap();
    library.insert_next("next-1", &copy).unwrap();
    library.select("next-1").unwrap();
    let back = library.slot("next-1").unwrap().read().unwrap().unwrap();
    assert_eq!(back, state);
    let saved = back.trails.resume.as_ref().unwrap();
    assert_eq!(saved.tick, 3);
    assert_eq!(saved.gear.ids(), back.loadouts[0].get(Preset::Second).slots);
    assert_eq!(saved.gear.get(Slot::Ring2).unwrap().id(), ring);
    assert_eq!(encode(&back).unwrap(), std::fs::read(&path).unwrap());
    let mut session = Session::open(target.path()).unwrap();
    assert!(session.pulse(1).is_ok());
    assert_eq!(store.read().unwrap(), Some(old));
}

#[test]
fn начатый_поход_v7_должен_продолжиться_с_прежней_экипировкой_после_расширения_склада() {
    let s = step(&decode(&legacy_bytes()).unwrap(), Command::Begin);
    let mut active = step(
        &s,
        Command::SaveRoom {
            point: s.active.unwrap(),
            tick: 3,
            playback: s.playback().unwrap(),
        },
    );
    let before = active.trails.resume.clone();
    let bytes = encode(&active).unwrap();
    assert_eq!(version(&bytes), Some(7));
    active = decode(&bytes).unwrap();
    active
        .inventory
        .issue(Stage::new(10).unwrap().drops().next().unwrap().spec)
        .unwrap();
    let upgraded = encode(&active).unwrap();
    assert_eq!(version(&upgraded), Some(8));
    assert_eq!(decode(&upgraded).unwrap().trails.resume, before);
}

#[test]
fn назначение_должно_сохранить_все_занятые_места_основателя_и_спутника() {
    let hero = HeroId::new(2).unwrap();
    let mut s = step(&full(), Command::Company(Change::Join(hero)));
    let spec = Stage::new(90).unwrap().drops().next().unwrap().spec;
    let id = s.inventory.issue(spec).unwrap().id;
    s = step(&s, Command::Company(Change::EquipAt(hero, id, Slot::Ring2)));
    let active = step(
        &s,
        Command::SendParty(0, [Some(FOUNDER), None, Some(hero), None, None]),
    );
    let back = decode(&encode(&active).unwrap()).unwrap();
    assert_eq!(back, active);
    assert_eq!(back.run().unwrap().item_ids.len(), Slot::COUNT + 2);
    assert!(
        back.apply(back.revision, Command::Company(Change::Unequip(hero, id)))
            .is_err()
    );
    let mut layout = back.inventory.equipped(FOUNDER).unwrap().ids();
    layout[Slot::Relic as usize] = None;
    assert!(
        back.apply(
            back.revision,
            Command::Outfit(vec![(FOUNDER, Box::new(layout))])
        )
        .is_err()
    );
}

#[test]
fn удаление_последней_новой_вещи_не_должно_понижать_версию_даже_после_загрузки() {
    let mut s = decode(&legacy_bytes()).unwrap();
    let id = s
        .inventory
        .issue(Stage::new(10).unwrap().drops().next().unwrap().spec)
        .unwrap()
        .id;
    let mut copy = decode(&encode(&s).unwrap()).unwrap();
    copy.inventory.remove_from_storage(id).unwrap();
    let bytes = encode(&copy).unwrap();
    assert_eq!(version(&bytes), Some(8));
    assert_eq!(encode(&decode(&bytes).unwrap()).unwrap(), bytes);
}

#[test]
fn одна_ссылка_на_утраченную_вещь_в_новом_месте_должна_сохраниться_в_v8() {
    let mut s = decode(&legacy_bytes()).unwrap();
    let id = s
        .inventory
        .issue(guild_systems::drops::for_win(std::num::NonZeroU64::MIN))
        .unwrap()
        .id;
    s.inventory.remove_from_storage(id).unwrap();
    let mut sets = [Preset::First, Preset::Second].map(|p| s.loadouts[0].get(p).clone());
    sets[1].slots[Slot::Relic as usize] = Some(id);
    s.loadouts[0] = Loadouts::restore(FOUNDER, sets, &s.inventory).unwrap();
    assert!(!s.inventory.extended());
    let bytes = encode(&s).unwrap();
    assert_eq!(version(&bytes), Some(8));
    let copy = decode(&bytes).unwrap();
    assert_eq!(copy.loadouts, s.loadouts);
    assert_eq!(encode(&copy).unwrap(), bytes);
}

#[cfg(feature = "prototypes")]
#[test]
fn стенд_с_четырьмя_местами_не_должен_принимать_расширенную_копию() {
    let mut s = decode(&legacy_bytes()).unwrap();
    assert!(squad::Campaign::migrate(&s, 2).is_ok());
    s.inventory
        .issue(Stage::new(10).unwrap().drops().next().unwrap().spec)
        .unwrap();
    assert!(squad::Campaign::migrate(&s, 2).is_err());
}

fn changed(bytes: &[u8], change: impl FnOnce(&mut Envelope)) -> Vec<u8> {
    let mut envelope: Envelope = serde_json::from_slice(bytes).unwrap();
    change(&mut envelope);
    envelope.checksum = envelope.body.checksum().unwrap();
    serde_json::to_vec(&envelope).unwrap()
}

#[test]
fn подмена_версии_не_должна_разрешать_усечение_набора_или_вещи_старого_формата() {
    let bytes = encode(&full()).unwrap();
    assert!(decode(&changed(&bytes, |e| e.format = 7)).is_err());
    assert!(decode(&changed(&legacy_bytes(), |e| e.format = 8)).is_err());
    let wrong = changed(&legacy_bytes(), |e| {
        let SavedItem::Ranked(issue, _) = &mut e.body.gear[1] else {
            panic!()
        };
        issue.1 = ItemDef::Belt;
        e.body.loadouts.clear();
    });
    assert!(decode(&wrong).is_err());
}

#[test]
fn отметка_второго_кольца_на_складе_должна_отклоняться() {
    let mut s = full();
    let ring = s
        .inventory
        .equipped(FOUNDER)
        .unwrap()
        .get(Slot::Ring2)
        .unwrap()
        .id();
    s.inventory.unequip(FOUNDER, ring).unwrap();
    let bytes = encode(&s).unwrap();
    assert_eq!(decode(&bytes).unwrap(), s);
    let wrong = changed(&bytes, |e| {
        let SavedItem::Ranked(_, code) = &mut e.body.storage[0] else {
            panic!()
        };
        *code |= SECOND_RING;
    });
    assert!(decode(&wrong).is_err());
}

#[test]
fn два_кольца_с_одним_номером_не_должны_заменять_исправную_копию() {
    let dir = tempfile::tempdir().unwrap();
    let state = full();
    let store = Store::open(dir.path()).unwrap();
    store.initialize(&state).unwrap();
    let bytes = encode(&state).unwrap();
    let bad = changed(&bytes, |e| {
        let SavedItem::Ranked(first, _) = &e.body.gear[12] else {
            panic!()
        };
        let same = first.0.clone();
        let SavedItem::Ranked(second, _) = &mut e.body.gear[13] else {
            panic!()
        };
        second.0 = same;
    });
    let path = dir.path().join("bad.glstudio");
    std::fs::write(&path, &bad).unwrap();
    assert!(transfer::preview(&path).is_err());
    assert!(transfer::export_new(&path, &state).is_err());
    assert_eq!(std::fs::read(&path).unwrap(), bad);
    assert_eq!(store.read().unwrap(), Some(state));
}
