use super::*;
use guild_systems::{drops::atlas_data, grants::Key};
use scenario_tests::{plan_for, starter};

fn grove() -> Scenario {
    Scenario::for_departure(atlas_data::Departure {
        key: Key {
            route: 2,
            difficulty: 0,
            version: 1,
        },
        completed: 0,
        goal: None,
    })
    .unwrap()
    .with_tactics()
}

fn blade(id: u64, group: bool, gloves: bool) -> (Stats, Build) {
    let mut s = state(1);
    equip(
        &mut s,
        ItemDef::Blade,
        8,
        Some(if group {
            Property::Group(3)
        } else {
            Property::Shield(4)
        }),
    );
    if gloves {
        equip(&mut s, ItemDef::Gloves, 1, None);
    }
    let b = Build::from_ids(
        starter(id).1.hero_id,
        if group { [1, 1, 0] } else { [4, 4, 0] },
    );
    (
        stats(s.inventory.equipped(FOUNDER).unwrap(), &s.progress),
        b,
    )
}

#[test]
fn остатки_пяти_целей_должны_совпасть_с_фактическим_уроном_одного_действия() {
    for (gloves, expected) in [(false, [2, 3, 0, 1, 2]), (true, [0, 1, 0, 0, 0])] {
        let team = vec![blade(1, true, gloves)];
        let opening = grove().opening(&team).unwrap()[1];
        let p = plan_for(grove(), 2, team);
        let mut a = p.restore(&p.checkpoint(15)).unwrap();
        assert!(a.volley_hits().is_empty());
        let frame = a.pulse(4).unwrap();
        let hits = a.volley_hits();
        assert_eq!(hits.len(), 5);
        assert!(
            hits.iter()
                .all(|h| h.tick == 16 && h.action_id == hits[0].action_id)
        );
        let wire = json!(opening);
        for (i, hp) in expected.into_iter().enumerate() {
            let id = i as u32 + 1;
            let h = hits.iter().find(|h| h.victim_id == id).unwrap();
            assert_eq!(wire["remaining"][i], json!({"id":id,"hp":hp,"shield":0}));
            assert_eq!((h.hp, h.damage), (hp, [18, 19, 16, 17, 18][i] - hp));
            let e = frame["events"]
                .as_array()
                .unwrap()
                .iter()
                .find(|e| {
                    e["kind"] == "contact" && e["action_id"] == h.action_id && e["victim_id"] == id
                })
                .unwrap();
            assert_eq!(e["damage"], h.damage);
        }
        assert_eq!(a.useful_actions().power_strike, 1);
        assert_eq!(
            a.volley_hits(),
            p.restore(&a.checkpoint()).unwrap().volley_hits()
        );
        assert!(json!(a.checkpoint()).get("volley").is_none());
    }
}

#[test]
fn первый_размах_должен_сохранить_сводку_залпа_и_один_зачёт() {
    let p = plan_for(grove(), 1, vec![blade(1, true, false)]);
    let a = advance(&p, p.start().unwrap(), 77).unwrap();
    let hits = a
        .events
        .iter()
        .filter(|e| e["kind"] == "contact" && e["attack"] == "sweep")
        .map(|e| e["damage"].as_u64().unwrap())
        .collect::<Vec<_>>();
    assert_eq!(hits, [12, 6]);
    assert_eq!(a.state.volley_hits().len(), 2);
    assert_eq!(a.state.useful_actions().sweep, 1);
}

#[test]
fn пробой_должен_учитывать_только_остаток_после_залпа() {
    for group in [true, false] {
        let p = plan_for(grove(), 3, vec![blade(1, group, false)]);
        let mut a = p.start().unwrap();
        a.run(77, None);
        let hit = a.volley_hits()[0];
        assert_eq!((hit.damage, hit.shield_loss, hit.shield), (0, 16, 32));
        assert_eq!(
            a.visible.targets[0].health.shield,
            if group { 24 } else { 12 }
        );
    }
}

fn hard() -> Scenario {
    Scenario::new(
        Key {
            route: 2,
            difficulty: 1,
            version: 6,
        },
        2,
        2,
        2,
        "Пример",
    )
    .unwrap()
}

fn trio() -> Vec<(Stats, Build)> {
    vec![
        blade(1, false, false),
        blade(2, true, false),
        blade(3, true, false),
    ]
}

#[test]
fn новая_сложность_должна_сохранить_состав_и_контакты_первых_залов() {
    for room in [1, 2] {
        let old = plan_for(grove(), room, vec![blade(1, true, false)]);
        let new = plan_for(hard(), room, vec![blade(1, true, false)]);
        assert_eq!(old.setup().unwrap(), new.setup().unwrap());
        assert_eq!(
            advance(&old, old.start().unwrap(), 25).unwrap().events,
            advance(&new, new.start().unwrap(), 25).unwrap().events
        );
        assert!(new.restore(&old.checkpoint(0)).is_err());
    }
    let mut k = hard().key();
    k.version = 1;
    assert!(Scenario::new(k, 2, 2, 2, "Пример").is_err());
}

#[test]
fn второй_контакт_должен_поднять_щит_до_третьего_залпа() {
    let opening = hard().opening(&trio()).unwrap()[2];
    let p = plan_for(hard(), 3, trio());
    let a = advance(&p, p.start().unwrap(), 21).unwrap();
    let boss = &a.state.visible.targets[0];
    assert_eq!((boss.health.hp, boss.health.shield), (60, 36));
    let event = a
        .events
        .iter()
        .position(|e| e["kind"] == "shield_raised")
        .unwrap();
    assert_eq!(a.events[event]["tick"], 20);
    assert!(a.events[event + 1..].iter().all(|e| e["kind"] != "contact"));
    let b = advance(&p, a.state, 4).unwrap();
    assert_eq!(opening.targets, 1);
    assert_eq!(opening.shield, 20);
    for (row, f) in opening
        .remaining
        .iter()
        .flatten()
        .zip(&b.state.visible.targets)
    {
        assert_eq!(
            (row.id, row.hp, row.shield),
            (f.base.id, f.health.hp, f.health.shield)
        );
    }
    let hit = b.state.volley_hits().last().unwrap();
    assert_eq!(
        (hit.tick, hit.damage, hit.shield_loss, hit.shield),
        (24, 0, 16, 20)
    );
    let c = advance(&p, b.state, 52).unwrap();
    assert!(!c.events.iter().any(|e| e["kind"] == "shield_raised"));
    let h = &c.state.visible.heroes[0];
    assert_eq!(
        (h.shield_bonus, h.school_uses, h.interrupted),
        (6, [0, 1], 1)
    );
    let boss = &c.state.visible.targets[0];
    assert_eq!(
        (boss.health.hp, boss.health.shield, boss.max_shield),
        (60, 0, 36)
    );
}

#[test]
fn выбор_размаха_должен_снять_обход_до_контакта() {
    for group in [true, false] {
        let team = vec![blade(1, group, false)];
        let risk = hard().opening(&team).unwrap()[2].risk.unwrap();
        assert_eq!((risk.heavy, risk.back, risk.front), (5, 3, 2));
        let p = plan_for(hard(), 3, team);
        let a = advance(&p, p.start().unwrap(), 93).unwrap();
        let hits = a
            .events
            .iter()
            .filter(|e| e["kind"] == "contact" && e["tick"] == 76)
            .map(|e| json!([e["attack"], e["victim_id"], e["damage"]]))
            .collect::<Vec<_>>();
        assert_eq!(
            json!(hits),
            if group {
                json!([["sweep", 1, 12], ["sweep", 2, 6]])
            } else {
                json!([["basic", 1, 8]])
            }
        );
        let h = &a.state.visible.heroes[0];
        assert_eq!(
            (
                h.damage_taken,
                h.interrupted,
                h.useful.sweep,
                h.school_uses[1]
            ),
            (if group { 2 } else { 5 }, 1, u32::from(group), 0)
        );
        let stagger = a.events.iter().find(|e| e["reason"] == "stagger").unwrap();
        assert_eq!(
            json!([
                stagger["start_tick"],
                stagger["contact_tick"],
                stagger["raw_damage"]
            ]),
            json!([56, 84, 5])
        );
    }
}

#[test]
fn гибель_последних_целей_на_одном_шаге_не_должна_дать_щит() {
    let p = plan_for(hard(), 3, vec![blade(1, true, false)]);
    let (mut setup, shield) = p.setup().unwrap();
    for f in &mut setup.enemies {
        f.hp = 16;
    }
    let a = advance(&p, Arena::from_setup(p.clone(), setup, shield).unwrap(), 17).unwrap();
    assert!(a.result.unwrap().won);
    assert!(!a.events.iter().any(|e| e["kind"] == "shield_raised"));
    assert!(
        a.state
            .visible
            .targets
            .iter()
            .all(|f| f.health.hp == 0 && f.health.shield == 0)
    );
}

#[test]
fn пауза_и_перенос_до_и_после_подъёма_должны_сохранить_порядок_событий() {
    let p = plan_for(hard(), 3, trio());
    for tick in [17, 21] {
        let mut a = p.start().unwrap();
        a.run(tick, None);
        let point: BattleCheckpoint = serde_json::from_value(json!(a.checkpoint())).unwrap();
        let expected = advance(&p, a, 8).unwrap();
        assert_eq!(
            expected
                .events
                .iter()
                .filter(|e| e["kind"] == "shield_raised")
                .count(),
            usize::from(tick == 17)
        );
        for speed in [1, 2, 4] {
            let mut resumed = p.restore(&point).unwrap();
            resumed.pulse(0).unwrap();
            let mut events = vec![];
            for _ in 0..8 / speed {
                events
                    .extend_from_slice(resumed.pulse(speed).unwrap()["events"].as_array().unwrap());
            }
            assert_eq!(events, expected.events);
            assert_eq!(resumed.view(), expected.state.view());
        }
        let mut hidden = p.restore(&point).unwrap();
        hidden.run(8, None);
        assert_eq!(hidden.view(), expected.state.view());
        assert_eq!(hidden.volley_hits(), expected.state.volley_hits());
    }
}

#[test]
fn одинаковая_сумма_атак_должна_учитывать_порядок_мест_в_строю() {
    let mut team = trio();
    let mut s = state(1);
    equip(&mut s, ItemDef::Blade, 9, None);
    equip(&mut s, ItemDef::Gloves, 5, None);
    team[0].0 = stats(s.inventory.equipped(FOUNDER).unwrap(), &s.progress);
    for expected in [(64, 4), (60, 8)] {
        let row = hard().opening(&team).unwrap()[2].remaining[0].unwrap();
        assert_eq!((row.hp, row.shield), expected);
        let mut a = plan_for(hard(), 3, team.clone()).start().unwrap();
        a.run(25, None);
        let actual = a.visible.targets[0].health;
        assert_eq!((actual.hp, actual.shield), expected);
        team.reverse();
    }
}

#[test]
fn первая_пара_должна_задеть_только_первого_занятого_даже_при_пропусках() {
    use guild_systems::{
        formation::{Formation, Roster},
        ids::HeroId,
    };
    for places in [[0, 0, 0, 0, 1], [0, 3, 1, 0, 2]] {
        let slots = places.map(HeroId::new);
        let ids = slots.into_iter().flatten().collect::<Vec<_>>();
        let formation = Formation::restore(
            slots,
            Roster {
                available: &ids,
                limit: 3,
            },
        )
        .unwrap();
        let team = (1..=ids.len())
            .map(|n| blade(n as u64, true, false))
            .collect();
        let plan = Plan::with_scenario(approach_tests::data(9), 1, 57, &formation, team).unwrap();
        let row = plan.comparison(ids[0]).unwrap().opening;
        assert_eq!(
            json!(row)["first_threat"],
            json!({"contact_tick":40,"hits":2,"raw_damage":8})
        );
        let mut a = plan.start().unwrap();
        a.run(41, None);
        for (i, h) in a.visible.heroes.iter().enumerate() {
            assert_eq!(h.id(), ids[i]);
            assert_eq!(
                (h.hero.hp, h.facts.simultaneous_loss),
                if i == 0 { (23, 7) } else { (30, 0) }
            );
        }
    }
}

#[test]
fn личный_ритм_должен_оставить_окно_перехвата_только_первому_из_троих() {
    let p = plan_for(hard(), 3, trio());
    let row = p.comparison(FOUNDER).unwrap().opening;
    assert_eq!(
        row.first_threat,
        Some(FirstThreat {
            contact_tick: 84,
            hits: 1,
            raw_damage: 5
        })
    );
    let a = advance(&p, p.start().unwrap(), 93).unwrap();
    let replies = a
        .events
        .iter()
        .filter(|e| {
            e["kind"] == "contact" && e["attack"] != "counter" && e["attack"] != "power_strike"
        })
        .map(|e| json!([e["actor_id"], e["tick"]]))
        .collect::<Vec<_>>();
    assert_eq!(
        replies,
        [json!([0, 76]), json!([101, 84]), json!([102, 92])]
    );
    let heroes = &a.state.visible.heroes;
    assert_eq!(
        heroes
            .iter()
            .map(|h| (h.hero.hp, h.interrupted))
            .collect::<Vec<_>>(),
        [(30, 1), (30, 0), (30, 0)]
    );
}

fn rear_plan(swapped: bool) -> Plan {
    use guild_systems::formation::{Formation, Roster};
    let mut s = state(1);
    let blade = s
        .inventory
        .issue(ItemSpec {
            def: ItemDef::Blade,
            base: 6,
            quality: Quality::Gray,
            property: None,
        })
        .unwrap();
    s.inventory.equip(FOUNDER, blade.id).unwrap();
    let strong = (
        stats(s.inventory.equipped(FOUNDER).unwrap(), &s.progress),
        starter(1).1,
    );
    let weak = starter(2);
    let mut team = [strong.clone(), weak.clone()];
    if swapped {
        team.reverse();
    }
    let ids = team.each_ref().map(|(_, b)| b.hero_id);
    let formation = Formation::restore(
        [Some(ids[0]), None, Some(ids[1]), None, None],
        Roster {
            available: &ids,
            limit: 3,
        },
    )
    .unwrap();
    Plan::with_scenario(hard(), 3, 57, &formation, team.to_vec()).unwrap()
}

#[test]
fn перестановка_должна_различать_контакт_обхода_и_гибель_врага_до_него() {
    for swapped in [false, true] {
        let p = rear_plan(swapped);
        let mut a = p.start().unwrap();
        let mut events = Vec::new();
        a.run(21, Some(&mut events));
        assert_eq!(
            a.visible.alive().map(|f| f.health.hp).collect::<Vec<_>>(),
            [74, 4, 10]
        );
        a.run(64, Some(&mut events));
        let leader = a.visible.targets[0].health.hp;
        assert_eq!(leader, if swapped { 71 } else { 68 });
        assert_eq!(a.visible.heroes[0].facts.heavy_stagger.unwrap().tick, 76);
        let mut restored = p.restore(&a.checkpoint()).unwrap();
        restored.run(8, None);
        a.run(8, Some(&mut events));
        let reply = a.visible.heroes[1].facts.rear_reply.unwrap();
        assert_eq!(restored.visible.heroes[1].facts.rear_reply, Some(reply));
        assert_eq!(
            (reply.actor_id, reply.tick, reply.contact_tick),
            (2, 84, 92)
        );
        assert_eq!(
            (reply.damage, reply.hp, reply.rear_loss),
            if swapped { (4, 0, 0) } else { (3, 1, 3) }
        );
        assert!(events.iter().any(|e| e["kind"] == "contact"
            && e["actor_id"] == 101
            && e["action_id"] == reply.by_action_id
            && e["victim_id"] == reply.actor_id
            && e["tick"] == reply.tick
            && e["hp"] == reply.hp
            && e["damage"] == reply.damage));
        assert!(events.iter().any(|e| e["action_id"] == reply.action_id
            && e["victim_id"] == 101
            && e["threat"] == "flank"
            && e["contact_tick"] == reply.contact_tick
            && if swapped {
                e["kind"] == "interrupted" && e["reason"] == "death" && e["tick"] == 84
            } else {
                e["kind"] == "contact" && e["tick"] == 92 && e["damage"] == 3
            }));
        let losses = a
            .visible
            .heroes
            .iter()
            .map(|h| (h.id().get(), h.facts.rear_loss))
            .collect::<std::collections::BTreeMap<_, _>>();
        assert_eq!((losses[&1], losses[&2]), (0, if swapped { 0 } else { 3 }));
        assert!(a.visible.heroes[0].facts.rear_reply.is_none());
        assert!(reply.valid(&a.visible.heroes[1].facts));
    }
}

#[test]
fn чужое_добивание_не_должно_считаться_защитой_своим_ударом() {
    let p = plan_for(hard(), 3, vec![starter(1), starter(2), starter(3)]);
    let mut a = p.start().unwrap();
    let rear = &mut a.visible.heroes[2];
    let mut clock = Clock::new(2, 60);
    let intent = Intent {
        threat: Threat::Flank,
        damage: 3,
        phase: "opening",
    };
    let threat = clock
        .start(72, 10, Move::Counter, vec![rear.actor], Some(intent))
        .clone();
    let mut reply = Clock::new(rear.actor, 44);
    let hit = reply.start(68, 9, Move::Basic, vec![2], None);
    let mut target = Target { hp: 4, shield: 0 };
    rear.note_reply(&[clock], hit, 2, target.hit(3));
    assert_eq!(rear.pending_reply.unwrap().hp, 1);
    rear.confirm_reply(&threat, 0, true);
    assert!(rear.facts.rear_reply.is_none());
}

fn ordered_opening(slots: [u64; 5], room: u8) -> Plan {
    use guild_systems::{
        formation::{Formation, Roster},
        ids::HeroId,
    };
    let slots = slots.map(HeroId::new);
    let ids = [
        HeroId::FIRST,
        HeroId::new(2).unwrap(),
        HeroId::new(3).unwrap(),
    ];
    let formation = Formation::restore(
        slots,
        Roster {
            available: &ids,
            limit: 3,
        },
    )
    .unwrap();
    let mut s = state(1);
    let mut team = vec![];
    for (id, base) in ids.into_iter().zip([8, 7, 6]) {
        if id != FOUNDER {
            s.inventory.add_hero(id).unwrap();
        }
        let blade = s
            .inventory
            .issue(ItemSpec {
                def: ItemDef::Blade,
                base,
                quality: Quality::Gray,
                property: None,
            })
            .unwrap();
        s.inventory.equip(id, blade.id).unwrap();
        if slots.contains(&Some(id)) {
            team.push((
                stats(s.inventory.equipped(id).unwrap(), &s.progress),
                starter(id.get()).1,
            ));
        }
    }
    let data = Scenario::new(
        Key {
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
    Plan::with_scenario(data, room, 57, &formation, team).unwrap()
}

#[test]
fn два_отряда_должны_сохранить_свои_остатки_после_залпа_в_каждом_зале() {
    use guild_systems::tempo::{Playback, Speed};
    use scheduler::fleet::{Fleet, Interval, Meta};
    use std::collections::BTreeMap;
    let meta = |speed| Meta {
        cycle: 1,
        playback: Playback {
            speed,
            paused: false,
        },
        clock: Default::default(),
        budget: None,
    };
    let inputs = BTreeMap::from([(9, meta(Speed::Normal)), (3, meta(Speed::Double))]);
    for room in 1..=3 {
        let pair = ordered_opening([1, 0, 2, 0, 0], room);
        let solo = ordered_opening([0, 3, 0, 0, 0], room);
        let mut fleet = Fleet::default();
        fleet.insert(9, pair.start().unwrap()).unwrap();
        fleet.insert(3, solo.start().unwrap()).unwrap();
        let rows = fleet.advance(Interval::Live(17), &inputs, Some(9)).unwrap();
        assert!(rows[0].events.is_empty());
        assert!(fleet.get(3).unwrap().volley_remaining().is_some());
        let current = fleet.get(9).unwrap();
        if room == 2 {
            assert_eq!(current.result(), Some((true, 17)));
            assert!(current.volley_hits().iter().all(|hit| hit.actor_id == HERO));
        } else {
            assert!(current.volley_remaining().is_none());
            fleet.advance(Interval::Live(4), &inputs, Some(3)).unwrap();
        }
        for (run, plan, id) in [(9, &pair, 1), (3, &solo, 3)] {
            let a = fleet.get(run).unwrap();
            assert_eq!(a.comparison_key().unwrap(), plan.comparison_key().unwrap());
            let opening = plan.comparison(starter(id).1.hero_id).unwrap().opening;
            assert_eq!(opening.room, room);
            let actual = a.volley_remaining().unwrap();
            assert_eq!(json!(actual), json!(opening)["remaining"]);
            if room == 1 {
                let hp = actual.iter().map(|t| t.hp).collect::<Vec<_>>();
                assert_eq!(hp, if run == 9 { [0, 1] } else { [16, 19] });
            }
        }
    }
}

#[test]
fn равный_залп_не_должен_скрывать_смену_места_или_порядка() {
    let a = ordered_opening([1, 0, 2, 0, 0], 1);
    let reversed = ordered_opening([2, 0, 1, 0, 0], 1);
    let shifted = ordered_opening([0, 1, 2, 0, 0], 1);
    let before = a.comparison(FOUNDER).unwrap().opening;
    for other in [&reversed, &shifted] {
        assert_eq!(other.comparison(FOUNDER).unwrap().opening, before);
        assert_ne!(other.comparison_key().unwrap(), a.comparison_key().unwrap());
    }
    for (plan, first) in [(a, 16), (reversed, 14)] {
        let mut state = plan.start().unwrap();
        state.run(21, None);
        assert_eq!(state.volley_hits()[0].damage, first);
        assert_eq!(json!(state.volley_remaining()), json!(before)["remaining"]);
    }
}

#[test]
fn итог_залпа_должен_учесть_подъём_щита_после_последнего_контакта() {
    let p = plan_for(hard(), 3, trio()[..2].to_vec());
    let mut a = p.start().unwrap();
    a.run(21, None);
    assert_eq!(a.volley_hits().last().unwrap().shield, 0);
    let expected = a.volley_remaining().unwrap().to_vec();
    assert_eq!(expected[0].shield, 36);
    let mut restored = p.restore(&a.checkpoint()).unwrap();
    restored.run(56, None);
    assert!(restored.visible.targets[0].health.shield < 36);
    assert_eq!(restored.volley_remaining(), Some(expected.as_slice()));
}

#[test]
fn факт_размаха_должен_совпасть_с_контактами_выбранной_ветви_после_личной_паузы() {
    use guild_systems::tempo::{Playback, Speed};
    use preview_tests::{early, opening_pair};
    use scheduler::batch::{self, Run};

    let mut trained = early(3, true);
    trained.1.branch = Some(Branch::Assault);
    let plain = opening_pair(vec![early(1, true), starter(2)]);
    let full = opening_pair(vec![trained, starter(4)]);
    let mut a = plain.restore(&plain.checkpoint(75)).unwrap();
    let mut b = full.restore(&full.checkpoint(75)).unwrap();
    let playback = |paused| Playback {
        speed: Speed::Quad,
        paused,
    };
    let rows = batch::advance(
        vec![
            Run::live(1, 1, &mut a, 1, playback(true)).unwrap(),
            Run::live(2, 1, &mut b, 1, playback(false)).unwrap(),
        ],
        Some(2),
    )
    .unwrap();
    assert_eq!(a.tick(), 75);
    assert!(a.sweep_pair(FOUNDER).is_none());
    let mut events = Vec::new();
    a.run(4, Some(&mut events));
    for (p, arena, log, loss, hp) in [
        (&plain, &a, &events, [6, 6], [0, 3]),
        (
            &full,
            &b,
            &rows.iter().find(|r| !r.events.is_empty()).unwrap().events,
            [6, 9],
            [0, 0],
        ),
    ] {
        let id = arena.visible.heroes[0].id();
        let preview = p.comparison(id).unwrap();
        let pair = arena.sweep_pair(id).unwrap();
        assert_eq!(json!(pair)["hero_id"], id.get().to_string());
        assert_eq!(pair.room, 1);
        assert_eq!(
            arena
                .volley_remaining()
                .unwrap()
                .iter()
                .map(|r| r.hp)
                .collect::<Vec<_>>(),
            [6, 9]
        );
        assert_eq!(pair.hits.map(|h| h.damage), loss);
        assert_eq!(pair.hits.map(|h| h.hp), hp);
        assert_ne!(pair.hits[0].victim_id, pair.hits[1].victim_id);
        assert_eq!(preview.matches_sweep(&pair), Some(true));
        for h in pair.hits {
            assert_eq!(h.tick, 76);
            assert!(log.iter().any(|e| e["kind"] == "contact"
                && e["attack"] == "sweep"
                && e["actor_id"] == h.actor_id
                && e["action_id"] == h.action_id
                && e["tick"] == h.tick
                && e["victim_id"] == h.victim_id
                && e["damage"] == h.damage
                && e["hp"] == h.hp
                && e["shield_loss"] == h.shield_loss
                && e["shield"] == h.shield));
        }
        assert_eq!(arena.visible.heroes[0].useful.sweep, 1);
        assert!(arena.sweep_pair(arena.visible.heroes[1].id()).is_none());
        assert_eq!(
            p.restore(&arena.checkpoint()).unwrap().sweep_pair(id),
            Some(pair)
        );
        let mut shielded = pair;
        shielded.hits[1].shield_loss = 1;
        assert_eq!(preview.matches_sweep(&shielded), None);
    }
}

#[test]
fn факт_размаха_не_должен_появиться_после_победы_залпом() {
    use preview_tests::{early, opening_pair};
    let p = opening_pair(vec![early(1, true), early(2, true)]);
    let mut arena = p.start().unwrap();
    arena.run(24, None);
    assert!(arena.result().unwrap().0);
    for hero in &arena.visible.heroes {
        assert!(arena.sweep_pair(hero.id()).is_none());
        assert_eq!(hero.useful.sweep, 0);
    }
}

#[test]
fn одна_уцелевшая_цель_должна_дать_один_зачёт_без_пары_контактов() {
    use preview_tests::{early, opening_pair};
    let mut second = starter(2);
    second.1.secondary = Some(Secondary::Sweep);
    let id = second.1.hero_id;
    let p = opening_pair(vec![early(1, false), second]);
    let frame = advance(&p, p.start().unwrap(), 85).unwrap();
    let hero = &frame.state.visible.heroes[1];
    let hits = frame
        .events
        .iter()
        .filter(|e| e["actor_id"] == hero.actor && e["kind"] == "contact" && e["attack"] == "sweep")
        .count();
    assert_eq!(hits, 1);
    assert_eq!(hero.useful.sweep, 1);
    assert!(frame.state.sweep_pair(id).is_none());
}

#[test]
fn возврат_в_зал_должен_связать_фоновый_обход_только_с_личным_итогом_тылового_героя() {
    use guild_systems::tempo::{Playback, Speed};
    use scheduler::batch::{Run, advance};

    let mut background = rear_plan(false).start().unwrap();
    let mut paused = plan_for(hard(), 3, vec![starter(3)]).start().unwrap();
    let mut seen = Vec::new();
    background.run(80, Some(&mut seen));
    let from = background.tick();
    let id = starter(2).1.hero_id;
    let rows = advance(
        vec![
            Run::live(
                1,
                1,
                &mut background,
                4,
                Playback {
                    speed: Speed::Quad,
                    paused: false,
                },
            )
            .unwrap(),
            Run::live(
                2,
                1,
                &mut paused,
                4,
                Playback {
                    speed: Speed::Normal,
                    paused: true,
                },
            )
            .unwrap(),
        ],
        Some(2),
    )
    .unwrap();
    assert!(rows.iter().all(|r| r.events.is_empty()));
    assert_eq!((from, background.tick(), paused.tick()), (80, 96, 0));
    let fact = background.rear_since(3, id, from).unwrap();
    assert_eq!(json!(fact)["hero_id"], "2");
    assert_eq!((fact.hero_actor_id, fact.reply.actor_id), (101, 2));
    assert!(fact.reply_in_window);
    assert_eq!(
        (fact.reply.tick, fact.resolved_tick, fact.reply.rear_loss),
        (84, 92, 3)
    );
    assert!(seen.iter().any(|e| e["kind"] == "started"
        && e["actor_id"] == fact.reply.actor_id
        && e["victim_id"] == fact.hero_actor_id
        && e["action_id"] == fact.reply.action_id
        && e["contact_tick"] == fact.resolved_tick));
    assert!(background.rear_since(3, FOUNDER, from).is_none());
    assert!(background.rear_since(2, id, from).is_none());
    assert!(background.rear_since(3, id, background.tick()).is_none());
    assert!(background.decision_facts().is_empty());
    background.run(1200, None);
    let reports = background.member_reports();
    let index = reports.iter().position(|r| r.hero_id == id).unwrap();
    let facts = background.decision_facts()[index];
    assert!(facts.consistent_with(&background.threat_reports()[index]));
    assert_eq!(facts.rear_reply, Some(fact.reply));
    assert!(background.rear_since(3, id, 96).is_none());
}

#[test]
fn возврат_в_зал_должен_отделить_старый_ответ_от_момента_потери() {
    let mut a = rear_plan(false).start().unwrap();
    let id = starter(2).1.hero_id;
    a.run(92, None);
    assert!(a.rear_since(3, id, 80).is_none());
    let from = a.tick();
    a.run(1, None);
    let hit = a.rear_since(3, id, from).unwrap();
    assert_eq!((hit.reply.tick, hit.resolved_tick), (84, 92));
    assert!(!hit.reply_in_window);
    assert!(a.rear_since(3, id, 84).unwrap().reply_in_window);
    assert!(!a.rear_since(3, id, 85).unwrap().reply_in_window);
}

#[test]
fn возврат_в_зал_не_должен_повторять_отмену_на_плановом_шаге_обхода() {
    let mut a = rear_plan(true).start().unwrap();
    a.run(85, None);
    let cancelled = a.rear_since(3, FOUNDER, 84).unwrap();
    assert_eq!(
        (cancelled.resolved_tick, cancelled.reply.contact_tick),
        (84, 92)
    );
    assert_eq!(cancelled.reply.rear_loss, 0);
    let from = a.tick();
    a.run(11, None);
    assert!(a.rear_since(3, FOUNDER, from).is_none());
}

#[test]
fn порядок_плана_должен_сохраниться_при_раннем_завершении_и_переносе_залпа() {
    // В обоих планах цели заданы как 3, 1. В снимке цели отсортированы по ID.
    for (route, location, version, tick, hp) in [(7, 13, 4, 20, 0), (8, 14, 5, 24, 10)] {
        let data = Scenario::new(
            Key {
                route,
                difficulty: 0,
                version,
            },
            location,
            route,
            route,
            "Пример",
        )
        .unwrap();
        let first = scenario_tests::fitted(3, false);
        let second = (first.0.clone(), starter(2).1);
        let team = vec![first, second, starter(3)];
        let expected = data.opening(&team).unwrap()[0];
        let plan = plan_for(data, 1, team);
        let mut a = plan.restore(&plan.checkpoint(tick)).unwrap();
        assert!(a.volley_remaining().is_none());
        assert_eq!(a.visible.targets[0].base.id, 1);
        assert_eq!(a.volley_hits()[0].victim_id, 3);
        a.run(1, None);
        let rows = a.volley_remaining().unwrap();
        assert_eq!(rows.iter().map(|r| r.id).collect::<Vec<_>>(), [3, 1]);
        assert_eq!(json!(rows), json!(expected)["remaining"]);
        assert!(rows.iter().all(|r| r.hp == hp && r.shield == 0));
        assert_eq!(a.result(), (hp == 0).then_some((true, tick + 1)));
        assert_eq!(a.volley_hits().iter().any(|h| h.actor_id == 102), hp > 0);
        let last = a.volley_hits().last().unwrap();
        assert_eq!(
            (last.tick, last.victim_id, last.damage),
            (tick, 1, if hp == 0 { 22 } else { 6 })
        );
        if hp > 0 {
            let resumed = plan.restore(&a.checkpoint()).unwrap();
            assert_eq!(resumed.volley_remaining(), Some(rows));
            assert_eq!(resumed.volley_hits(), a.volley_hits());
        }
    }
}

#[test]
fn порядок_плана_не_должен_позволить_подменить_роль_при_равном_залпе() {
    let plan = ordered_opening([1, 0, 2, 0, 0], 1);
    let other = ordered_opening([1, 2, 0, 0, 0], 1);
    let point = plan.checkpoint(20);
    assert!(other.restore(&point).is_err());
    let mut arena = plan.restore(&point).unwrap();
    arena.run(1, None);
    assert_eq!(
        arena.comparison_key().unwrap(),
        plan.comparison_key().unwrap()
    );
    assert_ne!(
        arena.comparison_key().unwrap(),
        other.comparison_key().unwrap()
    );
    let id = starter(2).1.hero_id;
    assert_eq!(
        json!(arena.volley_remaining()),
        json!(other.comparison(id).unwrap().opening)["remaining"]
    );
    let view = arena.view();
    let actor = &view["heroes"][1];
    assert_eq!(actor["role"], "back");
    assert_eq!(actor["hero_id"], "2");
    assert_eq!(
        actor["actor_id"],
        arena.volley_hits().last().unwrap().actor_id
    );
}

#[test]
fn смена_темпа_должна_оставить_пик_залпа_и_не_повторить_его_при_возврате() {
    use guild_systems::tempo::{Playback, Speed};
    use scheduler::fleet::{Fleet, Interval, Meta};
    use std::collections::BTreeMap;
    let meta = |speed, paused| Meta {
        cycle: 1,
        playback: Playback { speed, paused },
        clock: Default::default(),
        budget: None,
    };
    let mut fleet = Fleet::default();
    let plan = ordered_opening([1, 0, 2, 0, 0], 1);
    fleet.insert(1, plan.start().unwrap()).unwrap();
    fleet
        .insert(2, ordered_opening([0, 3, 0, 0, 0], 1).start().unwrap())
        .unwrap();
    let mut input = BTreeMap::from([
        (1, meta(Speed::Normal, false)),
        (2, meta(Speed::Normal, false)),
    ]);
    fleet.advance(Interval::Live(15), &input, Some(2)).unwrap();
    let entry = fleet.get(1).unwrap().view();
    assert_eq!(entry["tick"], 15);
    input.insert(1, meta(Speed::Quad, false));
    let rows = fleet.advance(Interval::Live(1), &input, Some(1)).unwrap();
    assert_eq!(rows[0].tick, 19);
    let hits = rows[0]
        .events
        .iter()
        .filter(|e| e["kind"] == "contact" && e["actor_id"] == HERO)
        .collect::<Vec<_>>();
    assert_eq!(hits.len(), 2);
    assert_ne!(hits[0]["victim_id"], hits[1]["victim_id"]);
    assert_eq!(hits[0]["action_id"], hits[1]["action_id"]);
    for h in hits {
        assert_eq!(h["tick"], 16);
        assert_eq!(h["contact_tick"], 16);
        assert_eq!(h["start_tick"], 0);
        assert_eq!(h["damage"], 16);
        assert!(
            entry["windups"]
                .as_array()
                .unwrap()
                .iter()
                .any(|w| w["action_id"] == h["action_id"] && w["tick"] == h["start_tick"])
        );
    }
    input.insert(1, meta(Speed::Double, true));
    let paused = fleet.advance(Interval::Live(1), &input, Some(2)).unwrap();
    assert!(paused[0].events.is_empty());
    assert_eq!(paused[0].tick, 19);
    let returned = fleet.get(1).unwrap().view();
    let windups = returned["windups"].as_array().unwrap();
    assert!(!windups.iter().any(|w| w["actor_id"] == HERO));
    assert!(
        windups
            .iter()
            .any(|w| w["actor_id"] == 101 && w["contact_tick"] == 20)
    );
    input.insert(1, meta(Speed::Double, false));
    let next = fleet.advance(Interval::Live(1), &input, Some(1)).unwrap();
    assert_eq!(next[0].tick, 21);
    assert!(
        next[0]
            .events
            .iter()
            .all(|e| e["tick"].as_u64().unwrap() >= 19)
    );
    assert_eq!(
        next[0]
            .events
            .iter()
            .filter(|e| e["kind"] == "contact"
                && e["actor_id"] == 101
                && e["start_tick"] == 4
                && e["tick"] == 20)
            .count(),
        2
    );
}

#[test]
fn смена_темпа_должна_оставить_пик_залпа_в_завершённом_зале() {
    use guild_systems::tempo::{Playback, Speed};
    use scheduler::fleet::{Fleet, Interval, Meta};
    use std::collections::BTreeMap;
    let mut fleet = Fleet::default();
    let pair = |room| ordered_opening([1, 0, 2, 0, 0], room);
    let mut a = pair(2).start().unwrap();
    a.run(15, None);
    fleet.insert(1, a).unwrap();
    let mut input = BTreeMap::from([(
        1,
        Meta {
            cycle: 1,
            playback: Playback {
                speed: Speed::Quad,
                paused: false,
            },
            clock: Default::default(),
            budget: None,
        },
    )]);
    let row = fleet
        .advance(Interval::Live(1), &input, Some(1))
        .unwrap()
        .remove(0);
    assert_eq!(
        (row.room, row.tick, row.remaining_budget.remaining()),
        (2, 17, 2)
    );
    assert_eq!(row.events.last().unwrap()["kind"], "finished");
    assert_eq!(row.member_reports.len(), 2);
    assert_eq!(
        row.events
            .iter()
            .filter(|e| e["kind"] == "contact"
                && e["actor_id"] == HERO
                && e["tick"] == 16
                && e["start_tick"] == 0)
            .count(),
        5
    );
    assert!(row.events.iter().any(|e| e["kind"] == "interrupted"
        && e["actor_id"] == 101
        && e["tick"] == 16
        && e["contact_tick"] == 20));
    fleet.remove(1);
    fleet.insert(1, pair(3).start().unwrap()).unwrap();
    let m = input.get_mut(&1).unwrap();
    m.budget = Some(row.remaining_budget);
    m.playback.paused = true;
    let next = fleet
        .advance(Interval::Resume, &input, None)
        .unwrap()
        .remove(0);
    assert_eq!(
        (next.room, next.tick, next.remaining_budget.remaining()),
        (3, 2, 0)
    );
    assert!(next.events.is_empty() && next.member_reports.is_empty());
    assert!(fleet.advance(Interval::Resume, &input, None).is_err());
    input.get_mut(&1).unwrap().budget = None;
    let back = fleet
        .advance(Interval::Live(1), &input, Some(1))
        .unwrap()
        .remove(0);
    assert_eq!(back.tick, 2);
    assert!(back.events.is_empty() && back.member_reports.is_empty());
    assert!(fleet.get(1).unwrap().volley_hits().is_empty());
}
