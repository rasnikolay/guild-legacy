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

fn repeat_team() -> State {
    use guild_systems::{drops, ids::HeroId, roster::company::Change, skills::Selection};
    let mut s = state(&[]);
    for n in 2..=3 {
        s = s
            .apply(
                s.revision,
                Command::Company(Change::Join(HeroId::new(n).unwrap())),
            )
            .unwrap()
            .unwrap();
    }
    for n in 1..=3 {
        let item = s
            .inventory
            .issue(drops::for_win(std::num::NonZeroU64::MIN))
            .unwrap();
        s.inventory.equip(HeroId::new(n).unwrap(), item.id).unwrap();
    }
    for route in [0, 1, 2, 7] {
        s.trails.history.wins.insert(latest(route, 0).unwrap(), 1);
    }
    s.skills.training = true;
    s.skills.guild_drill = true;
    s.skills.schools.nodes[0] = true;
    s.loadouts[0].set_selection(Selection::from_ids([3, 0, 0]).unwrap());
    s.skills.heroes.entry(FOUNDER).or_default().last = Some((9, 3));
    s.skills.schools.uses_by_hero.insert(FOUNDER, [23, 0]);
    s.progress.gain_experience(375).unwrap();
    s.skills.validate(&s.loadouts, s.progress.level()).unwrap();
    s
}

#[test]
fn смена_пути_должна_сверить_те_же_места_для_личной_цели() {
    let s = repeat_team();
    let slots = ["2", "1", "3", "", ""].map(String::from);
    for id in [7, 2] {
        let path = offer(&s, "map", get(id, 0).unwrap()).unwrap();
        assert!(path.unlocked && path.wins > 0 && path.repeat_reason.is_empty());
        let exact = opening(&s, "map", &path.key, slots.clone()).unwrap();
        assert_eq!(exact["slots"], json!(slots));
        assert_eq!(exact["hero_ids"], json!(["2", "1", "3"]));
        let rooms = exact["opening"].as_array().unwrap();
        assert_eq!(
            rooms
                .iter()
                .map(|r| r["room"].as_u64().unwrap())
                .collect::<Vec<_>>(),
            [1, 2, 3]
        );
        let alerts = &exact["personal_warnings"];
        let compared = compare(&s, "map", &path.key, slots.clone(), "1", 1, None).unwrap();
        assert_eq!(compared["personal_warnings"], *alerts);
        if id == 7 {
            assert!(rooms.iter().all(|r| r["targets"] == 1));
            assert_eq!(alerts.as_array().unwrap().len(), 1);
            assert_eq!(alerts[0]["hero_id"], "1");
            assert_eq!(alerts[0]["id"], "rally");
            assert_eq!(alerts[0]["skill"], "cover");
            assert_eq!(alerts[0]["missing_uses"], 1);
        } else {
            assert_eq!(
                rooms
                    .iter()
                    .map(|r| r["targets"].as_u64().unwrap())
                    .collect::<Vec<_>>(),
                [1, 4, 1]
            );
            assert_eq!(*alerts, json!([]));
        }
    }
}

#[test]
fn смена_пути_не_должна_подменять_зачёт_опытом() {
    use guild_systems::skills::milestones::{Milestone, Progress};
    for (id, count, total) in [(7, 5, 600), (2, 4, 615)] {
        let mut s = repeat_team();
        let reward = offer(&s, "map", get(id, 0).unwrap()).unwrap().reward;
        assert_eq!(count * reward.gold, 40);
        s.progress
            .gain_experience(count * reward.experience)
            .unwrap();
        assert_eq!(s.progress.total_experience(), total);
        let progress = Progress::for_goal(&s, FOUNDER, Milestone::Rally).unwrap();
        assert_eq!((progress.level, progress.uses), (7, 23));
        assert!(!progress.reached(Milestone::Rally));
    }
}

#[test]
fn смена_пути_должна_совпасть_с_готовой_строкой_того_же_строя() {
    let s = repeat_team();
    let path = offer(&s, "map", get(2, 0).unwrap()).unwrap();
    let rows = openings(&s, &path).unwrap();
    let slots = ["1", "2", "3", "", ""];
    let ready = rows.iter().find(|r| r["slots"] == json!(slots)).unwrap();
    let exact = opening(&s, "map", &path.key, slots.map(String::from)).unwrap();
    for field in ["opening", "personal_warnings", "hero_ids"] {
        assert_eq!(ready[field], exact[field]);
    }
}

#[test]
fn смена_пути_должна_отклонить_прошлый_ключ_и_закрытый_личный_рубеж() {
    use crate::session::focus;
    let mut s = repeat_team();
    let slots = ["2", "1", "3", "", ""].map(String::from);
    let route = get(2, 0).unwrap();
    let key = offer(&s, "map", route).unwrap().key;
    let check = |state: &State, prefix: &str, key: &str| {
        let cmd = depart(state, prefix, key, Some(slots.clone()))?;
        let goal = serde_json::from_value(json!({"hero_id":"1","id":"rally"})).unwrap();
        focus::personal(state, prefix.to_owned(), true, &cmd, Some(goal))
    };
    assert_eq!(check(&s, "map", &key).unwrap().0.unwrap().hero, FOUNDER);
    assert!(check(&s, "next", &key).is_err());
    // Победа другого отряда изменила доступное предложение на том же экране.
    s.trails.history.wins.insert(latest(2, 0).unwrap(), 2);
    assert!(opening(&s, "map", &key, slots.clone()).is_err());
    assert!(check(&s, "map", &key).is_err());
    let fresh = offer(&s, "map", route).unwrap().key;
    assert!(check(&s, "map", &fresh).is_ok());
    // Сам путь по-прежнему действителен. Допуск к цели проверяется отдельно.
    s.progress.gain_experience(225).unwrap();
    s.skills.schools.uses_by_hero.insert(FOUNDER, [24, 0]);
    assert!(opening(&s, "map", &fresh, slots.clone()).is_ok());
    assert!(check(&s, "map", &fresh).is_err());
}

#[test]
fn условия_карты_не_должны_сравнивать_разные_свойства_или_закрытый_путь() {
    let map = view(&state(&[0, 1, 2]), "map").unwrap();
    let closed = row(&map, 4, 1);
    assert_eq!(closed["unlocked"], false);
    assert!(closed.get("risk").is_none());
    assert_eq!(closed["loot"], json!([]));
    let loot = &row(&map, 2, 1)["loot"];
    // Два клинка одной редкости и базы, только один совпадает свойством.
    assert!(loot[0].get("normal_percent").is_none());
    assert_eq!(loot[1]["normal_percent"], 10);
}
