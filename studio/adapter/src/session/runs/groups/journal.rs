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
