use super::*;
use guild_systems::skills::Selection;
use scenario_tests::{plan_for, rules, starter};

fn member(id: u64, slots: [u8; 5]) -> (Stats, Build) {
    let (stats, owner) = starter(id);
    let selected = Selection::default().with_slots(slots).unwrap();
    (stats, Build::from_selection(owner.hero_id, selected))
}

fn plan_with(room: u8, slots: [u8; 5]) -> Plan {
    plan_for(rules(5, 0).with_tactics(), room, vec![member(1, slots)])
}

// Две одинаковые цели с известным моментом атаки. Достаточно времени
// для нескольких полных откатов без смены числа живых противников.
fn pair(plan: Plan, delay: u64) -> Arena {
    let setup = Setup {
        hero_hp: 100,
        enemies: [1, 4]
            .map(|id| Enemy {
                id,
                hp: 100,
                damage: 4,
            })
            .to_vec(),
    };
    Arena::with_clocks(plan, setup, 0, |_, id, _, _| {
        Clock::new(id, RECOVERY_TICKS).delayed(delay)
    })
    .unwrap()
}

#[test]
fn смешанный_набор_должен_выбирать_готовые_приёмы_по_местам() {
    let mut a = pair(plan_with(1, [7, 8, 2, 1, 3]), 0);
    let mut events = vec![];
    a.run(197, Some(&mut events));
    let starts = events
        .iter()
        .filter(|e| e["kind"] == "started" && e["actor_id"] == HERO)
        .map(|e| (e["tick"].as_u64().unwrap(), e["attack"].as_str().unwrap()))
        .collect::<Vec<_>>();
    assert_eq!(
        starts,
        [
            (0, "sweep"),
            (60, "power_strike"),
            (120, "sweep"),
            (180, "brace_hit")
        ]
    );
    assert_eq!(a.useful_actions().counts(), [0, 1, 2, 1]);
}

#[test]
fn вторичные_приёмы_должны_сохранять_отдельные_откаты() {
    let mut a = pair(plan_with(1, [0, 3, 2, 0, 9]), 0);
    a.run(61, None);
    let view = a.view();
    assert_eq!(view["slot_ticks"], json!([0, 29, 89, 0, 0]));
    assert_eq!(view["secondary_ticks"], 29);
    assert_eq!(view["heroes"][0]["slot_ticks"], view["slot_ticks"]);
    a.run(60, None);
    assert_eq!(a.view()["slot_ticks"], json!([0, 89, 29, 0, 0]));
}

#[test]
fn все_пассивные_навыки_должны_действовать_одновременно_по_своим_условиям() {
    let (stats, build) = member(1, [10, 0, 7, 8, 9]);
    let p = plan_for(rules(5, 0).with_tactics(), 1, vec![(stats.clone(), build)]);
    let mut a = pair(p, 0);
    a.run(17, None);
    let h = &a.visible.heroes[0];
    assert_eq!(h.hero_max, stats.start_hp(100) + 5);
    assert_eq!(h.blocked, 3);
    assert_eq!(h.facts.hp_dealt, stats.basic(2, false) + 1);
    assert_eq!(build.damage(&stats, 1, false), stats.basic(1, false) + 2);
}

#[test]
fn пустой_набор_должен_оставить_только_обычную_атаку() {
    let mut a = plan_with(3, [0; 5]).start().unwrap();
    assert!(!a.strike_selected());
    assert!(!a.set_auto(true));
    assert_eq!(a.view()["auto_strike"], false);
    let mut events = vec![];
    a.run(1000, Some(&mut events));
    assert!(a.useful_actions().basic > 0);
    assert!(
        events
            .iter()
            .filter(|e| e["actor_id"] == HERO && e["kind"] == "started")
            .all(|e| e["attack"] == "basic")
    );
    assert!(a.volley_hits().is_empty());
}

#[test]
fn одиночная_встреча_не_должна_возвращать_снятое_усиление() {
    let mut s = state(1);
    s.loadouts[0].set_selection(Selection::default().with_slots([0; 5]).unwrap());
    let mut a = Arena::new(&s).unwrap();
    a.run(17, None);
    assert_eq!(a.useful_actions().counts(), [1, 0, 0, 0]);
}

#[test]
fn усиление_после_другого_приёма_не_должно_попасть_в_начальный_залп() {
    let p = plan_with(1, [2, 1, 0, 0, 0]);
    let opening = p.comparison(FOUNDER).unwrap().opening;
    let mut a = p.start().unwrap();
    assert!(!a.strike_selected());
    for (row, target) in opening.remaining.iter().flatten().zip(&a.visible.targets) {
        assert_eq!(
            (row.id, row.hp, row.shield),
            (target.base.id, target.health.hp, target.health.shield)
        );
    }
    a.run(77, None);
    assert_eq!(a.useful_actions().power_strike, 1);
    assert!(a.volley_hits().is_empty());
    assert!(a.volley_remaining().is_none());
}

#[test]
fn лечение_должно_уступить_готовой_защите_и_дождаться_раны() {
    let mut a = pair(plan_with(1, [5, 4, 6, 3, 9]), 0);
    assert_eq!(a.view()["rules_version"], SUPPORT_RULES);
    a.run(77, None);
    let view = a.view();
    assert_eq!(view["useful_actions"]["cover"], 1);
    assert_eq!(view["useful_actions"]["mend"], 1);
    assert_eq!(view["useful_actions"]["sunder"], 0);
    assert_eq!(view["healing"]["given"], 5);
    assert_eq!(view["slot_ticks"], json!([0, 13, 73, 0, 0]));
}

#[test]
fn лечение_должно_соблюдать_порядок_мест_даже_при_ранении() {
    let mut before = plan_with(3, [6, 1, 0, 0, 0]).start().unwrap().visible;
    let mut after = plan_with(3, [3, 6, 1, 0, 0]).start().unwrap().visible;
    before.heroes[0].hero.hp -= 3;
    after.heroes[0].hero.hp -= 3;
    assert!(matches!(before.prepare_mend(0, 0), Some((Move::Mend, _))));
    assert!(after.prepare_mend(0, 0).is_none());
    assert!(after.heroes[0].prepare(&after.targets, 0).0 == Move::BraceHit);
}

#[test]
fn неподходящие_первые_места_не_должны_мешать_пробитию_одиночной_цели() {
    let p = plan_with(3, [4, 2, 6, 0, 5])
        .with_specializations(vec![(FOUNDER, Specialization::Finish)])
        .unwrap();
    let a = advance(&p, p.start().unwrap(), 17).unwrap();
    let h = &a.state.visible.heroes[0];
    assert_eq!(h.school_uses, [0, 1]);
    assert_eq!(h.shield_bonus, 4);
    assert_eq!(a.state.view()["slot_ticks"], json!([0, 0, 0, 0, 73]));
}

#[test]
fn ранняя_защита_из_дополнительного_места_должна_пройти_проверку_отчёта() {
    let p = plan_for(
        rules(5, 0).with_tactics(),
        1,
        vec![member(1, [0; 5]), member(2, [5, 4, 9, 0, 0])],
    );
    let mut a = pair(p, 10);
    a.run(10000, None);
    let facts = a.decision_facts()[1];
    assert_eq!(facts.best_guard.unwrap().tick, 26);
    assert!(facts.consistent_with(&a.threat_reports()[1]));
    let mut stale = facts;
    stale.belt = Some([5, 0, 9, 0, 0]);
    assert!(!stale.consistent_with(&a.threat_reports()[1]));
}

#[test]
fn личный_отчёт_должен_объяснять_зачёт_дополнительного_приёма() {
    let mut a = pair(plan_with(1, [5, 4, 9, 0, 0]), 0);
    a.run(10000, None);
    let facts = a.decision_facts()[0];
    let report = a.report().unwrap();
    assert_eq!(
        facts.secondaries().collect::<Vec<_>>(),
        [Secondary::Sunder, Secondary::Cover]
    );
    assert_eq!(
        facts.mastery_reason(
            Secondary::Cover,
            report.school_uses[0],
            report.school_mastery[0],
            None
        ),
        Some("room_limit")
    );
}

#[test]
fn реакция_должна_находить_приём_за_первым_неподходящим_местом() {
    let (stats, mut build) = member(1, [5, 0, 2, 8, 0]);
    build.branch = Some(Branch::Assault);
    let p = plan_for(rules(5, 0).with_tactics(), 2, vec![(stats, build)])
        .with_reactions(vec![(FOUNDER, Reaction::Assault)])
        .unwrap();
    let a = advance(&p, p.start().unwrap(), 1).unwrap();
    assert!(
        a.events
            .iter()
            .any(|e| e["attack"] == "sweep" && e["reaction"] == "assault")
    );
}

#[test]
fn резерв_не_должен_давать_шестое_место() {
    let p = plan_with(3, [2, 8, 7, 9, 10]);
    assert!(
        p.with_reserves(vec![(FOUNDER, Secondary::BraceHit)])
            .is_err()
    );
}

#[test]
fn резерв_не_должен_дублировать_приём_из_последнего_места() {
    let p = plan_with(3, [2, 0, 0, 0, 3]);
    assert!(
        p.with_reserves(vec![(FOUNDER, Secondary::BraceHit)])
            .is_err()
    );
}

#[test]
fn отдельный_резерв_должен_занимать_свободное_место_только_при_назначении() {
    let p = plan_with(3, [2, 0, 8, 9, 10]);
    let plain = advance(&p, p.start().unwrap(), 137).unwrap();
    assert_eq!(plain.state.useful_actions().brace_hit, 0);
    let assigned = p
        .with_reserves(vec![(FOUNDER, Secondary::BraceHit)])
        .unwrap();
    let used = advance(&assigned, assigned.start().unwrap(), 137).unwrap();
    assert_eq!(used.state.useful_actions().brace_hit, 1);
    assert!(
        used.events
            .iter()
            .any(|e| e["kind"] == "contact" && e["slot"] == "reserve")
    );
}

#[test]
fn восстановление_должно_продолжить_замах_без_повторного_бонуса() {
    let p = plan_for(
        rules(5, 0).with_tactics(),
        3,
        vec![member(1, [2, 3, 5, 8, 10]), member(2, [6, 0, 1, 8, 5])],
    );
    let a = advance(&p, p.start().unwrap(), 72).unwrap().state;
    let saved = serde_json::from_slice(&serde_json::to_vec(&a.checkpoint()).unwrap()).unwrap();
    let restored = p.restore(&saved).unwrap();
    assert_eq!(restored.view(), a.view());
    let expected = advance(&p, a, 4000).unwrap();
    let actual = advance(&p, restored, 4000).unwrap();
    assert!(actual.result.is_some());
    assert_eq!(actual.events, expected.events);
    assert_eq!(
        actual.state.member_reports(),
        expected.state.member_reports()
    );
    assert_eq!(
        actual.state.decision_facts(),
        expected.state.decision_facts()
    );
}

#[test]
fn замена_пятого_места_при_тех_же_проекциях_должна_отменить_восстановление() {
    let old = plan_with(3, [2, 0, 1, 8, 5]);
    let changed = plan_with(3, [2, 0, 1, 8, 3]);
    assert!(changed.restore(&old.checkpoint(1)).is_err());
}

#[test]
fn чтение_точки_не_должно_принимать_повторы_неизвестные_коды_или_неверный_размер() {
    let p = plan_with(1, [2, 1, 8, 0, 0]);
    for belt in [
        json!([2, 1, 8, 0, 2]),
        json!([2, 1, 8, 0, 255]),
        json!([2, 1, 8, 0]),
        json!([2, 1, 8, 0, 0, 0]),
        Value::Null,
    ] {
        let mut saved = json!(p.checkpoint(0));
        saved["build"]["belt"] = belt;
        assert!(serde_json::from_value::<BattleCheckpoint>(saved).is_err());
    }
}

#[test]
fn прежний_порядок_не_должен_появляться_в_двух_форматах_точки() {
    let mut saved = json!(plan_with(1, [1, 2, 8, 0, 0]).checkpoint(0));
    saved["build"]["belt"] = json!([1, 2, 8, 0, 0]);
    assert!(serde_json::from_value::<BattleCheckpoint>(saved).is_err());
}

#[test]
fn чтение_не_должно_принимать_устаревшую_проекцию_союзника() {
    let p = plan_for(
        rules(5, 0).with_tactics(),
        1,
        vec![starter(1), member(2, [3, 5, 8, 0, 0])],
    );
    let mut saved = json!(p.checkpoint(0));
    saved["allies"][0]["build"]["secondary"] = json!("sunder");
    assert!(serde_json::from_value::<BattleCheckpoint>(saved).is_err());
}

#[test]
fn план_не_должен_принимать_ошибочные_места_из_литерала() {
    let (stats, mut build) = member(1, [2, 1, 8, 0, 0]);
    build.belt = Some([2, 1, 8, 0, 255]);
    assert!(Plan::with_build(1, 1, stats, 17, build).is_err());
}

#[test]
fn прежний_порядок_должен_сохранить_сериализацию_и_ход_боя() {
    let original = plan_for(
        rules(5, 0).with_tactics(),
        1,
        vec![(starter(1).0, Build::from_ids(FOUNDER, [1, 2, 0]))],
    );
    let same = plan_with(1, [1, 2, 8, 0, 0]);
    assert_eq!(
        json!(same.checkpoint(0))["build"],
        json!({
            "hero_id":FOUNDER.get(), "secondary":"sweep", "passive":"vigor", "branch":null
        })
    );
    let start = advance(&original, original.start().unwrap(), 66).unwrap();
    let restored = same.restore(&start.state.checkpoint()).unwrap();
    assert_eq!(
        advance(&same, restored, 1000).unwrap().events,
        advance(&original, start.state, 1000).unwrap().events
    );
}
