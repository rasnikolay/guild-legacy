use super::*;
use approach_tests::{data, member};
use guild_systems::{
    elapsed::{Elapsed, Event},
    inventory::Slot,
    tempo::{Playback, Speed},
};
use scenario_tests::plan_for;
use scheduler::batch::{self, Run};

fn timed(team: Vec<(Stats, Build)>) -> Plan {
    plan_for(data(9), 3, team)
        .with_pairs(vec![(FOUNDER, Pair::Tempo)])
        .unwrap()
}

fn guarded_state() -> State {
    let mut s = state(1);
    for def in [ItemDef::Chest, ItemDef::Boots] {
        equip(&mut s, def, 2, None);
        let id = s
            .inventory
            .equipped(FOUNDER)
            .unwrap()
            .get(def.slot())
            .unwrap()
            .id();
        s.inventory.sharpen(id).unwrap();
    }
    s
}

fn guard_plan(s: &State) -> Plan {
    let h = (
        stats(s.inventory.equipped(FOUNDER).unwrap(), &s.progress),
        member(1, 8).1,
    );
    plan_for(data(8), 1, vec![h])
}

#[test]
fn прежняя_точка_не_должна_включать_эффект_по_наличию_вещей() {
    let p = plan_for(data(8), 3, vec![member(1, 12)]);
    let old = p.checkpoint(0);
    assert_eq!(p.clone().with_pairs(vec![]).unwrap(), p);
    assert!(json!(old).get("pair_by_hero").is_none());
    let new = p.clone().with_pairs(vec![(FOUNDER, Pair::Tempo)]).unwrap();
    assert!(new.restore(&old).is_err());
    let mut a = p.start().unwrap();
    a.run(77, None);
    assert_eq!(a.visible.heroes[0].secondary_until, 150);
}

#[test]
fn снятие_вещи_должно_исключать_новый_выбор_без_изменения_прежней_точки() {
    let mut s = guarded_state();
    let choice = vec![(FOUNDER, Pair::Guard)];
    let plan = guard_plan(&s).with_pairs(choice.clone()).unwrap();
    let saved = plan.checkpoint(40);
    let id = s
        .inventory
        .equipped(FOUNDER)
        .unwrap()
        .get(Slot::Boots)
        .unwrap()
        .id();
    s.inventory.unequip(FOUNDER, id).unwrap();
    assert!(guard_plan(&s).with_pairs(choice).is_err());
    let mut old = plan.restore(&saved).unwrap();
    old.run(7, None);
    assert_eq!(old.visible.heroes[0].blocked, 3);
}

#[test]
fn незаточенная_часть_должна_исключать_связку() {
    let p = plan_for(data(9), 3, vec![member(1, 12)]);
    assert!(p.with_pairs(vec![(FOUNDER, Pair::Guard)]).is_err());
}

#[test]
fn замена_идентификатора_в_точке_должна_отклоняться() {
    let p = timed(vec![member(1, 12)]);
    let mut value = json!(p.checkpoint(0));
    let entry = &mut value["pair_by_hero"][0];
    assert_eq!(entry["version"], 1);
    assert_eq!(
        entry["item_ids"][0],
        p.stats
            .equipment()
            .get(Slot::Blade)
            .unwrap()
            .id()
            .get()
            .to_string()
    );
    entry["item_ids"][0] = "999".into();
    assert!(p.restore(&serde_json::from_value(value).unwrap()).is_err());
}

#[test]
fn обход_должен_поглотиться_один_раз_после_обычных_блоков() {
    let p = guard_plan(&guarded_state())
        .with_pairs(vec![(FOUNDER, Pair::Guard)])
        .unwrap();
    let mut a = advance(&p, p.start().unwrap(), 47).unwrap();
    let hit = a
        .events
        .iter()
        .find(|e| e["threat"] == "flank" && e["kind"] == "contact")
        .unwrap();
    assert_eq!(
        json!([hit["pair_blocked"], hit["blocked"], hit["damage"]]),
        json!([3, 3, 3])
    );
    let h = &mut a.state.visible.heroes[0];
    let (hit, _) = h.receive(6, &mut false, false, true, None, &mut Value::Null);
    assert_eq!((hit.hp_loss, h.blocked), (6, 3));
    let mut fresh = p.start().unwrap().visible;
    let h = &mut fresh.heroes[0];
    h.credit(
        &Action {
            id: 7,
            actor: 0,
            skill: Move::BraceHit,
            victims: vec![3],
            contact: 16,
            intent: None,
            mark: Default::default(),
        },
        true,
    );
    let mut event = json!({});
    let (hit, _) = h.receive(3, &mut false, false, true, None, &mut event);
    assert_eq!((hit.hp_loss, h.blocked, h.useful.brace_hit), (0, 3, 1));
    assert_eq!(event["pair_blocked"], 1);
}

#[test]
fn перехват_должен_ускорить_только_автора_и_дать_по_одному_зачёту_за_приём() {
    for team in [
        vec![member(1, 12)],
        vec![member(1, 12), member(2, 8), member(3, 8)],
    ] {
        let p = timed(team);
        let a = advance(&p, p.start().unwrap(), 193).unwrap();
        let ticks = a
            .events
            .iter()
            .filter(|e| e.get("pair_ticks").is_some())
            .collect::<Vec<_>>();
        assert_eq!(ticks.len(), 1);
        let e = ticks[0];
        assert_eq!(
            json!([e["kind"], e["tick"], e["by_actor_id"], e["pair_ticks"]]),
            json!(["interrupted", 76, 0, 30])
        );
        let attacks = a
            .events
            .iter()
            .filter(|e| e["attack"] == "brace_hit" && e["kind"] == "contact" && e["actor_id"] == 0)
            .map(|e| e["tick"].as_u64().unwrap())
            .collect::<Vec<_>>();
        assert_eq!(attacks, [76, 136]);
        let h = &a.state.visible.heroes[0];
        assert_eq!(
            (h.interrupted, h.brace_blocked, h.useful.brace_hit),
            (1, 4, 2)
        );
        let hits = a
            .events
            .iter()
            .filter(|e| e["kind"] == "contact" && e["blocked"] == 2)
            .map(|e| e["tick"].as_u64().unwrap())
            .collect::<Vec<_>>();
        assert_eq!(hits[0], 132);
        assert!((188..=192).contains(&hits[1]));
    }
}

#[test]
fn эффект_не_должен_перейти_к_соседу_который_не_прервал_замах() {
    let second = member(2, 12);
    let id = second.1.hero_id;
    let p = plan_for(data(9), 3, vec![member(1, 8), second])
        .with_pairs(vec![(id, Pair::Tempo)])
        .unwrap();
    let a = advance(&p, p.start().unwrap(), 85).unwrap();
    assert_eq!(a.state.visible.heroes[0].interrupted, 1);
    assert_eq!(a.state.visible.heroes[1].secondary_until, 158);
    assert!(!a.events.iter().any(|e| e.get("pair_ticks").is_some()));
}

#[test]
fn ускорения_не_должны_складываться_в_любом_порядке() {
    let mut second = member(2, 8);
    second.1.secondary = Some(Secondary::Cover);
    let p = plan_for(data(8), 3, vec![member(1, 12), second.clone()])
        .with_specializations(vec![(second.1.hero_id, Specialization::Rally)])
        .unwrap()
        .with_pairs(vec![(FOUNDER, Pair::Tempo)])
        .unwrap();
    for first in [true, false] {
        let mut s = p.start().unwrap().visible;
        s.heroes[0].secondary_until = 150;
        if first {
            s.rally(101, 0, 76, &mut Value::Null);
        }
        let ticks = s.heroes[0].accelerate(76);
        if !first {
            s.rally(101, 0, 76, &mut Value::Null);
        }
        assert_eq!(ticks, if first { 0 } else { 30 });
        assert_eq!(s.heroes[0].secondary_until, 120);
    }
}

#[test]
fn перенос_в_замахе_и_пауза_должны_сохранить_состояние_на_разном_темпе_и_в_афк() {
    let p = timed(vec![member(1, 12)]);
    let mut a = p.start().unwrap();
    a.run(72, None);
    let point: BattleCheckpoint = serde_json::from_value(json!(a.checkpoint())).unwrap();
    a.pulse(0).unwrap();
    assert_eq!(a.checkpoint(), point);
    let expected = advance(&p, a, 120).unwrap();
    for (speed, frames) in [(Speed::Normal, 120), (Speed::Double, 60), (Speed::Quad, 30)] {
        let mut state = p.restore(&point).unwrap();
        let run = Run::live(
            1,
            2,
            &mut state,
            frames,
            Playback {
                speed,
                paused: false,
            },
        )
        .unwrap();
        let row = batch::advance(vec![run], Some(1)).unwrap().remove(0);
        assert_eq!(row.events, expected.events);
        assert_eq!(state.view(), expected.state.view());
    }
    let mut state = p.restore(&point).unwrap();
    let clock = Elapsed::default().propose(10, Event::Enable).next;
    let run = Run::away(
        1,
        2,
        &mut state,
        clock,
        12,
        Event::Stop,
        Playback {
            speed: Speed::Normal,
            paused: false,
        },
    );
    let row = batch::advance(vec![run], None).unwrap().remove(0);
    assert!(row.events.is_empty());
    assert_eq!(state.view(), expected.state.view());
    assert_eq!(p.restore(&row.checkpoint).unwrap().view(), state.view());
    assert_eq!(p.start().unwrap().view()["heroes"][0]["pair_spent"], false);
}

#[test]
fn ранний_исход_должен_вернуться_один_раз_без_ускорения_при_повторе_остатка() {
    let p = plan_for(data(9), 2, vec![member(1, 12), member(2, 8), member(3, 8)])
        .with_pairs(vec![(FOUNDER, Pair::Tempo)])
        .unwrap();
    let mut a = p.start().unwrap();
    let clock = Elapsed::default().propose(10, Event::Enable).next;
    let run = Run::away(
        1,
        2,
        &mut a,
        clock,
        11,
        Event::Stop,
        Playback {
            speed: Speed::Normal,
            paused: false,
        },
    );
    let row = batch::advance(vec![run], None).unwrap().remove(0);
    assert_eq!(row.member_reports.len(), 3);
    assert_eq!(row.member_reports[0].mastery.power_strike, 1);
    assert_eq!(a.view()["heroes"][0]["pair_spent"], false);
    assert_eq!(row.remaining_budget.remaining(), 35);
    let mut restored = p.restore(&row.checkpoint).unwrap();
    let replay = Run::resume(1, 2, &mut restored, row.remaining_budget);
    let again = batch::advance(vec![replay], None).unwrap().remove(0);
    assert!(again.member_reports.is_empty());
    assert_eq!(again.used, 0);
}

#[test]
fn равный_контакт_не_должен_давать_прерывание_или_ускорение() {
    let p = timed(vec![member(1, 12)]);
    let mut a = p.start().unwrap();
    let mut enemy = Clock::new(1, 40);
    enemy.start(
        0,
        1,
        Move::Counter,
        vec![0],
        Some(Intent {
            threat: Threat::Heavy,
            phase: "opening",
            damage: 7,
        }),
    );
    let mut h = Clock::new(0, 44);
    h.start(12, 2, Move::BraceHit, vec![1], None);
    a.visible.heroes[0].secondary_until = 102;
    a.encounter = Simulation::new(
        Combat {
            unpublished: false,
            state: a.visible.clone(),
            clocks: vec![enemy, h],
            next_id: 3,
            stats: vec![p.stats.clone()],
            varied: true,
            party: true,
            tactical: true,
        },
        17,
    );
    a.run(29, None);
    let owner = &a.visible.heroes[0];
    assert_eq!(
        (
            owner.damage_taken,
            owner.interrupted,
            owner.secondary_until,
            owner.useful.brace_hit
        ),
        (6, 0, 102, 1)
    );
}
