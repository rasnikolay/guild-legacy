use super::*;
use serde_json::json;
use std::collections::BTreeSet;

fn action(view: &Value, field: &str) -> Value {
    assert!(!view[field].as_str().unwrap().is_empty());
    json!({"key": view[field]})
}

#[test]
fn разбор_с_третьей_страницы_должен_совпасть_с_просмотром_всего_склада() {
    let mut demo = Demo::new().unwrap();
    let mut metal = demo.state.treasury.balance().metal;
    let mut kept = BTreeSet::new();
    let mut seen = BTreeSet::new();
    for (index, size) in [40, 40, 11].into_iter().enumerate() {
        let prefix = format!("page-{index}");
        let screen = demo.view(&prefix).unwrap();
        let rows = screen["rows"].as_array().unwrap();
        assert_eq!(rows.len(), size);
        for row in rows {
            let id = row["id"].as_str().unwrap().to_owned();
            assert!(seen.insert(id.clone()));
            if row["keep"] == true {
                assert_eq!(row["value"], "");
                kept.insert(id);
            } else {
                metal += row["value"].as_str().unwrap().parse::<u64>().unwrap();
            }
        }
        let field = if index < 2 { "next_key" } else { "confirm_key" };
        demo.apply(&prefix, &action(&screen, field)).unwrap();
    }

    let remaining: BTreeSet<_> = demo
        .state
        .inventory
        .items()
        .map(|item| item.id().get().to_string())
        .collect();
    assert_eq!(remaining, kept);
    assert_eq!(demo.state.treasury.balance().metal, metal);
    let screen = demo.view("result").unwrap();
    assert_eq!(screen["confirm_key"], "");
    assert_ne!(screen["undo_key"], "");
}

#[test]
fn возврат_должен_восстановить_исходные_экземпляры_и_остаток_по_одному_предложению() {
    let mut demo = Demo::new().unwrap();
    let before = demo.state.clone();
    let screen = demo.view("start").unwrap();
    demo.apply("start", &action(&screen, "confirm_key"))
        .unwrap();
    let entries = demo.history.snapshot().entries;
    assert!(entries.len() > 1);
    for entry in entries {
        let item = entry.receipt.item;
        let prefix = format!("return-{}", item.id().get());
        let screen = demo.view(&prefix).unwrap();
        let offer = screen["consequence"].as_str().unwrap();
        assert!(offer.contains(&format!(
            "№{} за {} ед.",
            item.id().get(),
            entry.receipt.metal
        )));
        assert_eq!(screen["confirm_key"], "");
        let balance = demo.state.treasury.balance();
        demo.apply(&prefix, &action(&screen, "undo_key")).unwrap();
        assert_eq!(demo.state.inventory.item(item.id()), Some(&item));
        assert_eq!(
            demo.state.treasury.balance().metal,
            balance.metal - entry.receipt.metal.get()
        );
    }
    let final_screen = demo.view("end").unwrap();
    assert_eq!(final_screen["undo_key"], "");
    assert_eq!(final_screen["confirm_key"], "");
    assert_eq!(demo.state.inventory, before.inventory);
    assert_eq!(demo.state.treasury, before.treasury);
    assert_eq!(demo.state.last, before.last);
}

#[test]
fn повтор_ключа_не_должен_выполнить_следующий_возврат() {
    let mut demo = Demo::new().unwrap();
    let screen = demo.view("start").unwrap();
    demo.apply("start", &action(&screen, "confirm_key"))
        .unwrap();
    let undo = action(&demo.view("first").unwrap(), "undo_key");
    demo.apply("first", &undo).unwrap();
    let state = demo.state.clone();
    let history = demo.history.clone();
    assert!(demo.apply("first", &undo).is_err());
    let next = demo.view("second").unwrap();
    assert_ne!(next["undo_key"], "");
    assert!(demo.apply("second", &undo).is_err());
    assert_eq!(demo.state, state);
    assert_eq!(demo.history, history);
}

#[test]
fn отказ_при_смене_ревизии_не_должен_сохранить_часть_разбора() {
    let mut state = sample().unwrap();
    state.revision = u64::MAX;
    let history = History::new(stock(&state).last_attempt);
    let mut demo = Demo::open(state.clone(), history.clone(), String::new()).unwrap();
    let confirm = action(&demo.view("limit").unwrap(), "confirm_key");
    assert!(demo.apply("limit", &confirm).is_err());
    assert_eq!(demo.state, state);
    assert_eq!(demo.history, history);
}
