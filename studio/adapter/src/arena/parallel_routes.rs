//! Один и тот же комплект до покупки школы. Вещи между героями не передаются.
use super::*;
use guild_systems::{
    campaign::Command,
    drops,
    formation::{Formation, Roster},
    roster::company::Change,
    stats::Target,
};
use std::num::NonZeroU64;

fn prepared() -> State {
    let second = HeroId::new(2).unwrap();
    let mut s = State::new(NonZeroU128::MIN, "test", "Г", "А").unwrap();
    s = s
        .apply(s.revision, Command::Company(Change::Join(second)))
        .unwrap()
        .unwrap();
    s.skills.training = true;
    for id in [FOUNDER, second] {
        let blade = s.inventory.issue(drops::for_win(NonZeroU64::MIN)).unwrap();
        s.inventory.equip(id, blade.id).unwrap();
    }
    s
}

fn party(s: &State, ids: &[u64]) -> (Formation, Vec<(Stats, Build)>) {
    let available = [FOUNDER, HeroId::new(2).unwrap()];
    let [first, second] = available.map(|id| ids.contains(&id.get()).then_some(id));
    let formation = Formation::restore(
        [first, second, None, None, None],
        Roster {
            available: &available,
            limit: 2,
        },
    )
    .unwrap();
    let members =
        crate::company::members(&s.roster().unwrap(), &s.inventory, &s.loadouts, &formation)
            .unwrap();
    assert!(
        members
            .iter()
            .map(|(_, b)| b.hero_id.get())
            .eq(ids.iter().copied())
    );
    (formation, members)
}

#[test]
fn второй_приём_должен_изменить_потери_одиночной_цели_только_при_выборе() {
    let (_, members) = party(&prepared(), &[1, 2]);
    let selected = Selection::from_ids([4, 0, 0]).unwrap();
    for (stats, build) in members {
        assert!(build.secondary.is_none() && build.passive.is_none() && build.branch.is_none());
        assert_eq!((stats.start_hp(30), stats.basic(2, false)), (30, 11));
        let mut target = Target { shield: 12, hp: 30 };
        let ordinary = stats.basic(1, true);
        stats.basic_contact(1, &mut target);
        assert_eq!((ordinary, target.shield, target.hp), (8, 4, 30));
        let enabled = Build::from_selection(build.hero_id, selected);
        let mut shielded = Target { shield: 12, hp: 30 };
        let (hit, bonus) =
            schools::strike(&mut shielded, ordinary, Move::Sunder, Some(enabled), false);
        assert_eq!((hit.shield_loss, hit.hp_loss, bonus), (12, 2, 6));
        assert_eq!(
            selected.sunder_preview(ordinary, 12),
            (hit.shield_loss, hit.hp_loss)
        );
    }
}

#[derive(Debug, PartialEq)]
struct Finish {
    won: bool,
    steps: u64,
    hp: Vec<Vec<u32>>,
}

fn finish_route(s: &State, route: u8, difficulty: u8, ids: &[u64]) -> Finish {
    trace_route(s, route, difficulty, ids, None, None)
}

type Record<'a> = dyn FnMut(u8, &[Value], &[BattleReport], &Arena) + 'a;

fn trace_route(
    s: &State,
    route: u8,
    difficulty: u8,
    ids: &[u64],
    order: Option<Order>,
    mut record: Option<&mut Record<'_>>,
) -> Finish {
    use guild_systems::tempo::Playback;
    use scheduler::{Budget, Lane, advance_until_boundary};

    let (formation, members) = party(s, ids);
    let scenario = Scenario::for_departure(atlas_data::Departure {
        key: atlas_data::latest(route, difficulty).unwrap(),
        completed: 1,
        goal: None,
    })
    .unwrap()
    .with_tactics()
    .with_focused_power();
    // Общий остаток на все залы. Переход не округляет время заново.
    let mut budget = Budget::live(60 * 60, Playback::BACKGROUND).unwrap();
    let mut steps = 0;
    let mut hp = Vec::new();
    for room in 1..=3 {
        let plan =
            Plan::with_scenario(scenario.clone(), room, 17, &formation, members.clone()).unwrap();
        let plan = match order {
            Some(choice) => plan.with_order(choice).unwrap(),
            None => plan,
        };
        let mut state = plan.start().unwrap();
        let mut lane = Lane {
            run_id: ids[0],
            cycle: 1,
            state: &mut state,
            budget: &mut budget,
        };
        let row = advance_until_boundary(
            std::slice::from_mut(&mut lane),
            record.is_some().then_some(ids[0]),
        )
        .unwrap()
        .pop()
        .unwrap();
        let result = row.result.unwrap();
        assert_eq!((row.room, row.used), (room, result.steps));
        steps += row.used;
        // На ×2 один шаг боя занимает две единицы из 240 в секунде.
        assert_eq!(row.at, u128::from(steps) * 2);
        let reports = state.member_reports();
        assert!(
            reports
                .iter()
                .map(|r| r.hero_id.get())
                .eq(ids.iter().copied())
        );
        if let Some(record) = &mut record {
            record(room, &row.events, &reports, &state);
        }
        hp.push(reports.iter().map(|r| r.hero_hp).collect());
        if !result.won {
            return Finish {
                won: false,
                steps,
                hp,
            };
        }
    }
    Finish {
        won: true,
        steps,
        hp,
    }
}

#[test]
fn разделение_должно_учитывать_время_обоих_финишей_и_здоровье_каждого() {
    let state = prepared();
    let together = [
        finish_route(&state, 2, 1, &[1, 2]),
        finish_route(&state, 3, 0, &[1, 2]),
    ];
    let separate = [
        finish_route(&state, 2, 1, &[1]),
        finish_route(&state, 3, 0, &[2]),
    ];
    assert_eq!(
        together,
        [
            Finish {
                won: true,
                steps: 971,
                hp: vec![vec![16, 30], vec![20, 24], vec![9, 26]]
            },
            Finish {
                won: true,
                steps: 483,
                hp: vec![vec![26, 30], vec![24, 26], vec![30, 30]]
            },
        ]
    );
    assert_eq!(
        separate,
        [
            Finish {
                won: false,
                steps: 723,
                hp: vec![vec![6], vec![0]]
            },
            Finish {
                won: true,
                steps: 711,
                hp: vec![vec![24], vec![18], vec![26]]
            },
        ]
    );
}

#[test]
fn выбор_защиты_должен_отсрочить_выбытие_одиночки_во_втором_зале() {
    let mut s = prepared();
    s.loadouts[0].set_selection(Selection::from_ids([2, 0, 0]).unwrap());
    s.skills.validate(&s.loadouts, s.progress.level()).unwrap();
    let result = finish_route(&s, 2, 1, &[1]);
    assert_eq!(
        result,
        Finish {
            won: false,
            steps: 810,
            hp: vec![vec![10], vec![0]]
        }
    );
}

#[test]
fn доспех_на_пять_здоровья_должен_сохранить_свойство_клинка_одиночки() {
    let mut s = prepared();
    let chest = ItemSpec {
        def: ItemDef::Chest,
        quality: Quality::Blue,
        base: 5,
        property: None,
    };
    let table = drops::table(2, 1).unwrap();
    assert!(table.entries().iter().any(|(spec, _)| *spec == chest));
    let item = s.inventory.issue(chest).unwrap();
    s.inventory.equip(FOUNDER, item.id).unwrap();
    assert_eq!(s.inventory.item(item.id).unwrap().level(), 0);
    let (_, members) = party(&s, &[1]);
    let (stats, build) = &members[0];
    assert_eq!(
        (
            stats.start_hp(30),
            stats.basic(1, false),
            stats.basic(2, false)
        ),
        (35, 8, 11)
    );
    assert!(build.secondary.is_none() && build.passive.is_none() && build.branch.is_none());
    let result = finish_route(&s, 2, 1, &[1]);
    assert_eq!(
        result,
        Finish {
            won: false,
            steps: 814,
            hp: vec![vec![11], vec![0]]
        }
    );
}

// Смотрим события того же расчёта на ×2. Между попытками не переносим добычу.
#[test]
fn два_приёма_должны_сопоставляться_в_одном_строю_на_двух_путях() {
    for (route, order) in [(3, None), (4, Some(Order::Mining))] {
        for (id, skill) in [(1, "sweep"), (2, "brace_hit")] {
            let mut s = prepared();
            s.loadouts[0].set_selection(Selection::from_ids([id, 0, 0]).unwrap());
            s.skills.validate(&s.loadouts, s.progress.level()).unwrap();
            let mut credits = Vec::new();
            let mut contacts = Vec::new();
            let result = trace_route(
                &s,
                route,
                0,
                &[1, 2],
                order,
                Some(&mut |room, events, reports, _| {
                    let owner = &reports[0];
                    assert_eq!(owner.hero_id, FOUNDER);
                    assert_eq!(
                        (reports[1].mastery.sweep, reports[1].mastery.brace_hit),
                        (0, 0)
                    );
                    credits.push((
                        owner.mastery.sweep,
                        owner.mastery.brace_hit,
                        owner.brace_blocked,
                    ));
                    for e in events.iter().filter(|e| e["kind"] == "contact") {
                        if (e["attack"] == skill && e["actor_id"] == 0)
                            || e.get("brace_action_id").is_some()
                        {
                            contacts.push(json!([
                                room,
                                e["tick"],
                                e["action_id"],
                                e["victim_id"],
                                e["damage"],
                                e["shield_loss"],
                                e["brace_action_id"],
                                e["brace_blocked"]
                            ]));
                        }
                    }
                }),
            );
            // Шаги, минимум ОЗ по участникам, зачёты и поглощение по залам,
            // два контакта одного Размаха либо первый удар и связанный блок.
            let (steps, minimum, expected, first) = match (route, id) {
                (3, 1) => (
                    483,
                    [24, 26],
                    [(0, 0, 0), (1, 0, 0), (0, 0, 0)],
                    json!([
                        [2, 76, 8, 1, 8, 0, null, null],
                        [2, 76, 8, 3, 5, 0, null, null]
                    ]),
                ),
                (3, 2) => (
                    483,
                    [25, 26],
                    [(0, 1, 2), (0, 2, 1), (0, 1, 0)],
                    json!([[1, 76, 5, 1, 8, 0, null, null], [1, 80, 6, 0, 0, 0, 5, 2]]),
                ),
                (4, 1) => (
                    607,
                    [22, 26],
                    [(0, 0, 0), (1, 0, 0), (0, 0, 0)],
                    json!([
                        [2, 76, 7, 4, 11, 0, null, null],
                        [2, 76, 7, 2, 5, 0, null, null]
                    ]),
                ),
                (4, 2) => (
                    603,
                    [24, 26],
                    [(0, 1, 2), (0, 2, 1), (0, 1, 2)],
                    json!([[1, 76, 5, 2, 8, 0, null, null], [1, 121, 7, 0, 0, 0, 5, 2]]),
                ),
                _ => unreachable!(),
            };
            assert!(result.won);
            assert_eq!(result.steps, steps);
            assert_eq!(
                [0, 1].map(|i| result.hp.iter().map(|row| row[i]).min().unwrap()),
                minimum
            );
            assert_eq!(credits, expected);
            assert_eq!(json!(&contacts[..2]), first);
        }
    }
}

#[test]
fn риск_должен_различать_две_сложности_для_одной_пары_без_заказа() {
    let mut s = prepared();
    s.loadouts[0].set_selection(Selection::from_ids([2, 0, 0]).unwrap());
    let samples = [0, 1].map(|difficulty| {
        let mut shield = None;
        let result = trace_route(
            &s,
            4,
            difficulty,
            &[1, 2],
            None,
            Some(&mut |room, _, _, arena| {
                if room == 3 {
                    let [target] = arena.volley_remaining().unwrap() else {
                        panic!()
                    };
                    shield = Some(target.shield);
                }
            }),
        );
        (result, shield)
    });
    assert_eq!(
        samples,
        [
            (
                Finish {
                    won: true,
                    steps: 603,
                    hp: vec![vec![25, 27], vec![24, 26], vec![24, 30]]
                },
                Some(0)
            ),
            (
                Finish {
                    won: true,
                    steps: 695,
                    hp: vec![vec![25, 24], vec![23, 26], vec![24, 30]]
                },
                Some(8)
            ),
        ]
    );
}

#[test]
fn первый_блок_должен_связать_два_действия_с_одним_зачётом() {
    let mut s = prepared();
    s.loadouts[0].set_selection(Selection::from_ids([2, 0, 0]).unwrap());
    let (formation, members) = party(&s, &[1, 2]);
    let scenario = Scenario::for_departure(atlas_data::Departure {
        key: atlas_data::latest(3, 0).unwrap(),
        completed: 1,
        goal: None,
    })
    .unwrap()
    .with_tactics()
    .with_focused_power();
    let mut a = Plan::with_scenario(scenario, 1, 17, &formation, members)
        .unwrap()
        .start()
        .unwrap();
    a.run(80, None);
    assert!(a.brace_block(FOUNDER).is_none());
    a.run(1, None);
    let b = a.brace_block(FOUNDER).unwrap();
    assert_eq!(
        (
            b.actor_id,
            b.action_id,
            b.tick,
            b.victim_id.0,
            b.counter_id,
            b.blocked_at,
            b.absorbed
        ),
        (0, 5, 76, FOUNDER, 6, 80, 2)
    );
    a.run(500, None);
    assert_eq!(a.member_reports()[0].mastery.brace_hit, 1);
}

fn clip_plan(skill: u8, seed: u64, room: u8) -> Plan {
    let mut s = prepared();
    s.loadouts[0].set_selection(Selection::from_ids([skill, 0, 0]).unwrap());
    let (formation, team) = party(&s, &[1, 2]);
    let scenario = Scenario::for_departure(atlas_data::Departure {
        key: atlas_data::latest(3, 0).unwrap(),
        completed: 1,
        goal: None,
    })
    .unwrap()
    .with_tactics()
    .with_focused_power();
    Plan::with_scenario(scenario, room, seed, &formation, team).unwrap()
}

fn restore_frame(frame: &mut Value, delta: &Value) {
    for (key, value) in delta.as_object().unwrap() {
        if matches!(key.as_str(), "heroes" | "targets") {
            let rows = frame[key].as_array_mut().unwrap();
            let updates = value.as_array().unwrap();
            assert_eq!(rows.len(), updates.len());
            for (row, update) in rows.iter_mut().zip(updates) {
                restore_frame(row, update);
            }
        } else if value.is_null() {
            frame.as_object_mut().unwrap().remove(key);
        } else {
            frame[key] = value.clone();
        }
    }
}

#[test]
fn парный_фрагмент_должен_сохранить_события_и_места_на_четверной_скорости() {
    let left = clip_plan(1, 17, 1);
    let mut right = clip_plan(2, 41, 1);
    let start = std::time::Instant::now();
    let clip = left.comparison_clip(&right).unwrap();
    let elapsed = start.elapsed();
    let bytes = serde_json::to_vec(&clip).unwrap().len();
    eprintln!(
        "clip {bytes} bytes, calculation {elapsed:?}, including encoding {:?}",
        start.elapsed()
    );
    assert_eq!(right.seed, 41);
    right.seed = left.seed;
    for (side, plan) in [("left", left), ("right", right)] {
        let frames = clip[side].as_array().unwrap();
        let mut actual = frames[0].clone();
        let mut expected = plan.start().unwrap();
        assert_eq!(actual, expected.pulse(0).unwrap());
        for group in frames[1..].chunks(4) {
            let mut events = Vec::new();
            for delta in group {
                restore_frame(&mut actual, delta);
                events.extend_from_slice(delta["events"].as_array().unwrap());
            }
            actual["events"] = Value::Array(events);
            let mut reference = Vec::new();
            expected.run(group.len() as u64, Some(&mut reference));
            let mut full = expected.view();
            full["events"] = Value::Array(reference);
            assert_eq!(actual, full);
        }
        assert!(expected.tick() == 87 || expected.result().is_some());
        assert!(frames.len() <= 88);
    }
}

#[test]
fn парный_фрагмент_не_должен_соединять_разные_залы() {
    assert!(
        clip_plan(1, 17, 1)
            .comparison_clip(&clip_plan(2, 17, 2))
            .is_err()
    );
}

// Используем вариант каталога и сохранённые опоры той же пары.
// Не подставляем победу в кампанию и не выдаём имущество по результату.
#[test]
fn новая_запись_должна_сохранить_ход_обычного_боя() {
    let base = atlas_data::get(4, 0).unwrap();
    let variant = atlas_data::get(10, 0).unwrap();
    let key = atlas_data::latest(variant.route, variant.difficulty).unwrap();
    assert_eq!(key.version, 7);
    let mut s = prepared();
    s.loadouts[0].set_selection(Selection::from_ids([2, 0, 0]).unwrap());
    s.skills.validate(&s.loadouts, s.progress.level()).unwrap();
    let (formation, team) = party(&s, &[1, 2]);
    let (free, _) = s
        .locks()
        .unwrap()
        .prepare(&s.roster().unwrap(), &s.inventory, formation.slots())
        .unwrap();
    assert_eq!(free.slots(), formation.slots());
    assert_eq!(team[0].1.secondary, Some(Secondary::BraceHit));
    assert_eq!(team[1].1.secondary, None);
    for (stats, build) in team {
        assert_eq!(
            (stats.attack(), stats.basic(2, false), stats.start_hp(30)),
            (8, 11, 30)
        );
        assert!(build.passive.is_none() && build.branch.is_none());
    }
    let mut shield = None;
    let result = trace_route(
        &s,
        variant.route,
        variant.difficulty,
        &[1, 2],
        None,
        Some(&mut |room, _, _, arena| {
            let frame = arena.view();
            if room == 1 {
                assert!(arena.plan.clone().with_order(Order::Mining).is_err());
            }
            assert_eq!(frame["route_id"], key.route);
            assert_eq!(frame["grant_version"], key.version);
            assert_eq!(frame["battle_id"], base.battle_id);
            assert_eq!(frame["scene_id"], base.scene_id);
            assert_eq!(frame["condition"], base.condition);
            if room == 3 {
                let [target] = arena.volley_remaining().unwrap() else {
                    panic!()
                };
                shield = Some(target.shield);
            }
        }),
    );
    assert_eq!(
        result,
        Finish {
            won: true,
            steps: 603,
            hp: vec![vec![25, 27], vec![24, 26], vec![24, 30]]
        }
    );
    assert_eq!(shield, Some(0));
}

#[test]
fn парный_отклик_должен_показать_откат_во_время_двух_попаданий() {
    let clip = clip_plan(1, 17, 2)
        .comparison_clip(&clip_plan(2, 17, 2))
        .unwrap();
    let frames = clip["left"].as_array().unwrap();
    let mut frame = frames[0].clone();
    let mut targets = Vec::new();
    for delta in &frames[1..=79] {
        restore_frame(&mut frame, delta);
        let hero = &frame["heroes"][0];
        if frame["tick"].as_u64().unwrap() >= 75 {
            assert_eq!(hero["actor_id"], 0);
            assert_eq!(
                hero["secondary_ticks"],
                150 - frame["tick"].as_u64().unwrap()
            );
        }
        for event in frame["events"].as_array().unwrap() {
            if event["kind"] == "contact" && event["attack"] == "sweep" && event["actor_id"] == 0 {
                targets.push(json!([
                    event["tick"],
                    event["action_id"],
                    event["victim_id"]
                ]));
            }
        }
    }
    assert_eq!(json!(targets), json!([[76, 8, 1], [76, 8, 3]]));
}

// Каждое назначение стартует с одной и той же исходной экипировкой.
// На поражении учитываем все затраченные шаги до остановки.
#[test]
fn одиночный_поход_должен_связать_остаток_защиты_и_исход_с_контактами_героя() {
    let mut s = prepared();
    s.loadouts[0].set_selection(Selection::from_ids([2, 0, 0]).unwrap());
    s.skills.validate(&s.loadouts, s.progress.level()).unwrap();
    let (formation, team) = party(&s, &[1]);
    assert_eq!(formation.slots(), [Some(FOUNDER), None, None, None, None]);
    s.locks()
        .unwrap()
        .prepare(&s.roster().unwrap(), &s.inventory, formation.slots())
        .unwrap();
    let (stats, build) = &team[0];
    assert_eq!(
        (stats.attack(), stats.basic(2, false), stats.start_hp(30)),
        (8, 11, 30)
    );
    assert_eq!(build.secondary, Some(Secondary::BraceHit));
    assert!(build.passive.is_none() && build.branch.is_none());
    for (route, difficulty) in [(10, 0), (4, 1)] {
        let mut elapsed = 0;
        let result = trace_route(
            &s,
            route,
            difficulty,
            &[1],
            None,
            Some(&mut |room, events, reports, arena| {
                let [report] = reports else { panic!() };
                assert_eq!(report.hero_id, FOUNDER);
                elapsed += report.steps;
                let evidence = arena.threat_reports();
                let fatal = evidence[0].fatal.as_ref();
                assert_eq!(fatal.is_some(), report.hero_hp == 0);
                if let Some(hit) = fatal {
                    assert!(events.iter().any(|e| e["kind"] == "contact"
                        && e["actor_id"] == hit.actor_id
                        && e["action_id"] == hit.action_id
                        && e["victim_id"] == 0
                        && e["tick"] == hit.tick
                        && e["hp"] == 0));
                }
                let block = arena
                    .brace_block(FOUNDER)
                    .map(|b| (b.tick, b.action_id, b.blocked_at, b.counter_id, b.absorbed));
                eprintln!(
                    "room {room}, steps {}, hp {}, absorbed {}, first {block:?}, fatal {fatal:?}",
                    report.steps, report.hero_hp, report.brace_blocked
                );
                if room == 3 {
                    let [target] = arena.volley_remaining().unwrap() else {
                        panic!()
                    };
                    let [first] = arena.volley_hits() else {
                        panic!()
                    };
                    assert_eq!(
                        (first.actor_id, first.victim_id, first.shield),
                        (0, target.id, target.shield)
                    );
                    let breaks: Vec<_> = events
                        .iter()
                        .filter(|e| {
                            e["kind"] == "contact"
                                && e["actor_id"] == 0
                                && e["victim_id"] == target.id
                                && e["shield_loss"].as_u64().unwrap_or(0) > 0
                                && e["shield"] == 0
                        })
                        .map(|e| {
                            json!([
                                e["tick"],
                                e["action_id"],
                                e["attack"],
                                e["shield_loss"],
                                e["damage"]
                            ])
                        })
                        .collect();
                    assert!(breaks.len() <= 1 && (!report.won || breaks.len() == 1));
                    eprintln!(
                        "shield {} -> {}, break {}",
                        first.shield + first.shield_loss,
                        target.shield,
                        json!(breaks)
                    );
                }
            }),
        );
        assert_eq!(elapsed, result.steps);
        assert_eq!(result.won, result.hp.len() == 3 && result.hp[2][0] > 0);
        eprintln!("steps {}, won {}", result.steps, result.won);
    }
}
