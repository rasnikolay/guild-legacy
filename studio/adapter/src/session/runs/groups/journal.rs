use super::*;
use crate::{
    book,
    session::{atlas, update_journal},
};
use guild_systems::drops::atlas_data;

fn start(mut s: State, route: u8, level: u8, third: &str) -> State {
    let v = atlas_data::get(route, level).unwrap();
    let key = atlas::offer(&s, "map", v).unwrap().key;
    let slots = ["1", "2", third, "", ""].map(str::to_owned);
    let cmd = atlas::depart(&s, "map", &key, Some(slots)).unwrap();
    s = s.apply(s.revision, cmd).unwrap().unwrap();
    s.trails.playback = Some(Playback::BACKGROUND);
    s
}
fn known(third: &str) -> State {
    let mut s = recruited();
    for (r, d) in [(4, 0), (4, 1), (10, 0)] {
        s = start(s, r, d, "3");
        while s.active.is_some() {
            let mut live = Live::restore(&s).unwrap();
            assert!((0..5000).any(|_| live.pulse(&s, 1).unwrap()["settle"] == true));
            let mut next = live.settle(&s).unwrap();
            update_journal(&s, &mut next);
            s = next;
        }
        assert!(s.last.unwrap().reward.is_some());
    }
    let mut s = start(s, 10, 0, third);
    s.enable_series(Some(100)).unwrap();
    s
}
fn portion(s: &State, separate: bool) -> State {
    let mut live = Live::default();
    live.ensure(s).unwrap();
    let mut draft = s.clone();
    let mut previous = s.clone();
    for _ in 0..100 {
        live.away_step(&mut draft, 200, 60).unwrap();
        if draft.sequence() == previous.sequence()
            || (!separate && draft.sequence() < s.sequence() + 2)
        {
            continue;
        }
        let mut next = live.snapshot(&draft).unwrap();
        next.revision = previous.revision + 1;
        update_journal(&previous, &mut next);
        if next.sequence() == s.sequence() + 2 {
            return decode(&encode(&next).unwrap()).unwrap();
        }
        if separate {
            previous = decode(&encode(&next).unwrap()).unwrap();
            draft = previous.clone();
            live = Live::recover(&draft).unwrap();
        }
    }
    panic!("Два цикла не завершились")
}
fn facts(s: &State) -> usize {
    book::view(s)
        .as_array()
        .unwrap()
        .iter()
        .find(|r| r["id"] == "supply")
        .unwrap()["observations"]
        .as_array()
        .unwrap()
        .len()
}
#[test]
fn перерыв_должен_сохранить_промежуточное_открытие() {
    let s = known("3");
    assert_eq!(facts(&s), 1);
    let split = portion(&s, true);
    assert_eq!(facts(&split), 2);
    let batch = portion(&s, false);
    assert_eq!(
        batch.last.unwrap().reward.unwrap().spec,
        s.last.unwrap().reward.unwrap().spec
    );
    assert_eq!(facts(&batch), 2);
    assert!(batch.journal == split.journal);
    assert!(batch.treasury == split.treasury && batch.inventory == split.inventory);
}

#[test]
fn отказ_не_должен_оставить_открытие_из_черновика() {
    let mut current = known("3");
    let saved = encode(&current).unwrap();
    let draft = portion(&current, false);
    crate::session::recover_write(&mut current, &draft, decode(&saved).unwrap());
    assert_eq!(facts(&current), 1);
    assert_eq!(encode(&current).unwrap(), saved);
    let mut retry = portion(&current, false);
    assert!(retry == draft);
    update_journal(&draft, &mut retry);
    assert!(retry == draft);
}

#[test]
fn соседняя_группа_не_должна_вытеснить_открытие() {
    let mut s = assign(known(""), 3);
    s.trails.playback = Some(Playback::BACKGROUND);
    s.enable_series(Some(100)).unwrap();
    let batch = portion(&s, false);
    assert_eq!(facts(&batch), 2);
    assert!(batch.trails.completed(10, 0).unwrap() >= 2);
    assert!(batch.trails.completed(3, 0).unwrap() > 0);
}

#[test]
fn журнал_на_пределе_должен_сверять_паузу_по_типу_слота() {
    use crate::store::{encode_for_slot, exhausted_attempt, outcome_reserve};
    use guild_systems::{
        ids::ItemId,
        inventory::{Inventory, IssuedItem, Item},
        salvage,
    };
    let mut s = start(recruited(), 4, 0, "3");
    while s.active.is_some() {
        let mut live = Live::restore(&s).unwrap();
        assert!((0..5000).any(|_| live.pulse(&s, 1).unwrap()["settle"] == true));
        let mut next = live.settle(&s).unwrap();
        update_journal(&s, &mut next);
        s = next;
    }
    let reward = s.last.unwrap().reward.unwrap();
    let ids: Vec<_> = salvage::prices(&s)
        .filter(|(_, p)| p.is_ok())
        .map(|(i, _)| i.id())
        .collect();
    let plan = salvage::Review::new(&s, &ids).unwrap();
    s = s
        .apply(s.revision, Command::Salvage(Box::new(plan)))
        .unwrap()
        .unwrap();
    s = start(s, 0, 0, "3");
    s.trails.playback.as_mut().unwrap().paused = true;
    book::retain_legacy(&mut s);
    let fill = |count: usize| {
        let mut stock = s.inventory.storage().to_vec();
        for n in 0..count {
            let id = ItemId::new(1_000_000 + n as u128).unwrap();
            stock.push(Item::restore(IssuedItem { id, ..reward }, 0, true).unwrap());
        }
        let mut draft = s.clone();
        draft.inventory = Inventory::restore(
            ItemId::new(100_000_000).unwrap(),
            s.inventory.heroes().map(|(h, e)| (h, e.clone())),
            stock,
        )
        .unwrap();
        draft
    };
    let limit = guild_profiles::MAX_BYTES - outcome_reserve(&s);
    let one = encode(&fill(1)).unwrap().len();
    let width = encode(&fill(2)).unwrap().len() - one;
    let bytes = encode(&fill(2 + (limit - one) / width)).unwrap();
    assert!(bytes.len() > limit);
    let ready = decode(&bytes).unwrap();
    let id = exhausted_attempt(&ready).unwrap();
    let mut next = ready.clone();
    next.revision += 1;
    next.trails.playback.as_mut().unwrap().paused = false;
    update_journal(&ready, &mut next);
    let mut old = next.clone();
    book::retain_legacy(&mut old);
    assert_ne!(old.journal, next.journal);
    for (legacy, valid, wrong) in [(true, &old, &next), (false, &next, &old)] {
        let write = |v| encode_for_slot(&ready, &bytes, v, false, Some(id), legacy);
        assert!(write(wrong).is_err());
        assert_eq!(&decode(&write(valid).unwrap()).unwrap(), valid);
    }
}
