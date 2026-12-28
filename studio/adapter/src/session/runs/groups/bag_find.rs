use super::*;
use crate::session::teams::{attach_bag_find, peer_find};

fn fifth() -> State {
    let before = crossed();
    let mut next = assign(before.clone(), 3);
    cycles::start(&before, &mut next).unwrap();
    decode(&encode(&next).unwrap()).unwrap()
}

fn report(s: &State, n: u64) -> Value {
    let mut view = views::archived(s, n).unwrap();
    if let Some(link) = peer_find(s, n) {
        view["peer_find"] = link;
    }
    attach_bag_find(s, n, &mut view);
    view
}

#[test]
fn после_нового_старта_должен_остаться_точный_адрес_вещи_без_общего_окна() {
    let s = fifth();
    let before = encode(&s).unwrap();
    for (a, b) in [(3, 4), (4, 3)] {
        let own = report(&s, a);
        let other = views::archived(&s, b).unwrap();
        assert!(own.get("peer_find").is_none());
        assert_eq!(own["goal_met"], false);
        assert_ne!(own["find_id"], other["find_id"]);
        assert_eq!(
            own["bag_find"],
            json!({"run_id":b.to_string(),"attempt_id":b.to_string(),"find_id":other["find_id"]})
        );
        assert_eq!(report(&s, a), own);
    }
    assert_eq!(before, encode(&s).unwrap());
}

#[test]
fn точная_встречная_ссылка_должна_остаться_единственной() {
    let s = crossed();
    let v = report(&s, 3);
    assert_eq!(v["peer_find"]["run_id"], "4");
    assert!(v.get("bag_find").is_none());
}

#[test]
fn предложение_разбора_не_должно_перекрываться_переходом_к_другой_вещи() {
    let s = fifth();
    let mut v = views::archived(&s, 3).unwrap();
    let price = json!({"item_id":v["find_id"],"metal":1});
    v["salvage_find"] = price.clone();
    attach_bag_find(&s, 3, &mut v);
    assert_eq!(v["salvage_find"], price);
    assert!(v.get("bag_find").is_none());
}

#[test]
fn закрепление_должно_закрыть_адрес_без_подстановки_похожей_вещи() {
    let s = fifth();
    let item = views::report_for(&s, 4).unwrap().reward.unwrap();
    let mut next = s
        .apply(s.revision, Command::Pin(item.id, true))
        .unwrap()
        .unwrap();
    next.inventory.issue(item.spec).unwrap();
    assert!(report(&next, 3).get("bag_find").is_none());
}

#[test]
fn две_подходящие_выдачи_не_должны_выбирать_за_игрока() {
    let s = finish_measured(fifth());
    let latest = s.last.unwrap().reward.unwrap();
    let id = if s.target_departure(3).unwrap().goal == Some(latest.spec) {
        3
    } else {
        4
    };
    assert!(report(&s, id).get("bag_find").is_none());
    let other = if id == 3 { 4 } else { 3 };
    assert!(report(&s, other)["bag_find"].is_object());
}

#[test]
fn подмена_состава_должна_закрыть_оба_направления() {
    let mut s = fifth();
    s.trails
        .company
        .samples
        .get_mut(&4)
        .unwrap()
        .slots
        .swap(0, 1);
    for n in [3, 4] {
        assert!(report(&s, n).get("bag_find").is_none());
    }
}
