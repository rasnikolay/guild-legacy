use super::*;
use guild_systems::{
    drops::atlas_data::{get, latest, record_best},
    grants::Key,
    skills::focus::Research,
    treasury::{Amount, Treasury},
};
use std::num::NonZeroU128;

fn state(wins: &[u8]) -> State {
    let mut s = State::new(NonZeroU128::MIN, "test", "Г", "А").unwrap();
    for &route in wins {
        s.trails.history.wins.insert(latest(route, 0).unwrap(), 1);
    }
    if !wins.is_empty() {
        s.treasury = Treasury::from_validated(Amount { gold: 9, metal: 2 }, wins.len() as u64);
    }
    s
}

fn row(map: &Value, id: u8, difficulty: u8) -> &Value {
    map["routes"]
        .as_array()
        .unwrap()
        .iter()
        .find(|r| r["id"] == id && r["difficulty"] == difficulty)
        .unwrap()
}

#[test]
fn обзор_должен_оставить_открытую_точку_без_ключа_и_скрыть_остальные_выплаты() {
    let s = state(&[]);
    let active = s.apply(s.revision, Command::Begin).unwrap().unwrap();
    for snapshot in [&s, &active] {
        let map = view(snapshot, "p").unwrap();
        assert_eq!(map["edges"], json!([]));
        assert_eq!(row(&map, 0, 0)["key"] == "", snapshot.active.is_some());
        assert_eq!(row(&map, 0, 0)["unlocked"], true);
        assert!(row(&map, 0, 0)["payout"].is_object());
        for r in &map["routes"].as_array().unwrap()[1..] {
            assert_eq!(r["unlocked"], false);
            assert!(r["payout"].is_null());
        }
    }
}

#[test]
fn обзор_должен_показать_оба_входа_только_после_двух_побед() {
    let place = |id| get(id, 0).unwrap().location_id;
    for wins in [vec![0, 1, 7], vec![0, 1, 4], vec![0, 1, 7, 4]] {
        let map = view(&state(&wins), "p").unwrap();
        let edges = map["edges"].as_array().unwrap();
        let expected = wins.len() == 4;
        for id in [4, 7] {
            let edge = json!({"from":place(id),"to":place(8)});
            assert_eq!(
                edges.iter().filter(|e| **e == edge).count(),
                usize::from(expected)
            );
        }
        let visible = |id: &Value| {
            map["routes"]
                .as_array()
                .unwrap()
                .iter()
                .any(|r| r["unlocked"] == true && r["location_id"] == *id)
        };
        for (i, e) in edges.iter().enumerate() {
            assert!(visible(&e["from"]) && visible(&e["to"]));
            assert_ne!(e["from"], e["to"]);
            assert!(!edges[..i].contains(e));
        }
    }
}

#[test]
fn обзор_должен_отделить_остаток_по_сложности_от_фактической_оплаты() {
    let mut s = state(&[0, 4]);
    s.skills.training = true;
    s.trails.company.focus = Some(Research::Infirmary);
    let initial = s.clone();
    let map = view(&s, "a").unwrap();
    assert_eq!(
        row(&map, 4, 0)["payout"],
        json!({"gold":7,"xp":40,"metal":0,"missing_after":{"gold":2,"metal":0}})
    );
    assert_eq!(
        row(&map, 4, 1)["payout"],
        json!({"gold":9,"xp":50,"metal":0,"missing_after":{"gold":0,"metal":0}})
    );
    assert_eq!(s, initial);
    s.treasury = s.treasury.pay(Amount { gold: 3, metal: 2 }).unwrap();
    let changed = view(&s, "b").unwrap();
    assert_eq!(
        row(&changed, 4, 1)["payout"]["missing_after"],
        json!({"gold":3,"metal":2})
    );
    s.trails.company.focus = Some(Research::Watch);
    assert_eq!(
        row(&view(&s, "c").unwrap(), 4, 1)["payout"]["missing_after"],
        json!({"gold":3,"metal":3})
    );
    s.trails.company.focus = None;
    assert!(row(&view(&s, "d").unwrap(), 4, 1)["payout"]["missing_after"].is_null());
}

#[test]
fn обзор_должен_учесть_металл_только_первой_победы() {
    let mut s = state(&[]);
    s.trails.company.focus = Some(Research::Training);
    let map = view(&s, "p").unwrap();
    let payout = &row(&map, 0, 0)["payout"];
    assert_eq!(payout["metal"], 2);
    assert_eq!(payout["missing_after"], json!({"gold":0,"metal":0}));
    s.treasury = Treasury::from_validated(Amount::default(), 1);
    let map = view(&s, "p").unwrap();
    let payout = &row(&map, 0, 0)["payout"];
    assert_eq!(payout["metal"], 0);
    assert_eq!(payout["missing_after"], json!({"gold":0,"metal":2}));
}

#[test]
fn обзор_должен_сохранить_рекорд_пары_при_смене_версии_выдачи() {
    let mut s = state(&[0, 4]);
    let key = latest(4, 0).unwrap();
    record_best(&mut s.trails.records, key, 90).unwrap();
    // Моделируем смену версии в счётчике, без записи профиля.
    s.trails.history.wins.insert(
        Key {
            version: key.version + 1,
            ..key
        },
        2,
    );
    let map = view(&s, "p").unwrap();
    let basic = row(&map, 4, 0);
    assert_eq!(basic["wins"], "3");
    assert_ne!(basic["best"], "—");
    assert_eq!(basic["repeat_reason"], "");
    let higher = row(&map, 4, 1);
    assert_eq!(higher["wins"], "0");
    assert_eq!(higher["best"], "—");
    assert_ne!(higher["repeat_reason"], "");
}

#[test]
fn прогноз_карты_должен_совпасть_с_контактом_на_выбранном_месте() {
    use crate::{arena, company};
    let mut s = state(&[0, 1]);
    s.skills.training = true;
    let offer = offer(&s, "map", get(6, 0).unwrap()).unwrap();
    let rows = openings(&s, &offer).unwrap();
    assert_eq!(rows[0]["slots"], json!(["1", "", "", "", ""]));
    let roster = s.roster().unwrap();
    for slots in [["1", "", "", "", ""], ["", "", "", "", "1"]] {
        let exact = opening(&s, "map", &offer.key, slots.map(String::from)).unwrap();
        assert_eq!(exact["slots"], json!(slots));
        if slots[0] == "1" {
            assert_eq!(rows[0]["opening"], exact["opening"]);
        }
        let (formation, _) = s
            .locks()
            .unwrap()
            .prepare(
                &roster,
                &s.inventory,
                company::slots(slots.map(String::from)).unwrap(),
            )
            .unwrap();
        let members = company::members(&roster, &s.inventory, &s.loadouts, &formation).unwrap();
        let scenario = manual_scenario(offer.select(&offer.key).unwrap()).unwrap();
        for room in 1..=3 {
            let plan =
                arena::Plan::with_scenario(scenario.clone(), room, 1, &formation, members.clone())
                    .unwrap();
            let battle = arena::advance(&plan, plan.start().unwrap(), 17)
                .unwrap()
                .state;
            assert_eq!(
                exact["opening"][usize::from(room - 1)]["remaining"],
                json!(battle.volley_remaining().unwrap())
            );
        }
    }
}
