use super::*;
use serde_json::json;

fn action(page: &Value, group: &str) -> Value {
    json!({"key": page[group]["key"]})
}

#[test]
fn первый_отчёт_должен_отделить_время_сверх_лимита() {
    let mut demo = Demo::new().unwrap();
    let page = demo.view("a").unwrap();
    let report = &page["report"];
    assert_eq!(report["elapsed"], "8 ч 15 мин");
    assert_eq!(report["credited"], "8 ч");
    assert_eq!(report["discarded"], "15 мин");
    assert_eq!(report["completed"], "32");
    assert_eq!(report["earned"], "96 ед.");
}

#[test]
fn возврат_должен_оставить_учёт_на_паузе_до_явного_возобновления() {
    let mut demo = Demo::new().unwrap();
    let first = demo.view("a").unwrap();
    demo.apply("a", &action(&first, "reserve")).unwrap();
    let manual = demo.view("b").unwrap();
    assert_eq!(manual["active"]["status"], "Бой на паузе");
    let stopped = demo.saved.progress;
    assert_eq!(stopped.elapsed.interval_start(), None);

    demo.apply("b", &action(&manual, "active")).unwrap();
    let paused = demo.view("c").unwrap();
    assert_eq!(paused["reserve"]["status"], "Учёт на паузе");
    assert_eq!(demo.saved.progress, stopped);

    demo.apply("c", &action(&paused, "reserve")).unwrap();
    let running = demo.view("d").unwrap();
    assert_eq!(running["reserve"]["status"], "Задание выполняется");
    assert_eq!(
        demo.saved.progress.elapsed.interval_start(),
        Some(stopped.elapsed.confirmed_through() + PAUSE_SECS)
    );
    assert_eq!(running["report"], manual["report"]);
    demo.apply("d", &action(&running, "reserve")).unwrap();
    assert_eq!(demo.saved.progress.completed, stopped.completed + 1);
}

#[test]
fn повторный_показ_должен_сохранить_итог_отдельно_от_последнего_интервала() {
    let mut demo = Demo::new().unwrap();
    let first = demo.view("a").unwrap();
    demo.apply("a", &action(&first, "reserve")).unwrap();
    let saved = demo.saved.clone();
    for prefix in ["b", "c"] {
        let page = demo.view(prefix).unwrap();
        assert_eq!(page["report"]["completed"], "1");
        assert_eq!(page["report"]["earned"], "3 ед.");
        assert!(page["_status"].as_str().unwrap().contains("99 ед."));
        assert_eq!(demo.saved, saved);
    }
}

#[test]
fn повтор_команды_не_должен_снова_учитывать_интервал() {
    let mut demo = Demo::new().unwrap();
    let stop = action(&demo.view("a").unwrap(), "reserve");
    demo.apply("a", &stop).unwrap();
    let saved = demo.saved.clone();
    assert!(demo.apply("a", &stop).is_err());
    assert_eq!(demo.saved, saved);
}

#[test]
fn прошлый_показ_не_должен_погасить_текущую_команду() {
    let mut demo = Demo::new().unwrap();
    let old = action(&demo.view("a").unwrap(), "reserve");
    let current = action(&demo.view("b").unwrap(), "reserve");
    assert!(demo.apply("a", &old).is_err());
    assert!(demo.apply("b", &old).is_err());
    demo.apply("b", &current).unwrap();
}
