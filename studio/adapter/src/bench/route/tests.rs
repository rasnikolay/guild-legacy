use super::*;

fn action(page: &Value, index: usize) -> Value {
    json!({"key": page["options"][index]["token"]})
}

#[test]
fn маршрут_должен_завершиться_с_двумя_решениями_без_временного_усиления() {
    let mut demo = Demo::new().unwrap();
    let first = demo.view("1").unwrap();
    assert_eq!(first["kind"], "paths");
    demo.apply("1", &action(&first, 1)).unwrap();
    let effects = demo.view("2").unwrap();
    assert_eq!(effects["kind"], "effects");
    demo.apply("2", &action(&effects, 2)).unwrap();
    let second = demo.view("3").unwrap();
    assert_eq!(second["kind"], "paths");
    assert!(
        route_memory::decode(OWNER, &demo.bytes)
            .unwrap()
            .effect()
            .is_some()
    );
    demo.apply("3", &action(&second, 0)).unwrap();

    let end = demo.view("4").unwrap();
    assert_eq!(end["_done"], true);
    assert!(!end["_status"].as_str().unwrap().is_empty());
    assert_eq!(end.as_object().unwrap().len(), 2);
    let restored = route_memory::decode(OWNER, &demo.bytes).unwrap();
    assert!(restored.snapshot().finished);
    assert_eq!(restored.path(Fork::First), Some(PATHS[1]));
    assert_eq!(restored.path(Fork::Second), Some(PATHS[0]));
    assert_eq!(restored.effect(), None);
}

#[test]
fn повторный_показ_должен_менять_только_ключи_предложений() {
    let mut demo = Demo::new().unwrap();
    for step in 1..=3 {
        let prefix = format!("{step}:2");
        let mut before = demo.view(&format!("{step}:1")).unwrap();
        let mut after = demo.view(&prefix).unwrap();
        let answer = action(&after, 0);
        let old = before["options"].as_array_mut().unwrap();
        let new = after["options"].as_array_mut().unwrap();
        for (a, b) in old.iter_mut().zip(new) {
            assert_ne!(
                a.as_object_mut().unwrap().remove("token"),
                b.as_object_mut().unwrap().remove("token")
            );
        }
        assert_eq!(before, after);
        demo.apply(&prefix, &answer).unwrap();
    }
}

#[test]
fn маршрут_не_должен_принимать_ключ_прошлого_показа() {
    let mut demo = Demo::new().unwrap();
    let old = action(&demo.view("1").unwrap(), 0);
    let current = demo.view("2").unwrap();
    assert!(demo.apply("1", &old).is_err());
    assert!(demo.apply("2", &old).is_err());
    demo.apply("2", &action(&current, 1)).unwrap();
}

#[test]
fn маршрут_не_должен_повторно_принимать_ответ_на_любом_шаге() {
    let mut demo = Demo::new().unwrap();
    for prefix in ["1", "2", "3"] {
        let answer = action(&demo.view(prefix).unwrap(), 0);
        demo.apply(prefix, &answer).unwrap();
        let saved = demo.bytes.clone();
        assert!(demo.apply(prefix, &answer).is_err());
        assert_eq!(demo.bytes, saved);
    }
}

#[test]
fn первый_выбор_должен_менять_набор_усилений() {
    let offers = [0, 1].map(|index| {
        let mut demo = Demo::new().unwrap();
        let first = demo.view("1").unwrap();
        demo.apply("1", &action(&first, index)).unwrap();
        let restored = route_memory::decode(OWNER, &demo.bytes).unwrap();
        let Some(Offer::Effects(options)) = restored.pending() else {
            panic!("Ожидался выбор усиления")
        };
        options.map(|effect| effect.id)
    });
    assert_ne!(offers[0], offers[1]);
}
