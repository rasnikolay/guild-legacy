use super::*;
use guild_systems::{
    formation::{Formation, Roster},
    grants::Key,
    ids::HeroId,
};

pub(super) fn rules(route: u8, difficulty: u8) -> Scenario {
    Scenario::new(
        Key {
            route,
            difficulty,
            version: 2,
        },
        if route == 5 { 11 } else { 10 },
        route,
        route,
        "Пример",
    )
    .unwrap()
}

pub(super) fn plan_for(data: Scenario, room: u8, inputs: Vec<(Stats, Build)>) -> Plan {
    let ids: Vec<_> = inputs.iter().map(|(_, b)| b.hero_id).collect();
    let mut slots = [None; 5];
    for (i, id) in ids.iter().enumerate() {
        slots[i] = Some(*id);
    }
    let formation = Formation::restore(
        slots,
        Roster {
            available: &ids,
            limit: 3,
        },
    )
    .unwrap();
    Plan::with_scenario(data, room, 57, &formation, inputs).unwrap()
}

pub(super) fn starter(id: u64) -> (Stats, Build) {
    let s = state(1);
    let gear = s.inventory.equipped(FOUNDER).unwrap();
    (
        stats(gear, &s.progress),
        Build::from_selection(HeroId::new(id).unwrap(), Default::default()),
    )
}

fn configured(
    property: Option<Property>,
    secondary: Option<Secondary>,
    passive: Option<Passive>,
) -> (Stats, Build) {
    let mut s = state(1);
    equip(&mut s, ItemDef::Blade, 8, property);
    let gear = s.inventory.equipped(FOUNDER).unwrap();
    (
        stats(gear, &s.progress),
        Build {
            hero_id: FOUNDER,
            belt: None,
            secondary,
            passive,
            branch: None,
        },
    )
}

fn start(plan: &Plan, ticks: u64) -> Advance {
    advance(plan, plan.start().unwrap(), ticks).unwrap()
}

#[test]
fn ритм_группы_должен_зависеть_от_задачи_без_ускорения_на_повышенной_сложности() {
    let starts = |route, difficulty| {
        let p = plan_for(rules(route, difficulty), 2, vec![starter(1)]);
        start(&p, 73)
            .events
            .into_iter()
            .filter(|e| e["kind"] == "started" && e["attack"] == "counter")
            .map(|e| e["tick"].as_u64().unwrap())
            .collect::<Vec<_>>()
    };
    assert_eq!(starts(3, 0), [0, 0, 18, 18, 36]);
    assert_eq!(starts(4, 0), [0, 18, 36, 54, 72]);
    assert_eq!(starts(4, 1), starts(4, 0));
}

#[test]
fn размах_и_групповое_свойство_должны_сработать_на_укреплённой_паре() {
    let hit = |property| {
        let gear = configured(property, Some(Secondary::Sweep), Some(Passive::Momentum));
        let p = plan_for(rules(4, 1), 1, vec![gear]);
        start(&p, 77)
            .events
            .into_iter()
            .filter(|e| e["kind"] == "contact" && e["attack"] == "sweep")
            .map(|e| e["damage"].as_u64().unwrap())
            .collect::<Vec<_>>()
    };
    assert_eq!(hit(None), [9, 4]);
    assert_eq!(hit(Some(Property::Group(3))), [12, 6]);
}

#[test]
fn щитовое_свойство_должно_снять_дополнительную_защиту_в_испытании() {
    let remaining = |property| {
        let gear = configured(property, Some(Secondary::BraceHit), Some(Passive::Vigor));
        let p = plan_for(rules(5, 0), 3, vec![gear]);
        start(&p, 77).state.view()["targets"][0]["shield"].clone()
    };
    assert_eq!(remaining(None), 36);
    assert_eq!(remaining(Some(Property::Shield(4))), 32);
}

#[test]
fn стойка_должна_ослабить_второй_удар_в_испытании() {
    let hp = |skill| {
        let gear = configured(Some(Property::Shield(4)), skill, Some(Passive::Vigor));
        let p = plan_for(rules(5, 0), 3, vec![gear]);
        start(&p, 113).state.view()["hero_hp"].clone()
    };
    assert_eq!(hp(None), 27);
    assert_eq!(hp(Some(Secondary::BraceHit)), 29);
}

#[test]
fn один_план_должен_передавать_условия_карты_всем_участникам() {
    let p = plan_for(rules(4, 1), 1, vec![starter(1), starter(2)]);
    let view = p.start().unwrap().view();
    assert_eq!(view["heroes"].as_array().unwrap().len(), 2);
    assert_eq!(view["rules_version"], SCENARIO_RULES);
    assert_eq!(view["location"], "Пример");
    assert_eq!(view["location_id"], 10);
    assert_eq!(view["scene_id"], 4);
    assert_eq!(view["route_id"], 4);
    assert_eq!(view["battle_id"], 4);
    assert_eq!(view["condition"], "fortified");
    assert_eq!(view["difficulty"], 1);
    assert_eq!(view["grant_version"], 2);
}

#[test]
fn перенос_должен_продолжить_исходную_версию_после_обновления_каталога() {
    let old = rules(3, 1);
    let p = plan_for(old.clone(), 2, vec![starter(1)]);
    let first = start(&p, 20);
    let saved: BattleCheckpoint =
        serde_json::from_slice(&serde_json::to_vec(&first.state.checkpoint()).unwrap()).unwrap();
    let mut key = old.key();
    key.version += 1;
    let new = Scenario::new(key, 10, 3, 3, "Пример").unwrap();
    assert!(plan_for(new, 2, vec![starter(1)]).restore(&saved).is_err());
    let frozen = saved.scenario().unwrap().clone();
    assert_eq!(frozen.key(), old.key());
    let resumed = plan_for(frozen, 2, vec![starter(1)]);
    let next = advance(&resumed, resumed.restore(&saved).unwrap(), 16).unwrap();
    let control = advance(&p, first.state, 16).unwrap();
    assert_eq!(next.events, control.events);
    assert_eq!(next.state.view(), control.state.view());
}

#[test]
fn старая_попытка_должна_остаться_без_параметров_нового_каталога() {
    let plan = groups(1);
    let point = plan.start().unwrap().checkpoint();
    assert!(
        serde_json::to_value(&point)
            .unwrap()
            .get("scenario")
            .is_none()
    );
    assert!(
        plan.restore(&point)
            .unwrap()
            .view()
            .get("scene_id")
            .is_none()
    );
}

#[test]
fn предложение_каталога_должно_передавать_свою_версию_и_условия_в_бой() {
    use guild_systems::drops::atlas_data;
    for v in atlas_data::variants() {
        let key = atlas_data::latest(v.route, v.difficulty).unwrap();
        let data = Scenario::for_departure(atlas_data::Departure {
            key,
            completed: 0,
            goal: None,
        })
        .unwrap();
        assert_eq!(data.key(), key);
        let view = plan_for(data, 1, vec![starter(1)]).start().unwrap().view();
        assert_eq!(view["scene_id"], v.scene_id);
        assert_eq!(view["condition"], v.condition);
        assert_eq!(view["location"], v.title);
    }
}

#[test]
fn новое_отправление_не_должно_принимать_устаревший_ключ() {
    use guild_systems::drops::atlas_data;
    let mut key = atlas_data::latest(0, 0).unwrap();
    key.version += 1;
    assert!(
        Scenario::for_departure(atlas_data::Departure {
            key,
            completed: 0,
            goal: None
        })
        .is_err()
    );
}

pub(super) fn fitted(gloves: u32, sharpen: bool) -> (Stats, Build) {
    let mut s = state(1);
    equip(&mut s, ItemDef::Blade, 8, Some(Property::Group(3)));
    let item = s
        .inventory
        .issue(ItemSpec {
            def: ItemDef::Gloves,
            base: gloves,
            quality: if gloves == 3 {
                Quality::Green
            } else {
                Quality::Blue
            },
            property: None,
        })
        .unwrap();
    s.inventory.equip(FOUNDER, item.id).unwrap();
    if sharpen {
        let blade = s
            .inventory
            .equipped(FOUNDER)
            .unwrap()
            .get(guild_systems::inventory::Slot::Blade)
            .unwrap()
            .id();
        s.inventory.sharpen(blade).unwrap();
    }
    (
        stats(s.inventory.equipped(FOUNDER).unwrap(), &s.progress),
        starter(1).1,
    )
}

#[test]
fn первый_обмен_должен_отделить_эффект_заточки_от_суммы_трёх_усилений() {
    for (gloves, sharpen, first, final_hp) in [
        (3, false, [13, 17], [1, 5]),
        (3, true, [11, 15], [0, 3]),
        (4, false, [11, 15], [0, 3]),
    ] {
        let team = vec![fitted(gloves, sharpen), starter(2), starter(3)];
        let p = plan_for(rules(4, 1).with_tactics(), 1, team);
        let row = p.comparison(FOUNDER).unwrap().opening;
        let exchange = row.first_exchange.unwrap();
        assert_eq!(exchange.hero_id, FOUNDER);
        assert_eq!(exchange.remaining.map(|r| r.hp), first);
        assert_eq!((exchange.tick, exchange.incoming), (16, 5));
        let mut a = p.start().unwrap();
        a.run(17, None);
        assert_eq!(a.visible.heroes[0].damage_taken, 5);
        assert!(a.volley_remaining().is_none());
        assert_eq!(a.volley_hits().len(), 2);
        for (hit, expected) in a.volley_hits().iter().zip(exchange.remaining) {
            assert_eq!(
                (hit.tick, hit.victim_id, hit.hp),
                (exchange.tick, expected.id, expected.hp)
            );
        }
        a.run(8, None);
        assert_eq!(
            [0, 1].map(|i| a.volley_remaining().unwrap()[i].hp),
            final_hp
        );
        assert_eq!(json!(a.volley_remaining()), json!(row)["remaining"]);
    }
}

#[test]
fn первый_обмен_при_перестановке_должен_менять_замах_при_равном_остатке_пары() {
    let ids = [FOUNDER, HeroId::new(2).unwrap()];
    for (order, threat, contact, hp) in [
        ([1, 0, 0, 2, 0], "flank", 38, [6, 9]),
        ([2, 0, 0, 1, 0], "heavy", 46, [22, 25]),
    ] {
        let formation = Formation::restore(
            order.map(HeroId::new),
            Roster {
                available: &ids,
                limit: 3,
            },
        )
        .unwrap();
        let data = rules(4, 0).with_tactics();
        let p = Plan::with_scenario(data, 1, 57, &formation, vec![starter(2), fitted(3, false)])
            .unwrap();
        let opening = p.comparison(FOUNDER).unwrap().opening;
        let first = opening.first_exchange.unwrap();
        assert_eq!(first.hero_id.get(), order[0]);
        assert_eq!(first.remaining.map(|r| r.hp), hp);
        let reply = first.reply.unwrap();
        assert_eq!(
            (reply.start_tick, reply.threat, reply.contact_tick),
            (18, threat, contact)
        );
        assert_eq!((reply.stop_tick, reply.reason), (Some(20), Some("stagger")));
        let out = start(&p, 21);
        let announced = out
            .events
            .iter()
            .find(|e| e["kind"] == "started" && e["actor_id"] == reply.actor_id)
            .unwrap();
        assert_eq!(announced["tick"], reply.start_tick);
        assert_eq!(announced["threat"], reply.threat);
        assert_eq!(announced["contact_tick"], reply.contact_tick);
        let stopped = out
            .events
            .iter()
            .find(|e| e["kind"] == "interrupted" && e["action_id"] == announced["action_id"])
            .unwrap();
        assert_eq!(stopped["tick"], reply.stop_tick.unwrap());
        assert_eq!(stopped["reason"], "stagger");
        let hit = out.state.volley_hits().last().unwrap();
        assert_eq!(stopped["by_action_id"], hit.action_id);
        assert_eq!(hit.tick, 20);
        assert_eq!(
            [0, 1].map(|i| out.state.volley_remaining().unwrap()[i].hp),
            [0, 3]
        );
        assert_eq!(
            json!(out.state.volley_remaining()),
            json!(opening)["remaining"]
        );
    }
}

#[test]
fn первый_обмен_без_напарника_не_должен_обещать_срыв() {
    let p = plan_for(rules(4, 1).with_tactics(), 1, vec![fitted(3, false)]);
    let row = p.comparison(FOUNDER).unwrap().opening;
    let reply = row.first_exchange.unwrap().reply.unwrap();
    assert_eq!((reply.reason, reply.stop_tick), (None, None));
    let out = start(&p, reply.contact_tick + 1);
    assert!(out.events.iter().any(|e| e["kind"] == "contact"
        && e["actor_id"] == reply.actor_id
        && e["tick"] == reply.contact_tick));
    assert!(
        rules(4, 1).opening(&[fitted(3, false)]).unwrap()[0]
            .first_exchange
            .is_none()
    );
}

#[test]
fn первый_обмен_при_гибели_цели_не_должен_обещать_зачёт_срыва() {
    let p = plan_for(
        rules(4, 1).with_tactics(),
        1,
        vec![fitted(3, false), approach_tests::member(2, 9)],
    );
    let reply = p
        .comparison(FOUNDER)
        .unwrap()
        .opening
        .first_exchange
        .unwrap()
        .reply
        .unwrap();
    assert_eq!(reply.reason, Some("death"));
    let out = start(&p, 21);
    assert!(out.events.iter().any(|e| e["kind"] == "interrupted"
        && e["actor_id"] == reply.actor_id
        && e["reason"] == "death"
        && e["tick"] == reply.stop_tick.unwrap()));
    assert_eq!(out.state.member_reports()[1].interrupted, 0);
}
