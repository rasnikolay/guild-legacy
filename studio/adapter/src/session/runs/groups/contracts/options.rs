use super::*;
use guild_systems::skills::Selection;
fn prepared() -> State {
    let mut s = recruited();
    for _ in 0..3 {
        s = cleared(route(s, 3, false));
    }
    s.skills.training = true;
    s.loadouts[0].set_selection(Selection::from_ids([1, 0, 0]).unwrap());
    s.loadouts[0].restore_reserves([2, 0, 0]).unwrap();
    copy(&s)
}

#[test]
fn резерв_должен_остаться_личным_после_отказа_и_перерыва() {
    let mut s = route(prepared(), 3, false);
    s.enable_series(Some(100)).unwrap();
    let first = s.active.unwrap().attempt;
    let mut s = settle(&settle(&s));
    let before = copy(&s);
    let next = settle(&s);
    crate::session::recover_write(&mut s, &next, before.clone());
    assert_eq!(s, before);
    crate::session::recover_write(&mut s, &next, copy(&next));
    let restored = part(&s, 101);
    let n = restored.attempt_for(first).unwrap();
    assert_ne!(n, first);
    assert_eq!(restored.treasury.wins(), before.treasury.wins() + 1);
    assert_eq!(restored.trails.company.series.orders[&n].income.cycles(), 1);
    assert_eq!(
        room::open(&restored).unwrap().view()["heroes"][0]["reserve"],
        "brace_hit"
    );
}
#[test]
fn подмена_выбора_занятого_героя_должна_отклонить_точку() {
    let mut s = copy(&route(prepared(), 3, true));
    room::check_start(&s).unwrap();
    assert!(room::open(&s).unwrap().view()["heroes"][1]["reserve"].is_null());
    s.loadouts[0].restore_reserves([0; 3]).unwrap();
    assert!(encode(&s).is_err());
}
#[test]
fn дополнительный_зал_должен_сохранить_снимок_без_повторной_выдачи() {
    let s = cleared(add(prepared(), 1, "blueprint", false));
    let n = s.last.unwrap().attempt;
    let mut after = copy(&s);
    orders::finish_bonus(&mut after, n, false).unwrap();
    assert_eq!(copy(&after).treasury, s.treasury);
    assert_eq!(after.skills, s.skills);
}
