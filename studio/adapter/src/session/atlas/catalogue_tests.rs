use super::*;
use crate::{
    session::{recover_write, room, views},
    wire::{decode, encode},
};
use guild_systems::{
    room::Summary,
    sorting::{Rule, Rules},
};
use std::num::NonZeroU128;

fn start() -> State {
    State::new(NonZeroU128::MIN, "test", "А", "Б").unwrap()
}
fn copy(s: &State) -> State {
    decode(&encode(s).unwrap()).unwrap()
}
fn step(s: &State, c: Command) -> State {
    s.apply(s.revision, c).unwrap().unwrap()
}
fn send(s: &State, r: u8, d: u8, goal: bool) -> State {
    let map = view(s, "p").unwrap();
    let row = map["routes"]
        .as_array()
        .unwrap()
        .iter()
        .find(|row| row["id"] == r && row["difficulty"] == d)
        .unwrap();
    let key = if goal {
        &row["loot"][0]["goal_key"]
    } else {
        &row["key"]
    };
    let cmd = depart(s, "p", key.as_str().unwrap(), None).unwrap();
    step(s, cmd)
}
fn report(s: &State, won: bool, steps: u64) -> Command {
    let hp = if won { 10 } else { 0 };
    use guild_systems::room::{Fatal, Impact, ThreatReport};
    Command::TeamReport {
        school_uses: vec![[0; 2]],
        threats: vec![ThreatReport {
            pressure: Impact {
                contacts: 5,
                hp_loss: 30 - hp,
                ..Default::default()
            },
            flank: Impact::default(),
            heavy: Impact::default(),
            fatal: (!won).then(|| Fatal {
                actor_id: 1,
                action_id: 3,
                tick: steps - 1,
                threat: "pressure".into(),
                phase: "opening".into(),
            }),
        }],
        point: s.active.unwrap(),
        won,
        steps,
        reports: vec![(
            FOUNDER,
            Summary {
                hero_hp: hp,
                damage_taken: 30 - hp,
                blocked: 0,
                brace_blocked: 0,
                interrupted: 0,
                useful: [1, 0, 0, 0],
            },
        )],
    }
}
fn win(mut s: State, n: u64) -> State {
    for _ in 0..3 {
        s = step(&s, report(&s, true, n));
    }
    s
}
#[test]
fn карта_должна_разделять_рекорды_скорости_и_допуски() {
    let mut s = win(send(&start(), 0, 0, false), 100);
    s = win(send(&s, 3, 0, false), 80);
    let screen = view(&s, "map").unwrap();
    let rows = screen["routes"].as_array().unwrap();
    assert_eq!(rows.len(), 8);
    assert_eq!(rows[3]["start_speed"], 2);
    assert_eq!(rows[5]["start_speed"], 1);
    assert!(rows[5]["unlocked"].as_bool().unwrap());
    assert_eq!(rows[7]["key"], "");
    let active = copy(&send(&s, 3, 1, false));
    let arena = room::open(&active).unwrap();
    assert_eq!(arena.view()["difficulty"], 1);
    assert_eq!(arena.view()["rules_version"], 6);
    assert_eq!(
        arena.checkpoint().scenario().unwrap().key(),
        active.trails.history.started.unwrap()
    );
    let saved = copy(&win(active, 120));
    assert_eq!(saved.trails.records[&(3, 0)], 240);
    assert_eq!(saved.trails.records[&(3, 1)], 360);
    assert_eq!(saved.progress.total_experience(), 25 + 30 + 40);
    assert_eq!(view(&saved, "p").unwrap()["selected_difficulty"], 1);
}
#[test]
fn отказ_и_повтор_должны_сохранить_цель_один_раз() {
    let mut s = start();
    s.sort_rules = Rules {
        automatic: true,
        gray: Rule::Salvage,
        green: Rule::Salvage,
        blue: Rule::Salvage,
    };
    let mut s = copy(&send(&s, 0, 0, true));
    for _ in 0..2 {
        s = step(&s, report(&s, true, 100));
    }
    let command = report(&s, true, 100);
    let next = step(&s, command.clone());
    let old = copy(&s);
    recover_write(&mut s, &next, old);
    assert_eq!(s.treasury.wins(), 0);
    let saved = copy(&step(&s, command.clone()));
    assert_eq!(saved, next);
    assert!(saved.apply(saved.revision, command).is_err());
    let item = saved.last.unwrap().reward.unwrap();
    assert_eq!(saved.inventory.item(item.id).unwrap().issued(), item);
    assert_eq!(views::receipt(&saved).unwrap()["goal_met"], true);
}
#[test]
fn поражение_должно_сохранить_ключ_без_выдачи() {
    let s = win(send(&start(), 0, 0, false), 100);
    let active = send(&s, 4, 0, true);
    let end = copy(&step(&active, report(&active, false, 50)));
    assert_eq!(end.trails.loss, active.trails.history.started);
    assert_eq!(end.treasury, s.treasury);
    assert!(end.trails.history.last_grant.is_none());
    assert_eq!(views::receipt(&end).unwrap()["goal_met"], false);
}
#[test]
fn учебное_назначение_не_должно_допускать_второго_старта() {
    let s = start();
    let key = view(&s, "p").unwrap()["routes"][0]["key"]
        .as_str()
        .unwrap()
        .to_string();
    let cmd = depart(&s, "p", &key, None).unwrap();
    let active = step(&s, cmd.clone());
    assert!(active.apply(active.revision, cmd).is_err());
    assert!(depart(&active, "p", &key, None).is_err());
    assert!(depart(&s, "next", &key, None).is_err());
}
#[test]
fn неверная_позиция_выдачи_должна_отклоняться() {
    let mut s = send(&start(), 0, 0, true);
    s.trails
        .company
        .runs
        .get_mut(&1)
        .unwrap()
        .mission
        .as_mut()
        .unwrap()
        .departure
        .completed += 1;
    assert!(encode(&s).is_err());
}

#[test]
fn прежняя_отправка_должна_остаться_на_пятых_правилах() {
    let mut s = send(&start(), 0, 0, false);
    s.trails.rules = guild_systems::room::Rules::Scenario;
    let loaded = copy(&s);
    assert_eq!(room::open(&loaded).unwrap().view()["rules_version"], 5);
    let mut command = report(&loaded, true, 120);
    if let Command::TeamReport { threats, .. } = &mut command {
        threats.clear();
    }
    let next = copy(&step(&loaded, command));
    assert_eq!(room::open(&next).unwrap().view()["rules_version"], 5);
}

#[test]
fn шестые_правила_должны_сохранить_реальный_урон_и_причину() {
    let s = send(&start(), 0, 0, false);
    let mut command = report(&s, false, 120);
    if let Command::TeamReport {
        reports, threats, ..
    } = &mut command
    {
        reports[0].1.blocked = 1;
        threats[0].pressure.hp_loss = 25;
        threats[0].heavy = guild_systems::room::Impact {
            contacts: 1,
            hp_loss: 5,
            blocked: 1,
            interrupted: 0,
        };
        threats[0].fatal.as_mut().unwrap().threat = "heavy".into();
    }
    let saved = copy(&step(&s, command));
    let view = views::receipt(&saved).unwrap();
    assert_eq!(view["battle"]["threat_report"]["heavy"]["hp_loss"], 5);
    assert_eq!(view["battle"]["threat_report"]["heavy"]["blocked"], 1);
    assert_eq!(view["battle"]["threat_report"]["fatal"]["hero_id"], "1");
    assert_eq!(
        view["members"][0]["threat_report"]["fatal"]["threat"],
        "heavy"
    );
}
#[test]
fn подмена_защиты_не_должна_начислить_итог() {
    let s = send(&start(), 0, 0, false);
    let mut command = report(&s, false, 120);
    if let Command::TeamReport { threats, .. } = &mut command {
        threats[0].pressure.blocked = 100;
    }
    assert!(s.apply(s.revision, command).is_err());
}
#[test]
fn личные_строки_должны_совпасть_со_снимком_боевого_шага() {
    let s = send(&start(), 0, 0, false);
    let mut arena = room::open(&s).unwrap();
    arena.pulse(4).unwrap();
    let view = arena.view();
    let reports = crate::wire::threat::read(&view).unwrap();
    assert_eq!(
        crate::wire::threat::view(&reports[0]),
        view["heroes"][0]["threat_report"]
    );
}

#[test]
fn школа_должна_зачесть_владение_один_раз_и_сохранить_реальное_число_приёмов() {
    use guild_systems::skills::{Secondary, Selection};
    let mut before = start();
    before.skills.training = true;
    before.skills.schools.nodes = [true, false];
    before.loadouts[0].set_selection(Selection {
        secondary: Some(Secondary::Cover),
        ..Default::default()
    });
    let s = copy(&send(&before, 0, 0, false));
    let mut cmd = report(&s, false, 120);
    if let Command::TeamReport { school_uses, .. } = &mut cmd {
        school_uses[0] = [5, 0];
    }
    let saved = copy(&step(&s, cmd.clone()));
    assert_eq!(saved.skills.schools.uses(FOUNDER), [3, 0]);
    let view = views::receipt(&saved).unwrap();
    assert_eq!(view["battle"]["useful"]["cover"], 5);
    assert_eq!(view["members"][0]["mastery"]["cover"], 3);
    assert!(saved.apply(saved.revision, cmd).is_err());
}

#[test]
fn неподключённая_школа_не_должна_получить_владение() {
    let s = send(&start(), 0, 0, false);
    let mut cmd = report(&s, false, 120);
    if let Command::TeamReport { school_uses, .. } = &mut cmd {
        school_uses[0] = [0, 1];
    }
    assert!(s.apply(s.revision, cmd).is_err());
}
