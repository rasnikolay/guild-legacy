use super::*;
use scenario_tests::{plan_for, rules, starter};

fn workshop(room: u8) -> Plan {
    plan_for(rules(4, 0).with_tactics(), room, vec![starter(1)])
}

#[test]
fn добыча_должна_сохранить_боевые_события_и_зафиксировать_отдельную_точку() {
    let plain = workshop(1);
    let p = plain.clone().with_order(Order::Mining).unwrap();
    let a = advance(&plain, plain.start().unwrap(), 19).unwrap();
    let b = advance(&p, p.start().unwrap(), 19).unwrap();
    assert_eq!(a.events, b.events);
    assert!(json!(a.state.checkpoint()).get("order").is_none());
    assert_eq!(b.state.view()["order"], "mining");
    let point: BattleCheckpoint = serde_json::from_value(json!(b.state.checkpoint())).unwrap();
    assert_eq!(point.order(), Some(Order::Mining));
    assert!(plain.restore(&point).is_err());
    assert_eq!(p.restore(&point).unwrap().view(), b.state.view());
}

#[test]
fn заказ_не_должен_принимать_другую_сложность_или_повторный_выбор() {
    let p = plan_for(rules(4, 1).with_tactics(), 1, vec![starter(1)]);
    assert!(p.with_order(Order::Mining).is_err());
    assert!(
        workshop(1)
            .with_order(Order::Mining)
            .unwrap()
            .with_order(Order::Mining)
            .is_err()
    );
}
