//! Отдельные контакты и пороги доступности. Без подсчёта процента побед.
use super::*;
use guild_systems::{drops::atlas_data, ids::HeroId, loadouts::skills::Selection};
use scenario_tests::plan_for;

fn room(route: u8, number: u8, members: Vec<(Stats, Build)>) -> Plan {
    let offer = atlas_data::Departure {
        key: atlas_data::latest(route, 0).unwrap(),
        completed: 0,
        goal: None,
    };
    plan_for(
        Scenario::for_departure(offer).unwrap().with_tactics(),
        number,
        members,
    )
}

fn member(id: u64, stats: Stats, ids: [u8; 3]) -> (Stats, Build) {
    (
        stats,
        Build::from_selection(HeroId::new(id).unwrap(), Selection::from_ids(ids).unwrap()),
    )
}

fn current(s: &State) -> Stats {
    stats(s.inventory.equipped(FOUNDER).unwrap(), &s.progress)
}

#[test]
fn первый_контакт_по_щиту_должен_учитывать_остаток_после_усилений_всего_строя() {
    let mut s = state(3);
    equip(&mut s, ItemDef::Blade, 8, Some(Property::Shield(4)));
    let hero = |id| member(id, current(&s), [4, 4, 0]);
    let first = |members| {
        let p = room(5, 3, members);
        let frame = advance(&p, p.start().unwrap(), 93).unwrap();
        frame
            .events
            .iter()
            .filter(|e| e["kind"] == "contact" && e["attack"] == "sunder")
            .map(|e| json!([e["tick"], e["shield_bonus"], e["shield_loss"], e["damage"]]))
            .collect::<Vec<_>>()
    };
    assert_eq!(first(vec![hero(1)]), [json!([76, 6, 20, 0])]);
    assert_eq!(
        first(vec![hero(1), hero(2), hero(3)]),
        [
            json!([76, 6, 12, 8]),
            json!([84, 0, 0, 10]),
            json!([92, 0, 0, 10])
        ]
    );
}

#[test]
fn перчатки_должны_сдвинуть_порог_доступности_прикрытия_на_поздней_группе() {
    let mut s = state(2);
    equip(&mut s, ItemDef::Blade, 8, Some(Property::Shield(4)));
    let after_opening = |s: &State| {
        let p = room(5, 2, vec![member(1, current(s), [3, 3, 0])]);
        let mut frame = advance(&p, p.start().unwrap(), 17).unwrap();
        let snapshot = &mut frame.state.visible;
        let hp = snapshot
            .targets
            .iter()
            .map(|e| e.health.hp)
            .collect::<Vec<_>>();
        let decision = snapshot.heroes[0].prepare(&snapshot.targets, 60).0;
        (hp, decision)
    };
    let (hp, decision) = after_opening(&s);
    assert_eq!(hp, [2, 3, 0, 1, 2]);
    assert!(decision == Move::Cover);
    equip(&mut s, ItemDef::Gloves, 1, None);
    let (hp, decision) = after_opening(&s);
    assert_eq!(hp, [0, 1, 0, 0, 0]);
    assert!(decision == Move::Basic);
}

#[test]
fn прикрытие_должно_поглотить_реальный_ответ_на_поздней_группе_без_второго_зачёта() {
    let p = room(5, 2, vec![member(1, current(&state(2)), [3, 3, 0])]);
    let frame = advance(&p, p.start().unwrap(), 87).unwrap();
    let hit = frame
        .events
        .iter()
        .find(|e| e["kind"] == "contact" && e["attack"] == "cover")
        .unwrap();
    assert_eq!(hit["tick"], 76);
    let response = frame
        .events
        .iter()
        .find(|e| e["cover_action_id"] == hit["action_id"])
        .unwrap();
    assert!((82..=86).contains(&response["tick"].as_u64().unwrap()));
    assert_eq!(response["cover_blocked"], 2);
    assert_eq!(response["damage"], 0);
    assert_eq!(frame.state.visible.heroes[0].school_uses, [1, 0]);
}

#[test]
fn защита_строя_должна_учитывать_совпадение_только_по_владельцу() {
    // Условно совмещаем два прямых удара по 2. В реальной волне их старты разведены.
    let hit = |passives: &[u8]| {
        let team = passives
            .iter()
            .enumerate()
            .map(|(i, &passive)| member(i as u64 + 1, current(&state(1)), [0, passive, 0]))
            .collect();
        let p = room(5, 1, team);
        let setup = Setup {
            hero_hp: 30,
            enemies: vec![
                Enemy {
                    id: 1,
                    hp: 40,
                    damage: 2,
                },
                Enemy {
                    id: 4,
                    hp: 40,
                    damage: 2,
                },
            ],
        };
        let frame = advance(&p, Arena::from_setup(p.clone(), setup, 0).unwrap(), 17).unwrap();
        frame
            .state
            .visible
            .heroes
            .iter()
            .map(|h| h.hero_max - h.hero.hp)
            .collect::<Vec<_>>()
    };
    assert_eq!(hit(&[3]), [1]);
    assert_eq!(hit(&[3, 0, 0]), [1, 0, 0]);
    assert_eq!(hit(&[0, 3, 3]), [3, 0, 0]);
}

#[test]
fn новый_зал_должен_заново_открыть_усиление_и_сбросить_защиту_и_личный_зачёт() {
    let mut s = state(1);
    equip(&mut s, ItemDef::Chest, 6, None);
    equip(&mut s, ItemDef::Boots, 5, None);
    let hero = member(1, current(&s), [3, 2, 0]);
    let p = room(5, 1, vec![hero.clone()]);
    let old = advance(&p, p.start().unwrap(), 77).unwrap();
    let before = old.state.view();
    assert_eq!(before["heroes"][0]["cover_remaining"], 2);
    assert_eq!(before["heroes"][0]["mastery"]["cover"], 1);
    let next = room(5, 2, vec![hero]);
    assert!(next.restore(&old.state.checkpoint()).is_err());
    let mut fresh = next.start().unwrap();
    let view = fresh.pulse(1).unwrap();
    let h = &view["heroes"][0];
    assert_eq!(h["hp"], 46);
    assert_eq!(h["mastery"]["cover"], 0);
    assert!(h.get("cover_remaining").is_none());
    assert!(
        view["events"]
            .as_array()
            .unwrap()
            .iter()
            .any(|e| e["attack"] == "power_strike" && e["tick"] == 0)
    );
}

#[test]
fn на_ранней_паре_усиление_должно_развести_контакт_и_прерывание() {
    let p = room(0, 1, vec![member(1, current(&state(1)), [3, 3, 0])]);
    let first = advance(&p, p.start().unwrap(), 17).unwrap();
    let h = &first.state.visible.heroes[0];
    assert_eq!((h.hero.hp, h.blocked, h.interrupted), (28, 0, 1));
    assert_eq!(
        first
            .state
            .visible
            .alive()
            .map(|e| e.health.hp)
            .collect::<Vec<_>>(),
        [12, 12]
    );
}
