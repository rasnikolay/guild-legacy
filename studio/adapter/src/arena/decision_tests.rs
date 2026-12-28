use super::*;
use guild_systems::{
    room::{Impact, ThreatReport},
    tempo::{Playback, Speed},
};
use scenario_tests::{plan_for, rules, starter};
use scheduler::batch::{self, Run};

fn arena_with(
    team: Vec<(Stats, Build)>,
    hp: u32,
    enemies: &[(u32, u32, u32)],
    shield: u32,
) -> Arena {
    let p = plan_for(rules(5, 0).with_tactics(), 1, team);
    let setup = Setup {
        hero_hp: hp,
        enemies: enemies
            .iter()
            .map(|&(id, hp, damage)| Enemy { id, hp, damage })
            .collect(),
    };
    Arena::from_setup(p, setup, shield).unwrap()
}

#[test]
fn реальные_потери_должны_иметь_приоритет_над_блоками_и_последним_ударом() {
    let mut report = ThreatReport {
        pressure: Impact {
            hp_loss: 5,
            contacts: 2,
            ..Default::default()
        },
        flank: Impact {
            hp_loss: 5,
            contacts: 1,
            ..Default::default()
        },
        heavy: Impact {
            hp_loss: 1,
            blocked: 9,
            contacts: 2,
            interrupted: 3,
        },
        fatal: Some(guild_systems::room::Fatal {
            actor_id: 2,
            action_id: 8,
            tick: 60,
            threat: "heavy".into(),
            phase: "opening".into(),
        }),
    };
    assert_eq!(leading_threats(&report), ["pressure", "flank"]);
    report.pressure.hp_loss = 4;
    assert_eq!(leading_threats(&report), ["flank"]);
    assert!(decision_hints(false, &report, None).is_empty());
}

#[test]
fn совпавшие_удары_должны_давать_совет_только_при_потере_здоровья_без_пассивки() {
    for passive in [None, Some(Passive::FormationGuard)] {
        let mut h = starter(1);
        h.1.passive = passive;
        let mut a = arena_with(vec![h], 4, &[(1, 35, 4), (4, 35, 4)], 0);
        a.run(17, None);
        let facts = a.decision_facts()[0];
        let t = &a.threat_reports()[0];
        assert_eq!(facts.simultaneous_loss, 4);
        assert_eq!(t.pressure.hp_loss, 4);
        assert_eq!(t.pressure.blocked, if passive.is_none() { 1 } else { 3 });
        assert_eq!(
            decision_hints(false, t, Some(&facts)),
            if passive.is_none() {
                vec!["guard_victim"]
            } else {
                vec![]
            }
        );
    }
}

#[test]
fn обход_должен_учитывать_реальное_место_жертвы() {
    for slot in [0, 2] {
        let mut p = plan_for(
            Scenario::new(
                guild_systems::grants::Key {
                    route: 7,
                    difficulty: 0,
                    version: 4,
                },
                13,
                7,
                7,
                "Пример",
            )
            .unwrap(),
            1,
            vec![starter(1)],
        );
        p.first_slot = Some(slot);
        let (mut setup, shield) = p.setup().unwrap();
        setup.hero_hp = 3;
        let mut a = Arena::from_setup(p, setup, shield).unwrap();
        a.run(47, None);
        let t = &a.threat_reports()[0];
        assert_eq!(leading_threats(t), ["flank"]);
        let f = a.decision_facts()[0];
        assert_eq!(
            decision_hints(false, t, Some(&f)),
            if slot == 2 {
                vec!["rear_support"]
            } else {
                vec![]
            }
        );
    }
}

#[test]
fn ранняя_победа_не_должна_создавать_угрозу_или_лишний_урон() {
    let mut a = arena_with(vec![starter(1), starter(2)], 30, &[(2, 3, 7)], 0);
    a.run(17, None);
    let facts = a.decision_facts();
    assert_eq!(facts[0].hp_dealt, 3);
    assert_eq!(
        facts[1],
        DecisionFacts {
            shield_contacts: Some(0),
            ..Default::default()
        }
    );
    for (t, f) in a.threat_reports().iter().zip(facts) {
        assert!(leading_threats(t).is_empty());
        assert!(decision_hints(true, t, Some(&f)).is_empty());
    }
}

#[test]
fn прерывание_не_должно_считаться_поглощением_или_потерей() {
    let mut a = arena_with(vec![starter(1)], 30, &[(2, 8, 2), (5, 5, 2)], 0);
    a.run(77, None);
    let h = a.report().unwrap();
    let t = &a.threat_reports()[0];
    assert_eq!((h.interrupted, t.heavy.interrupted), (1, 1));
    assert_eq!((h.blocked, h.damage_taken), (0, 0));
    assert!(leading_threats(t).is_empty());
}

#[test]
fn щит_должен_дать_повод_сравнить_пробой_только_после_повторного_удара() {
    for skill in [None, Some(Secondary::Sunder)] {
        let mut h = starter(1);
        h.1.secondary = skill;
        let mut a = arena_with(vec![h], 3, &[(1, 100, 4)], 50);
        a.run(53, None);
        let f = a.decision_facts()[0];
        assert_eq!((f.shield_removed, f.shielded_followups), (6, 0));
        assert!(decision_hints(false, &a.threat_reports()[0], Some(&f)).is_empty());
    }
}

#[test]
fn темп_пауза_и_перенос_должны_сохранить_сводку_каждого_героя() {
    let team = (1..=3)
        .map(|id| {
            let mut s = state(1);
            equip(&mut s, ItemDef::Blade, 8, None);
            (
                stats(s.inventory.equipped(FOUNDER).unwrap(), &s.progress),
                starter(id).1,
            )
        })
        .collect();
    let p = plan_for(rules(5, 0).with_tactics(), 1, team);
    let mut a = p.start().unwrap();
    a.run(17, None);
    assert!(a.decision_facts().is_empty());
    let saved: BattleCheckpoint = serde_json::from_value(json!(a.checkpoint())).unwrap();
    let read = |speed, frames, observed| {
        let mut state = p.restore(&saved).unwrap();
        state.pulse(0).unwrap();
        let run = Run::live(
            1,
            1,
            &mut state,
            frames,
            Playback {
                speed,
                paused: false,
            },
        )
        .unwrap();
        let row = batch::advance(vec![run], observed).unwrap().remove(0);
        (state.decision_facts(), row.member_reports, row.threats)
    };
    let expected = read(Speed::Normal, 8, Some(1));
    assert_eq!(
        expected.0.iter().map(|f| f.hp_dealt).collect::<Vec<_>>(),
        [32, 32, 17]
    );
    assert_eq!(expected, read(Speed::Quad, 2, None));
    let full = advance(&p, p.start().unwrap(), 25).unwrap();
    assert_eq!(expected.0, full.state.decision_facts());
    let stored: Vec<DecisionFacts> = serde_json::from_value(json!(expected.0)).unwrap();
    assert_eq!(stored, expected.0);
    assert_eq!(expected.1[0].damage_taken, 4);
    assert_eq!(expected.2[0].pressure.hp_loss, 4);
}

#[test]
fn затяжной_щит_должен_учитывать_уже_выбранный_пробой() {
    for skill in [None, Some(Secondary::Sunder)] {
        let mut h = starter(1);
        h.1.secondary = skill;
        let p = plan_for(rules(4, 0).with_tactics(), 3, vec![h]);
        let mut a = Arena::from_setup(
            p,
            Setup {
                hero_hp: 3,
                enemies: vec![Enemy {
                    id: 1,
                    hp: 100,
                    damage: 4,
                }],
            },
            50,
        )
        .unwrap();
        a.run(105, None);
        let f = a.decision_facts()[0];
        let removed = if skill.is_some() { 15 } else { 9 };
        assert_eq!(f.shield_contacts, Some(2));
        assert_eq!(
            (f.shield_removed, f.shielded_followups, f.shield_left),
            (removed, 1, 50 - removed)
        );
        assert_eq!(
            decision_hints(false, &a.threat_reports()[0], Some(&f)),
            if skill.is_some() {
                vec![]
            } else {
                vec!["compare_sunder"]
            }
        );
    }
}

#[test]
fn лечение_не_должно_скрывать_потери_или_увеличивать_урон() {
    let mut h = starter(1);
    h.1.secondary = Some(Secondary::Mend);
    let mut a = arena_with(vec![h, starter(2)], 30, &[(1, 15, 4)], 0);
    a.run(85, None);
    let r = a.report().unwrap();
    assert_eq!(
        (r.damage_taken, r.healing.received, r.healing.given),
        (4, 4, 4)
    );
    assert_eq!(a.threat_reports()[0].pressure.hp_loss, 4);
    assert_eq!(
        a.decision_facts()
            .iter()
            .map(|f| f.hp_dealt)
            .collect::<Vec<_>>(),
        [6, 9]
    );
}

#[test]
fn противоречивая_строка_не_должна_давать_советы() {
    let mut a = arena_with(vec![starter(1)], 4, &[(1, 35, 4), (4, 35, 4)], 0);
    a.run(17, None);
    let mut f = a.decision_facts()[0];
    f.simultaneous_loss += 1;
    let t = &a.threat_reports()[0];
    assert!(!f.consistent_with(t));
    assert!(decision_hints(false, t, Some(&f)).is_empty());
}

#[test]
fn снятие_остатка_щита_должно_учитываться_только_у_фактического_автора() {
    let team = [3, 1, 2].into_iter().map(starter).collect();
    let mut a = arena_with(team, 30, &[(1, 15, 2)], 8);
    let mut events = Vec::new();
    a.run(25, Some(&mut events));
    let facts = a.decision_facts();
    let reports = a.member_reports();
    assert_eq!(facts.len(), 3);
    for (i, (id, removed, count)) in [(3, 6, 1), (1, 2, 1), (2, 0, 0)].into_iter().enumerate() {
        let f = facts[i];
        assert_eq!(reports[i].hero_id.get(), id);
        assert_eq!(
            (f.shield_removed, f.shield_contacts),
            (removed, Some(count))
        );
        assert_eq!(
            events
                .iter()
                .filter(|e| e["kind"] == "contact"
                    && e["actor_id"] == party::ACTORS[i]
                    && e["shield_loss"].as_u64().unwrap() > 0)
                .count(),
            count as usize
        );
    }
}

#[test]
fn старый_итог_не_должен_подменять_неизвестное_число_контактов_нулём() {
    let old = DecisionFacts {
        shield_removed: 8,
        shielded_followups: 1,
        ..Default::default()
    };
    let value = json!(old);
    assert!(value.get("shield_contacts").is_none());
    let mut f: DecisionFacts = serde_json::from_value(value).unwrap();
    let t = ThreatReport {
        pressure: Impact::default(),
        flank: Impact::default(),
        heavy: Impact::default(),
        fatal: None,
    };
    assert_eq!(f.shield_contacts, None);
    assert!(f.consistent_with(&t));
    for n in [0, 9] {
        f.shield_contacts = Some(n);
        assert!(!f.consistent_with(&t));
    }
    f.shield_contacts = Some(2);
    assert!(f.consistent_with(&t));
    assert_eq!(
        serde_json::from_value::<DecisionFacts>(json!(f)).unwrap(),
        f
    );
}

#[test]
fn пробой_должен_снять_последний_щит_на_один_удар_раньше_обычной_атаки() {
    let mut s = state(3);
    equip(&mut s, ItemDef::Blade, 9, None);
    let gear = stats(s.inventory.equipped(FOUNDER).unwrap(), &s.progress);
    let route = Scenario::new(
        guild_systems::grants::Key {
            route: 1,
            difficulty: 0,
            version: 1,
        },
        1,
        1,
        1,
        "Пример",
    )
    .unwrap()
    .with_tactics();
    for (skill, left, tick, hp) in [(None, 5, 136, 40), (Some(Secondary::Sunder), 0, 76, 43)] {
        let mut build = starter(1).1;
        build.secondary = skill;
        let plan = plan_for(route.clone(), 3, vec![(gear.clone(), build)]);
        let mut a = plan.start().unwrap();
        let mut events = Vec::new();
        a.run(77, Some(&mut events));
        assert_eq!(a.volley_hits()[0].shield, 14);
        assert_eq!(a.visible.targets[0].health.shield, left);
        let mut restored = plan.restore(&a.checkpoint()).unwrap();
        restored.pulse(0).unwrap();
        restored.run(300, None);
        a.run(300, Some(&mut events));
        let facts = a.decision_facts();
        assert_eq!(facts, restored.decision_facts());
        let hit = facts[0].shield_break.unwrap();
        assert_eq!((hit.tick, hit.victim_id, hit.hp), (tick, 1, hp));
        assert!(facts[0].consistent_with(&a.threat_reports()[0]));
        assert!(events.iter().any(|e| e["kind"] == "contact"
            && e["actor_id"] == HERO
            && e["action_id"] == hit.action_id
            && e["victim_id"] == hit.victim_id
            && e["tick"] == tick
            && e["shield"] == 0
            && e["hp"] == hp));
    }
}

#[test]
fn одновременная_гибель_цели_должна_оставить_автора_снятия_щита() {
    let mut a = arena_with(vec![starter(3), starter(2)], 30, &[(1, 12, 2)], 8);
    a.run(21, None);
    let f = a.decision_facts();
    assert!(f[0].shield_break.is_none());
    let last = f[1].shield_break.unwrap();
    assert_eq!(
        (a.member_reports()[1].hero_id.get(), last.tick, last.hp),
        (2, 20, 0)
    );
    let mut old = json!(f[1]);
    old.as_object_mut().unwrap().remove("shield_break");
    assert!(
        serde_json::from_value::<DecisionFacts>(old)
            .unwrap()
            .shield_break
            .is_none()
    );
}

#[test]
fn остаток_щита_должен_исключать_запись_о_его_снятии() {
    let mut lost = arena_with(vec![starter(1)], 3, &[(1, 100, 4)], 50);
    lost.run(53, None);
    let mut row = lost.decision_facts()[0];
    assert!(row.shield_left > 0 && row.shield_break.is_none());
    row.shield_break = Some(ShieldBreak {
        tick: 16,
        action_id: 1,
        victim_id: 1,
        hp: 50,
    });
    assert!(!row.consistent_with(&lost.threat_reports()[0]));
}

#[test]
fn вклад_защитника_должен_различать_автора_срыва_и_цель_замаха() {
    let team = vec![approach_tests::member(2, 8), approach_tests::member(1, 12)];
    let plan = plan_for(approach_tests::data(8), 3, team);
    let mut a = plan.start().unwrap();
    let mut events = vec![];
    a.run(89, Some(&mut events));
    let fact = a.visible.heroes[0].facts.heavy_stagger.unwrap();
    assert_eq!(a.visible.heroes[0].id().get(), 2);
    assert_eq!(fact.victim_id, Some(Recipient(FOUNDER)));
    assert_eq!(fact.tick, 76);
    assert!(a.visible.heroes[1].facts.heavy_stagger.is_none());
    assert!(events.iter().any(|e| e["kind"] == "interrupted"
        && e["action_id"] == fact.action_id
        && e["by_actor_id"] == HERO
        && e["by_action_id"] == fact.by_action_id));
    let mut old = json!(fact);
    assert_eq!(
        old.as_object_mut().unwrap().remove("victim_id"),
        Some(json!("1"))
    );
    assert_eq!(
        serde_json::from_value::<HeavyStagger>(old)
            .unwrap()
            .victim_id,
        None
    );
}

fn contribution_window(
    plan: &Plan,
    speed: Speed,
    frames: u64,
    restore: bool,
) -> (Arena, Vec<Value>) {
    let mut a = plan.start().unwrap();
    a.run(73, None);
    if restore {
        let checkpoint = serde_json::from_value(json!(a.checkpoint())).unwrap();
        a = plan.restore(&checkpoint).unwrap();
    }
    let run = Run::live(
        1,
        1,
        &mut a,
        frames,
        Playback {
            speed,
            paused: false,
        },
    )
    .unwrap();
    let row = batch::advance(vec![run], Some(1)).unwrap().remove(0);
    assert_eq!(a.tick(), 133);
    (a, row.events)
}

#[test]
fn вклад_защитника_должен_совпасть_по_порядку_контактов_после_переноса() {
    let mut first = starter(1);
    first.1.secondary = Some(Secondary::Sweep);
    let mut second = starter(2);
    second.1.secondary = Some(Secondary::Cover);
    let p = plan_for(approach_tests::data(9), 1, vec![first, second]);
    let (a, events) = contribution_window(&p, Speed::Normal, 60, false);
    let (restored, replay) = contribution_window(&p, Speed::Quad, 15, true);
    assert_eq!(events, replay);
    let hits = events
        .iter()
        .filter(|e| e["kind"] == "contact" && e["attack"] == "sweep")
        .collect::<Vec<_>>();
    assert_eq!(hits.len(), 2);
    assert_eq!(hits[0]["action_id"], hits[1]["action_id"]);
    assert_ne!(hits[0]["victim_id"], hits[1]["victim_id"]);
    let guards = events
        .iter()
        .filter(|e| e.get("cover_action_id").is_some())
        .collect::<Vec<_>>();
    assert_eq!(guards.len(), 2);
    let fact = a.visible.heroes[1].facts.best_guard.unwrap();
    assert_eq!(fact.victim_id, Recipient(FOUNDER));
    assert_eq!(fact.by_attack, Secondary::Cover);
    assert_eq!(guards[0]["action_id"], fact.action_id);
    assert_eq!(guards[0]["cover_action_id"], fact.by_action_id);
    assert_eq!(guards[1]["cover_action_id"], fact.by_action_id);
    assert_eq!(guards[0]["tick"], fact.tick);
    assert_eq!(guards[0]["blocked"], fact.blocked);
    assert_eq!(guards[0]["damage"], fact.hp_loss);
    assert_eq!(fact.absorbed, 2);
    for state in [a, restored] {
        let h = &state.visible.heroes;
        assert_eq!((h[0].useful.sweep, h[1].school_uses[0]), (1, 1));
        assert_eq!(h[1].facts.best_guard, Some(fact));
        assert!(h[0].facts.best_guard.is_none());
    }
}

#[test]
fn вклад_защитника_должен_отделить_переданный_заряд_от_потери_союзника() {
    use guild_systems::formation::{Formation, Roster};
    let mut front = starter(1);
    front.1.secondary = Some(Secondary::BraceHit);
    front.1.branch = Some(Branch::Defense);
    let back = starter(2);
    let ids = [front.1.hero_id, back.1.hero_id];
    let formation = Formation::restore(
        [Some(ids[0]), None, Some(ids[1]), None, None],
        Roster {
            available: &ids,
            limit: 3,
        },
    )
    .unwrap();
    let p = Plan::with_scenario(
        approach_tests::data(8),
        1,
        57,
        &formation,
        vec![front, back],
    )
    .unwrap()
    .with_reactions(vec![(FOUNDER, Reaction::Defense)])
    .unwrap();
    let (observed, events) = contribution_window(&p, Speed::Quad, 15, true);
    let mut quiet = p.start().unwrap();
    quiet.run(133, None);
    let fact = observed.visible.heroes[0].facts.best_guard.unwrap();
    assert_eq!(fact.victim_id, Recipient(ids[1]));
    assert_eq!(fact.by_attack, Secondary::BraceHit);
    assert_eq!((fact.absorbed, fact.blocked, fact.hp_loss), (2, 2, 4));
    assert!(events.iter().any(|e| e["kind"] == "contact"
        && e["action_id"] == fact.action_id
        && e["brace_action_id"] == fact.by_action_id
        && e["brace_actor_id"] == HERO
        && e["victim_id"] == observed.visible.heroes[1].actor));
    assert_eq!(quiet.visible.heroes[0].facts.best_guard, Some(fact));
    assert_eq!(quiet.visible.heroes[1].damage_taken, 10);
    assert_eq!(quiet.visible.heroes[1].blocked, 2);
    assert_eq!(quiet.visible.heroes[0].useful.brace_hit, 1);
    quiet.run(600, None);
    let rows = quiet.decision_facts();
    assert_eq!(rows[0].best_guard, Some(fact));
    let mut stored: DecisionFacts = serde_json::from_value(json!(rows[0])).unwrap();
    let threats = quiet.threat_reports();
    assert!(stored.consistent_with(&threats[0]));
    stored.best_guard.as_mut().unwrap().absorbed = 3;
    assert!(!stored.consistent_with(&threats[0]));
}

#[test]
fn вклад_защитника_при_двух_срывах_должен_дать_одно_применение_размаха() {
    let mut hero = approach_tests::member(2, 8);
    hero.1.secondary = Some(Secondary::Sweep);
    let p = plan_for(
        approach_tests::data(9),
        2,
        vec![hero, approach_tests::member(1, 8)],
    );
    let (a, events) = contribution_window(&p, Speed::Normal, 60, false);
    let (b, restored) = contribution_window(&p, Speed::Quad, 15, true);
    assert_eq!(events, restored);
    let order = events
        .iter()
        .filter(|e| e["tick"] == 76 && (e["kind"] == "contact" || e["reason"] == "stagger"))
        .collect::<Vec<_>>();
    assert_eq!(order.len(), 4);
    let first = a.visible.heroes[0].facts.heavy_stagger.unwrap();
    for i in 0..2 {
        assert_eq!(order[i]["attack"], "sweep");
        assert_eq!(order[i]["action_id"], first.by_action_id);
        assert_eq!(order[i + 2]["by_action_id"], first.by_action_id);
        assert_eq!(order[i + 2]["actor_id"], order[i]["victim_id"]);
    }
    assert_eq!(order[2]["action_id"], first.action_id);
    for mut state in [a, b] {
        state.run(160, None);
        let reports = state.member_reports();
        assert_eq!(reports[0].hero_id.get(), 2);
        assert_eq!((reports[0].useful.sweep, reports[0].interrupted), (1, 2));
        assert_eq!(reports[1].interrupted, 0);
        assert_eq!(state.decision_facts()[0].heavy_stagger, Some(first));
    }
}
