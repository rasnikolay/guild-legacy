use super::*;
use Specialization::*;
use scenario_tests::{plan_for, rules, starter};

fn hero(id: u64, skill: Secondary) -> (Stats, Build) {
    let (stats, mut b) = starter(id);
    b.secondary = Some(skill);
    (stats, b)
}

fn plan(room: u8, team: Vec<(Stats, Build)>) -> Plan {
    plan_for(rules(5, 0).with_tactics(), room, team)
}

fn choose(p: Plan, choice: Specialization) -> Plan {
    p.with_specializations(vec![(FOUNDER, choice)]).unwrap()
}

fn contact(actor: u32, skill: Move, victim: u32, id: u64, tick: u64) -> Action {
    Action {
        id,
        actor,
        skill,
        victims: vec![victim],
        contact: tick,
        intent: None,
        mark: Default::default(),
    }
}

#[test]
fn прежняя_точка_не_должна_получить_новый_выбор() {
    let p = plan(2, vec![hero(1, Secondary::Cover)]);
    let old = p.checkpoint(0);
    assert_eq!(p.clone().with_specializations(vec![]).unwrap(), p);
    assert!(json!(old).get("specializations").is_none());
    assert!(choose(p, Rally).restore(&old).is_err());
}

#[test]
fn повторный_выбор_одного_героя_должен_отклоняться() {
    let p = plan(2, vec![hero(1, Secondary::Cover)]);
    assert!(
        p.with_specializations(vec![(FOUNDER, Rally), (FOUNDER, Rescue)])
            .is_err()
    );
}

#[test]
fn несовместимый_приём_не_должен_получить_специализацию() {
    assert!(
        plan(2, vec![hero(1, Secondary::Cover)])
            .with_specializations(vec![(FOUNDER, Finish)])
            .is_err()
    );
}

#[test]
fn передача_заряда_должна_сохранить_суммарную_защиту_и_один_зачёт() {
    let p = choose(
        plan(2, vec![hero(1, Secondary::Cover), starter(2), starter(3)]),
        Rescue,
    );
    let mut s = p.start().unwrap().visible;
    s.heroes[2].hero.hp -= 4;
    let mut event = json!({});
    s.apply_cover(
        0,
        &contact(0, Move::Cover, 1, 7, 76),
        false,
        Some(&mut event),
    );
    assert_eq!(event["cover_ids"], json!([0, 102]));
    assert_eq!(event["cover_charges"], json!([1, 1]));
    for i in [2, 0] {
        let (_, source) = s.heroes[i].receive(3, &mut false, false, false, None, &mut Value::Null);
        if let Some(source) = source.credit() {
            s.credit_cover(source);
        }
        assert_eq!(s.heroes[i].blocked, 2);
    }
    assert_eq!(s.heroes[0].school_uses, [1, 0]);
}

#[test]
fn одиночка_без_раненых_союзников_должен_сохранить_оба_заряда() {
    let p = choose(plan(2, vec![hero(1, Secondary::Cover)]), Rescue);
    let a = advance(&p, p.start().unwrap(), 77).unwrap();
    assert_eq!(a.state.view()["heroes"][0]["cover_remaining"], 2);
}

#[test]
fn пробитие_должно_проверить_щит_до_каждого_контакта() {
    let team = (1..=3)
        .map(|id| {
            let mut s = state(3);
            equip(&mut s, ItemDef::Blade, 8, None);
            (
                stats(s.inventory.equipped(FOUNDER).unwrap(), &s.progress),
                hero(id, Secondary::Sunder).1,
            )
        })
        .collect::<Vec<_>>();
    let choices = team
        .iter()
        .rev()
        .map(|(_, b)| (b.hero_id, Finish))
        .collect();
    let p = plan(3, team).with_specializations(choices).unwrap();
    let a = advance(&p, p.start().unwrap(), 93).unwrap();
    let hits = a
        .events
        .iter()
        .filter(|e| e["kind"] == "contact" && e["attack"] == "sunder")
        .map(|e| json!([e["shield_bonus"], e["damage"], e["finish_damage"]]))
        .collect::<Vec<_>>();
    assert_eq!(
        hits,
        [json!([4, 0, null]), json!([0, 10, 2]), json!([0, 10, 2])]
    );
}

#[test]
fn разрушение_щита_должно_усилить_один_обычный_контакт_после_загрузки() {
    let mut s = state(3);
    equip(&mut s, ItemDef::Blade, 8, None);
    let mut owner = hero(1, Secondary::Sunder);
    owner.0 = stats(s.inventory.equipped(FOUNDER).unwrap(), &s.progress);
    let p = choose(
        plan_for(rules(4, 0).with_tactics(), 3, vec![owner, starter(2)]),
        Relay,
    );
    let mut quiet = p.start().unwrap();
    quiet.run(77, None);
    let saved: BattleCheckpoint = serde_json::from_value(json!(quiet.checkpoint())).unwrap();
    let resume = p.restore(&saved).unwrap();
    let id = resume.view()["heroes"][1]["relay_action_id"]
        .as_u64()
        .unwrap();
    let a = advance(&p, resume, 8).unwrap();
    let hit = a
        .events
        .iter()
        .find(|e| e["relay_action_id"] == id)
        .unwrap();
    assert_eq!(hit["damage"], 6);
    assert_eq!(hit["relay_damage"], 3);
    assert_eq!(a.state.visible.heroes[1].useful.basic, 1);
    assert_eq!(a.state.visible.heroes[0].school_uses, [0, 1]);
    assert!(a.state.view()["heroes"][1].get("relay_action_id").is_none());
    assert_eq!(
        a.state.view(),
        advance(&p, p.start().unwrap(), 85).unwrap().state.view()
    );
}

#[test]
fn последний_блок_должен_ускорить_одиночку_после_загрузки_на_119() {
    let p = choose(
        plan_for(
            rules(3, 0).with_tactics(),
            2,
            vec![hero(1, Secondary::Cover)],
        ),
        Rally,
    );
    let mut quiet = p.start().unwrap();
    quiet.run(119, None);
    let resumed = p.restore(&quiet.checkpoint()).unwrap();
    let a = advance(&p, resumed, 2).unwrap();
    let full = advance(&p, p.start().unwrap(), 121).unwrap();
    assert_eq!(a.state.view(), full.state.view());
    assert_eq!(
        full.events
            .iter()
            .filter_map(|e| e["rally_ticks"].as_u64())
            .collect::<Vec<_>>(),
        [30]
    );
    assert!(
        a.events
            .iter()
            .any(|e| e["kind"] == "started" && e["tick"] == 120 && e["attack"] == "cover")
    );
    assert_eq!(a.state.visible.heroes[0].school_uses, [1, 0]);
}

#[test]
fn поздний_блок_должен_сократить_следующий_откат_без_замены_замаха() {
    let p = choose(
        plan(
            2,
            vec![hero(1, Secondary::Cover), hero(2, Secondary::Sweep)],
        ),
        Rally,
    );
    let mut s = p.start().unwrap().visible;
    let h = &mut s.heroes[1];
    assert!(h.prepare(&s.targets, 0).0 == Move::Power);
    assert!(h.prepare(&s.targets, 60).0 == Move::Sweep);
    assert!(h.prepare(&s.targets, 120).0 == Move::Basic);
    let mut event = json!({});
    s.rally(0, 1, 121, &mut event);
    assert_eq!(event["rally_pending"], true);
    let h = &mut s.heroes[1];
    assert_eq!(h.secondary_until, 150);
    assert!(h.prepare(&s.targets, 180).0 == Move::Power);
    assert!(h.prepare(&s.targets, 240).0 == Move::Sweep);
    assert_eq!(h.secondary_until, 300);
    assert!(h.prepare(&s.targets, 300).0 == Move::Sweep);
    assert_eq!(h.secondary_until, 390);
}

#[test]
fn два_источника_не_должны_суммировать_ускорения_одного_отката() {
    let team = vec![
        hero(1, Secondary::Cover),
        hero(2, Secondary::Sweep),
        hero(3, Secondary::Cover),
    ];
    let third = team[2].1.hero_id;
    let p = plan(2, team)
        .with_specializations(vec![(FOUNDER, Rally), (third, Rally)])
        .unwrap();
    let mut s = p.start().unwrap().visible;
    s.heroes[1].secondary_until = 150;
    s.rally(0, 1, 86, &mut Value::Null);
    s.rally(102, 1, 120, &mut Value::Null);
    assert_eq!(s.heroes[1].secondary_until, 120);
    s.heroes[1].secondary_until = 0;
    s.rally(0, 1, 121, &mut Value::Null);
    let mut view = json!({});
    s.heroes[1].effects.describe(&mut view);
    assert!(view.get("rally_pending").is_none());
}

#[test]
fn ветвь_должна_сохранить_полное_прикрытие_третьего_участника() {
    let mut owner = hero(1, Secondary::Cover);
    owner.1.branch = Some(Branch::Warden);
    let p = choose(plan(2, vec![owner, starter(2), starter(3)]), Rescue);
    let mut s = p.start().unwrap().visible;
    s.heroes[1].hero.hp -= 1;
    s.heroes[2].hero.hp -= 4;
    let mut event = json!({});
    s.apply_cover(
        0,
        &contact(0, Move::Cover, 1, 7, 76),
        true,
        Some(&mut event),
    );
    assert_eq!(event["cover_ids"], json!([0, 102, 101]));
    assert_eq!(event["cover_charges"], json!([1, 1, 2]));
}

#[test]
fn одинокий_пробойник_не_должен_передавать_усиление_себе() {
    let p = choose(plan(3, vec![hero(1, Secondary::Sunder)]), Relay);
    let mut a = p.start().unwrap();
    let mut event = json!({});
    a.visible.relay(0, 7, Some(&mut event));
    assert!(event.get("relay_actor_id").is_none());
    assert_eq!(a.view()["heroes"][0]["specialization_spent"], false);
}

#[test]
fn передача_не_должна_накапливаться_или_повторяться_от_одного_источника() {
    let team = vec![
        hero(1, Secondary::Sunder),
        starter(2),
        hero(3, Secondary::Sunder),
    ];
    let third = team[2].1.hero_id;
    let p = plan(3, team)
        .with_specializations(vec![(FOUNDER, Relay), (third, Relay)])
        .unwrap();
    let mut s = p.start().unwrap().visible;
    s.relay(0, 7, None);
    s.relay(2, 8, None);
    assert_eq!(s.heroes[1].effects.basic_bonus(5, 3), Some((7, 2)));
    s.relay(0, 9, None);
    assert_eq!(s.heroes[1].effects.basic_bonus(10, 3), None);
}

#[test]
fn ускорение_в_момент_выбора_должно_сохранить_приоритет_и_число_целей() {
    let p = choose(
        plan(
            2,
            vec![hero(1, Secondary::Cover), hero(2, Secondary::Sweep)],
        ),
        Rally,
    );
    let mut s = p.start().unwrap().visible;
    s.heroes[1].cooldown_until = 180;
    s.heroes[1].secondary_until = 150;
    s.rally(0, 1, 120, &mut Value::Null);
    let h = &mut s.heroes[1];
    assert!(h.prepare(&s.targets, 120).0 == Move::Sweep);
    assert!(h.prepare(&s.targets, 180).0 == Move::Power);
    h.selected = s.targets[0].base.id;
    assert!(h.prepare(&s.targets[..1], 240).0 == Move::Basic);
}

#[test]
fn загрузка_не_должна_заменять_выбор_специализации_другим() {
    let p = plan(2, vec![hero(1, Secondary::Cover)]);
    let point = choose(p.clone(), Rescue).checkpoint(70);
    assert!(choose(p, Rally).restore(&point).is_err());
}
