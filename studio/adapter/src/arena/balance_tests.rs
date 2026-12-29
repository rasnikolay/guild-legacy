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

mod focused_power {
    use super::*;
    use scenario_tests::starter;

    fn focused(mut plan: Plan) -> Plan {
        plan.scenario = plan.scenario.map(Scenario::with_focused_power);
        plan
    }

    fn five() -> (Stats, Build) {
        let mut s = state(1);
        equip(&mut s, ItemDef::Gloves, 2, None);
        member(1, current(&s), [0; 3])
    }

    #[test]
    fn первая_дорога_должна_остаться_проходимой_до_тренировки() {
        for (members, old, new) in [
            (vec![starter(1)], [317, 197, 617], [497, 737, 617]),
            (
                vec![starter(1), starter(2), starter(3)],
                [25, 21, 213],
                [161, 317, 213],
            ),
            (vec![five()], [197, 17, 377], [317, 377, 377]),
        ] {
            for n in 1..=3 {
                let plan = room(0, n, members.clone());
                for (p, steps) in [(plan.clone(), old), (focused(plan), new)] {
                    let mut a = p.start().unwrap();
                    a.run(steps[n as usize - 1], None);
                    assert_eq!(a.result(), Some((true, steps[n as usize - 1])));
                    let preview = p.comparison(FOUNDER).unwrap();
                    assert!(
                        preview
                            .opening
                            .remaining
                            .iter()
                            .flatten()
                            .eq(a.volley_remaining().unwrap())
                    );
                }
            }
        }
    }

    #[test]
    fn перехват_должен_сорвать_только_второй_замах() {
        let p = focused(room(0, 1, vec![five()]));
        let first = advance(&p, p.start().unwrap(), 17).unwrap();
        assert_eq!(first.state.volley_hits().len(), 1);
        assert_eq!(first.state.volley_hits()[0].victim_id, 2);
        assert_eq!(first.state.visible.heroes[0].hero.hp, 28);
        assert_eq!(first.state.visible.heroes[0].interrupted, 1);
        assert_eq!(first.state.useful_actions().power_strike, 1);
    }

    #[test]
    fn парный_приём_должен_сохранить_обе_цели_с_разными_остатками() {
        let p = focused(preview_tests::example(
            1,
            vec![preview_tests::early(1, true)],
        ));
        let e = p.comparison(FOUNDER).unwrap().exchange.unwrap();
        assert_eq!(
            (e.hp_after_volley, e.second_hp_after_volley),
            (24, Some(40))
        );
        let hits = advance(&p, p.start().unwrap(), 87).unwrap();
        assert_eq!(hits.state.visible.heroes[0].hero.hp, e.hp_after_pair);
        assert_eq!(hits.state.useful_actions().sweep, 1);
        assert_eq!(
            hits.events
                .iter()
                .filter(|v| v["attack"] == "sweep" && v["kind"] == "contact")
                .map(|v| v["damage"].as_u64().unwrap() as u32)
                .collect::<Vec<_>>(),
            e.damage
        );
    }
    #[test]
    fn пауза_и_перенос_перед_контактом_должны_сохранить_очередь_и_первый_блок() {
        for (secondary, hp) in [
            (None, [13, 8]),
            (Some(Secondary::Sweep), [13, 6]),
            (Some(Secondary::BraceHit), [13, 8]),
        ] {
            let mut hero = five();
            hero.1.secondary = secondary;
            let old = room(0, 1, vec![hero]);
            let p = focused(old.clone());
            assert_ne!(p.comparison_key().unwrap(), old.comparison_key().unwrap());
            let mut a = p.start().unwrap();
            let mut reference = None;
            let mut old_state = old.start().unwrap();
            old_state.run(15, None);
            let bytes = serde_json::to_vec(&old_state.checkpoint()).unwrap();
            assert!(
                !std::str::from_utf8(&bytes)
                    .unwrap()
                    .contains("focused_power")
            );
            let point = serde_json::from_slice(&bytes).unwrap();
            assert!(p.restore(&point).is_err());
            assert_eq!(old.restore(&point).unwrap().view(), old_state.view());
            for rate in [1, 2, 4] {
                a.run(15, None);
                let mut events = vec![];
                for before in [15, 75] {
                    a.run(before - a.tick(), None);
                    let saved = a.checkpoint();
                    assert!(old.restore(&saved).is_err());
                    a = p.restore(&saved).unwrap();
                    assert_eq!(a.pulse(0).unwrap()["events"], json!([]));
                    for _ in 0..4 / rate {
                        events.extend(
                            a.pulse(rate).unwrap()["events"]
                                .as_array()
                                .unwrap()
                                .iter()
                                .cloned(),
                        );
                    }
                    assert_eq!(a.tick(), before + 4);
                    let expected = if before == 15 { [18, 8] } else { hp };
                    assert!(a.visible.targets.iter().map(|f| f.health.hp).eq(expected));
                }
                assert_eq!(a.visible.heroes[0].hero.hp, 28);
                assert_eq!(a.visible.heroes[0].brace_blocked, 0);
                if secondary == Some(Secondary::BraceHit) {
                    let later = advance(&p, a, 60).unwrap();
                    assert!(
                        later.events.iter().any(|e| e["tick"] == 80
                            && e["brace_blocked"] == 2
                            && e["damage"] == 0)
                    );
                    a = later.state;
                }
                assert_eq!(reference.get_or_insert_with(|| events.clone()), &events);
                let mut quiet = p.start().unwrap();
                quiet.run(1100, None);
                let _ = finish(&mut a, rate);
                assert_eq!(a.report(), quiet.report());
                a = p.start().unwrap();
            }
        }
    }

    #[test]
    fn затяжная_пара_должна_получить_четыре_одиночных_удара() {
        let p = focused(room(6, 1, vec![five()]));
        let result = advance(&p, p.start().unwrap(), 197).unwrap();
        let hits = result
            .events
            .iter()
            .filter(|e| e["kind"] == "contact" && e["actor_id"] == 0)
            .map(|e| json!([e["tick"], e["damage"]]))
            .collect::<Vec<_>>();
        assert_eq!(
            hits,
            [
                json!([16, 10]),
                json!([76, 5]),
                json!([136, 5]),
                json!([196, 10])
            ]
        );
    }
    #[test]
    fn прогноз_должен_учитывать_перехват_и_места_до_первого_удара() {
        use guild_systems::formation::{Formation, Roster};
        let members = vec![five(), starter(2), starter(3)];
        let ids = members.iter().map(|(_, b)| b.hero_id).collect::<Vec<_>>();
        let places = Formation::restore(
            [Some(ids[0]), None, Some(ids[1]), None, Some(ids[2])],
            Roster {
                available: &ids,
                limit: 3,
            },
        )
        .unwrap();
        for (r, d, n) in [(0, 0, 1), (4, 0, 1), (2, 1, 3)] {
            let offer = atlas_data::Departure {
                key: atlas_data::latest(r, d).unwrap(),
                completed: 0,
                goal: None,
            };
            let scenario = Scenario::for_departure(offer)
                .unwrap()
                .with_tactics()
                .with_focused_power();
            assert!(scenario.opening(&members).is_err());
            let preview = scenario.formation_opening(&members, &places).unwrap()[n as usize - 1];
            let p = Plan::with_scenario(scenario, n, 17, &places, members.clone()).unwrap();
            let mut a = p.start().unwrap();
            a.run(25, None);
            assert_eq!(preview, p.comparison(FOUNDER).unwrap().opening);
            assert!(
                preview
                    .remaining
                    .iter()
                    .flatten()
                    .eq(a.volley_remaining().unwrap())
            );
        }
    }
}

mod focused_routes {
    use super::*;
    use guild_systems::formation::{Formation, Roster};
    use scenario_tests::starter;

    // Фиксированный клинок без свойства. За победы ничего не выдаём,
    // поэтому экипировка и личные прибавки в обоих назначениях одинаковы.
    fn path(route: u8, size: usize, secondary: Option<Secondary>) -> (u64, [u32; 3]) {
        let mut s = state(1);
        equip(&mut s, ItemDef::Blade, 8, None);
        let mut members = vec![(current(&s), starter(1).1)];
        members[0].1.secondary = secondary;
        members.extend((2..=size as u64).map(starter));
        let ids = members.iter().map(|(_, b)| b.hero_id).collect::<Vec<_>>();
        let formation = Formation::restore(
            std::array::from_fn(|i| ids.get(i).copied()),
            Roster {
                available: &ids,
                limit: 3,
            },
        )
        .unwrap();
        let data = Scenario::for_departure(atlas_data::Departure {
            key: atlas_data::latest(route, 0).unwrap(),
            completed: 0,
            goal: None,
        })
        .unwrap()
        .with_tactics()
        .with_focused_power();
        let opening = data.formation_opening(&members, &formation).unwrap();
        if route == 1 {
            let pair = opening[0]
                .remaining
                .iter()
                .flatten()
                .map(|t| t.hp)
                .collect::<Vec<_>>();
            assert_eq!(pair, [28, if size == 1 { 15 } else { 3 }]);
            assert_eq!(opening[2].shield, if size == 1 { 16 } else { 4 });
        }
        let mut steps = 0;
        let mut minimum = [0; 3];
        for row in opening {
            let p = Plan::with_scenario(data.clone(), row.room, 17, &formation, members.clone())
                .unwrap();
            let mut a = p.start().unwrap();
            a.run(2500, None);
            let report = a.report().unwrap();
            assert!(
                row.remaining
                    .iter()
                    .flatten()
                    .eq(a.volley_remaining().unwrap())
            );
            let remaining = a
                .member_reports()
                .iter()
                .map(|h| h.hero_hp)
                .collect::<Vec<_>>();
            assert_eq!(remaining.len(), size);
            assert!(report.won);
            steps += report.steps;
            // Ни один из этих наборов не восстанавливает HP.
            minimum[usize::from(row.room - 1)] = *remaining.iter().min().unwrap();
        }
        (steps, minimum)
    }

    #[test]
    fn одиночка_должен_сохранить_пути_к_победе_на_второй_дороге() {
        assert_eq!(path(1, 1, None), (1071, [7, 11, 13]));
        assert_eq!(path(1, 1, Some(Secondary::Sweep)), (1071, [7, 12, 13]));
        assert_eq!(path(1, 1, Some(Secondary::BraceHit)), (1071, [11, 14, 17]));
    }

    #[test]
    fn тройка_должна_пройти_обе_дороги_с_тем_же_снаряжением() {
        assert_eq!(path(1, 3, None), (671, [15, 21, 22]));
        assert_eq!(path(1, 3, Some(Secondary::Sweep)), (635, [20, 20, 22]));
        assert_eq!(path(1, 3, Some(Secondary::BraceHit)), (671, [17, 23, 24]));
        assert_eq!(path(2, 3, None), (863, [18, 21, 22]));
        assert_eq!(path(2, 3, Some(Secondary::Sweep)), (823, [18, 22, 22]));
        assert_eq!(path(2, 3, Some(Secondary::BraceHit)), (863, [20, 24, 26]));
    }
}

mod split_routes {
    use super::*;
    use guild_systems::{
        campaign::Command,
        drops,
        formation::{Formation, Roster},
        roster::company::Change,
        stats::Target,
    };
    use std::num::NonZeroU64;

    // Сохраняем исходные места даже при отправке одного спутника.
    fn expedition(route: u8, ids: &[u64]) -> (bool, u64, Vec<Vec<u32>>) {
        let available = [1, 2, 3].map(|n| HeroId::new(n).unwrap());
        let slots = std::array::from_fn(|i| {
            available
                .get(i)
                .copied()
                .filter(|id| ids.contains(&id.get()))
        });
        let formation = Formation::restore(
            slots,
            Roster {
                available: &available,
                limit: 3,
            },
        )
        .unwrap();
        let mut s = State::new(NonZeroU128::MIN, "test", "Г", "А").unwrap();
        let item = s.inventory.issue(drops::for_win(NonZeroU64::MIN)).unwrap();
        for cmd in [
            Command::Equip(item.id),
            Command::Company(Change::Join(available[1])),
            Command::Company(Change::Join(available[2])),
        ] {
            s = s.apply(s.revision, cmd).unwrap().unwrap();
        }
        let mut members =
            crate::company::members(&s.roster().unwrap(), &s.inventory, &s.loadouts, &formation)
                .unwrap();
        for (stats, build) in &mut members {
            assert_eq!(stats.start_hp(30), 30);
            assert!(build.passive.is_none() && build.branch.is_none() && build.secondary.is_none());
            if build.hero_id == FOUNDER {
                build.secondary = Some(Secondary::BraceHit);
                let mut target = Target { shield: 0, hp: 30 };
                assert_eq!(stats.basic_contact(2, &mut target).hp_loss, 11);
                assert_eq!(stats.basic_contact(1, &mut target).hp_loss, 8);
            } else {
                assert_eq!(stats.attack(), 3);
            }
        }
        let scenario = Scenario::for_departure(atlas_data::Departure {
            key: atlas_data::latest(route, 0).unwrap(),
            completed: 0,
            goal: None,
        })
        .unwrap()
        .with_tactics()
        .with_focused_power();
        let mut steps = 0;
        let mut hp = Vec::new();
        for room in 1..=3 {
            let plan = Plan::with_scenario(scenario.clone(), room, 17, &formation, members.clone())
                .unwrap();
            let mut arena = plan.start().unwrap();
            arena.run(2500, None);
            let report = arena.report().unwrap();
            let rows = arena.member_reports();
            assert!(rows.iter().map(|r| r.hero_id.get()).eq(ids.iter().copied()));
            steps += report.steps;
            hp.push(rows.iter().map(|r| r.hero_hp).collect());
            if !report.won {
                return (false, steps, hp);
            }
        }
        (true, steps, hp)
    }

    #[test]
    fn основатель_и_два_спутника_должны_пройти_разные_дороги_с_одним_клинком() {
        // Первые отправки раздельные. Проверяем только бой, без выдачи
        // добычи одной группы и её использования другой группой.
        assert_eq!(
            expedition(7, &[1]),
            (true, 1371, vec![vec![13], vec![23], vec![26]])
        );
        assert_eq!(
            expedition(2, &[2, 3]),
            (true, 2063, vec![vec![10, 18], vec![2, 17], vec![14, 30]])
        );
    }

    #[test]
    fn перестановка_должна_оставить_клинок_в_паре_и_остановить_одиночку_после_поражения() {
        assert_eq!(
            expedition(2, &[1, 2]),
            (true, 1071, vec![vec![10, 30], vec![20, 24], vec![24, 30]])
        );
        assert_eq!(expedition(7, &[3]), (false, 675, vec![vec![0]]));
    }

    #[test]
    fn полный_состав_должен_пройти_дорогу_пары_со_штатным_свойством_клинка() {
        assert_eq!(
            expedition(2, &[1, 2, 3]),
            (
                true,
                847,
                vec![vec![20, 30, 24], vec![24, 27, 24], vec![26, 30, 30]]
            )
        );
    }
}

mod cover_detour {
    use super::*;
    use guild_systems::{
        campaign::Command,
        drops,
        formation::{Formation, Roster},
        roster::company::Change,
    };

    // Два независимых продолжения одного состава до выбора пути.
    // 375 опыта ещё не дают личной прибавки. Награду здесь не выдаём.
    fn prepared(route: u8) -> (State, Formation, Scenario, Vec<(Stats, Build)>) {
        let ids = [2, 1, 3].map(|n| HeroId::new(n).unwrap());
        let formation = Formation::restore(
            [Some(ids[0]), Some(ids[1]), Some(ids[2]), None, None],
            Roster {
                available: &ids,
                limit: 3,
            },
        )
        .unwrap();
        let mut s = State::new(NonZeroU128::MIN, "test", "Г", "А").unwrap();
        for id in [ids[0], ids[2]] {
            s = s
                .apply(s.revision, Command::Company(Change::Join(id)))
                .unwrap()
                .unwrap();
        }
        s.progress.gain_experience(375).unwrap();
        for id in ids {
            let blade = s
                .inventory
                .issue(drops::for_win(std::num::NonZeroU64::MIN))
                .unwrap();
            s.inventory.equip(id, blade.id).unwrap();
        }
        s.skills.training = true;
        s.skills.schools.nodes[0] = true;
        s.skills.heroes.entry(FOUNDER).or_default().last = Some((9, 3));
        s.skills.schools.uses_by_hero.insert(FOUNDER, [23, 0]);
        let selected = Selection::from_ids([3, 0, 0]).unwrap();
        s.loadouts[0].set_selection(selected);
        let members =
            crate::company::members(&s.roster().unwrap(), &s.inventory, &s.loadouts, &formation)
                .unwrap();
        s.skills.validate(&s.loadouts, s.progress.level()).unwrap();
        let scenario = Scenario::for_departure(atlas_data::Departure {
            key: atlas_data::latest(route, 0).unwrap(),
            completed: 1,
            goal: None,
        })
        .unwrap()
        .with_tactics()
        .with_focused_power();
        (s, formation, scenario, members)
    }

    fn expedition(route: u8) -> ([usize; 3], [u64; 3], Vec<(u8, u64)>) {
        let (s, formation, scenario, members) = prepared(route);
        let selected = s.loadouts[0].selection();
        let mut book = s.skills;
        let rows = scenario.formation_opening(&members, &formation).unwrap();
        assert_eq!(
            Opening::excluded_on_route(&rows, Secondary::Cover),
            route == 7
        );
        let mut targets = [0; 3];
        let mut totals = [0; 3];
        let mut contacts = Vec::new();
        for row in rows {
            let index = usize::from(row.room - 1);
            targets[index] = row.targets;
            let plan =
                Plan::with_scenario(scenario.clone(), row.room, 17, &formation, members.clone())
                    .unwrap();
            let mut arena = plan.start().unwrap();
            let mut events = Vec::new();
            arena.run(2500, Some(&mut events));
            assert!(arena.report().unwrap().won);
            assert!(
                row.remaining
                    .iter()
                    .flatten()
                    .eq(arena.volley_remaining().unwrap())
            );
            for hit in events
                .iter()
                .filter(|e| e["kind"] == "contact" && e["attack"] == "cover")
            {
                assert_eq!(hit["actor_id"], 101);
                assert!(hit["damage"].as_u64().unwrap() > 0);
                contacts.push((row.room, hit["tick"].as_u64().unwrap()));
            }
            for report in arena.member_reports() {
                if report.hero_id != FOUNDER {
                    assert_eq!(report.school_uses, [0; 2]);
                    continue;
                }
                let mut credit = || {
                    book.credit_with_schools(
                        report.hero_id,
                        10,
                        row.room,
                        report.useful.counts(),
                        report.school_uses,
                        selected,
                    )
                    .unwrap()
                };
                assert!(credit());
                assert!(!credit());
            }
            totals[index] = book.schools.uses(FOUNDER)[0];
        }
        (targets, totals, contacts)
    }

    #[test]
    fn пауза_после_поглощения_должна_оставить_один_зачёт_автору_при_обоих_темпах() {
        use guild_systems::tempo::{Playback, Speed};
        use scheduler::batch::{self, Run};

        let (_, formation, scenario, members) = prepared(2);
        let plan = Plan::with_scenario(scenario, 2, 17, &formation, members).unwrap();
        let mut initial = plan.start().unwrap();
        initial.run(83, None);
        let mut reference = None;
        for speed in [Speed::Normal, Speed::Quad] {
            let mut state = plan.restore(&initial.checkpoint()).unwrap();
            let mut hits = Vec::new();
            let mut paused = false;
            let reports = loop {
                let run = Run::live(
                    8,
                    1,
                    &mut state,
                    1,
                    Playback {
                        speed,
                        paused: false,
                    },
                )
                .unwrap();
                let row = batch::advance(vec![run], Some(8)).unwrap().remove(0);
                let block = row
                    .events
                    .iter()
                    .any(|e| e["cover_blocked"].as_u64().is_some_and(|n| n > 0));
                hits.extend(row.events.into_iter().filter(|e| e["kind"] == "contact"));
                if block && !paused {
                    let before = state.view();
                    let pause = Run::live(
                        8,
                        1,
                        &mut state,
                        1,
                        Playback {
                            speed,
                            paused: true,
                        },
                    )
                    .unwrap();
                    let still = batch::advance(vec![pause], None).unwrap().remove(0);
                    assert!(still.events.is_empty() && still.member_reports.is_empty());
                    assert_eq!(still.used, 0);
                    assert_eq!(state.tick(), 87);
                    assert_eq!(state.view(), before);
                    state = plan.restore(&state.checkpoint()).unwrap();
                    assert_eq!(state.view(), before);
                    paused = true;
                }
                if !row.member_reports.is_empty() {
                    break row.member_reports;
                }
                assert!(row.used > 0);
            };
            assert!(paused);
            let cast = hits.iter().find(|h| h["attack"] == "cover").unwrap();
            assert_eq!(cast["cover_ids"], json!([0]));
            assert_eq!(
                (
                    cast["tick"].as_u64(),
                    cast["actor_id"].as_u64(),
                    cast["action_id"].as_u64()
                ),
                (Some(84), Some(101), Some(10))
            );
            let blocks = hits
                .iter()
                .filter(|h| {
                    h["cover_actor_id"] == cast["actor_id"]
                        && h["cover_action_id"] == cast["action_id"]
                })
                .map(|h| {
                    json!([
                        h["tick"],
                        h["action_id"],
                        h["victim_id"],
                        h["cover_blocked"]
                    ])
                })
                .collect::<Vec<_>>();
            assert_eq!(blocks, [json!([86, 11, 0, 2]), json!([181, 19, 0, 1])]);
            assert_eq!(reports[0].school_uses, [0, 0]);
            assert_eq!(reports[1].school_uses, [1, 0]);
            assert_eq!(reports[1].hero_id, FOUNDER);
            assert_eq!(reports[1].school_mastery, [1, 0]);
            let current = (hits, reports);
            assert_eq!(&*reference.get_or_insert_with(|| current.clone()), &current);
        }
    }

    #[test]
    fn три_одиночных_остатка_должны_сохранить_счётчик_прикрытия() {
        assert_eq!(expedition(7), ([1; 3], [23; 3], vec![]));
    }

    #[test]
    fn смена_пути_должна_дать_недостающее_прикрытие_в_зале_группы() {
        // Второй участник начинает на 4-м такте и восстанавливается 44 + 4.
        let required = guild_systems::skills::milestones::Milestone::Rally.uses();
        assert_eq!(
            expedition(2),
            ([1, 4, 1], [23, required, required], vec![(2, 84)])
        );
    }
}

#[path = "parallel_routes.rs"]
mod parallel_routes;
