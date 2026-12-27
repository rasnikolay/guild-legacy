use super::*;
use guild_systems::{
    campaign::Checkpoint,
    growth::{PersonalChoice, PersonalProgress},
    inventory::{Inventory, ItemDef, ItemSpec, Property, Quality},
    stats::{Comparison, compare},
};
use std::num::NonZeroU128;

fn state(encounter: u8) -> State {
    let mut s = State::new(NonZeroU128::MIN, "test", "Гильдия", "Герой").unwrap();
    s.active = Some(Checkpoint {
        attempt: 1,
        encounter,
        completed_steps: u64::from(encounter - 1),
    });
    s
}

#[test]
fn авто_должно_повторить_удар_в_первый_доступный_ход_на_всех_скоростях() {
    let mut reference = None;
    for speed in [1, 2, 4] {
        let mut a = Arena::new(&state(3)).unwrap();
        assert!(a.set_auto(true));
        let history = finish(&mut a, speed);
        let times: Vec<_> = history
            .iter()
            .filter(|e| e["kind"] == "started" && e["attack"] == "power_strike")
            .map(|e| e["tick"].as_u64().unwrap())
            .collect();
        assert!(times.len() >= 2);
        for (i, tick) in times.iter().enumerate() {
            assert_eq!(*tick, i as u64 * COOLDOWN_TICKS);
        }
        assert_eq!(reference.get_or_insert_with(|| history.clone()), &history);
        assert!(!a.set_auto(false));
    }
}

#[test]
fn ручная_цель_должна_иметь_приоритет_над_авто_после_паузы() {
    let mut a = Arena::new(&state(1)).unwrap();
    assert!(a.set_auto(true));
    assert!(a.strike(2));
    assert!(a.select(1));
    assert!(a.set_auto(false));
    assert!(a.set_auto(true));
    assert_eq!(a.pulse(0).unwrap()["tick"], 0);
    let next = a.pulse(4).unwrap();
    let starts: Vec<_> = next["events"]
        .as_array()
        .unwrap()
        .iter()
        .filter(|e| e["kind"] == "started")
        .collect();
    assert_eq!(starts.len(), 1);
    assert_eq!(starts[0]["attack"], "power_strike");
    assert_eq!(starts[0]["target_id"], 2);
}

#[test]
fn перезарядка_должна_стоять_на_паузе_и_допустить_приказ_на_границе() {
    let mut a = Arena::new(&state(3)).unwrap();
    assert!(a.set_auto(true));
    for _ in 0..44 {
        a.pulse(4).unwrap();
    }
    for _ in 0..3 {
        a.pulse(1).unwrap();
    }
    for _ in 0..30 {
        assert_eq!(a.pulse(0).unwrap()["cooldown_ticks"], 1);
        assert!(!a.strike_selected());
    }
    let charged = a.pulse(1).unwrap();
    assert_eq!(charged["cooldown_ticks"], 0);
    assert_eq!(charged["can_strike"], true);
    assert!(a.strike_selected());
    assert!(!a.strike_selected());
    assert_eq!(a.pulse(4).unwrap()["cooldown_ticks"], 176);
}

#[test]
fn отключение_авто_не_должно_оставлять_приказ_на_следующее_применение() {
    let mut a = Arena::new(&state(3)).unwrap();
    a.set_auto(true);
    a.pulse(4).unwrap();
    a.set_auto(false);
    let history = finish(&mut a, 4);
    assert!(
        history
            .iter()
            .all(|e| e["kind"] != "started" || e["attack"] != "power_strike")
    );
}

fn equip(s: &mut State, def: ItemDef, base: u32, property: Option<Property>) -> Comparison {
    let item = s
        .inventory
        .issue(ItemSpec {
            def,
            base,
            quality: Quality::Blue,
            property,
        })
        .unwrap();
    let forecast = compare(&s.inventory, FOUNDER, &s.progress, item.id).unwrap();
    s.inventory.equip(FOUNDER, item.id).unwrap();
    forecast
}

fn finish(arena: &mut Arena, speed: u8) -> Vec<Value> {
    let mut events = Vec::new();
    for _ in 0..2000 {
        let frame = arena.pulse(speed).unwrap();
        events.extend(frame["events"].as_array().unwrap().iter().cloned());
        if arena.result().is_some() {
            return events;
        }
    }
    panic!("Встреча не завершилась");
}

fn basics(s: &State) -> Vec<Value> {
    finish(&mut Arena::new(s).unwrap(), 4)
        .into_iter()
        .filter(|e| e["kind"] == "contact" && e["attack"] == "basic")
        .collect()
}

#[test]
fn пауза_должна_сохранить_очередь_до_первого_шага() {
    let mut arena = Arena::new(&state(1)).unwrap();
    assert!(arena.select(2));
    assert!(arena.strike(2));
    assert!(arena.select(1));
    for _ in 0..2 {
        let paused = arena.pulse(0).unwrap();
        assert_eq!(paused["tick"], 0);
        assert_eq!(paused["events"], json!([]));
        assert_eq!(paused["can_strike"], false);
    }
    let frame = arena.pulse(4).unwrap();
    assert_eq!(
        frame["events"],
        json!([
            {"tick": 0, "kind": "selected", "target_id": 2},
            {"tick": 0, "kind": "queued", "attack": "power_strike", "target_id": 2},
            {"tick": 0, "kind": "selected", "target_id": 1},
            {"tick": 0, "kind": "started", "attack": "power_strike", "target_id": 2}
        ])
    );
    assert_eq!(frame["tick"], 4);
    assert_eq!(frame["selected"], 1);
    assert_eq!(frame["targets"][1]["hp"], 18);
    assert_eq!(arena.pulse(2).unwrap()["events"], json!([]));
}

#[test]
fn смена_цели_на_паузе_не_должна_перенаправить_начатый_удар() {
    let mut arena = Arena::new(&state(1)).unwrap();
    arena.pulse(1).unwrap();
    assert!(arena.select(2));
    let paused = arena.pulse(0).unwrap();
    assert_eq!(paused["tick"], 1);
    assert_eq!(paused["selected"], 2);
    for _ in 1..WINDUP_TICKS {
        arena.pulse(1).unwrap();
    }
    let frame = arena.pulse(1).unwrap();
    assert_eq!(frame["events"][0]["kind"], "contact");
    assert_eq!(frame["events"][0]["target_id"], 1);
    assert_eq!(frame["targets"][0]["hp"], 15);
    assert_eq!(frame["targets"][1]["hp"], 18);
    assert_eq!(frame["selected"], 2);
}

#[test]
fn ускорение_не_должно_менять_события_и_длину_встречи() {
    let run = |speed| {
        let mut arena = Arena::new(&state(2)).unwrap();
        assert!(arena.strike(2));
        let events = finish(&mut arena, speed);
        (events, arena.view(), arena.result())
    };
    let normal = run(1);
    assert_eq!(normal, run(2));
    assert_eq!(normal, run(4));
}

#[test]
fn стартовый_комплект_должен_дать_первую_победу_без_ручных_приказов() {
    // Первый контакт на шаге 16, затем один контакт героя каждые 60 шагов.
    for (index, steps) in [(1, 677), (2, 797), (3, 857)] {
        let mut arena = Arena::new(&state(index)).unwrap();
        let events = finish(&mut arena, 4);
        assert_eq!(
            events.last().unwrap(),
            &json!({
                "kind": "finished", "outcome": "victory", "tick": steps - 1
            })
        );
        assert_eq!(arena.result(), Some((true, steps)));
        assert_eq!(arena.view()["tick"], steps);
    }
}

#[test]
fn завершённая_встреча_не_должна_принимать_приказы_или_повторять_итог() {
    let mut arena = Arena::new(&state(1)).unwrap();
    finish(&mut arena, 4);
    let final_view = arena.view();
    assert_eq!(final_view["finished"], true);
    assert_eq!(final_view["can_strike"], false);
    assert!(!arena.select(1));
    assert!(!arena.strike(1));
    assert_eq!(arena.pulse(4).unwrap()["events"], json!([]));
    assert_eq!(arena.view(), final_view);
}

#[test]
fn ответный_удар_должен_завершить_встречу_при_потере_здоровья_героя() {
    let mut s = state(3);
    s.inventory = Inventory::migrate(FOUNDER, (1, 1), []).unwrap();
    let mut arena = Arena::new(&s).unwrap();
    let events = finish(&mut arena, 4);
    let last = &events[events.len() - 2];
    assert_eq!(last["attack"], "counter");
    assert_eq!(last["hp"], 0);
    assert_eq!(events.last().unwrap()["outcome"], "defeat");
    assert_eq!(arena.result(), Some((false, 887)));
    assert_eq!(arena.view()["tick"], 887);
}

#[test]
fn потеря_цели_при_замахе_должна_вернуть_усиленный_удар() {
    let mut s = state(1);
    s.inventory = Inventory::migrate(FOUNDER, (1, 18), []).unwrap();
    let mut arena = Arena::new(&s).unwrap();
    arena.pulse(4).unwrap();
    assert!(arena.strike(1));
    for _ in 0..3 {
        arena.pulse(4).unwrap();
    }
    let frame = arena.pulse(4).unwrap();
    assert_eq!(frame["events"][0]["kind"], "contact");
    assert_eq!(
        frame["events"][1],
        json!({
            "tick": WINDUP_TICKS, "kind": "rejected", "attack": "power_strike",
            "target_id": 1, "reason": "target_unavailable"
        })
    );
    assert_eq!(frame["targets"][0]["id"], 1);
    assert_eq!(frame["targets"][0]["hp"], 0);
    assert_eq!(frame["selected"], 2);
    assert_eq!(frame["can_strike"], true);
    assert!(!arena.select(1));
    assert!(!arena.strike(1));
    assert!(arena.strike(2));
    assert!(finish(&mut arena, 4).iter().any(|e| {
        e["kind"] == "contact" && e["attack"] == "power_strike" && e["target_id"] == 2
    }));
}

#[test]
fn попадания_должны_совпасть_с_прогнозом_до_и_после_смены_числа_целей() {
    let mut s = state(1);
    let forecast = equip(&mut s, ItemDef::Blade, 8, Some(Property::Group(3)));
    let hits = basics(&s);
    assert_eq!(hits[0]["damage"], forecast.basic(2, false).after);
    assert_eq!(hits[1]["hp"], 0);
    assert_eq!(hits[2]["target_id"], 2);
    assert_eq!(hits[2]["damage"], forecast.basic(1, false).after);
}

#[test]
fn попадания_должны_совпасть_с_прогнозом_до_и_после_пробития() {
    let mut s = state(3);
    let forecast = equip(&mut s, ItemDef::Blade, 9, Some(Property::Shield(4)));
    let view = Arena::new(&s).unwrap().view();
    assert_eq!(
        view["targets"],
        json!([{"id": 1, "hp": 21, "max_hp": 21, "shield": 24, "max_shield": 24}])
    );
    let hits = basics(&s);
    assert_eq!(hits[0]["shield_loss"], forecast.basic(1, true).after);
    assert_eq!(hits[0]["damage"], 0);
    assert_eq!(hits[1]["shield_loss"], 11);
    assert_eq!(hits[1]["shield"], 0);
    assert_eq!(hits[1]["damage"], 2);
    assert_eq!(hits[1]["hp"], 19);
    assert_eq!(hits[2]["damage"], forecast.basic(1, false).after);
    assert_eq!(hits[2]["shield_loss"], 0);
}

#[test]
fn усиленный_удар_должен_удвоить_только_постоянную_атаку_один_раз() {
    let mut s = state(3);
    s.progress = PersonalProgress::restore(400, Some(PersonalChoice::Attack)).unwrap();
    equip(&mut s, ItemDef::Blade, 8, Some(Property::Shield(4)));
    equip(&mut s, ItemDef::Gloves, 2, None);
    let mut arena = Arena::new(&s).unwrap();
    assert!(arena.strike(1));
    assert!(!arena.strike(1));
    let events = finish(&mut arena, 4);
    let hits: Vec<_> = events
        .iter()
        .filter(|e| e["kind"] == "contact" && e["attack"] == "power_strike")
        .collect();
    assert_eq!(hits.len(), 1);
    assert_eq!(hits[0]["shield_loss"], 22);
    assert_eq!(hits[0]["damage"], 0);
}

#[test]
fn здоровье_на_старте_должно_учесть_броню_и_личный_выбор() {
    let mut s = state(1);
    s.progress = PersonalProgress::restore(400, Some(PersonalChoice::Health)).unwrap();
    equip(&mut s, ItemDef::Chest, 4, None);
    equip(&mut s, ItemDef::Boots, 2, None);
    let view = Arena::new(&s).unwrap().view();
    assert_eq!(view["hero_max"], 41);
    assert_eq!(view["hero_hp"], 41);
}

#[test]
fn ошибочная_скорость_не_должна_продвинуть_встречу_или_сбросить_очередь() {
    let mut arena = Arena::new(&state(1)).unwrap();
    assert!(arena.select(2));
    let before = arena.view();
    assert!(arena.pulse(3).is_err());
    assert_eq!(arena.view(), before);
    assert_eq!(
        arena.pulse(1).unwrap()["events"][0],
        json!({
            "tick": 0, "kind": "selected", "target_id": 2
        })
    );
}

#[test]
fn запуск_должен_отклонить_отсутствующую_точку() {
    let mut s = state(1);
    s.active = None;
    assert!(Arena::new(&s).is_err());
}

#[test]
fn запуск_должен_отклонить_неверный_номер_встречи() {
    assert!(Arena::new(&state(ENCOUNTERS + 1)).is_err());
}
