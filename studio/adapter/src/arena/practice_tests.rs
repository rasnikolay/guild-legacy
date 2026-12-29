use super::*;
use guild_systems::{
    grants::Key,
    ids::HeroId,
    tempo::{Playback, Speed},
};
use scenario_tests::{plan_for, starter};
use scheduler::batch::{self, Run};

fn practice(difficulty: u8) -> Scenario {
    Scenario::new(
        Key {
            route: 6,
            difficulty,
            version: 3,
        },
        12,
        6,
        6,
        "Пример",
    )
    .unwrap()
}

fn fighter(id: u64, skill: Option<Secondary>, passive: Option<Passive>) -> (Stats, Build) {
    let mut s = state(1);
    let breach = skill == Some(Secondary::Sunder);
    equip(
        &mut s,
        ItemDef::Blade,
        if breach { 8 } else { 9 },
        breach.then_some(Property::Shield(4)),
    );
    let stats = stats(s.inventory.equipped(FOUNDER).unwrap(), &s.progress);
    (
        stats,
        Build {
            hero_id: HeroId::new(id).unwrap(),
            belt: None,
            secondary: skill,
            passive,
            branch: None,
        },
    )
}

fn guard(count: usize, cover: Option<usize>, passive: bool) -> Plan {
    let team = (0..count)
        .map(|i| {
            fighter(
                i as u64 + 1,
                (Some(i) == cover).then_some(Secondary::Cover),
                (i == 0 && passive).then_some(Passive::FormationGuard),
            )
        })
        .collect();
    plan_for(practice(u8::from(count > 1)), 1, team)
}

fn breach(count: usize) -> Plan {
    let team = (1..=count)
        .map(|id| fighter(id as u64, Some(Secondary::Sunder), Some(Passive::Focus)))
        .collect();
    plan_for(practice(u8::from(count > 1)), 3, team)
}

#[test]
fn пара_должна_объявить_два_прямых_удара_до_второго_приёма() {
    for (count, hp) in [(1, 22), (3, 58)] {
        let p = guard(count, None, false);
        let a = advance(&p, p.start().unwrap(), 71).unwrap();
        let view = a.state.view();
        assert_eq!(view["rules_version"], 6);
        assert_eq!(
            view["condition"],
            if count == 1 {
                "practice"
            } else {
                "practice_hard"
            }
        );
        let targets = &view["targets"];
        for (i, id) in [1, 4].into_iter().enumerate() {
            assert_eq!(targets[i]["id"], id);
            assert_eq!(targets[i]["hp"], hp);
        }
        let hits = a
            .events
            .iter()
            .filter(|e| e["kind"] == "started" && e["attack"] == "counter")
            .map(|e| {
                json!([
                    e["actor_id"],
                    e["victim_id"],
                    e["tick"],
                    e["contact_tick"],
                    e["raw_damage"]
                ])
            })
            .collect::<Vec<_>>();
        assert_eq!(hits, [json!([1, 0, 70, 86, 2]), json!([4, 0, 70, 86, 2])]);
    }
}

#[test]
fn парный_удар_должен_учесть_только_успевшую_защиту() {
    for (count, cover, passive, loss) in [
        (1, None, false, 3),
        (1, None, true, 1),
        (1, Some(0), false, 0),
        (3, None, false, 3),
        (3, None, true, 1),
        (3, Some(1), false, 0),
        (3, Some(2), false, 3),
    ] {
        let p = guard(count, cover, passive);
        let a = advance(&p, p.start().unwrap(), 87).unwrap();
        let first = &a.state.visible.heroes[0];
        assert_eq!(
            (first.hero_max - first.hero.hp, first.blocked),
            (loss, 4 - loss),
            "{count} {cover:?} {passive}"
        );
    }
}

#[test]
fn средний_зал_должен_сохранить_обычную_группу() {
    for d in [0, 1] {
        let p = plan_for(practice(d), 2, vec![starter(1)]);
        assert_eq!(
            p.setup().unwrap(),
            scenarios::base_room(1 + d, 2, true).unwrap()
        );
    }
}

#[test]
fn пробой_должен_расходовать_реальный_остаток_щита() {
    for (count, shield, hp, expected) in
        [(1, 36, 32, vec![20, 0]), (3, 100, 48, vec![52, 32, 12, 0])]
    {
        let p = breach(count);
        let mut a = p.start().unwrap();
        assert_eq!(a.visible.targets[0].health.shield, shield);
        a.run(25, None);
        let opening = a.visible.targets[0].health.shield;
        let frame = advance(&p, a, 68).unwrap();
        let values = std::iter::once(opening)
            .chain(
                frame
                    .events
                    .iter()
                    .filter(|e| e["kind"] == "contact" && e["attack"] == "sunder")
                    .map(|e| e["shield"].as_u64().unwrap() as u32),
            )
            .collect::<Vec<_>>();
        assert_eq!(values, expected);
        assert_eq!(frame.state.visible.targets[0].health.hp, hp);
    }
}

#[test]
fn перезаход_в_замахе_и_темп_должны_сохранить_оба_контакта() {
    let p = guard(3, Some(1), false);
    let mut a = p.start().unwrap();
    a.run(72, None);
    let point = a.checkpoint();
    let step = |speed, frames, observed| {
        let mut a = p.restore(&point).unwrap();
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
        let row = batch::advance(vec![run], observed).unwrap().remove(0);
        assert_eq!(row.tick, 88);
        (a.view(), row.events)
    };
    let one = step(Speed::Normal, 16, Some(1));
    assert_eq!(one, step(Speed::Quad, 4, Some(1)));
    assert_eq!(step(Speed::Quad, 4, None), (one.0, vec![]));
    assert_eq!(one.1, advance(&p, a, 16).unwrap().events);
}

#[test]
#[ignore = "Дневная проверка полных прохождений на условной экипировке"]
fn дневное_сравнение_должно_показать_выживание_и_личные_зачёты() {
    for difficulty in [0, 1] {
        for count in [1, 3] {
            for (name, skill, passive) in [
                ("watch", Secondary::Cover, Passive::FormationGuard),
                ("breach", Secondary::Sunder, Passive::Focus),
            ] {
                let team = (1..=count)
                    .map(|id| fighter(id, Some(skill), Some(passive)))
                    .collect::<Vec<_>>();
                for room in 1..=ENCOUNTERS {
                    let p = plan_for(practice(difficulty), room, team.clone());
                    let mut a = p.start().unwrap();
                    let bound = a
                        .visible
                        .targets
                        .iter()
                        .map(|t| u64::from(t.base.hp))
                        .sum::<u64>()
                        * (WINDUP_TICKS + RECOVERY_TICKS + 8);
                    a.run(bound, None);
                    let (won, ticks) = a
                        .result()
                        .expect("Зал не завершился в границах восстановления");
                    let reports = a.member_reports();
                    assert_eq!(reports.len(), team.len());
                    for h in reports {
                        println!(
                            "difficulty={difficulty} count={count} set={name} room={room} won={won} ticks={ticks} hero={} hp={} blocked={} uses={:?} mastery={:?}",
                            h.hero_id.get(),
                            h.hero_hp,
                            h.blocked,
                            h.school_uses,
                            h.school_mastery
                        );
                    }
                    if !won {
                        break;
                    }
                }
            }
        }
    }
}

#[test]
fn прогноз_должен_совпасть_с_контактами_отряда_до_второго_приёма() {
    let team = (1..=3)
        .map(|id| fighter(id, Some(Secondary::Sunder), Some(Passive::Focus)))
        .collect::<Vec<_>>();
    let data = practice(1);
    let rows = data.opening(&team).unwrap();
    let mut view = json!(rows);
    for row in view.as_array_mut().unwrap() {
        let remaining = row.as_object_mut().unwrap().remove("remaining").unwrap();
        assert_eq!(
            remaining.as_array().unwrap().len(),
            [2, 5, 1][row["room"].as_u64().unwrap() as usize - 1]
        );
    }
    assert_eq!(
        view,
        json!([
            {"room":1,"targets":2,"shield":0},
            {"room":2,"targets":0,"shield":0,"sweep_excluded":"volley_end"},
            {"room":3,"targets":1,"shield":52,"sweep_excluded":"single_target"}
        ])
    );
    for row in rows {
        let p = plan_for(data.clone(), row.room, team.clone());
        let mut a = p.start().unwrap();
        a.run(25, None);
        assert_eq!(row.targets, a.visible.alive().count());
        assert_eq!(
            row.shield,
            a.visible.alive().map(|f| f.health.shield).sum::<u32>()
        );
    }
}

#[test]
fn одиночный_прогноз_должен_учитывать_порог_гибели_без_бонусов_пробоя() {
    let gear = fighter(1, Some(Secondary::Sunder), Some(Passive::Focus));
    let rows = practice(1).opening(&[gear]).unwrap();
    assert_eq!(rows[1].targets, 4);
    assert_eq!(rows[2].shield, 84);
}

#[test]
fn сравнение_не_должно_считать_одного_героя_дважды() {
    assert!(practice(0).opening(&[starter(1), starter(1)]).is_err());
}

#[test]
fn отчёт_должен_зачесть_только_фактическую_прибавку_к_снятию_щита() {
    let team = (1..=2)
        .map(|id| fighter(id, Some(Secondary::Sunder), Some(Passive::Focus)))
        .collect();
    let p = plan_for(practice(0), 3, team);
    let mut a = p.start().unwrap();
    a.run(80, None);
    let mut restored = p.restore(&a.checkpoint()).unwrap();
    restored.run(5, None);
    let observed = advance(&p, p.start().unwrap(), 85).unwrap();
    let reports = |a: &Arena| {
        a.visible
            .heroes
            .iter()
            .map(|h| h.report(false, a.tick()))
            .collect::<Vec<_>>()
    };
    let rows = reports(&restored);
    assert_eq!(rows, reports(&observed.state));
    assert_eq!(rows[0].shield_bonus, 4);
    assert_eq!(rows[1].shield_bonus, 0);
    assert!(json!(rows[1]).get("shield_bonus").is_none());
    assert_eq!(
        observed
            .events
            .iter()
            .filter_map(|e| e["shield_bonus"].as_u64())
            .sum::<u64>(),
        4
    );
}

#[test]
fn исключение_размаха_на_всём_пути_должно_требовать_причину_в_каждом_зале() {
    let team = (1..=3)
        .map(|id| preview_tests::early(id, id == 1))
        .collect::<Vec<_>>();
    let data = practice(0);
    let rows = data.opening(&team).unwrap();
    assert_eq!(
        rows.iter().map(|r| r.sweep_excluded).collect::<Vec<_>>(),
        [
            Some("volley_end"),
            Some("volley_end"),
            Some("single_target")
        ]
    );
    assert!(Opening::sweep_excluded_on_route(&rows));
    assert!(!Opening::sweep_excluded_on_route(&rows[1..]));
    assert!(!Opening::sweep_excluded_on_route(&[
        rows[1], rows[2], rows[1]
    ]));
    for row in rows {
        let mut a = plan_for(data.clone(), row.room, team.clone())
            .start()
            .unwrap();
        a.run(25, None);
        assert_eq!(a.visible.alive().count(), row.targets);
        assert_eq!(a.visible.heroes[0].useful.sweep, 0);
        assert_eq!(a.result().is_some(), row.targets == 0);
    }
}

#[test]
fn две_живые_цели_должны_снять_исключение_без_обещания_зачёта() {
    let team = vec![
        preview_tests::early(1, true),
        preview_tests::early(2, false),
    ];
    let data = practice(0);
    let rows = data.opening(&team).unwrap();
    assert_eq!([0, 1].map(|i| rows[0].remaining[i].unwrap().hp), [8, 8]);
    assert!(json!(rows[0]).get("sweep_excluded").is_none());
    assert!(!Opening::sweep_excluded_on_route(&rows));
    let mut a = plan_for(data, 1, team).start().unwrap();
    a.run(76, None);
    assert_eq!(a.visible.heroes[0].useful.sweep, 0);
    a.run(1, None);
    assert_eq!(a.visible.heroes[0].useful.sweep, 1);
}

#[test]
fn выбор_приёма_должен_различать_исключение_по_залам_и_неизвестность() {
    let mut team = (1..=3)
        .map(|id| preview_tests::early(id, false))
        .collect::<Vec<_>>();
    team[0].1.secondary = Some(Secondary::Cover);
    let data = practice(0);
    let rows = data.opening(&team).unwrap();
    assert!(Opening::excluded_on_route(&rows, Secondary::Cover));
    assert!(!Opening::excluded_on_route(&rows[..2], Secondary::Cover));
    assert!(!Opening::excluded_on_route(&rows, Secondary::BraceHit));
    assert_eq!(rows[2].exclusion(Secondary::Cover), Some("single_target"));
    assert_eq!(rows[0].exclusion(Secondary::Mend), Some("volley_end"));
    let pair = data.opening(&team[..2]).unwrap();
    assert!(!Opening::excluded_on_route(&pair, Secondary::Cover));
    assert_eq!(pair[0].exclusion(Secondary::Sunder), None);
    let preview = plan_for(data, 1, team[..2].to_vec())
        .comparison(FOUNDER)
        .unwrap();
    assert!(json!(preview).get("secondary_excluded").is_none());
}

#[test]
fn выбор_приёма_должен_связать_два_совпавших_блока_с_одним_прикрытием() {
    let mut second = starter(2);
    second.1.secondary = Some(Secondary::Cover);
    let id = second.1.hero_id;
    let plan = plan_for(practice(0), 1, vec![starter(1), second]);
    assert_eq!(plan.comparison(id).unwrap().secondary_excluded, None);
    let mut a = plan.start().unwrap();
    let mut events = Vec::new();
    a.run(87, Some(&mut events));
    let blocks = events
        .iter()
        .filter(|e| e["tick"] == 86 && e.get("cover_action_id").is_some())
        .collect::<Vec<_>>();
    assert_eq!(blocks.len(), 2);
    assert_eq!(blocks[0]["cover_action_id"], blocks[1]["cover_action_id"]);
    assert_eq!(a.visible.heroes[1].school_uses[0], 1);
    a.run(500, Some(&mut events));
    // Урон самого Прикрытия тоже полезен. Один action_id учитывается
    // однажды, даже когда его защита затем поглотила оба удара.
    let actions = events
        .iter()
        .filter_map(|e| {
            if e["kind"] == "contact" && e["attack"] == "cover" && e["damage"].as_u64()? > 0 {
                e["action_id"].as_u64()
            } else {
                e.get("cover_action_id")?.as_u64()
            }
        })
        .collect::<std::collections::BTreeSet<_>>();
    assert_eq!(actions.len(), 2);
    let rows = a.member_reports();
    assert_eq!(rows[1].hero_id, id);
    assert_eq!(a.decision_facts()[1].secondary, Some(Secondary::Cover));
    assert_eq!(rows[0].school_uses[0], 0);
    assert_eq!(rows[1].school_uses[0] as usize, actions.len());
}

#[test]
fn выбор_приёма_должен_сохранить_автора_резерва_и_причину_нулевого_счёта() {
    let team = (1..=3)
        .map(|id| preview_tests::early(id, id == 1))
        .collect::<Vec<_>>();
    for (room, count, reason, uses) in [(1, 3, "volley_end", 0), (3, 2, "single_target", 1)] {
        let plan = plan_for(practice(0), room, team[..count].to_vec())
            .with_reserves(vec![(FOUNDER, Secondary::BraceHit)])
            .unwrap();
        let preview = plan.comparison(FOUNDER).unwrap();
        assert_eq!(preview.secondary_excluded, Some(reason));
        assert_eq!(
            preview.reserve_excluded,
            (room == 1).then_some("volley_end")
        );
        let mut a = plan.start().unwrap();
        a.run(15, None);
        let mut a = plan.restore(&a.checkpoint()).unwrap();
        a.run(240, None);
        let facts = a.decision_facts();
        let row = &a.member_reports()[0];
        assert_eq!(row.hero_id, FOUNDER);
        assert_eq!((row.useful.sweep, row.useful.brace_hit), (0, uses));
        assert_eq!(facts[0].secondary, Some(Secondary::Sweep));
        assert_eq!(facts[0].reserve, Some(Secondary::BraceHit));
        assert_eq!(facts[1].reserve, None);
        assert!(facts[0].consistent_with(&a.threat_reports()[0]));
    }
}

#[test]
fn выбор_приёма_не_должен_приписывать_ячейку_старому_отчёту() {
    let old = json!(DecisionFacts::default());
    assert!(old.get("secondary").is_none() && old.get("reserve").is_none());
    let facts: DecisionFacts = serde_json::from_value(old).unwrap();
    assert_eq!((facts.secondary, facts.reserve), (None, None));
}

#[test]
fn предел_зала_должен_отличаться_от_победы_на_залпе_и_неизвестного_выбора() {
    let team = (1..=3)
        .map(|id| preview_tests::early(id, id == 1))
        .collect();
    let mut a = plan_for(practice(0), 1, team).start().unwrap();
    a.run(25, None);
    let facts = a.decision_facts()[0];
    let row = a.member_reports()[0];
    assert_eq!((row.useful.sweep, row.mastery.sweep), (0, 0));
    let reason = |facts: DecisionFacts, remaining: Option<&[Remaining]>| {
        facts.mastery_reason(
            Secondary::Sweep,
            row.useful.sweep,
            row.mastery.sweep,
            remaining,
        )
    };
    assert_eq!(reason(facts, a.volley_remaining()), Some("volley_end"));
    assert_eq!(reason(facts, None), None);
    assert_eq!(reason(facts, Some(&[])), None);
    assert_eq!(reason(DecisionFacts::default(), a.volley_remaining()), None);
}

#[test]
fn предел_зала_не_должен_подменять_расход_резерва_или_неполный_зачёт() {
    let mut facts = DecisionFacts {
        secondary: Some(Secondary::BraceHit),
        reserve: Some(Secondary::Sweep),
        ..Default::default()
    };
    assert_eq!(
        facts.mastery_reason(Secondary::Sweep, 1, 1, None),
        Some("reserve_spent")
    );
    assert_eq!(facts.mastery_reason(Secondary::Sweep, 2, 2, None), None);
    facts.secondary = Some(Secondary::Sweep);
    facts.reserve = None;
    assert_eq!(facts.mastery_reason(Secondary::Sweep, 3, 0, None), None);
    assert_eq!(facts.mastery_reason(Secondary::Sweep, 2, 2, None), None);
    assert_eq!(
        facts.mastery_reason(Secondary::Sweep, 3, 3, None),
        Some("room_limit")
    );
}

#[test]
fn предел_зала_должен_сохраниться_после_переноса_в_четвёртом_замахе() {
    use guild_systems::{
        loadouts::skills::Selection,
        skills::milestones::{Milestone, Progress},
    };
    let mut s = state(1);
    s.skills.training = true;
    equip(&mut s, ItemDef::Gloves, 3, None);
    equip(&mut s, ItemDef::Chest, 6, None);
    equip(&mut s, ItemDef::Boots, 5, None);
    let selection = Selection::from_ids([1, 2, 0]).unwrap();
    let hero = (
        stats(s.inventory.equipped(FOUNDER).unwrap(), &s.progress),
        Build::from_selection(FOUNDER, selection),
    );
    assert_eq!(hero.0.attack(), 6);
    let p = plan_for(practice(1), 1, vec![hero]);
    let mut a = p.start().unwrap();
    let mut events = Vec::new();
    a.run(610, Some(&mut events));
    assert_eq!(a.visible.heroes[0].useful.sweep, 3);
    let saved = serde_json::from_value(json!(a.checkpoint())).unwrap();
    let mut resumed = p.restore(&saved).unwrap();
    resumed.run(7, Some(&mut events));
    let hits = events
        .iter()
        .filter(|e| e["kind"] == "contact" && e["attack"] == "sweep")
        .collect::<Vec<_>>();
    assert_eq!(hits.len(), 8);
    for pair in hits.chunks_exact(2) {
        assert_eq!(pair[0]["action_id"], pair[1]["action_id"]);
        assert_ne!(pair[0]["victim_id"], pair[1]["victim_id"]);
    }
    assert_eq!(hits[6]["tick"], 616);
    assert_eq!(resumed.visible.heroes[0].useful.sweep, 4);
    resumed.run(700, None);
    assert!(resumed.result().is_some());
    let row = resumed.member_reports()[0];
    assert_eq!((row.useful.sweep, row.mastery.sweep), (5, 3));
    let facts = resumed.decision_facts()[0];
    assert_eq!(
        facts.mastery_reason(
            Secondary::Sweep,
            row.useful.sweep,
            row.mastery.sweep,
            resumed.volley_remaining()
        ),
        Some("room_limit")
    );

    // Тот же отчёт в уже обученной книге с восемью прежними зачётами.
    s.skills.heroes.entry(FOUNDER).or_default().mastery[2] = 8;
    for fresh in [true, false] {
        assert_eq!(
            s.skills
                .credit(row.hero_id, 4, 1, row.useful.counts(), selection)
                .unwrap(),
            fresh
        );
        let goal = Milestone::Assault;
        let progress = Progress::for_goal(&s, row.hero_id, goal).unwrap();
        assert_eq!(
            (progress.uses, goal.uses().saturating_sub(progress.uses)),
            (11, 1)
        );
    }
}

#[test]
fn предел_зала_не_должен_объяснять_ноль_при_одной_цели() {
    let team = (1..=3)
        .map(|id| preview_tests::early(id, id == 1))
        .collect();
    let mut a = plan_for(practice(0), 3, team).start().unwrap();
    a.run(120, None);
    let row = a.member_reports()[0];
    assert_eq!((row.useful.sweep, row.mastery.sweep), (0, 0));
    let facts = a.decision_facts()[0];
    assert_eq!(
        facts.mastery_reason(Secondary::Sweep, 0, 0, a.volley_remaining()),
        Some("single_target")
    );
}
