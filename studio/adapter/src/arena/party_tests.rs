use super::*;
use guild_systems::{
    formation::{Formation, Roster},
    ids::HeroId,
};

fn id(n: u64) -> HeroId {
    HeroId::new(n).unwrap()
}

fn formation(ids: [u64; 5]) -> Formation {
    let slots = ids.map(HeroId::new);
    let available: Vec<_> = slots.iter().flatten().copied().collect();
    Formation::restore(
        slots,
        Roster {
            available: &available,
            limit: 5,
        },
    )
    .unwrap()
}

fn team(ids: &[u64]) -> Vec<(Stats, Build)> {
    ids.iter()
        .map(|&n| {
            let mut s = state(1);
            s.inventory = Inventory::migrate(FOUNDER, (if n == 3 { 5 } else { n }, 3), []).unwrap();
            if n == 2 {
                equip(&mut s, ItemDef::Chest, 2, None);
            }
            let gear = s.inventory.equipped(FOUNDER).unwrap();
            let build = Build {
                hero_id: id(n),
                belt: None,
                secondary: match n {
                    1 => Some(Secondary::Sweep),
                    2 => Some(Secondary::BraceHit),
                    _ => None,
                },
                passive: match n {
                    1 => Some(Passive::Momentum),
                    2 => Some(Passive::Vigor),
                    _ => None,
                },
                branch: None,
            };
            (stats(gear, &s.progress), build)
        })
        .collect()
}

pub(super) fn trio() -> Plan {
    Plan::with_party(2, 1, 7, &formation([1, 0, 2, 0, 3]), team(&[3, 1, 2])).unwrap()
}

#[test]
fn строй_должен_связать_портреты_с_личной_экипировкой_независимо_от_порядка_входа() {
    let view = trio().start().unwrap().view();
    let rows: Vec<_> = view["heroes"]
        .as_array()
        .unwrap()
        .iter()
        .map(|h| {
            json!([
                h["hero_id"],
                h["actor_id"],
                h["slot"],
                h["role"],
                h["max_hp"],
                h["equipment"]["chest"],
                h["equipment"]["wide"]
            ])
        })
        .collect();
    assert_eq!(
        json!(rows),
        json!([
            ["1", 0, 0, "front", 30, false, false],
            ["2", 101, 2, "back", 37, true, true],
            ["3", 102, 4, "back", 30, false, false]
        ])
    );
}

#[test]
fn роли_должны_различать_опасную_и_ослабленную_цели() {
    let plan = trio();
    let start = advance(&plan, plan.start().unwrap(), 9).unwrap();
    let aims: Vec<_> = start
        .events
        .iter()
        .filter(|e| e["attack"] == "power_strike")
        .map(|e| json!([e["actor_id"], e["tick"], e["target_id"]]))
        .collect();
    assert_eq!(json!(aims), json!([[0, 0, 1], [101, 4, 2], [102, 8, 2]]));
}

#[test]
fn личные_умения_должны_иметь_разные_цели_откаты_и_зачёты() {
    let plan = trio();
    let step = advance(&plan, plan.start().unwrap(), 93).unwrap();
    let view = step.state.view();
    let rows: Vec<_> = view["heroes"]
        .as_array()
        .unwrap()
        .iter()
        .map(|h| {
            json!([
                h["secondary_ticks"],
                h["brace_remaining"],
                h["useful_actions"]["sweep"],
                h["useful_actions"]["brace_hit"],
                h["useful_actions"]["basic"]
            ])
        })
        .collect();
    assert_eq!(
        json!(rows),
        json!([[57, 0, 1, 0, 0], [65, 1, 0, 1, 0], [0, 0, 0, 0, 1]])
    );
}

#[test]
fn восстановление_отряда_должно_сохранить_события_и_личные_итоги() {
    let plan = trio();
    let first = advance(&plan, plan.start().unwrap(), 75).unwrap();
    let bytes = serde_json::to_vec(&first.state.checkpoint()).unwrap();
    let restored = plan
        .restore(&serde_json::from_slice(&bytes).unwrap())
        .unwrap();
    assert_eq!(restored.view(), first.state.view());
    let mut observed = restored;
    let tail = finish(&mut observed, 4);
    let background = advance(&plan, first.state, 1000).unwrap();
    assert_eq!(tail, background.events);
    assert_eq!(observed.member_reports(), background.state.member_reports());
    assert_eq!(observed.report(), background.result);
}

#[test]
fn общий_итог_должен_возвращаться_один_раз_на_всех() {
    let plan = trio();
    let end = advance(&plan, plan.start().unwrap(), 1000).unwrap();
    let result = end.result.unwrap();
    assert!(result.won);
    assert_eq!(
        end.events
            .iter()
            .filter(|e| e["kind"] == "finished")
            .count(),
        1
    );
    let rows = end.state.member_reports();
    assert_eq!(rows.len(), 3);
    assert!(rows.iter().all(|r| r.steps == end.used && r.won));
    let after = advance(&plan, end.state, 1000).unwrap();
    assert!(after.result.is_none());
    assert_eq!(after.used, 0);
}

#[test]
fn повторный_герой_вместо_участника_должен_отклоняться() {
    assert!(Plan::with_party(0, 1, 7, &formation([1, 2, 0, 0, 0]), team(&[1, 1])).is_err());
}

#[test]
fn четвёртый_участник_не_должен_попадать_в_расчёт() {
    assert!(Plan::with_party(0, 1, 7, &formation([1, 2, 3, 4, 0]), team(&[1, 2, 3, 4])).is_err());
}

#[test]
fn смена_позиции_не_должна_проходить_при_восстановлении() {
    let point = trio().checkpoint(75);
    let modified =
        Plan::with_party(2, 1, 7, &formation([1, 0, 0, 2, 3]), team(&[1, 2, 3])).unwrap();
    assert!(modified.restore(&point).is_err());
}

#[test]
fn замена_навыка_союзника_не_должна_проходить_при_восстановлении() {
    let mut plan = trio();
    let original = plan.checkpoint(16);
    plan.allies[0].build.passive = None;
    assert!(plan.restore(&original).is_err());
}

fn pair(hero_hp: u32, ally: u64, foes: &[(u32, u32)]) -> (Plan, Arena) {
    let plan = Plan::with_party(0, 1, 7, &formation([1, 0, ally, 0, 0]), team(&[1, ally])).unwrap();
    let enemies = foes
        .iter()
        .enumerate()
        .map(|(i, &(hp, damage))| Enemy {
            id: i as u32 + 1,
            hp,
            damage,
        })
        .collect();
    let battle = Arena::from_setup(plan.clone(), Setup { hero_hp, enemies }, 0).unwrap();
    (plan, battle)
}

#[test]
fn после_гибели_первого_героя_враг_должен_выбрать_следующего_без_смены_id() {
    let (plan, battle) = pair(2, 2, &[(9, 1), (13, 1)]);
    let end = advance(&plan, battle, 100).unwrap();
    assert!(end.result.unwrap().won);
    let heroes = &end.state.view()["heroes"];
    assert_eq!(heroes[0]["hp"], 0);
    assert_eq!(heroes[1]["actor_id"], 101);
    assert!(end.events.iter().any(|e| e["kind"] == "started"
        && e["actor_id"] == 2
        && e["victim_id"] == 101
        && e["target_id"] == 2));
    assert!(
        !end.events
            .iter()
            .any(|e| e["kind"] == "started" && e["actor_id"] == 0 && e["tick"] != 0)
    );
    let reports = end.state.member_reports();
    assert_eq!(reports[0].useful.power_strike, 1);
    assert_eq!(reports[1].useful.brace_hit, 1);
}

#[test]
fn поражение_должно_наступить_после_гибели_последнего_героя() {
    let (plan, battle) = pair(1, 3, &[(100, 1)]);
    let first = advance(&plan, battle, 17).unwrap();
    assert!(first.result.is_none());
    let last = advance(&plan, first.state, 100).unwrap();
    assert!(!last.result.unwrap().won);
    assert!(last.state.member_reports().iter().all(|r| r.hero_hp == 0));
}

#[test]
fn потеря_цели_должна_отменить_только_будущий_удар_союзника() {
    let (plan, battle) = pair(30, 2, &[(15, 2), (50, 1)]);
    let batch = advance(&plan, battle, 90).unwrap();
    let missed = batch
        .events
        .iter()
        .find(|e| {
            e["kind"] == "interrupted"
                && e["actor_id"] == 101
                && e["reason"] == "target_unavailable"
        })
        .unwrap();
    assert_eq!(missed["contact_tick"], 84);
    assert!(
        !batch
            .events
            .iter()
            .any(|e| e["kind"] == "contact" && e["action_id"] == missed["action_id"])
    );
    assert_eq!(
        batch.state.view()["heroes"][1]["useful_actions"]["brace_hit"],
        0
    );
}

#[test]
fn частичная_потеря_целей_не_должна_переносить_урон_на_погибшего() {
    let (plan, battle) = pair(30, 2, &[(6, 2), (15, 1)]);
    let frame = advance(&plan, battle, 21).unwrap();
    let victims: Vec<_> = frame
        .events
        .iter()
        .filter(|e| e["kind"] == "contact" && e["actor_id"] == 101)
        .map(|e| e["victim_id"].clone())
        .collect();
    assert_eq!(json!(victims), json!([2]));
    assert_eq!(
        frame.state.view()["heroes"][1]["useful_actions"]["power_strike"],
        1
    );
}

#[test]
fn одиночка_в_заднем_ряду_должен_сохранить_свой_id_без_округления() {
    let plan = Plan::with_party(
        0,
        1,
        7,
        &formation([0, 0, 0, 0, u64::MAX]),
        team(&[u64::MAX]),
    )
    .unwrap();
    let view = plan.start().unwrap().view();
    let h = &view["heroes"][0];
    assert_eq!(h["hero_id"], u64::MAX.to_string());
    assert_eq!(h["slot"], 4);
    assert_eq!(h["actor_id"], 0);
}

#[test]
fn личные_зачёты_должны_считаться_по_уникальным_полезным_замахам() {
    let plan = trio();
    let end = advance(&plan, plan.start().unwrap(), 1000).unwrap();
    for (actor, report) in party::ACTORS.into_iter().zip(end.state.member_reports()) {
        let actions: std::collections::BTreeSet<_> = end
            .events
            .iter()
            .filter(|e| {
                e["actor_id"] == actor
                    && e["kind"] == "contact"
                    && e["attack"] == "power_strike"
                    && e["damage"] != 0
            })
            .map(|e| e["action_id"].as_u64().unwrap())
            .collect();
        assert_eq!(report.useful.power_strike, actions.len() as u32);
        assert_eq!(
            report.mastery.power_strike,
            report.useful.power_strike.min(3)
        );
    }
}

#[test]
fn ускорение_и_пауза_не_должны_менять_контакты_трёх_героев_по_пяти_целям() {
    let plan = Plan::with_party(2, 2, 7, &formation([1, 0, 2, 0, 3]), team(&[1, 2, 3])).unwrap();
    let expected = advance(&plan, plan.start().unwrap(), 25).unwrap();
    let mut battle = plan.start().unwrap();
    let mut history = Vec::new();
    for speed in [4, 4, 4, 2, 1, 0, 4, 2, 4] {
        let view = battle.pulse(speed).unwrap();
        history.extend(view["events"].as_array().unwrap().iter().cloned());
    }
    assert_eq!(history, expected.events);
    assert_eq!(battle.view(), expected.state.view());
    for actor in party::ACTORS {
        let victims: Vec<_> = history
            .iter()
            .filter(|e| e["kind"] == "contact" && e["actor_id"] == actor)
            .map(|e| e["victim_id"].clone())
            .collect();
        assert_eq!(victims.len(), 5);
    }
}
