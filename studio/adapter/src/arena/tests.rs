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
    s.trails.history = s.legacy_history().unwrap();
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
fn прежние_команды_не_должны_менять_решение_героя() {
    let mut a = Arena::new(&state(1)).unwrap();
    let mut reference = Arena::new(&state(1)).unwrap();
    assert!(a.select(2));
    assert!(a.strike_selected());
    assert!(a.set_auto(false));
    assert_eq!(a.pulse(0).unwrap()["selected"], 2);
    assert_eq!(a.pulse(1).unwrap(), reference.pulse(1).unwrap());
}

#[test]
fn перезарядка_должна_остановиться_на_паузе() {
    let mut a = Arena::new(&state(3)).unwrap();
    a.pulse(4).unwrap();
    let before = a.view();
    assert_eq!(a.pulse(0).unwrap()["events"], json!([]));
    assert_eq!(a.view(), before);
    assert_eq!(a.pulse(4).unwrap()["cooldown_ticks"], 172);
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

fn fixture(s: &State, hero_hp: u32, enemies: &[(u32, u32)], shield: u32) -> Arena {
    let gear = s.inventory.equipped(FOUNDER).unwrap();
    let enemies = enemies
        .iter()
        .enumerate()
        .map(|(i, &(hp, damage))| Enemy {
            id: i as u32 + 1,
            hp,
            damage,
        })
        .collect();
    Arena::from_setup(
        Plan::new(0, 1, stats(gear, &s.progress), 17, CLASSIC_RULES).unwrap(),
        Setup { hero_hp, enemies },
        shield,
    )
    .unwrap()
}

fn basics(mut arena: Arena) -> Vec<Value> {
    finish(&mut arena, 4)
        .into_iter()
        .filter(|e| e["kind"] == "contact" && e["attack"] == "basic")
        .collect()
}

#[test]
fn два_замаха_и_удар_по_группе_должны_дать_четыре_контакта_за_шаг() {
    let mut a = Arena::new(&state(1)).unwrap();
    let start = a.pulse(1).unwrap();
    let starts = start["events"].as_array().unwrap();
    assert_eq!(starts.len(), 3);
    assert_eq!(starts[2]["victim_ids"], json!([1, 2]));
    assert!(
        starts
            .iter()
            .all(|e| e["kind"] == "started" && e["contact_tick"] == 16)
    );
    for _ in 0..3 {
        a.pulse(4).unwrap();
    }
    assert_eq!(a.pulse(2).unwrap()["tick"], 15);
    let frame = a.pulse(4).unwrap();
    assert_eq!(frame["tick"], 19);
    let rows: Vec<_> = frame["events"]
        .as_array()
        .unwrap()
        .iter()
        .map(|e| {
            json!([
                e["tick"],
                e["kind"],
                e["action_id"],
                e["actor_id"],
                e["victim_id"],
                e["target_id"]
            ])
        })
        .collect();
    assert_eq!(
        json!(rows),
        json!([
            [16, "contact", 1, 1, 0, 1],
            [16, "contact", 2, 2, 0, 2],
            [16, "contact", 3, 0, 1, 1],
            [16, "contact", 3, 0, 2, 2]
        ])
    );
}

#[test]
fn попадание_по_группе_должно_дать_одно_полезное_применение() {
    let mut a = Arena::new(&state(1)).unwrap();
    for _ in 0..5 {
        a.pulse(4).unwrap();
    }
    assert_eq!(a.view()["useful_actions"]["power_strike"], 1);
}

#[test]
fn защита_должна_смягчить_один_из_двух_совпавших_ударов() {
    let mut a = Arena::new(&state(1)).unwrap();
    for _ in 0..5 {
        a.pulse(4).unwrap();
    }
    assert_eq!(a.view()["hero_hp"], 28);
}

#[test]
fn ускорение_не_должно_менять_события_и_длину_встречи() {
    let run = |speed| {
        let mut arena = Arena::new(&state(2)).unwrap();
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
    for (index, steps) in [(1, 317), (2, 377), (3, 617)] {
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
    let last = events
        .iter()
        .rev()
        .find(|e| e["attack"] == "counter" && e["kind"] == "contact")
        .unwrap();
    assert_eq!(last["attack"], "counter");
    assert_eq!(last["hp"], 0);
    assert_eq!(events.last().unwrap()["outcome"], "defeat");
    assert_eq!(arena.result(), Some((false, 857)));
    assert_eq!(arena.view()["tick"], 857);
}

#[test]
fn гибель_не_должна_отменять_уже_готовый_контакт() {
    let mut s = state(1);
    s.inventory = Inventory::migrate(FOUNDER, (1, 18), []).unwrap();
    let mut arena = Arena::new(&s).unwrap();
    let events = finish(&mut arena, 4);
    assert_eq!(arena.view()["hero_hp"], 28);
    assert_eq!(events.iter().filter(|e| e["kind"] == "finished").count(), 1);
    assert_eq!(events.last().unwrap()["tick"], 16);
}

#[test]
fn попадания_должны_совпасть_с_прогнозом_до_и_после_смены_числа_целей() {
    let mut s = state(1);
    let forecast = equip(&mut s, ItemDef::Blade, 8, Some(Property::Group(3)));
    let hits = basics(fixture(&s, 30, &[(34, 2), (42, 1)], 0));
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
    let hits = basics(Arena::new(&s).unwrap());
    assert_eq!(hits[0]["shield_loss"], 6);
    assert_eq!(hits[0]["shield"], 0);
    assert_eq!(hits[0]["damage"], forecast.basic(1, true).after - 6);
    assert_eq!(hits[0]["hp"], 14);
    assert_eq!(hits[1]["damage"], forecast.basic(1, false).after);
    assert_eq!(hits[1]["shield_loss"], 0);
}

#[test]
fn усиленный_удар_должен_удвоить_только_постоянную_атаку_один_раз() {
    let mut s = state(3);
    s.progress = PersonalProgress::restore(400, Some(PersonalChoice::Attack)).unwrap();
    equip(&mut s, ItemDef::Blade, 8, Some(Property::Shield(4)));
    equip(&mut s, ItemDef::Gloves, 2, None);
    let mut arena = Arena::new(&s).unwrap();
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
fn ошибочная_скорость_не_должна_продвинуть_встречу() {
    let mut arena = Arena::new(&state(1)).unwrap();
    let before = arena.view();
    assert!(arena.pulse(3).is_err());
    assert_eq!(arena.view(), before);
}

#[test]
fn запуск_должен_отклонить_отсутствующую_точку() {
    let mut s = state(1);
    s.active = None;
    s.trails.history = s.legacy_history().unwrap();
    assert!(Arena::new(&s).is_err());
}

#[test]
fn запуск_должен_отклонить_неверный_номер_встречи() {
    assert!(Arena::new(&state(ENCOUNTERS + 1)).is_err());
}

#[test]
fn прерывание_должно_снять_только_будущий_контакт_и_дать_новый_замах() {
    let mut a = fixture(&state(1), 12, &[(20, 1), (24, 5)], 0);
    let events = finish(&mut a, 4);
    let cancelled = events
        .iter()
        .find(|e| e["kind"] == "interrupted" && e["reason"] == "stagger")
        .unwrap();
    assert_eq!(cancelled["tick"], 76);
    assert_eq!(cancelled["contact_tick"], 84);
    assert_eq!(cancelled["actor_id"], 2);
    assert!(
        !events
            .iter()
            .any(|e| e["kind"] == "contact" && e["action_id"] == cancelled["action_id"])
    );
    assert!(
        events
            .iter()
            .any(|e| e["kind"] == "started" && e["actor_id"] == 2 && e["tick"] == 128)
    );
}

#[test]
fn погибший_во_время_замаха_не_должен_атаковать_снова() {
    let mut a = fixture(&state(1), 30, &[(20, 1), (9, 2)], 0);
    let events = finish(&mut a, 4);
    let cancelled = events
        .iter()
        .find(|e| e["kind"] == "interrupted" && e["reason"] == "death")
        .unwrap();
    assert_eq!(cancelled["tick"], 76);
    assert_eq!(cancelled["actor_id"], 2);
    assert!(
        !events
            .iter()
            .any(|e| e["actor_id"] == 2 && e["tick"].as_u64().unwrap() > 76)
    );
}

#[test]
fn одновременная_гибель_должна_дать_одно_поражение_после_всех_контактов() {
    let mut a = fixture(&state(1), 2, &[(6, 2), (6, 1)], 0);
    let events = finish(&mut a, 4);
    assert_eq!(events.iter().filter(|e| e["kind"] == "contact").count(), 4);
    assert_eq!(events.iter().filter(|e| e["kind"] == "finished").count(), 1);
    assert_eq!(events.last().unwrap()["outcome"], "defeat");
    assert_eq!(a.result(), Some((false, 17)));
}

#[test]
fn пять_слабых_целей_не_должны_убить_героя_первой_атакой() {
    let mut a = fixture(&state(1), 30, &[(6, 1); 5], 0);
    let events = finish(&mut a, 4);
    assert_eq!(a.view()["hero_hp"], 25);
    assert_eq!(
        events
            .iter()
            .filter(|e| e["kind"] == "contact" && e["actor_id"] == 0)
            .count(),
        5
    );
    assert_eq!(a.useful_actions().power_strike, 1);
}

#[test]
fn мастерство_должно_ограничиваться_отдельно_по_приёмам() {
    let mut a = Arena::new(&state(3)).unwrap();
    finish(&mut a, 4);
    let uses = a.useful_actions();
    assert_eq!(
        uses,
        Uses {
            basic: 7,
            power_strike: 4,
            ..Uses::default()
        }
    );
    assert_eq!(
        uses.mastery(),
        Uses {
            basic: 3,
            power_strike: 3,
            ..Uses::default()
        }
    );
    assert_eq!(
        a.view()["mastery"],
        json!({"basic":3,"power_strike":3,"limit":3})
    );
}

fn plan(room: u8) -> Plan {
    let s = state(room);
    let gear = s.inventory.equipped(FOUNDER).unwrap();
    Plan::new(0, room, stats(gear, &s.progress), u64::MAX, CLASSIC_RULES).unwrap()
}

#[test]
fn неизвестный_номер_не_должен_запустить_или_восстановить_план() {
    for version in [0, 9, u8::MAX] {
        let mut bad = plan(1);
        bad.rules_version = version;
        let checkpoint = bad.checkpoint(0);
        assert!(plan(1).restore(&checkpoint).is_err());
        assert!(bad.start().is_err());
        assert!(bad.restore(&checkpoint).is_err());
    }
}

#[test]
fn разбиение_шагов_не_должно_менять_события_и_итог_зала() {
    let plan = plan(2);
    let whole = advance(&plan, plan.start().unwrap(), u64::MAX).unwrap();
    let mut battle = plan.start().unwrap();
    let mut events = Vec::new();
    let mut used = 0;
    for ticks in [15, 0, 4, 43, 10, 109, 1, 400] {
        let part = advance(&plan, battle, ticks).unwrap();
        used += part.used;
        events.extend(part.events);
        battle = part.state;
    }
    assert_eq!(events, whole.events);
    assert_eq!(used, whole.used);
    assert_eq!(battle.report(), whole.result);
    assert_eq!(battle.view(), whole.state.view());
}

#[test]
fn восстановление_замаха_должно_сохранить_события_вплоть_до_последнего_контакта() {
    let plan = plan(1);
    let part = advance(&plan, plan.start().unwrap(), 72).unwrap();
    let encoded = serde_json::to_string(&part.state.checkpoint()).unwrap();
    let restored = plan
        .restore(&serde_json::from_str(&encoded).unwrap())
        .unwrap();
    let view = restored.view();
    assert_eq!(view, part.state.view());
    assert_eq!(view["windups"].as_array().unwrap().len(), 3);
    assert_eq!(view["windups"][1]["tick"], 68);
    assert_eq!(view["windups"][1]["contact_tick"], 84);
    let expected = advance(&plan, part.state, 500).unwrap();
    let actual = advance(&plan, restored, 500).unwrap();
    assert_eq!(actual.events, expected.events);
    assert_eq!(actual.result, expected.result);
}

#[test]
fn завершённый_зал_не_должен_повторно_отдать_итог_или_занять_время() {
    let plan = plan(1);
    let end = advance(&plan, plan.start().unwrap(), 1000).unwrap();
    let report = end.result.unwrap();
    assert_eq!(end.used, report.steps);
    let restored = plan.restore(&end.state.checkpoint()).unwrap();
    let next = advance(&plan, restored, 4).unwrap();
    assert_eq!(next.used, 0);
    assert!(next.events.is_empty());
    assert_eq!(next.result, None);
    assert_eq!(next.state.report(), Some(report));
}

#[test]
fn восстановление_не_должно_принимать_чужой_план() {
    let mut other = plan(1);
    other.seed = 7;
    let original = plan(1).start().unwrap();
    assert!(other.restore(&original.checkpoint()).is_err());
    assert!(advance(&other, original, 1).is_err());
}

#[test]
fn восстановление_не_должно_принимать_шаг_за_границей_зала() {
    let plan = plan(1);
    let end = advance(&plan, plan.start().unwrap(), 1000).unwrap();
    let mut saved = serde_json::to_value(end.state.checkpoint()).unwrap();
    for tick in [end.used + 1, u64::MAX] {
        saved["tick"] = tick.into();
        assert!(
            plan.restore(&serde_json::from_value(saved.clone()).unwrap())
                .is_err()
        );
    }
}

#[test]
fn просмотр_и_фон_должны_дать_одинаковые_контакты_и_мастерство() {
    let plan = plan(1);
    let background = advance(&plan, plan.start().unwrap(), 1000).unwrap();
    let mut watched = plan.start().unwrap();
    assert_eq!(finish(&mut watched, 4), background.events);
    assert_eq!(watched.report(), background.result);
}

fn groups(room: u8) -> Plan {
    Plan::new(0, room, plan(room).stats, 73, GROUP_RULES).unwrap()
}

#[test]
fn новая_версия_должна_чередовать_пару_группу_и_одиночную_цель() {
    for (room, count) in [(1, 2), (2, 5), (3, 1)] {
        let view = groups(room).start().unwrap().view();
        assert_eq!(view["targets"].as_array().unwrap().len(), count);
    }
}

#[test]
fn прежняя_попытка_не_должна_получить_новый_состав_при_переносе() {
    let old = plan(2);
    let point = old.start().unwrap().checkpoint();
    let mut new = old.clone();
    new.rules_version = GROUP_RULES;
    assert!(new.restore(&point).is_err());
    let original = old.restore(&point).unwrap();
    assert_eq!(original.view()["targets"].as_array().unwrap().len(), 2);
}

#[test]
fn группа_должна_вступать_постепенно_с_одним_прерванным_замахом() {
    let plan = groups(2);
    let first = advance(&plan, plan.start().unwrap(), 41).unwrap();
    let times: Vec<_> = first
        .events
        .iter()
        .filter(|e| e["kind"] == "contact" && e["actor_id"] != 0)
        .map(|e| e["tick"].as_u64().unwrap())
        .collect();
    assert_eq!(times, [16, 16, 32, 40]);
    assert!(
        first
            .events
            .iter()
            .any(|e| e["kind"] == "interrupted" && e["actor_id"] == 3 && e["reason"] == "stagger")
    );
    assert_eq!(first.state.view()["hero_hp"], 26);
}

#[test]
fn стартовый_комплект_должен_справляться_с_пятью_слабыми_целями() {
    let plan = groups(2);
    let end = advance(&plan, plan.start().unwrap(), 1000).unwrap();
    assert!(end.result.unwrap().won);
}

#[test]
fn восстановление_группы_должно_продолжить_ту_же_последовательность_интервалов() {
    let plan = groups(2);
    let first = advance(&plan, plan.start().unwrap(), 73).unwrap();
    let resumed = plan.restore(&first.state.checkpoint()).unwrap();
    let expected = advance(&plan, first.state, 500).unwrap();
    let actual = advance(&plan, resumed, 500).unwrap();
    assert_eq!(actual.events, expected.events);
    assert_eq!(actual.result, expected.result);
}

#[test]
fn одиночная_цель_должна_восстанавливаться_дольше_героя() {
    let plan = groups(3);
    let events = advance(&plan, plan.start().unwrap(), 81).unwrap().events;
    let second = events
        .iter()
        .find(|e| e["kind"] == "started" && e["actor_id"] == 1 && e["tick"] != 0)
        .unwrap();
    assert!((76..=80).contains(&second["tick"].as_u64().unwrap()));
}

#[path = "skill_tests.rs"]
mod skills;

#[path = "belt_tests.rs"]
mod belt_tests;

#[path = "party_tests.rs"]
mod party_tests;

#[path = "scenario_tests.rs"]
mod scenario_tests;

#[path = "scheduler_tests.rs"]
mod scheduler_tests;

#[path = "tactics_tests.rs"]
mod tactics_tests;

#[path = "school_tests.rs"]
mod school_tests;

#[path = "balance_tests.rs"]
mod balance_tests;

#[path = "specialization_tests.rs"]
mod specialization_tests;

#[path = "practice_tests.rs"]
mod practice_tests;

#[path = "support_tests.rs"]
mod support_tests;

#[path = "crossfire_tests.rs"]
mod crossfire_tests;

#[path = "order_tests.rs"]
mod order_tests;

#[path = "preview_tests.rs"]
mod preview_tests;

#[path = "decision_tests.rs"]
mod decision_tests;

#[path = "approach_tests.rs"]
mod approach_tests;

#[path = "pair_tests.rs"]
mod pair_tests;

#[path = "option_tests.rs"]
mod option_tests;

#[path = "comparison_tests.rs"]
mod comparison_tests;

#[path = "volley_tests.rs"]
mod volley_tests;

#[path = "moment_tests.rs"]
mod moment_tests;
