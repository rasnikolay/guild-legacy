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
        healing: vec![[0; 4]],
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
    assert_eq!(rows.len(), 14);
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
    let active = send(&s, 0, 0, true);
    let goal = super::super::views::run_by_id(&active, active.sequence()).unwrap();
    assert!(goal["goal_name"].as_str().is_some_and(|v| !v.is_empty()));
    assert_eq!(
        goal["condition"],
        guild_systems::drops::atlas_data::get(0, 0)
            .unwrap()
            .condition
    );
    let mut s = copy(&active);
    assert_eq!(
        super::super::views::run_by_id(&s, s.sequence()).unwrap(),
        goal
    );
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
fn первый_контакт_должен_следовать_версии_назначения_после_чтения() {
    let fresh = send(&start(), 0, 0, false);
    assert!(fresh.run().unwrap().focused_power);
    let mut old = fresh.clone();
    old.trails.company.runs.get_mut(&1).unwrap().focused_power = false;
    for (state, expected) in [(old, [12, 12]), (fresh, [18, 12])] {
        let saved = copy(&state);
        assert_eq!(saved.run(), state.run());
        let mut arena = room::open(&saved).unwrap();
        for _ in 0..4 {
            arena.pulse(4).unwrap();
        }
        let hit = arena.pulse(1).unwrap();
        assert_eq!(
            [0, 1].map(|i: usize| hit["targets"][i]["hp"].as_u64().unwrap()),
            expected
        );
    }
}

#[test]
fn прежняя_отправка_должна_остаться_на_пятых_правилах() {
    let mut s = send(&start(), 0, 0, false);
    s.trails.company.runs.get_mut(&1).unwrap().focused_power = false;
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

mod parallel {
    use super::*;
    use guild_systems::{
        ids::HeroId,
        roster::company::Change,
        tempo::{Playback, Speed},
    };
    fn ready() -> State {
        let mut s = win(send(&start(), 0, 0, false), 100);
        for id in [2, 3] {
            s = step(&s, Command::Company(Change::Join(HeroId::new(id).unwrap())));
        }
        s
    }
    fn assign(s: &State, heroes: [u64; 5], route: u8) -> Command {
        let variant = guild_systems::drops::atlas_data::get(route, 0).unwrap();
        let offer = Offer::new(
            "p",
            &s.trails.history.wins,
            variant,
            false,
            s.training_busy(),
        )
        .unwrap();
        Command::Dispatch(
            Mission::new(offer.select(&offer.key).unwrap()).unwrap(),
            heroes.map(HeroId::new),
        )
    }
    #[test]
    fn общий_приём_должен_сохранить_обоих_получателей_и_одно_владение() {
        let mut s = ready();
        s.skills.training = true;
        s.skills.support.infirmary = true;
        s.loadouts[0].set_selection(guild_systems::skills::Selection::from_ids([5, 0, 0]).unwrap());
        let next = copy(&step(&s, assign(&s, [1, 2, 0, 0, 0], 3)));
        let mut c = report(&next, false, 30);
        if let Command::TeamReport {
            reports,
            threats,
            healing,
            school_uses,
            ..
        } = &mut c
        {
            reports.push((HeroId::new(2).unwrap(), reports[0].1));
            threats.push(threats[0].clone());
            school_uses.push([0; 2]);
            *healing = vec![[5, 3, 1, 1], [0, 2, 0, 0]];
        }
        let end = copy(&step(&next, c));
        let members = &views::receipt(&end).unwrap()["members"];
        assert_eq!(members[0]["healing"]["mastery"], "1");
        assert_eq!(members[1]["healing"]["received"], "2");
        assert_eq!(members[1]["healing"]["mastery"], "0");
    }
    #[test]
    fn явная_панель_должна_остаться_в_подтверждённой_строке_после_открытия() {
        use crate::{library::Library, session::Session};
        use guild_systems::skills::Selection;
        for (slots, room, secondary, tick) in [
            ([1, 2, 4, 0, 0], "action_room", "sweep", 163),
            ([4, 2, 9, 0, 0], "last_room", "cover", 34),
        ] {
            let mut s = ready();
            for _ in 0..3 {
                s = win(single(&s, 1), 100);
            }
            s.skills.training = true;
            s.skills.schools.nodes = [true, false];
            s.loadouts[0].set_selection(Selection::default().with_slots([0; 5]).unwrap());
            s.loadouts[1].set_selection(Selection::default().with_slots(slots).unwrap());
            let next = copy(&step(&s, assign(&s, [1, 2, 0, 0, 0], 3)));
            let n = next.active.unwrap().attempt.to_string();
            let root = tempfile::tempdir().unwrap();
            let library = Library::open(root.path()).unwrap();
            library.insert_next("next-1", &next).unwrap();
            library.select("next-1").unwrap();
            let mut session = Session::open(root.path()).unwrap();
            for _ in 0..3 {
                assert!((0..6000).any(|_| session.pulse(1).unwrap()["settle"] == true));
                let ack = session.request(json!({"op":"settle"}));
                assert_eq!(ack["page"], "run_ack", "{}", ack["error"]);
                if session.state.active.is_none() {
                    break;
                }
            }
            let cmd = json!({"op":"report","run_id":n});
            let live = session.request(cmd.clone());
            let mut opened = Session::open(root.path()).unwrap();
            let saved = opened.request(cmd);
            let record = &live["view"][room]["members"][1]["facts"];
            for i in 0..2 {
                let actor = &live["view"]["members"][i]["actor_id"];
                assert!(actor.is_u64());
                assert_eq!(actor, &live["view"][room]["members"][i]["actor_id"]);
            }
            assert_eq!(record["belt"], json!(slots));
            assert_eq!(record["secondary"], secondary);
            assert_eq!(record["best_guard"]["tick"], tick);
            assert_eq!(record["best_guard"]["victim_id"], "1");
            assert!(saved["view"][room].is_null());
            let saved_facts = &saved["view"]["members"][1]["facts"];
            assert_eq!(saved_facts["belt"], json!(slots));
            assert_eq!(saved_facts, &live["view"]["members"][1]["facts"]);
        }
    }

    #[test]
    fn резерв_и_школа_разных_героев_должны_сохраниться_в_архиве() {
        use guild_systems::skills::Selection;
        let mut s = ready();
        for _ in 0..3 {
            s = win(single(&s, 1), 100);
        }
        s.skills.training = true;
        s.skills.schools.nodes = [true, false];
        s.loadouts[0].set_selection(Selection::from_ids([1, 0, 0]).unwrap());
        s.loadouts[0].restore_reserves([2, 0, 0]).unwrap();
        s.loadouts[1].set_selection(Selection::from_ids([3, 0, 0]).unwrap());
        let next = copy(&step(&s, assign(&s, [1, 2, 0, 0, 0], 3)));
        let n = next.active.unwrap().attempt;
        let mut c = report(&next, false, 300);
        if let Command::TeamReport {
            reports,
            threats,
            healing,
            school_uses,
            ..
        } = &mut c
        {
            reports.push((HeroId::new(2).unwrap(), reports[0].1));
            reports[0].1.useful = [1, 0, 2, 1];
            threats.push(threats[0].clone());
            school_uses.push([2, 0]);
            healing.push([0; 4]);
        }
        let mut end = copy(&step(&next, c.clone()));
        assert!(end.apply(end.revision, c).is_err());
        assert_eq!(&end.skills.record(FOUNDER).mastery[2..], &[2, 1]);
        assert_eq!(end.skills.schools.uses(HeroId::new(2).unwrap()), [2, 0]);
        end.loadouts[0].restore_reserves([0; 3]).unwrap();
        let mut later = copy(&win(single(&end, 1), 100));
        assert_eq!(later.trails.company.previous[0].end.attempt, n);
        later.trails.company.reserves.remove(&(n, FOUNDER));
        assert!(encode(&later).is_err());
    }
    fn proposal() -> (State, serde_json::Value) {
        use guild_systems::treasury::{Amount, Treasury};
        let mut s = ready();
        s.skills.training = true;
        for _ in 1..10 {
            s = win(send(&s, 0, 0, false), 100);
        }
        s.treasury = Treasury::from_validated(Amount { gold: 48, metal: 5 }, 10);
        let s = crate::session::focus::pin(s, "guild_drill")
            .unwrap()
            .unwrap();
        let mut v = json!({});
        crate::session::focus::attach(&s, FOUNDER, "p", &mut v).unwrap();
        assert_eq!(v["contribution_enabled"], true);
        (s, v["focus"]["distribution"]["groups"].clone())
    }
    #[test]
    fn двор_должен_сохранить_цель_после_первого_зала_и_обновить_вклад_один_раз() {
        use crate::session::focus;
        let (s, g) = proposal();
        let mut next = step(&s, assign(&s, [1, 0, 0, 0, 0], 3));
        focus::bind(&s, &mut next, g[0]["group_key"].as_str().unwrap()).unwrap();
        let first = step(&next, report(&next, true, 100));
        let show = |s: &State| {
            let mut home = views::home(s);
            focus::home(s, FOUNDER, "run_ack", &mut home);
            home["focus"].clone()
        };
        let row = show(&first);
        assert!(row["distribution"].is_object());
        assert_eq!(row["contribution"]["groups"][0]["status"], "running");
        assert_eq!(row["contribution"]["gold"], "0");
        let second = step(&first, report(&first, true, 100));
        let end = copy(&step(&second, report(&second, true, 100)));
        let row = show(&end);
        assert_eq!(row["contribution"]["gold"], "6");
        assert_eq!(row["contribution"]["groups"][0]["status"], "done");
        assert_eq!(show(&end), row);
        assert_eq!(end.sequence(), next.sequence());
    }
    #[test]
    fn вклад_должен_перенести_оба_назначения_и_учесть_одну_выдачу() {
        use crate::session::focus;
        let (s, g) = proposal();
        let mut first = step(&s, assign(&s, [0, 1, 0, 0, 0], 3));
        focus::bind(&s, &mut first, g[0]["group_key"].as_str().unwrap()).unwrap();
        let first = copy(&first);
        let v = focus::current(&first, FOUNDER, "").unwrap();
        let map = view(&first, "p").unwrap();
        let route = map["routes"]
            .as_array()
            .unwrap()
            .iter()
            .find(|r| r["id"] == 6 && r["difficulty"] == 0)
            .unwrap();
        let cmd = depart(
            &first,
            "p",
            route["key"].as_str().unwrap(),
            Some(["3", "", "2", "", ""].map(str::to_owned)),
        )
        .unwrap();
        let mut both = step(&first, cmd);
        assert!(focus::bind(&first, &mut both, g[1]["group_key"].as_str().unwrap()).is_err());
        let key = v["distribution"]["groups"][1]["group_key"]
            .as_str()
            .unwrap();
        both.enable_series(None).unwrap();
        focus::bind(&first, &mut both, key).unwrap();
        let end = finish(copy(&both), 11);
        let v = focus::current(&end, FOUNDER, "").unwrap();
        assert_eq!(v["contribution"]["gold"], "6");
        let rows = &v["contribution"]["groups"];
        assert_eq!(rows[0]["status"], "done");
        assert_eq!(rows[1]["status"], "running");
        assert_eq!(rows[1]["series"], true);
        assert_eq!(v, focus::current(&copy(&end), FOUNDER, "").unwrap());
    }
    #[test]
    fn оплата_цели_должна_снять_привязку_до_переноса() {
        use crate::session::focus;
        use guild_systems::{
            skills::{Action, Plan},
            treasury::{Amount, Treasury},
        };
        let (s, g) = proposal();
        let mut first = single(&s, 1);
        focus::bind(&s, &mut first, g[0]["group_key"].as_str().unwrap()).unwrap();
        let end = finish(first, 11);
        let mut funded = finish(single(&end, 1), 12);
        funded.treasury = Treasury::from_validated(Amount { gold: 60, metal: 6 }, 12);
        let plan = Plan::new(&funded, &funded.skills, FOUNDER, Action::GuildDrill).unwrap();
        let paid = copy(&step(&funded, Command::Skill(Box::new(plan))));
        assert!(paid.skills.guild_drill && paid.trails.company.focus.is_none());
        assert!(paid.trails.company.tracking.is_none());
        assert_eq!(paid.treasury.balance(), Amount::default());
    }
    #[test]
    fn возврат_к_той_же_цели_не_должен_возродить_прежний_вклад() {
        use crate::session::focus;
        let (s, g) = proposal();
        let key = g[0]["group_key"].as_str().unwrap();
        let mut wrong = single(&s, 2);
        assert!(focus::bind(&s, &mut wrong, key).is_err());
        assert!(wrong.trails.company.tracking.is_none());
        let mut first = single(&s, 1);
        focus::bind(&s, &mut first, key).unwrap();
        let old = first.trails.company.tracking.clone();
        let mut off = focus::pin(copy(&first), "").unwrap().unwrap();
        assert!(off.trails.company.tracking.is_none());
        let same = focus::pin(copy(&off), "guild_drill").unwrap().unwrap();
        assert!(focus::current(&same, FOUNDER, "").unwrap()["contribution"].is_null());
        off.trails.company.tracking = old;
        assert!(encode(&off).is_err());
    }
    fn single(s: &State, id: u64) -> State {
        step(s, assign(s, [id, 0, 0, 0, 0], 3))
    }
    fn finish(mut s: State, id: u64) -> State {
        s.focus_run(id).unwrap();
        for _ in 0..3 {
            let mut cmd = report(&s, true, 100);
            if let Command::TeamReport { reports, .. } = &mut cmd {
                reports[0].0 = s.run().unwrap().formation.participants().next().unwrap();
            }
            s = step(&s, cmd);
        }
        copy(&s)
    }

    #[test]
    fn соседний_итог_не_должен_подменить_выбранную_попытку() {
        let first = finish(single(&ready(), 2), 2);
        let retry = Retry::capture(&first, 2).unwrap();
        let mut both = single(&single(&first, 3), 2);
        retry.link(&mut both).unwrap();
        let after = finish(copy(&both), 3);
        let saved = finish(after, 4);
        let v = views::archived(&saved, 4).unwrap();
        assert_eq!(v["retry_attempt_id"], "2");
        assert_eq!(v["previous"]["attempt_id"], "2");
        let later = finish(single(&saved, 1), 5);
        let v = views::archived(&later, 4).unwrap();
        assert_eq!(v["retry_attempt_id"], "2");
        assert!(v["previous"].is_null());
        let mut broken = later;
        broken.trails.company.retries.insert(4, 4);
        assert!(encode(&broken).is_err());
    }

    #[test]
    fn две_квитанции_должны_сохранить_свои_места_после_возврата_к_подготовке() {
        let s = finish(single(&ready(), 2), 2);
        let retry = Retry::capture(&s, 2).unwrap().view(&s, "new").unwrap();
        let second = step(&s, assign(&s, [0, 0, 2, 0, 0], 3));
        let s = finish(second, 3);
        let v = views::archived(&s, 3).unwrap();
        assert_eq!(v["attempt_id"], "3");
        assert_eq!(v["slots"], json!(["", "", "2", "", ""]));
        let prior = &v["previous"];
        assert_eq!(prior["attempt_id"], "2");
        assert_eq!(prior["slots"], retry["slots"]);
        assert_eq!(prior["members"][0]["hero_id"], v["members"][0]["hero_id"]);
        assert_eq!(prior["steps"], "300");
        assert_eq!(prior["won"], true);
        assert_eq!(v["comparable"], false);
        assert!(prior["battle"]["moment"].is_null());
        let mut current = s;
        for n in [2, 3] {
            current
                .trails
                .company
                .moments
                .insert(n, serde_json::to_vec(&(6, 100, None::<u8>, true)).unwrap());
        }
        let current = copy(&current);
        assert_eq!(views::archived(&current, 3).unwrap()["comparable"], true);
        let mut other = finish(single(&current, 1), 4);
        other
            .trails
            .company
            .moments
            .insert(4, other.trails.company.moments[&3].clone());
        assert_eq!(
            views::archived(&copy(&other), 4).unwrap()["comparable"],
            false
        );
    }

    #[test]
    fn сравнение_должно_требовать_известный_одинаковый_мощный_удар() {
        let first = finish(single(&ready(), 2), 2);
        let mut s = finish(single(&first, 2), 3);
        for (old, new, comparable) in [
            (None, None, false),
            (None, Some(true), false),
            (Some(false), Some(true), false),
            (Some(false), Some(false), true),
            (Some(true), Some(true), true),
        ] {
            for (id, version) in [(2, old), (3, new)] {
                let row = match version {
                    Some(flag) => json!([6, 100, null, flag]),
                    None => json!([6, 100, null]),
                };
                s.trails
                    .company
                    .moments
                    .insert(id, serde_json::to_vec(&row).unwrap());
            }
            let saved = copy(&s);
            assert_eq!(saved.trails.company.moments, s.trails.company.moments);
            let report = views::archived(&saved, 3).unwrap();
            assert_eq!(report["battle"]["focused_power"], json!(new));
            assert_eq!(report["previous"]["battle"]["focused_power"], json!(old));
            assert_eq!(report["comparable"], comparable);
        }
    }

    #[test]
    fn возврат_из_архива_должен_сохранить_состав_и_обновить_ключ_цели() {
        let s = ready();
        let key = view(&s, "a").unwrap()["routes"][3]["loot"][0]["goal_key"]
            .as_str()
            .unwrap()
            .to_owned();
        let slots = ["2", "", "", "", ""].map(str::to_owned);
        let s = step(&s, depart(&s, "a", &key, Some(slots)).unwrap());
        let s = finish(single(&s, 3), 2);
        let before = Retry::capture(&s, 2).unwrap().view(&s, "b").unwrap();
        let s = finish(s, 3);
        let retry = Retry::capture(&s, 2).unwrap().view(&s, "c").unwrap();
        assert_eq!(retry["slots"][0], "2");
        assert_ne!(before["goal_key"], retry["goal_key"]);
        assert!(depart(&s, "c", before["goal_key"].as_str().unwrap(), None).is_err());
        let Command::Dispatch(mission, _) =
            depart(&s, "c", retry["goal_key"].as_str().unwrap(), None).unwrap()
        else {
            panic!()
        };
        assert_eq!(mission.departure.goal, s.target_departure(2).unwrap().goal);
    }
    #[test]
    fn снятие_и_примерка_набора_должны_оставить_фокус_исходной_находки() {
        use guild_systems::loadouts::{Plan, Preset};
        let mut s = ready();
        let item = s.last.unwrap().reward.unwrap();
        use guild_systems::inventory::{ItemDef, ItemSpec, Quality};
        let old = s
            .inventory
            .issue(ItemSpec {
                def: ItemDef::Gloves,
                base: 3,
                quality: Quality::Gray,
                property: None,
            })
            .unwrap()
            .id;
        let s = step(&s, Command::Equip(old));
        let view = views::archived(&s, 1).unwrap();
        let find =
            FindRetry::capture(&s, &Retry::capture(&s, 1).unwrap(), 1, FOUNDER, &view).unwrap();
        let bare = step(&s, Command::Unequip(old));
        assert_eq!(FindRetry::stock_focus(None, &bare, Some(old)), Some(old));
        let worn = step(&bare, Command::Equip(item.id));
        let plan = Plan::new(&worn, FOUNDER, Preset::First, Some("Тест")).unwrap();
        let saved = step(&worn, Command::Loadout(Box::new(plan)));
        for (state, fallback) in [(&bare, Some(old)), (&worn, None), (&saved, None)] {
            let focus = FindRetry::stock_focus(Some(&find), state, fallback);
            let page = crate::gear_page::view(state, "v", focus, None).unwrap();
            assert_eq!(page["focus_id"], view["find_id"]);
            find.check(state, FOUNDER, 1).unwrap();
            assert_eq!(state.treasury, s.treasury);
        }
    }
    #[test]
    fn заточка_надетой_должна_вернуть_сравнение_к_исходной_находке() {
        use guild_systems::forge::{self, Action};
        let mut s = ready();
        let item = s.last.unwrap().reward.unwrap();
        let old = s.inventory.issue(item.spec).unwrap().id;
        let s = step(&s, Command::Equip(old));
        let view = views::archived(&s, 1).unwrap();
        let find =
            FindRetry::capture(&s, &Retry::capture(&s, 1).unwrap(), 1, FOUNDER, &view).unwrap();
        let cmd = Command::Forge(Box::new(
            forge::preview(&s.inventory, &s.treasury, s.revision, old, Action::Sharpen).unwrap(),
        ));
        let paid = step(&s, cmd.clone());
        assert!(paid.apply(paid.revision, cmd).is_err());
        let gear = crate::gear_page::view(&paid, "new", find.focus(&paid), None).unwrap();
        assert_eq!(gear["focus_id"], view["find_id"]);
        assert_eq!(gear["find_compare"]["worn_id"], old.get().to_string());
        assert_eq!(gear["find_compare"]["items"][0]["level"], 1);
        assert_eq!(gear["find_compare"]["items"][1]["level"], 0);
        let worn = step(&paid, Command::Equip(item.id));
        assert_eq!(worn.treasury, paid.treasury);
        assert!(find.check(&worn, FOUNDER, 1).is_ok());
    }
    #[test]
    fn находка_должна_вернуть_исходный_строй_после_фоновой_выдачи() {
        let s = finish(single(&single(&ready(), 2), 3), 2);
        let hero = HeroId::new(2).unwrap();
        let v = views::archived(&s, 2).unwrap();
        let r = Retry::capture(&s, 2).unwrap();
        let find = FindRetry::capture(&s, &r, 2, hero, &v).unwrap();
        let after = finish(s, 3);
        assert!(find.check(&after, hero, 2).is_ok());
        assert_eq!(find.view(&after, hero)["slots"], v["slots"]);
        assert!(find.check(&after, hero, 3).is_err());
        assert!(find.check(&after, FOUNDER, 2).is_err());
        let mut changed = find.clone();
        changed.retry.slots.swap(0, 1);
        assert!(changed.check(&after, hero, 2).is_err());
        changed.retry = r.clone();
        changed.retry.key.difficulty += 1;
        assert!(changed.check(&after, hero, 2).is_err());
        changed.retry = r.clone();
        changed.item = after.last.unwrap().reward.unwrap();
        assert!(changed.check(&after, hero, 2).is_err());
        let mut next = single(&after, 2);
        assert!(find.check(&next, hero, 2).is_err());
        r.link(&mut next).unwrap();
        assert_eq!(copy(&next).trails.company.retries[&4], 2);
    }
    #[test]
    fn заточка_должна_сохранить_повтор_без_повторной_оплаты() {
        use crate::session::Page::*;
        use guild_systems::{
            forge::{self, Action},
            inventory::Slot,
        };
        for pair in [Map, Bag, Forge, Forge, Map].windows(2) {
            assert!(pair[0].keeps_preparation(pair[1]));
        }
        assert!(!Bag.keeps_preparation(Home));
        assert!(!Receipt.keeps_preparation(Bag));
        let s = ready();
        let retry = Retry::capture(&s, 1).unwrap();
        let id = s
            .inventory
            .equipped(FOUNDER)
            .unwrap()
            .get(Slot::Blade)
            .unwrap()
            .id();
        let action = Command::Forge(Box::new(
            forge::preview(&s.inventory, &s.treasury, s.revision, id, Action::Sharpen).unwrap(),
        ));
        let paid = step(&s, action.clone());
        assert!(paid.apply(paid.revision, action).is_err());
        let shown = retry.view(&paid, "back").unwrap();
        assert_eq!(shown["slots"][0], "1");
        let mut next = send(&paid, 0, 0, false);
        retry.link(&mut next).unwrap();
        assert_eq!(next.trails.company.retries[&2], 1);
        assert_eq!(next.treasury.balance(), paid.treasury.balance());
    }
    #[test]
    fn три_назначения_должны_сохранить_свои_скорости_и_точки() {
        let mut s = ready();
        for (i, speed) in [Speed::Normal, Speed::Quad, Speed::Double]
            .into_iter()
            .enumerate()
        {
            s = single(&s, i as u64 + 1);
            s = step(
                &s,
                Command::SaveRoom {
                    point: s.active.unwrap(),
                    tick: i as u64 + 1,
                    playback: Playback {
                        speed,
                        paused: i == 0,
                    },
                },
            );
        }
        let mut saved = copy(&s);
        assert_eq!(saved, s);
        for (id, rate) in [(2, 0), (3, 4), (4, 2)] {
            saved.focus_run(id).unwrap();
            assert_eq!(saved.playback().unwrap().rate(), rate);
            assert_eq!(saved.run().unwrap().tick, id - 1);
            assert_eq!(copy(&saved), saved);
        }
    }
    #[test]
    fn обратный_порядок_побед_должен_сохранить_общий_склад_и_последнюю_отправку() {
        let mut s = ready();
        s.sort_rules = Rules {
            automatic: true,
            gray: Rule::Salvage,
            green: Rule::Salvage,
            blue: Rule::Salvage,
        };
        for id in 1..=3 {
            s = single(&s, id);
        }
        let before = s.inventory.last_item_id().get();
        let gold = s.treasury.balance().gold;
        for id in [4, 3, 2] {
            s = finish(s, id);
        }
        assert_eq!(s.latest_attempt(), 4);
        assert_eq!(s.last.unwrap().attempt, 2);
        assert_eq!(s.sort_history.snapshot().attempt, 4);
        assert_eq!(s.sort_history.snapshot().entries.len(), 3);
        assert_eq!(s.inventory.last_item_id().get(), before + 3);
        assert_eq!(s.treasury.wins(), 4);
        assert_eq!(
            s.treasury.balance().gold,
            gold + 3 * CURRENT.reward(s.trails.last_key().unwrap()).unwrap().gold
        );
        assert_eq!(single(&s, 2).latest_attempt(), 5);
    }
    #[test]
    fn два_плюс_один_должны_отклонять_пересечение() {
        let s = ready();
        let pair = step(&s, assign(&s, [1, 0, 3, 0, 0], 0));
        assert!(
            pair.apply(pair.revision, assign(&pair, [3, 0, 2, 0, 0], 3))
                .is_err()
        );
        let both = copy(&single(&pair, 2));
        assert_eq!(both.locks().unwrap().busy().heroes.len(), 3);
        assert_eq!(both.run_ids().len(), 2);
    }
    #[test]
    fn повреждённая_точка_второго_отряда_должна_отклоняться() {
        let mut s = single(&single(&ready(), 1), 2);
        s.trails.company.others.get_mut(&2).unwrap().point.encounter = 0;
        assert!(encode(&s).is_err());
    }
}

#[test]
fn новый_путь_должен_проверять_допуск_на_карте_при_отправке_и_чтении() {
    let mut s = win(send(&start(), 0, 0, false), 30);
    assert_eq!(view(&s, "map").unwrap()["routes"][8]["key"], "");
    s.skills.training = true;
    let map = view(&s, "map").unwrap();
    let row = &map["routes"][8];
    assert_eq!(row["openings"][0]["opening"].as_array().unwrap().len(), 3);
    assert_eq!(row["loot"][0]["percent"], 70);
    let cmd = depart(&s, "map", row["key"].as_str().unwrap(), None).unwrap();
    s.skills.training = false;
    assert!(s.apply(s.revision, cmd).is_err());
    s.skills.training = true;
    let mut active = copy(&send(&s, 6, 0, true));
    assert_eq!(room::open(&active).unwrap().view()["rules_version"], 6);
    active.trails.rules = guild_systems::room::Rules::Scenario;
    assert!(encode(&active).is_err());
    active.trails.rules = guild_systems::room::Rules::Tactics;
    active.skills.training = false;
    assert!(encode(&active).is_err());
}
#[test]
fn вторая_сложность_должна_дать_отдельную_выдачу_после_сбоя() {
    let mut s = win(send(&start(), 0, 0, false), 30);
    s.skills.training = true;
    let s = copy(&win(send(&s, 6, 0, false), 40));
    assert_eq!(
        view(&s, "map").unwrap()["routes"][9]["loot"][0]["percent"],
        65
    );
    let mut s = send(&s, 6, 1, false);
    for _ in 0..2 {
        s = step(&s, report(&s, true, 50));
    }
    let cmd = report(&s, true, 50);
    let next = step(&s, report(&s, true, 50));
    let mut current = s.clone();
    recover_write(&mut current, &next, copy(&s));
    assert_eq!(step(&current, report(&current, true, 50)), next);
    recover_write(&mut current, &next, copy(&next));
    assert!(current.apply(current.revision, cmd).is_err());
    assert_eq!(current.trails.records[&(6, 0)], 120);
    assert_eq!(current.trails.records[&(6, 1)], 150);
}

#[test]
fn все_билеты_обеих_сложностей_должны_совпасть_с_предложениями() {
    let mut s = start();
    s.skills.training = true;
    for (v, split) in guild_systems::drops::atlas_data::PRACTICE
        .into_iter()
        .zip([70, 65])
    {
        let o = offer(&s, "map", v).unwrap();
        let d = o.select(&o.key).unwrap();
        let pool = d.pool().unwrap();
        let tickets = pool
            .entries()
            .iter()
            .flat_map(|(spec, weight)| std::iter::repeat_n(*spec, usize::from(*weight)))
            .collect::<Vec<_>>();
        assert_eq!(tickets.len(), 100);
        for (ticket, spec) in tickets.into_iter().enumerate() {
            assert_eq!(spec, o.loot[usize::from(ticket >= split)].spec);
        }
        s.trails.history.wins.insert(o.grant, 1);
    }
}

mod specialties {
    use super::*;
    use guild_systems::{
        inventory::{ItemDef, ItemSpec, Slot},
        loadouts::{Loadout, Preset},
        skills::{Mode, Secondary},
    };
    fn ready() -> State {
        let mut s = start();
        s.skills.training = true;
        s.skills.schools.nodes[1] = true;
        s.skills.studies[1] = true;
        let id = s
            .inventory
            .issue(ItemSpec {
                def: ItemDef::Gloves,
                base: 3,
                quality: Quality::Green,
                property: None,
            })
            .unwrap()
            .id;
        s.inventory.equip(FOUNDER, id).unwrap();
        let blade = s
            .inventory
            .equipped(FOUNDER)
            .unwrap()
            .get(Slot::Blade)
            .unwrap()
            .id();
        for part in [blade, id] {
            s.inventory.sharpen(part).unwrap();
        }
        let mut set = Loadout::capture("Один", s.inventory.equipped(FOUNDER).unwrap());
        set.selection.secondary = Some(Secondary::Sunder);
        let pair = &mut s.loadouts[0];
        pair.save(Preset::First, set, &s.inventory).unwrap();
        pair.restore_specializations([0, 2, 0]).unwrap();
        pair.activate(Preset::First);
        copy(&s)
    }
    fn settle_all(s: State, rules: u8) -> State {
        use crate::{library::Library, session::Session};
        let root = tempfile::tempdir().unwrap();
        let library = Library::open(root.path()).unwrap();
        library.insert_next("next-1", &s).unwrap();
        library.select("next-1").unwrap();
        let n = s.active.unwrap().attempt;
        for _ in 0..3 {
            let mut session = Session::open(root.path()).unwrap();
            assert_eq!(
                room::open(&session.state).unwrap().view()["rules_version"],
                rules
            );
            assert!((0..6000).any(|_| session.pulse(1).unwrap()["settle"] == true));
            let ack = session.request(json!({"op":"settle"}));
            assert_eq!(ack["page"], "run_ack", "{}", ack["error"]);
            if session.state.active.is_none() {
                break;
            }
        }
        let mut opened = Session::open(root.path()).unwrap();
        let report = opened.request(json!({"op":"report","run_id":n.to_string()}));
        assert_eq!(report["view"]["room"], report["view"]["battle"]["room"]);
        assert_eq!(report["view"]["room"], opened.state.last.unwrap().encounter);
        let end = opened.state;
        assert!(end.active.is_none());
        let archive = views::archived(&end, n).unwrap();
        assert_eq!(archive["battle"]["rules_version"], rules);
        assert_eq!(archive["battle"]["focused_power"], true);
        end
    }

    #[test]
    fn каждая_граница_должна_сохранить_события_и_байты_вплоть_до_повторного_итога() {
        use crate::{library::Library, session::Session};
        let initial = ready();
        let open = || {
            let root = tempfile::tempdir().unwrap();
            let library = Library::open(root.path()).unwrap();
            library.insert_next("next-1", &initial).unwrap();
            library.select("next-1").unwrap();
            let game = Session::open(root.path()).unwrap();
            (root, game)
        };
        let (_live, mut live) = open();
        let (root, mut replay) = open();
        for _ in 0..2 {
            let begin = |game: &mut Session| {
                let map = game.request(json!({"op":"map"}));
                let row = map["view"]["routes"]
                    .as_array()
                    .unwrap()
                    .iter()
                    .find(|r| r["id"] == 0 && r["difficulty"] == 0)
                    .unwrap();
                let result =
                    game.request(json!({"op":"depart","key":row["key"],"background":true}));
                assert_eq!(result["ok"], true);
                game.state.active.unwrap().attempt
            };
            let id = begin(&mut live);
            assert_eq!(begin(&mut replay), id);
            let before = live.state.treasury.wins();
            let mut events = 0;
            for room in 1..=3 {
                replay = Session::open(root.path()).unwrap();
                assert!(live.state == replay.state);
                assert_eq!(replay.state.active.unwrap().encounter, room);
                let observe = json!({"op":"observe","run_id":id.to_string()});
                let a = live.request(observe.clone());
                let b = replay.request(observe);
                assert_eq!(a["view"]["rules_version"], 7);
                assert!(a["view"] == b["view"]);
                assert!((0..6000).any(|_| {
                    let a = live.pulse(1).unwrap();
                    let b = replay.pulse(1).unwrap();
                    assert!(a == b);
                    events += a["events"].as_array().unwrap().len();
                    a["settle"] == true
                }));
                for (session, key) in [(&mut live, &a["key"]), (&mut replay, &b["key"])] {
                    assert_eq!(session.request(json!({"op":"settle"}))["page"], "run_ack");
                    assert_eq!(
                        session.request(json!({"op":"finish","key":key}))["ok"],
                        true
                    );
                }
                assert!(encode(&live.state).unwrap() == encode(&replay.state).unwrap());
            }
            assert!(events > 0);
            assert_eq!(live.state.treasury.wins(), before + 1);
            replay = Session::open(root.path()).unwrap();
            assert!(live.state == replay.state);
            assert!(
                views::archived(&live.state, id).unwrap()
                    == views::archived(&replay.state, id).unwrap()
            );
            assert_eq!(live.request(json!({"op":"home"}))["ok"], true);
        }
    }

    #[test]
    fn последняя_запись_должна_принимать_тактические_версии_при_перезапуске() {
        let end = settle_all(send(&ready(), 0, 0, false), 7);
        assert!(end.last.unwrap().reward.is_some());
        settle_all(send(&start(), 0, 0, false), 6);
        settle_all(super::support::ready(), 8);
    }

    #[test]
    fn поражение_со_специализацией_должно_сохраняться_при_перезапуске() {
        let s = win(send(&ready(), 0, 0, false), 100);
        let mut s = win(send(&s, 6, 0, false), 80);
        use guild_systems::inventory::Inventory;
        let old = Inventory::migrate(FOUNDER, (1, 3), [(50, 1)]).unwrap();
        let id = old.last_item_id();
        let mut stock = s.inventory.storage().to_vec();
        stock.extend_from_slice(old.storage());
        s.inventory =
            Inventory::restore(id, s.inventory.heroes().map(|(h, e)| (h, e.clone())), stock)
                .unwrap();
        s.inventory.equip(FOUNDER, id).unwrap();
        s.inventory.sharpen(id).unwrap();
        let mut set = Loadout::capture("Один", s.inventory.equipped(FOUNDER).unwrap());
        set.selection.secondary = Some(Secondary::Sunder);
        s.loadouts[0]
            .save(Preset::First, set, &s.inventory)
            .unwrap();
        s.loadouts[0].restore_specializations([0, 2, 0]).unwrap();
        s.loadouts[0].activate(Preset::First);
        let end = settle_all(send(&s, 6, 1, false), 7);
        assert!(end.last.unwrap().reward.is_none());
    }

    #[test]
    fn назначение_должно_сохранить_выбор_и_версию_при_переходе() {
        let s = copy(&send(&ready(), 0, 0, false));
        room::check_start(&s).unwrap();
        assert_eq!(room::open(&s).unwrap().view()["rules_version"], 7);
        let next = copy(&step(&s, report(&s, true, 30)));
        assert_eq!(room::open(&next).unwrap().view()["rules_version"], 7);
        let mut current = s.clone();
        recover_write(&mut current, &next, copy(&s));
        assert_eq!(current, s);
        recover_write(&mut current, &next, copy(&next));
        assert!(
            current
                .apply(current.revision, report(&s, true, 30))
                .is_err()
        );
        assert_eq!(current.loadouts[0].specialization_ids(), [1, 2, 0]);
    }
    #[test]
    fn неподходящий_выбор_не_должен_подменять_сохранённый_план() {
        let mut s = send(&ready(), 0, 0, false);
        s.trails.company.specializations.get_mut(&1).unwrap()[0].1 = Mode::Rescue;
        assert!(encode(&s).is_err());
    }
    #[test]
    fn без_нужной_вещи_должна_остаться_шестая_версия() {
        let mut s = ready();
        let id = s
            .inventory
            .equipped(FOUNDER)
            .unwrap()
            .get(Slot::Gloves)
            .unwrap()
            .id();
        s.inventory.unequip(FOUNDER, id).unwrap();
        let saved = copy(&send(&s, 0, 0, false));
        assert_eq!(room::open(&saved).unwrap().view()["rules_version"], 6);
    }

    #[test]
    fn просроченный_выбор_должен_допускать_новый_просмотр_без_списания() {
        use crate::company::specialties;
        let mut s = ready();
        let view = specialties::view(&s, FOUNDER, "old").unwrap();
        let key = view[0]["choices"][0]["key"].as_str().unwrap();
        let (plan, _, _) = specialties::preview(&s, FOUNDER, "old", key).unwrap();
        s.revision += 1;
        assert!(s.apply(s.revision, Command::Skill(Box::new(plan))).is_err());
        let next = specialties::view(&s, FOUNDER, "fresh").unwrap();
        let new_key = next[0]["choices"][0]["key"].as_str().unwrap();
        assert_ne!(key, new_key);
        assert!(specialties::preview(&s, FOUNDER, "fresh", new_key).is_ok());
    }
    #[test]
    fn подтверждение_кузницы_должно_сработать_один_раз() {
        use crate::company::specialties;
        let s = ready();
        let view = specialties::view(&s, FOUNDER, "forge").unwrap();
        let key = view[0]["choices"][0]["key"].as_str().unwrap();
        let (plan, _, _) = specialties::preview(&s, FOUNDER, "forge", key).unwrap();
        assert!(specialties::preview(&s, FOUNDER, "next", key).is_err());
        let cmd = Command::Skill(Box::new(plan));
        let saved = copy(&step(&s, cmd.clone()));
        assert_eq!(saved.loadouts[0].specialization_ids(), [0; 3]);
        assert!(saved.apply(saved.revision, cmd).is_err());
    }
}

mod support {
    use super::*;
    pub(super) fn ready() -> State {
        let mut s = start();
        s.skills.training = true;
        s.skills.support.infirmary = true;
        s.loadouts[0].set_selection(guild_systems::skills::Selection::from_ids([5, 0, 0]).unwrap());
        copy(&send(&s, 0, 0, false))
    }
    fn result(s: &State, won: bool, received: u32) -> Command {
        let mut c = report(s, won, 30);
        if let Command::TeamReport { healing, .. } = &mut c {
            healing[0] = [5, received, 1, 1];
        }
        c
    }
    #[test]
    fn зачёт_должен_пережить_чтение_между_залами_без_повтора() {
        let s = ready();
        assert_eq!(room::open(&s).unwrap().view()["rules_version"], 8);
        let next = copy(&step(&s, result(&s, true, 5)));
        let cmd = result(&next, false, 5);
        let end = copy(&step(&next, cmd.clone()));
        assert_eq!(end.skills.support.healing(FOUNDER).counts(), [10, 10, 2, 2]);
        assert_eq!(
            views::receipt(&end).unwrap()["members"][0]["healing"]["given"],
            "10"
        );
        assert!(end.apply(end.revision, cmd).is_err());
    }
    #[test]
    fn несовпадение_сумм_не_должно_изменить_профиль() {
        let s = ready();
        assert!(s.apply(s.revision, result(&s, true, 4)).is_err());
        assert_eq!(copy(&s), s);
    }
}

mod crossfire {
    use super::*;
    fn ready() -> State {
        let s = win(send(&start(), 0, 0, false), 30);
        win(send(&s, 1, 0, false), 30)
    }
    #[test]
    fn прогноз_должен_совпасть_с_доступом_и_версией_назначения() {
        let closed = view(&start(), "p").unwrap();
        assert_eq!(closed["routes"][10]["key"], "");
        let s = ready();
        let map = view(&s, "p").unwrap();
        let row = &map["routes"][10];
        assert_eq!(row["condition"], "crossfire");
        assert_eq!(row["grant_version"], 4);
        let opening = &row["openings"][0]["opening"];
        assert_eq!(opening[0]["risk"]["back"], 3);
        assert_eq!(opening[2]["risk"]["heavy"], 5);
        let mut active = copy(&send(&s, 7, 0, false));
        assert_eq!(room::open(&active).unwrap().view()["rules_version"], 6);
        active.trails.rules = guild_systems::room::Rules::Scenario;
        assert!(active.validate().is_err());
    }
    #[test]
    fn отказ_должен_сохранить_позицию_и_единственную_выдачу() {
        let mut s = send(&ready(), 7, 0, true);
        for _ in 0..2 {
            s = step(&s, report(&s, true, 30));
        }
        let cmd = report(&s, true, 30);
        let draft = step(&s, cmd.clone());
        let before = copy(&s);
        recover_write(&mut s, &draft, before);
        let saved = copy(&step(&s, cmd.clone()));
        assert_eq!(saved, draft);
        assert_eq!(saved.trails.completed(7, 0), Some(1));
        assert!(saved.apply(saved.revision, cmd).is_err());
    }
}

#[test]
fn смена_свойства_должна_пережить_потерю_ответа_с_одним_списанием() {
    use crate::{session::workshop::pay, smith::workshop};
    use guild_systems::{
        forge::workshop::Workshop,
        inventory::{ItemDef, ItemSpec},
    };
    let mut s = win(send(&start(), 0, 0, false), 30);
    s.trails.company.workshop = Workshop {
        alloy: 6,
        plan_escort: true,
        plan_mining: true,
    };
    let issued = s
        .inventory
        .issue(ItemSpec {
            def: ItemDef::Blade,
            quality: Quality::Blue,
            base: 8,
            property: Some(Property::Group(3)),
        })
        .unwrap();
    let id = issued.id;
    s.inventory.set_pinned(id, true).unwrap();
    s.inventory.sharpen(id).unwrap();
    let mut v = json!({});
    workshop::attach(&mut v, &s, s.trails.company.workshop, FOUNDER, id, "a");
    let (review, _) = workshop::preview(
        &s,
        s.trails.company.workshop,
        FOUNDER,
        id,
        "a",
        v["reforge"]["key"].as_str().unwrap(),
    )
    .unwrap();
    let next = pay(copy(&s), review).unwrap();
    let before = copy(&s);
    recover_write(&mut s, &next, before.clone());
    assert_eq!(s, before);
    recover_write(&mut s, &next, copy(&next));
    assert!(pay(s.clone(), review).is_err());
    let blade = s.inventory.item(id).unwrap();
    assert_eq!(blade.issued(), issued);
    assert_eq!(blade.effective_property(), Some(Property::Shield(4)));
    assert!(blade.pinned() && blade.level() == 1);
    assert_eq!(s.trails.company.workshop.alloy, 3);
    s.trails.company.workshop.plan_escort = false;
    assert!(encode(&s).is_err());
}

mod decisions {
    use super::*;
    use crate::{arena::DecisionFacts, wire::decisions::record};
    fn lost(s: &State) -> State {
        let s = send(s, 0, 0, false);
        step(&s, report(&s, false, 120))
    }
    #[test]
    fn сравнение_должно_сохранить_личные_основания_предыдущего_итога() {
        let mut s = lost(&start());
        let f = DecisionFacts {
            simultaneous_loss: 4,
            hp_dealt: 13,
            ..Default::default()
        };
        record(&mut s, 1, &[f]).unwrap();
        let second = copy(&lost(&s));
        let v = views::archived(&second, 2).unwrap();
        assert_eq!(v["previous"]["members"][0]["facts"]["hp_dealt"], 13);
        assert_eq!(
            v["previous"]["members"][0]["decision_hints"],
            json!(["guard_victim"])
        );
        assert_eq!(v["members"][0]["leading_threats"], json!(["pressure"]));
        assert!(v["members"][0]["facts"].is_null());
        assert_eq!(v["members"][0]["decision_hints"], json!([]));
        assert!(views::archived(&second, 1).unwrap()["previous"].is_null());
    }
    #[test]
    fn неподтверждённая_потеря_не_должна_создать_совет() {
        let mut s = lost(&start());
        assert!(
            record(
                &mut s,
                1,
                &[DecisionFacts {
                    rear_loss: 1,
                    ..Default::default()
                }]
            )
            .is_err()
        );
        assert_eq!(copy(&s), s);
    }
    #[test]
    fn одна_выдача_должна_сохранить_один_итог_на_трёх_темпах() {
        let mut expected = None;
        for speed in [1u8, 2, 4] {
            let mut s = send(&start(), 0, 0, false);
            s.trails.playback.as_mut().unwrap().speed = speed.try_into().unwrap();
            let mut end = win(s, 60);
            let facts = DecisionFacts {
                hp_dealt: 9,
                shield_removed: 4,
                ..Default::default()
            };
            record(&mut end, 1, &[facts]).unwrap();
            let saved = copy(&end);
            let current = (
                saved.last,
                saved.treasury,
                saved.progress,
                views::receipt(&saved).unwrap(),
            );
            assert_eq!(expected.get_or_insert(current.clone()), &current);
        }
    }
}

mod research {
    use super::*;
    use crate::session::focus;
    use guild_systems::{
        skills::{Plan, focus::Research},
        treasury::Amount,
    };

    #[test]
    fn выбор_должен_пережить_потерю_ответа_и_сниматься_только_после_покупки() {
        let mut s = win(send(&start(), 0, 0, false), 30);
        let before = copy(&s);
        let next = focus::pin(s.clone(), "training").unwrap().unwrap();
        recover_write(&mut s, &next, before);
        assert!(s.trails.company.focus.is_none());
        recover_write(&mut s, &next, copy(&next));
        assert_eq!(s.trails.company.focus, Some(Research::Training));
        assert!(focus::pin(s.clone(), "training").unwrap().is_none());
        let plan = Plan::new(&s, &s.skills, FOUNDER, Research::Training.action()).unwrap();
        let cmd = Command::Skill(Box::new(plan));
        let bought = copy(&step(&s, cmd.clone()));
        assert!(bought.skills.training && bought.trails.company.focus.is_none());
        assert!(bought.apply(bought.revision, cmd).is_err());
    }
    #[test]
    fn просмотр_должен_пересчитать_нехватку_после_расхода() {
        let mut s = focus::pin(win(send(&start(), 0, 0, false), 30), "training")
            .unwrap()
            .unwrap();
        let mut v = serde_json::json!({});
        focus::attach(&s, FOUNDER, "p", &mut v).unwrap();
        assert_eq!(v["focus"]["funded"], true);
        assert!(!v["focus"]["key"].as_str().unwrap().is_empty());
        s.treasury = s.treasury.pay(Amount { gold: 3, metal: 2 }).unwrap();
        focus::attach(&copy(&s), FOUNDER, "", &mut v).unwrap();
        assert_eq!(
            Research::Training.status(&s).missing,
            Amount { gold: 3, metal: 2 }
        );
        assert_eq!(v["focus"]["funded"], false);
        assert!(v["focus"]["key"].as_str().unwrap_or("").is_empty());
    }
}

mod approaches {
    use super::*;
    pub(super) fn ready() -> State {
        let mut s = start();
        for r in [0, 1, 7, 4] {
            s = win(send(&s, r, 0, false), 30);
        }
        copy(&s)
    }
    #[test]
    fn оба_пути_должны_требовать_две_прежние_победы() {
        let first = win(send(&start(), 0, 0, false), 30);
        let s = win(send(&first, 1, 0, false), 30);
        for r in [4, 7] {
            let one = win(send(&s, r, 0, false), 30);
            for route in [8, 9] {
                assert!(!one.trails.unlocked(route, 0));
                assert_eq!(
                    view(&one, "p").unwrap()["routes"][route as usize + 3]["key"],
                    ""
                );
            }
        }
    }
    #[test]
    fn оба_варианта_должны_закрепить_версию_условия_и_одну_выдачу() {
        let s = ready();
        let map = view(&s, "p").unwrap();
        for (r, condition) in [(8, "water"), (9, "workshop")] {
            let row = &map["routes"][r as usize + 3];
            assert_eq!(row["location_id"], 14);
            assert_eq!(row["condition"], condition);
            assert_eq!(row["grant_version"], 5);
            assert_eq!(row["openings"][0]["opening"][2]["risk"]["front"], 5);
            assert_eq!(row["loot"].as_array().unwrap().len(), 2);
            assert!(
                row["loot"]
                    .as_array()
                    .unwrap()
                    .iter()
                    .all(|l| l["percent"] == 50)
            );
            let mut active = copy(&send(&s, r, 0, true));
            let key = active.trails.history.started.unwrap();
            assert_eq!(
                room::open(&active)
                    .unwrap()
                    .checkpoint()
                    .scenario()
                    .unwrap()
                    .key(),
                key
            );
            assert_eq!(key.version, 5);
            let mut bad = active.clone();
            bad.trails.rules = guild_systems::room::Rules::Scenario;
            assert!(encode(&bad).is_err());
            for _ in 0..2 {
                active = step(&active, report(&active, true, 30));
            }
            let cmd = report(&active, true, 30);
            let next = step(&active, cmd.clone());
            let before = copy(&active);
            recover_write(&mut active, &next, before.clone());
            assert_eq!(active, before);
            recover_write(&mut active, &next, copy(&next));
            assert_eq!(active.trails.last_key(), Some(key));
            assert_eq!(
                active.treasury.balance().gold,
                s.treasury.balance().gold + 12
            );
            assert_eq!(
                active.progress.total_experience(),
                s.progress.total_experience() + 65
            );
            assert!(active.last.unwrap().reward.is_some());
            assert!(guild_systems::skills::study_open(&active));
            assert!(active.apply(active.revision, cmd).is_err());
        }
    }
}

#[test]
fn сравнение_должно_сохранить_ключ_и_профиль_карты() {
    let s = start();
    let before = encode(&s).unwrap();
    let map = view(&s, "p").unwrap();
    assert_eq!(map["compare_enabled"], true);
    let key = map["routes"][0]["key"].as_str().unwrap();
    let id = FOUNDER.get().to_string();
    let mut slots: [String; 5] = Default::default();
    slots[0] = id.clone();
    assert!(compare(&s, "q", key, slots.clone(), &id, 1, None).is_err());
    let row = compare(&s, "p", key, slots.clone(), &id, 1, None).unwrap();
    assert_eq!(row["sets"].as_array().unwrap().len(), 2);
    assert_eq!(before, encode(&s).unwrap());
    assert!(depart(&s, "p", key, Some(slots)).is_ok());
}

mod volley_order;
mod volley {
    use super::*;
    fn ready() -> State {
        let s = win(send(&start(), 0, 0, false), 30);
        win(send(&s, 1, 0, false), 30)
    }
    #[test]
    fn архив_должен_сохранить_прогноз_и_контакты_именно_последнего_зала() {
        let s = ready();
        let map = view(&s, "p").unwrap();
        let forecast = &map["routes"][2]["openings"][0]["opening"][1]["remaining"];
        assert_eq!(forecast.as_array().unwrap().len(), 5);
        let first = send(&s, 2, 0, false);
        let active = step(&first, report(&first, true, 30));
        let mut point = active.clone();
        point
            .trails
            .company
            .runs
            .get_mut(&active.active.unwrap().attempt)
            .unwrap()
            .tick = 17;
        let arena = room::open(&point).unwrap();
        let n = active.active.unwrap().attempt;
        let v = crate::wire::volley::snapshot(&active, &arena, 2)
            .unwrap()
            .unwrap();
        let mut end = step(&active, report(&active, false, 50));
        assert!(
            views::receipt(&end).unwrap()["battle"]
                .get("opening")
                .is_none()
        );
        crate::wire::volley::record(&mut end, n, v).unwrap();
        let next = send(&copy(&end), 2, 0, false);
        let saved = copy(&step(&next, report(&next, false, 30)));
        let old = views::archived(&saved, n).unwrap();
        assert_eq!(old["battle"]["opening"]["remaining"], *forecast);
        assert_eq!(old["battle"]["volley_hits"], json!(arena.volley_hits()));
        assert_eq!(
            old["battle"]["volley_remaining"],
            json!(arena.volley_remaining().unwrap())
        );
        assert_eq!(
            old["members"][0]["actor_id"],
            arena.volley_hits()[0].actor_id
        );
    }
}

mod ordered {
    use super::*;
    use guild_systems::{drops::atlas_data::RETINUE, ids::HeroId, roster::company::Change};

    fn base() -> State {
        let mut s = start();
        for r in [0, 1, 2] {
            s = win(send(&s, r, 0, false), 30);
        }
        copy(&s)
    }

    fn team(s: &State) -> Command {
        let mut cmd = report(s, true, 100);
        let Command::TeamReport {
            reports,
            threats,
            healing,
            school_uses,
            ..
        } = &mut cmd
        else {
            unreachable!()
        };
        healing[0] = [5, 3, 1, 1];
        for i in [2, 3] {
            reports.push((HeroId::new(i).unwrap(), reports[0].1));
            threats.push(threats[0].clone());
            healing.push([0, if i == 2 { 2 } else { 0 }, 0, 0]);
            school_uses.push([0; 2]);
        }
        cmd
    }

    // Снимок после переноса без архива. Отчёты расчётные, контакты из точки зала.
    fn triple() -> (usize, State) {
        // Проверка предельного размера сохраняет все 14 контактов старого назначения.
        assignment(false)
    }

    fn assignment(focused: bool) -> (usize, State) {
        let mut s = base();
        s.trails.company.previous.clear();
        s.skills.training = true;
        s.skills.support.infirmary = true;
        s.loadouts[0].set_selection(guild_systems::skills::Selection::from_ids([5, 0, 0]).unwrap());
        for i in [2, 3] {
            s = step(&s, Command::Company(Change::Join(HeroId::new(i).unwrap())));
        }
        let key = offer(&s, "p", RETINUE).unwrap().key;
        let slots = ["1", "2", "3", "", ""].map(String::from);
        let mut a = step(&s, depart(&s, "p", &key, Some(slots)).unwrap());
        let n = a.active.unwrap().attempt;
        assert!(a.run().unwrap().focused_power);
        if !focused {
            a.trails.company.runs.get_mut(&n).unwrap().focused_power = false;
        }
        let start = encode(&a).unwrap().len();
        for _ in 0..2 {
            a = step(&a, team(&a));
        }
        a.trails.company.runs.get_mut(&n).unwrap().tick = 24;

        (start, a)
    }
    #[test]
    fn новый_залп_должен_сохранить_по_одной_цели_на_участника() {
        let (_, mut a) = assignment(true);
        let n = a.active.unwrap().attempt;
        a.trails.company.runs.get_mut(&n).unwrap().tick = 25;
        let arena = room::open(&copy(&a)).unwrap();
        assert_eq!(arena.volley_hits().len(), 3);
        let v = crate::wire::volley::snapshot(&a, &arena, 3)
            .unwrap()
            .unwrap();
        let mut end = step(&a, team(&a));
        crate::wire::volley::record(&mut end, n, v).unwrap();
        let receipt = views::archived(&copy(&end), n).unwrap();
        assert_eq!(receipt["battle"]["volley_hits"], json!(arena.volley_hits()));
        assert_eq!(
            receipt["battle"]["volley_remaining"],
            json!(arena.volley_remaining().unwrap())
        );
    }
    fn finish(a: &State) -> State {
        let n = a.active.unwrap().attempt;
        let arena = room::open(a).unwrap();
        assert_eq!(
            arena.volley_hits().len(),
            // До третьего контакта одна из пяти целей уже выбыла.
            if a.run().unwrap().tick == 24 { 10 } else { 14 }
        );
        let v = crate::wire::volley::snapshot(a, &arena, 3)
            .unwrap()
            .unwrap();
        let mut end = step(a, team(a));
        crate::wire::volley::record(&mut end, n, v).unwrap();
        let hit = crate::arena::Moment {
            hero_id: "1".into(),
            tick: 49,
            action_id: 12,
            actor_id: 1,
            victim_id: 0,
            attack: "counter".into(),
            threat: Some("pressure".into()),
            damage: 2,
            blocked: 1,
            hp: 28,
            shield_loss: 0,
            shield: 0,
        };
        end.trails
            .company
            .moments
            .insert(n, serde_json::to_vec(&(8, 100, hit)).unwrap());
        let mut facts = [crate::arena::DecisionFacts {
            hp_dealt: 35,
            shield_removed: 2,
            shield_contacts: Some(1),
            ..Default::default()
        }; 3];
        facts[0].best_heal = Some(crate::arena::BestHeal {
            tick: 88,
            action_id: 13,
            primary: crate::arena::HealTarget {
                hero_id: FOUNDER,
                restored: 3,
            },
            extra: Some(crate::arena::HealTarget {
                hero_id: HeroId::new(2).unwrap(),
                restored: 2,
            }),
        });
        facts[1].shield_break = Some(crate::arena::ShieldBreak {
            tick: 41,
            action_id: 11,
            victim_id: 2,
            hp: 0,
        });
        crate::wire::decisions::record(&mut end, n, &facts).unwrap();
        end
    }

    #[test]
    fn причина_должна_остаться_у_автора_и_не_восстанавливаться_по_текущему_набору() {
        let (_, a) = triple();
        let mut s = finish(&a);
        let n = s.last.unwrap().attempt;
        let mut facts = crate::wire::decisions::read(&s, n).unwrap();
        s.trails.company.decisions.remove(&n);
        facts[0].secondary = Some(crate::arena::Secondary::Sweep);
        facts[0].reserve = Some(crate::arena::Secondary::BraceHit);
        s.trails.company.last_team.as_mut().unwrap().1[0].useful[3] = 1;
        crate::wire::decisions::record(&mut s, n, &facts).unwrap();
        let view = views::archived(&copy(&s), n).unwrap();
        assert_eq!(
            view["members"][0]["mastery_reason"]["brace_hit"],
            "reserve_spent"
        );
        assert!(view["members"][1]["mastery_reason"]["brace_hit"].is_null());
        s.trails.company.decisions.remove(&n);
        assert!(
            views::archived(&copy(&s), n).unwrap()["members"][0]
                .get("mastery_reason")
                .is_none()
        );
    }
    #[test]
    fn остаток_залпа_должен_зависеть_от_факта_в_точке_без_подстановки_прогноза() {
        let (_, mut a) = triple();
        let n = a.active.unwrap().attempt;
        assert!(room::open(&a).unwrap().volley_remaining().is_none());
        assert!(
            views::archived(&copy(&finish(&a)), n).unwrap()["battle"]
                .get("volley_remaining")
                .is_none()
        );
        a.trails.company.runs.get_mut(&n).unwrap().tick = 25;
        let arena = room::open(&a).unwrap();
        let mut end = copy(&finish(&a));
        let before = views::archived(&end, n).unwrap();
        assert_eq!(
            before["battle"]["volley_remaining"],
            json!(arena.volley_remaining().unwrap())
        );
        let mut v: serde_json::Value =
            serde_json::from_slice(&end.trails.company.volleys[&n]).unwrap();
        v.as_object_mut().unwrap().remove("after");
        end.trails
            .company
            .volleys
            .insert(n, serde_json::to_vec(&v).unwrap());
        let old = views::archived(&copy(&end), n).unwrap();
        assert!(old["battle"].get("volley_remaining").is_none());
        assert_eq!(old["battle"]["opening"], before["battle"]["opening"]);
    }

    #[test]
    fn момент_должен_сохранить_жертву_и_отдельного_автора_снятия_щита() {
        let (_, a) = triple();
        let mut end = copy(&finish(&a));
        let n = end.last.unwrap().attempt;
        let v = views::archived(&end, n).unwrap();
        assert_eq!(v["battle"]["moment"]["hero_id"], "1");
        assert_eq!(v["battle"]["ticks"], 100);
        assert_eq!(v["members"][1]["facts"]["shield_break"]["hp"], 0);
        let mut facts = crate::wire::decisions::read(&end, n).unwrap();
        end.trails.company.decisions.remove(&n);
        facts[0].shield_break = facts[1].shield_break;
        assert!(crate::wire::decisions::record(&mut end, n, &facts).is_err());
        facts[0].shield_break = None;
        facts[1].shield_break.as_mut().unwrap().tick = 100;
        assert!(crate::wire::decisions::record(&mut end, n, &facts).is_err());
        let mut row: serde_json::Value =
            serde_json::from_slice(&end.trails.company.moments[&n]).unwrap();
        for (field, val) in [
            ("tick", serde_json::json!(100)),
            ("hero_id", serde_json::json!("2")),
        ] {
            let saved = row[2][field].take();
            row[2][field] = val;
            end.trails
                .company
                .moments
                .insert(n, serde_json::to_vec(&row).unwrap());
            assert!(encode(&end).is_err());
            row[2][field] = saved;
        }
    }

    #[test]
    fn действие_должно_сохранить_обоих_получателей_из_своего_зала() {
        let (_, a) = triple();
        let mut end = copy(&finish(&a));
        let n = end.last.unwrap().attempt;
        let v = views::archived(&end, n).unwrap();
        let heal = &v["members"][0]["facts"]["best_heal"];
        assert_eq!(heal["primary"]["hero_id"], "1");
        assert_eq!(heal["extra"]["hero_id"], "2");
        // По одному применению в каждом из трёх залов, включая действие на две цели.
        assert_eq!(v["members"][0]["healing"]["mastery"], "3");
        assert_eq!(v["members"][1]["healing"]["mastery"], "0");
        let mut facts = crate::wire::decisions::read(&end, n).unwrap();
        end.trails.company.decisions.remove(&n);
        facts[0].best_heal.as_mut().unwrap().tick = 100;
        assert!(crate::wire::decisions::record(&mut end, n, &facts).is_err());
        let h = facts[0].best_heal.as_mut().unwrap();
        h.tick = 88;
        h.extra.as_mut().unwrap().hero_id = HeroId::new(3).unwrap();
        assert!(crate::wire::decisions::record(&mut end, n, &facts).is_err());
    }
    #[test]
    fn ответ_тылового_героя_должен_сохранить_своё_место_и_план_отменённого_обхода() {
        let (_, a) = triple();
        let mut end = finish(&a);
        let n = end.last.unwrap().attempt;
        let mut rows = crate::wire::decisions::read(&end, n).unwrap();
        end.trails.company.decisions.remove(&n);
        let hit = crate::arena::RearReply {
            actor_id: 1,
            action_id: 16,
            by_action_id: 17,
            tick: 98,
            contact_tick: 103,
            damage: 5,
            hp: 0,
            rear_loss: 0,
        };
        rows[0].rear_reply = Some(hit);
        assert!(crate::wire::decisions::record(&mut end, n, &rows).is_err());
        rows[0].rear_reply = None;
        rows[2].rear_reply = Some(hit);
        crate::wire::decisions::record(&mut end, n, &rows).unwrap();
        let v = views::archived(&copy(&end), n).unwrap();
        assert_eq!(v["members"][2]["hero_id"], v["slots"][2]);
        assert_eq!(v["members"][2]["facts"]["rear_reply"]["contact_tick"], 103);
        assert!(v["members"][0]["facts"].get("rear_reply").is_none());
    }
    #[test]
    fn потеря_от_обхода_должна_входить_в_пределы_зала_и_общую_потерю_героя() {
        let (_, a) = triple();
        let mut end = finish(&a);
        let n = end.last.unwrap().attempt;
        let mut rows = crate::wire::decisions::read(&end, n).unwrap();
        end.trails.company.decisions.remove(&n);
        let t = &mut end.trails.company.threats[2];
        t.pressure.hp_loss -= 6;
        t.flank.contacts = 2;
        t.flank.hp_loss = 6;
        rows[2].rear_loss = 6;
        rows[2].rear_reply = Some(crate::arena::RearReply {
            actor_id: 1,
            action_id: 16,
            by_action_id: 17,
            tick: 94,
            contact_tick: 100,
            damage: 5,
            hp: 1,
            rear_loss: 3,
        });
        assert!(crate::wire::decisions::record(&mut end, n, &rows).is_err());
        rows[2].rear_reply.as_mut().unwrap().contact_tick = 99;
        crate::wire::decisions::record(&mut end, n, &rows).unwrap();
        let saved = copy(&end);
        let f = crate::wire::decisions::read(&saved, n).unwrap()[2];
        assert_eq!((f.rear_loss, f.rear_reply.unwrap().rear_loss), (6, 3));
    }

    #[test]
    fn срыв_должен_учесть_автора_и_другую_цель_после_переноса() {
        let (_, a) = triple();
        let mut end = finish(&a);
        let n = end.last.unwrap().attempt;
        let mut rows = crate::wire::decisions::read(&end, n).unwrap();
        let c = &mut end.trails.company;
        c.decisions.remove(&n);
        c.last_team.as_mut().unwrap().1[2].interrupted = 1;
        c.threats[1].heavy.interrupted = 1;
        rows[2].heavy_stagger=Some(serde_json::from_value(json!({"tick":95,"contact_tick":104,"action_id":16,"by_action_id":17,"by_attack":"brace_hit"})).unwrap());
        crate::wire::decisions::record(&mut end, n, &rows).unwrap();
        let v = views::archived(&copy(&end), n).unwrap();
        assert_eq!(
            v["members"][2]["facts"]["heavy_stagger"]["contact_tick"],
            104
        );
        assert!(v["members"][1]["facts"]["heavy_stagger"].is_null());
        end.trails.company.decisions.remove(&n);
        rows[2].heavy_stagger.as_mut().unwrap().tick = 100;
        assert!(crate::wire::decisions::record(&mut end, n, &rows).is_err());
    }
    #[test]
    fn прежний_итог_не_должен_подменять_пропуск_измеренным_нулём() {
        let (_, a) = triple();
        let mut end = finish(&a);
        let n = end.last.unwrap().attempt;
        end.trails.company.decisions.remove(&n);
        end.trails.company.moments.remove(&n);
        let mut rows = [crate::arena::DecisionFacts::default(); 3];
        rows[1].shield_contacts = Some(0);
        crate::wire::decisions::record(&mut end, n, &rows).unwrap();
        let v = views::archived(&copy(&end), n).unwrap();
        let facts = &v["members"][0]["facts"];
        assert!(facts.get("shield_contacts").is_none());
        assert!(facts.get("shield_break").is_none());
        assert!(facts.get("best_heal").is_none());
        assert_eq!(v["members"][1]["facts"]["shield_contacts"], 0);
        assert!(v["battle"].get("moment").is_none());
    }
    fn guarded(a: &State) -> State {
        use crate::arena::{BestGuard, Recipient, Secondary};
        let mut end = finish(a);
        let n = end.last.unwrap().attempt;
        let mut rows = crate::wire::decisions::read(&end, n).unwrap();
        let c = &mut end.trails.company;
        c.decisions.remove(&n);
        let reports = &mut c.last_team.as_mut().unwrap().1;
        reports[0].blocked = 4;
        reports[0].brace_blocked = 2;
        c.threats[0].pressure.blocked = 4;
        reports[2].interrupted = 1;
        c.threats[1].heavy.interrupted = 1;
        rows[2].heavy_stagger=Some(serde_json::from_value(json!({"victim_id":"2","tick":95,"contact_tick":104,"action_id":16,"by_action_id":17,"by_attack":"brace_hit"})).unwrap());
        for (i, by_attack) in [(1, Secondary::Cover), (2, Secondary::BraceHit)] {
            rows[i].secondary = Some(by_attack);
            rows[i].best_guard = Some(BestGuard {
                tick: 98,
                action_id: 19,
                by_action_id: 15 + i as u64,
                by_attack,
                victim_id: Recipient(FOUNDER),
                absorbed: 2,
                blocked: 4,
                hp_loss: 1,
            });
        }
        crate::wire::decisions::record(&mut end, n, &rows).unwrap();
        end
    }

    #[test]
    fn отчёт_должен_проверять_общего_получателя_двух_защит_без_удвоения() {
        let mut end = copy(&guarded(&triple().1));
        let n = end.last.unwrap().attempt;
        let v = views::archived(&end, n).unwrap();
        assert_eq!(v["members"][2]["facts"]["heavy_stagger"]["victim_id"], "2");
        assert_eq!(v["members"][1]["facts"]["best_guard"]["victim_id"], "1");
        assert_eq!(v["members"][0]["blocked"], 4);
        let rows = crate::wire::decisions::read(&end, n).unwrap();
        end.trails.company.decisions.remove(&n);
        for id in [1, 3, 4] {
            let mut bad = rows.clone();
            bad[2].heavy_stagger.as_mut().unwrap().victim_id =
                Some(crate::arena::Recipient(HeroId::new(id).unwrap()));
            assert!(crate::wire::decisions::record(&mut end, n, &bad).is_err());
        }
        for id in [2, 3, 4] {
            let mut bad = rows.clone();
            bad[1].best_guard.as_mut().unwrap().victim_id =
                crate::arena::Recipient(HeroId::new(id).unwrap());
            assert!(crate::wire::decisions::record(&mut end, n, &bad).is_err());
        }
    }
    #[test]
    fn запас_должен_вместить_итог_тройки_с_контактами_по_пяти_целям() {
        let (start, mut a) = triple();
        a.trails.company.runs.values_mut().next().unwrap().tick = 25;
        let end = guarded(&a);
        let size = encode(&end).unwrap().len();
        assert!(
            size <= start + crate::store::outcome_reserve(&a),
            "{}",
            size - start
        );
    }

    #[test]
    fn отказ_по_размеру_должен_оставить_точку_до_разгрузки_склада() {
        use guild_systems::{inventory::Inventory, salvage::Review};
        let (_, mut a) = triple();
        // Имитируем уже начатый поход с прежним почти полным складом.
        // В серии каждая пара занимает 32 байта, включая разделители.
        let count = (guild_profiles::MAX_BYTES - encode(&a).unwrap().len() - 256) / 32;
        let old = Inventory::migrate(
            FOUNDER,
            (1, 3),
            (0..count as u64).map(|i| (u64::MAX - i, u32::MAX)),
        )
        .unwrap();
        let mut stock = a.inventory.storage().to_vec();
        stock.extend_from_slice(old.storage());
        a.inventory = Inventory::restore(
            old.last_item_id(),
            a.inventory.heroes().map(|(h, e)| (h, e.clone())),
            stock,
        )
        .unwrap();
        let point = encode(&a).unwrap();
        let draft = finish(&a);
        assert_eq!(
            encode(&draft).unwrap_err(),
            "Пробный снимок превышает 1 МиБ"
        );
        recover_write(&mut a, &draft, decode(&point).unwrap());
        assert!(encode(&a).unwrap() == point);
        let live = crate::session::runs::Live::recover(&a).unwrap();
        assert_eq!(live.snapshot(&a).unwrap().run().unwrap().tick, 24);
        // Освобождаем запас под итог и изменение длины счётчиков.
        let needed = crate::store::outcome_reserve(&a).div_ceil(32);
        let ids = old.storage()[..needed]
            .iter()
            .map(|item| item.id())
            .collect::<Vec<_>>();
        let review = Review::new(&a, &ids).unwrap();
        let freed = step(&a, Command::Salvage(Box::new(review)));
        assert!(
            encode(&freed).unwrap().len() + crate::store::outcome_reserve(&freed)
                <= guild_profiles::MAX_BYTES
        );
        let end = copy(&finish(&freed));
        assert_eq!(end.last, draft.last);
        assert_eq!(end.treasury.wins(), a.treasury.wins() + 1);
        assert!(end.apply(end.revision, team(&freed)).is_err());
    }

    #[test]
    fn точный_прогноз_должен_сохранить_свободные_места_и_отклонить_старый_ключ() {
        let mut s = base();
        for i in [2, 3] {
            s = step(&s, Command::Company(Change::Join(HeroId::new(i).unwrap())));
        }
        let before = s.clone();
        let key = offer(&s, "map", RETINUE).unwrap().key;
        let slots = ["3", "", "1", "", "2"].map(String::from);
        let v = opening(&s, "map", &key, slots.clone()).unwrap();
        assert_eq!(v["slots"], json!(slots));
        assert_eq!(v["hero_ids"], json!(["3", "1", "2"]));
        assert_eq!(v["opening"].as_array().unwrap().len(), 3);
        assert!(opening(&s, "new", &key, slots).is_err());
        assert!(opening(&s, "map", &key, ["1", "1", "", "", ""].map(String::from)).is_err());
        assert_eq!(s, before);
    }

    #[test]
    fn карта_должна_различать_очерёдность_занятых_мест() {
        let mut s = base();
        for i in [2, 3] {
            s = step(&s, Command::Company(Change::Join(HeroId::new(i).unwrap())));
        }
        let map = view(&s, "p").unwrap();
        let row = map["routes"]
            .as_array()
            .unwrap()
            .iter()
            .find(|r| r["condition"] == "retinue")
            .unwrap();
        let rows = row["openings"].as_array().unwrap();
        assert_eq!(rows.len(), 15);
        for ids in [json!(["1", "2", "3"]), json!(["3", "2", "1"])] {
            let item = rows.iter().find(|r| r["hero_ids"] == ids).unwrap();
            assert!(item["personal_warnings"].is_array());
            assert_eq!(item["opening"][2]["remaining"].as_array().unwrap().len(), 5);
        }
        let slots = ["3", "", "2", "", "1"].map(String::from);
        let cmd = depart(&s, "p", row["key"].as_str().unwrap(), Some(slots)).unwrap();
        let mut active = copy(&step(&s, cmd));
        let ids = active
            .run()
            .unwrap()
            .formation
            .participants()
            .map(|h| h.get())
            .collect::<Vec<_>>();
        assert_eq!(ids, [3, 2, 1]);
        active.trails.rules = guild_systems::room::Rules::Scenario;
        assert!(encode(&active).is_err());
    }

    #[test]
    fn фоновая_точка_не_должна_терять_правила_после_смены_наблюдения() {
        let s = step(
            &base(),
            Command::Company(Change::Join(HeroId::new(2).unwrap())),
        );
        let first = send(&s, 2, 1, false);
        let id = first.active.unwrap().attempt;
        let o = offer(&first, "p", RETINUE).unwrap();
        let cmd = depart(
            &first,
            "p",
            &o.key,
            Some(["", "2", "", "", ""].map(String::from)),
        )
        .unwrap();
        let mut both = copy(&step(&first, cmd));
        let mut damaged = both.clone();
        damaged.trails.company.others.get_mut(&id).unwrap().rules =
            guild_systems::room::Rules::Scenario;
        assert!(encode(&damaged).is_err());
        both.focus_run(id).unwrap();
        assert_eq!(
            copy(&both).trails.rules,
            guild_systems::room::Rules::Tactics
        );
    }
    #[test]
    fn отдельная_сложность_должна_защитить_выдачу_при_потере_ответа() {
        let mut s = base();
        let old = s.last.unwrap().reward.unwrap();
        let before = s.treasury.balance().gold;
        let o = offer(&s, "p", RETINUE).unwrap();
        assert!(!o.repeat_reason.is_empty());
        let d = o.select(&o.key).unwrap();
        assert_eq!(d.key.version, 6);
        let spec = d.draw(NonZeroU128::MIN, s.latest_attempt() + 1).unwrap();
        let goal = &o.loot.iter().find(|l| l.spec == spec).unwrap().goal_key;
        s.sort_rules = Rules {
            automatic: true,
            gray: Rule::Salvage,
            green: Rule::Salvage,
            blue: Rule::Salvage,
        };
        let mut a = copy(&step(&s, depart(&s, "p", goal, None).unwrap()));
        assert!(
            room::open(&a)
                .unwrap()
                .checkpoint()
                .scenario()
                .unwrap()
                .key()
                == d.key
        );
        for _ in 0..2 {
            a = copy(&step(&a, report(&a, true, 30)));
        }
        let cmd = report(&a, true, 30);
        let next = step(&a, cmd.clone());
        let old_point = copy(&a);
        recover_write(&mut a, &next, old_point.clone());
        assert_eq!(a, old_point);
        recover_write(&mut a, &next, copy(&next));
        assert!(a.apply(a.revision, cmd).is_err());
        assert_eq!(a.treasury.balance().gold, before + 13);
        assert_eq!(a.trails.completed(2, 0), Some(1));
        assert_eq!(a.trails.completed(2, 1), Some(1));
        assert!(offer(&a, "p", RETINUE).unwrap().repeat_reason.is_empty());
        let issued = a.last.unwrap().reward.unwrap();
        assert_eq!(issued.spec, spec);
        assert_eq!(a.inventory.item(issued.id).unwrap().issued(), issued);
        assert_eq!(a.inventory.item(old.id).unwrap().issued(), old);
    }
}

pub(in crate::session) fn prepared_party() -> State {
    use guild_systems::{ids::HeroId, roster::company::Change};
    let mut s = start();
    for r in [0, 1, 2] {
        s = win(send(&s, r, 0, false), 30);
    }
    s.trails.company.previous.clear();
    for n in 2..=3 {
        s = step(&s, Command::Company(Change::Join(HeroId::new(n).unwrap())));
    }
    copy(&s)
}

#[test]
fn жёсткий_предел_повтора_должен_сохранить_перерыв_до_входа() {
    let mut s = win(send(&prepared_party(), 2, 1, false), 30);
    s.trails.company.previous.clear();
    s.skills.training = true;
    s.skills.support.infirmary = true;
    for l in &mut s.loadouts {
        l.set_selection(guild_systems::skills::Selection::from_ids([5, 0, 0]).unwrap());
    }
    s.skills.schools.nodes[0] = true;
    s.skills.guild_drill = true;
    s.progress.gain_experience(600).unwrap();
    s.loadouts[0].set_selection(guild_systems::skills::Selection::from_ids([3, 0, 0]).unwrap());
    let key = offer(
        &s,
        "map",
        guild_systems::drops::atlas_data::get(2, 1).unwrap(),
    )
    .unwrap()
    .key;
    let mut a = step(
        &s,
        depart(
            &s,
            "map",
            &key,
            Some(["2", "", "3", "1", ""].map(String::from)),
        )
        .unwrap(),
    );
    a.trails.playback = Some(crate::session::Playback::BACKGROUND);
    a.enable_series(Some(100)).unwrap();
    crate::session::runs::cycles::start(&s, &mut a).unwrap();
    crate::session::runs::away::first_portion::check_repeat_limit(copy(&a));
}

#[test]
fn общий_прогноз_должен_учесть_только_действующую_попытку_для_той_же_цели() {
    use guild_systems::{
        skills::focus::Research,
        treasury::{Amount, Treasury},
    };
    let mut s = win(send(&prepared_party(), 2, 1, false), 30);
    s = win(send(&s, 3, 0, false), 30);
    s.skills.training = true;
    s.trails.company.focus = Some(Research::Breach);
    s.treasury = Treasury::from_validated(Amount { gold: 5, metal: 2 }, s.treasury.wins());
    s = send(&s, 2, 1, false);
    let n = s.active.unwrap().attempt;
    s.enable_series(None).unwrap();
    s.trails
        .company
        .series
        .orders
        .get_mut(&n)
        .unwrap()
        .until_focus = s.trails.company.focus;
    let payout = |s: &State| {
        let map = view(s, "p").unwrap();
        map["routes"]
            .as_array()
            .unwrap()
            .iter()
            .find(|r| r["id"] == 3 && r["difficulty"] == 0)
            .unwrap()["payout"]
            .clone()
    };
    let p = payout(&s);
    assert_eq!(p["gold"], 6);
    assert_eq!(p["missing_after"], json!({"gold":13,"metal":0}));
    assert_eq!(
        p["with_active"],
        json!({"focus_id":"breach","attempt_id":n.to_string(),"assignment_id":n.to_string(),"gold":13})
    );
    let mut paused = s.playback().unwrap();
    paused.paused = true;
    assert!(
        payout(&step(&s, Command::SetPlayback(paused)))
            .get("with_active")
            .is_none()
    );
    let mut legacy = s.clone();
    legacy
        .trails
        .company
        .series
        .orders
        .get_mut(&n)
        .unwrap()
        .income = Default::default();
    assert!(payout(&legacy).get("with_active").is_none());
    let mut changed = s.clone();
    changed.treasury = Treasury::from_validated(Amount { gold: 4, metal: 2 }, s.treasury.wins());
    assert!(payout(&changed).get("with_active").is_none());
    s.trails.company.focus = Some(Research::Watch);
    assert!(payout(&s).get("with_active").is_none());
}

#[test]
fn условия_карты_должны_сравнить_ту_же_цель_и_выдачу_на_двух_сложностях() {
    use guild_systems::{
        skills::focus::Research,
        treasury::{Amount, Treasury},
    };
    let mut s = win(send(&prepared_party(), 4, 0, false), 30);
    s.skills.training = true;
    s.trails.company.focus = Some(Research::Infirmary);
    s.treasury = Treasury::from_validated(Amount { gold: 9, metal: 2 }, s.treasury.wins());
    let map = view(&s, "map").unwrap();
    let mut basic = None;
    for (difficulty, shield, bonus, chance, gold, xp, missing) in
        [(0, 32, 0, 35, 7, 40, 2), (1, 40, 25, 50, 9, 50, 0)]
    {
        let row = map["routes"]
            .as_array()
            .unwrap()
            .iter()
            .find(|r| r["id"] == 4 && r["difficulty"] == difficulty)
            .unwrap();
        assert_eq!(
            row["risk"],
            json!({"final_shield":shield,"hp_bonus_percent":bonus})
        );
        let item = row["loot"]
            .as_array()
            .unwrap()
            .iter()
            .find(|r| {
                if difficulty == 0 {
                    r["percent"] == chance
                } else {
                    r["normal_percent"] == 35
                }
            })
            .unwrap();
        assert_eq!(item["percent"], chance);
        let cmd = depart(&s, "map", item["goal_key"].as_str().unwrap(), None).unwrap();
        let Command::Dispatch(mission, _) = &cmd else {
            panic!()
        };
        let spec = mission.departure.goal.unwrap();
        if difficulty == 0 {
            basic = Some(spec);
            assert!(item.get("normal_percent").is_none());
        } else {
            assert_eq!(basic, Some(spec));
            assert_eq!(item["normal_percent"], 35);
        }
        let after = win(step(&s, cmd), 30);
        let grant = after.trails.history.last_grant.unwrap();
        assert_eq!((grant.gold, grant.xp), (gold, xp));
        assert_eq!(row["payout"]["gold"], grant.gold);
        assert_eq!(row["payout"]["xp"], grant.xp);
        assert_eq!(
            after.treasury.balance(),
            Amount {
                gold: 9 + gold,
                metal: 2
            }
        );
        assert_eq!(
            Research::Infirmary.status(&after).missing,
            Amount {
                gold: missing,
                metal: 0
            }
        );
        assert_eq!(
            row["payout"]["missing_after"],
            json!({"gold":missing,"metal":0})
        );
    }
}

#[test]
fn дополнительный_источник_должен_появиться_только_после_подтверждения() {
    let first = win(send(&start(), 0, 0, false), 100);
    let ordinary = win(send(&first, 4, 0, false), 100);
    let prior = view(&ordinary, "p").unwrap();
    let rows = prior["routes"].as_array().unwrap();
    assert_eq!(rows.len(), 14);
    assert!(!rows.iter().any(|r| r["id"] == 10));
    let completed = win(send(&ordinary, 4, 1, false), 100);
    let after = view(&completed, "q").unwrap();
    assert_eq!(after["selected"], 4);
    assert_eq!(after["selected_difficulty"], 1);
    let rows = after["routes"].as_array().unwrap();
    assert_eq!(rows.len(), 15);
    let added = rows.last().unwrap();
    assert_eq!(added["id"], 10);
    assert_eq!(
        added["risk"],
        json!({"final_shield":32,"hp_bonus_percent":0})
    );
    let loot = &added["loot"][1];
    assert_eq!(loot["percent"], 50);
    assert_eq!(
        loot["alternatives"],
        json!([
            {"route_id":4,"difficulty":0,"index":1},
            {"route_id":4,"difficulty":1,"index":1}
        ])
    );
    let key = loot["goal_key"].as_str().unwrap();
    assert!(depart(&ordinary, "q", key, None).is_err());
    let command = depart(&completed, "q", key, None).unwrap();
    let (offer, f) = crate::session::orders::options(&completed, "q", &command).unwrap();
    assert_eq!(
        crate::smith::workshop::orders(&offer, &f, false, false),
        json!([])
    );
    let active = step(&completed, command);
    let result = win(active, 100);
    assert_eq!(
        result.treasury.balance().gold,
        completed.treasury.balance().gold + 6
    );
    assert_eq!(
        result.progress.total_experience(),
        completed.progress.total_experience() + 30
    );
    assert_eq!(result.trails.completed(10, 0), Some(1));
    assert_eq!(result.trails.completed(4, 1), Some(1));
    assert_eq!(
        result.trails.last_selection.unwrap().goal,
        Some(offer.loot[1].spec)
    );
}

#[test]
fn справочник_должен_подтвердить_источник_только_по_его_выдаче_один_раз() {
    use crate::{book, book::update_journal};

    let first = win(send(&start(), 0, 0, false), 100);
    let ordinary = win(send(&first, 4, 0, false), 100);
    let mut completed = win(send(&ordinary, 4, 1, false), 100);
    update_journal(&ordinary, &mut completed);
    let completed = copy(&completed);
    let prior = book::view(&completed);
    let entries = |rows: &Value| {
        rows.as_array()
            .unwrap()
            .iter()
            .filter(|row| row["id"] == "supply")
            .cloned()
            .collect::<Vec<_>>()
    };
    assert!(entries(&prior).is_empty());
    assert_eq!(book::receipt_entry(&completed), None);
    assert!(
        views::receipt(&completed)
            .unwrap()
            .get("journal_id")
            .is_none()
    );

    let active = send(&completed, 10, 0, true);
    assert!(entries(&book::view(&active)).is_empty());
    let mut result = win(active, 100);
    let item = result.last.unwrap().reward.unwrap();
    let mut wrong = result.clone();
    wrong.trails.history.last_grant.as_mut().unwrap().item_id =
        completed.last.unwrap().reward.unwrap().id;
    assert!(entries(&book::view(&wrong)).is_empty());
    assert_eq!(book::receipt_entry(&wrong), None);
    let paid = result.treasury;

    update_journal(&completed, &mut result);
    let restored = copy(&result);
    let before = restored.clone();
    let view = book::view(&restored);
    assert_eq!(view, book::view(&restored));
    assert_eq!(restored, before);
    assert_eq!(
        view.as_array().unwrap().len(),
        prior.as_array().unwrap().len() + 1
    );
    let rows = entries(&view);
    assert_eq!(rows.len(), 1);
    let row = &rows[0];
    assert_eq!(row["sources"].as_array().unwrap().len(), 1);
    assert_eq!(row["observations"].as_array().unwrap().len(), 1);
    assert!(row.get("hero_id").is_none());
    assert_eq!(book::receipt_entry(&restored), Some("supply"));
    assert_eq!(views::receipt(&restored).unwrap()["journal_id"], "supply");
    let links = row["compare"].as_array().unwrap();
    assert_eq!(links.len(), 1);
    let link = &links[0];
    assert_eq!(link["route_id"], 10);
    assert_eq!(link["difficulty"], 0);
    assert_eq!(link["grant_version"], 7);
    assert_eq!(link["color"], crate::gear::color(item.spec.quality));
    let expected = match item.spec.quality {
        Quality::Green => "Зелёные перчатки",
        Quality::Blue => "Синие перчатки",
        _ => panic!("Неизвестный образец"),
    };
    assert_eq!(link["label"], expected);
    assert!(link.get("goal_key").is_none());
    let selected = offer(
        &restored,
        "fresh",
        guild_systems::drops::atlas_data::get(10, 0).unwrap(),
    )
    .unwrap();
    assert_eq!(
        selected.loot[link["index"].as_u64().unwrap() as usize].spec,
        item.spec
    );

    let saved = book::restore(&restored, restored.journal.clone());
    assert_eq!(book::view_from(&restored, &saved), view);
    // Проверяем вывод при неполном свидетельстве о втором пути.
    let mut partial = restored.clone();
    partial
        .trails
        .history
        .wins
        .remove(&guild_systems::drops::atlas_data::latest(0, 0).unwrap());
    let partial_rows = entries(&book::view_from(&partial, &saved));
    assert_eq!(partial_rows[0]["compare"], json!([]));
    let source = partial_rows[0]["sources"][0].as_str().unwrap();
    assert_eq!(source, "В «Отборной партии» гильдия получила перчатки.");
    assert!(row["sources"][0].as_str().unwrap().starts_with(source));
    assert_ne!(row["sources"], partial_rows[0]["sources"]);
    assert_eq!(restored.treasury, paid);
}

#[test]
fn итог_должен_ссылаться_на_свой_образец_при_двух_открытых() {
    let mut s = start();
    for (r, d) in [(0, 0), (4, 0), (4, 1), (10, 0), (10, 0)] {
        let mut next = win(send(&s, r, d, false), 100);
        crate::book::update_journal(&s, &mut next);
        s = copy(&next);
    }
    let view = crate::book::view(&s);
    let rows = view
        .as_array()
        .unwrap()
        .iter()
        .find(|row| row["id"] == "supply")
        .unwrap()["compare"]
        .as_array()
        .unwrap();
    assert_eq!(rows.len(), 2);
    for link in rows {
        let v = guild_systems::drops::atlas_data::get(10, 0).unwrap();
        let spec = offer(&s, "map", v).unwrap().loot[link["index"].as_u64().unwrap() as usize].spec;
        let end = [s.last.unwrap()]
            .into_iter()
            .chain(s.trails.company.previous.iter().map(|r| r.end))
            .find(|e| e.reward.is_some_and(|i| i.spec == spec))
            .unwrap();
        let receipt = views::archived(&s, end.attempt).unwrap();
        assert_eq!(&receipt["journal_link"], link);
    }
}

mod repeat_pair {
    use super::*;
    use crate::session::focus;
    use guild_systems::{drops, ids::HeroId, roster::company::Change, skills::Selection};

    fn prepared() -> (State, Offer) {
        let mut s = start();
        for r in [0, 1, 7] {
            s = win(send(&s, r, 0, false), 30);
        }
        for n in 2..=3 {
            s = step(&s, Command::Company(Change::Join(HeroId::new(n).unwrap())));
        }
        s.skills.training = true;
        for n in 1..=3 {
            let item = s
                .inventory
                .issue(drops::for_win(std::num::NonZeroU64::MIN))
                .unwrap();
            s.inventory.equip(HeroId::new(n).unwrap(), item.id).unwrap();
        }
        s.loadouts[0].set_selection(Selection::from_ids([1, 0, 0]).unwrap());
        s.skills.heroes.entry(FOUNDER).or_default().mastery[2] = 11;
        s.validate().unwrap();
        let route = offer(&s, "map", drops::atlas_data::get(7, 0).unwrap()).unwrap();
        (s, route)
    }

    fn choice() -> focus::Personal {
        serde_json::from_value(json!({"hero_id":"1","id":"assault"})).unwrap()
    }

    #[test]
    fn готовый_прогноз_тройки_и_пары_должен_совпасть_с_запрошенным() {
        let (s, offer) = prepared();
        let map = view(&s, "map").unwrap();
        let route = map["routes"]
            .as_array()
            .unwrap()
            .iter()
            .find(|r| r["key"] == offer.key)
            .unwrap();
        for (members, targets) in [(3, [1, 1, 1]), (2, [2, 2, 1])] {
            let mut slots = ["1", "2", "3", "", ""].map(String::from);
            slots[members..].fill(String::new());
            let row = route["openings"]
                .as_array()
                .unwrap()
                .iter()
                .find(|r| r["slots"] == json!(slots))
                .unwrap();
            assert_eq!(row["route_id"], route["id"]);
            assert_eq!(row["difficulty"], route["difficulty"]);
            assert_eq!(row["hero_ids"], json!(slots[..members]));
            assert_eq!(
                row["opening"]
                    .as_array()
                    .unwrap()
                    .iter()
                    .map(|r| r["targets"].as_u64().unwrap())
                    .collect::<Vec<_>>(),
                targets
            );
            assert_eq!(
                row["personal_warnings"].as_array().unwrap().len(),
                members - 2
            );
            assert_eq!(*row, opening(&s, "map", &offer.key, slots).unwrap());
        }
    }

    #[test]
    fn пара_в_повторе_должна_сохранить_обе_цели_при_смене_строя() {
        let (s, route) = prepared();
        let initial = s.clone();
        let key = &route.loot[0].goal_key;
        let trio = ["2", "1", "3", "", ""].map(String::from);
        let pair = ["1", "2", "", "", ""].map(String::from);
        let before = opening(&s, "map", key, trio).unwrap();
        let after = opening(&s, "map", key, pair.clone()).unwrap();
        let targets = |row: &Value| {
            row["opening"]
                .as_array()
                .unwrap()
                .iter()
                .map(|r| r["targets"].as_u64().unwrap())
                .collect::<Vec<_>>()
        };
        assert_eq!(targets(&before), [1, 1, 1]);
        assert_eq!(targets(&after), [2, 2, 1]);
        let warning = &before["personal_warnings"][0];
        assert_eq!(warning["hero_id"], "1");
        assert_eq!(warning["id"], "assault");
        assert_eq!(warning["missing_uses"], 1);
        assert_eq!(warning["skill"], "sweep");
        assert_eq!(after["personal_warnings"], json!([]));
        assert_eq!(after["slots"], json!(pair));
        assert_eq!(after["hero_ids"], json!(["1", "2"]));
        assert_eq!(s, initial);

        let cmd = depart(&s, "map", key, Some(pair)).unwrap();
        let departure = route.select(key).unwrap();
        assert_eq!(departure.goal, Some(route.loot[0].spec));
        crate::company::income::gate(&s, departure).unwrap();
        let (goal, _) = focus::personal(&s, "map".into(), true, &cmd, Some(choice())).unwrap();
        let mut next = step(&s, cmd);
        next.trails.playback = Some(crate::session::Playback::BACKGROUND);
        next.enable_series(None).unwrap();
        let n = next.active.unwrap().attempt;
        next.trails
            .company
            .series
            .orders
            .get_mut(&n)
            .unwrap()
            .until_personal = goal;
        let restored = copy(&next);
        assert_eq!(restored.target_departure(n), Some(departure));
        let saved = restored.trails.company.series.orders[&n]
            .until_personal
            .unwrap();
        assert_eq!(saved.hero, FOUNDER);
        assert_eq!(saved.milestone.id(), "assault");
        let formation = &restored.run().unwrap().formation;
        assert_eq!(
            formation.slots(),
            [Some(FOUNDER), HeroId::new(2), None, None, None]
        );
        assert!(!saved.reached(&restored, formation).unwrap());
    }

    #[test]
    fn пара_в_повторе_не_должна_переносить_рубеж_без_героя() {
        let (s, route) = prepared();
        let slots = ["2", "3", "", "", ""].map(String::from);
        let cmd = depart(&s, "map", &route.loot[0].goal_key, Some(slots)).unwrap();
        assert!(focus::personal(&s, "map".into(), true, &cmd, Some(choice())).is_err());
    }
}

mod shift_reports {
    use super::*;
    use guild_systems::drops::atlas_data;

    fn two(campaign: u128, order: [u8; 2], retreat: bool) -> State {
        let start = State::new(NonZeroU128::new(campaign).unwrap(), "test", "А", "Б").unwrap();
        let mut s = win(send(&start, 0, 0, false), 100);
        for route in order {
            let previous = s;
            let o = offer(&previous, "map", atlas_data::get(route, 0).unwrap()).unwrap();
            let key = if route == 3 {
                &o.loot[1].goal_key
            } else {
                &o.key
            };
            let active = step(&previous, depart(&previous, "map", key, None).unwrap());
            s = if retreat && route == 3 {
                step(&active, report(&active, false, 100))
            } else {
                win(active, 100)
            };
            crate::book::update_journal(&previous, &mut s);
        }
        copy(&s)
    }

    fn note(s: &State) -> Value {
        let home = views::home(s);
        let mut rows = home["reports"]
            .as_array()
            .unwrap()
            .iter()
            .filter(|row| row["shift"].is_object());
        let Some(row) = rows.next() else {
            return Value::Null;
        };
        assert!(rows.next().is_none());
        let v = &row["shift"];
        assert_eq!(v["campaign_id"], s.campaign.to_string());
        assert_eq!(v["revision"], s.revision.to_string());
        assert_eq!(v["compare"][0]["attempt_id"], row["attempt_id"]);
        assert_eq!(v["compare"][0]["run_id"], row["id"]);
        v.clone()
    }

    #[test]
    fn промах_должен_сохранить_ссылку_на_цель_и_обе_попытки_в_любом_порядке() {
        for order in [[3, 4], [4, 3]] {
            let s = two(1, order, false);
            let before = encode(&s).unwrap();
            let v = note(&s);
            assert_eq!(
                v["text"],
                "В обеих строках перчатки, а стрелку к нагруднику оставим?"
            );
            let map = view(&s, "fresh").unwrap();
            for (i, r) in [3, 4].into_iter().enumerate() {
                let link = &v["compare"][i];
                let n = if order[0] == r { 2 } else { 3 };
                assert_eq!(link["attempt_id"], n.to_string());
                assert_eq!(link["run_id"], n.to_string());
                let receipt = views::archived(&s, n).unwrap();
                assert_eq!(link["route_id"], r);
                assert_eq!(link["tasks"], true);
                assert_eq!(link["grant_version"], receipt["grant_version"]);
                let route = map["routes"]
                    .as_array()
                    .unwrap()
                    .iter()
                    .find(|row| row["id"] == r && row["difficulty"] == link["difficulty"])
                    .unwrap();
                assert_eq!(route["grant_version"], link["grant_version"]);
                let loot = &route["loot"][link["index"].as_u64().unwrap() as usize];
                let cmd = depart(&s, "fresh", loot["goal_key"].as_str().unwrap(), None).unwrap();
                let Command::Dispatch(mission, _) = cmd else {
                    unreachable!()
                };
                if r == 3 {
                    assert_eq!(link["index"], 1);
                    assert_eq!(receipt["journal_link"]["index"], 0);
                    assert_eq!(mission.departure.goal, s.target_departure(n).unwrap().goal);
                } else {
                    assert_eq!(link["index"], receipt["journal_link"]["index"]);
                    let original = s.target_departure(n).unwrap();
                    assert_eq!(
                        mission.departure.goal,
                        Some(original.draw(s.campaign, n).unwrap())
                    );
                }
            }
            assert_eq!(note(&s), v);
            assert_eq!(encode(&s).unwrap(), before);
        }
    }

    #[test]
    fn поражение_должно_оставить_цель_без_выдачи() {
        for order in [[3, 4], [4, 3]] {
            let s = two(1, order, true);
            let v = note(&s);
            assert_eq!(
                v["text"],
                "Здесь отступили — стрелку оставить или перенести к перчаткам?"
            );
            let n = v["compare"][0]["attempt_id"]
                .as_str()
                .unwrap()
                .parse()
                .unwrap();
            let row = views::archived(&s, n).unwrap();
            assert_eq!(row["won"], false);
            assert_eq!(row["find_id"], "");
            assert_eq!(v["compare"][0]["index"], 1);
        }
    }

    #[test]
    fn совпадение_должно_подтверждаться_выдачей_этой_попытки() {
        let s = two(4, [3, 4], false);
        assert_eq!(views::archived(&s, 2).unwrap()["goal_met"], true);
        assert_eq!(note(&s)["text"], "Нагрудник — в графу „нашли“");
    }

    #[test]
    fn запись_журнала_не_должна_заменять_утраченный_итог() {
        let mut s = two(1, [3, 4], false);
        assert!(s.journal.is_some());
        s.trails.company.previous.clear();
        assert!(note(&s).is_null());
    }

    #[test]
    fn подмена_версии_или_экземпляра_не_должна_давать_сравнение() {
        let s = two(1, [4, 3], false);
        let mut stale = s.clone();
        stale.trails.company.previous[0].key.version += 1;
        assert!(note(&stale).is_null());
        let mut stale = s.clone();
        stale.trails.history.last_grant.as_mut().unwrap().item_id =
            s.trails.company.previous[0].end.reward.unwrap().id;
        assert!(note(&stale).is_null());
        let mut stale = s.clone();
        stale.trails.last_selection.as_mut().unwrap().goal = None;
        assert!(note(&stale).is_null());
    }
}

mod salvage_find {
    use super::*;
    use crate::session::focus;
    use guild_systems::{
        salvage::Review,
        skills::{Plan, focus::Research},
        treasury::Amount,
    };

    fn pay(s: &State, node: Research) -> State {
        let plan = Plan::new(s, &s.skills, FOUNDER, node.action()).unwrap();
        step(s, Command::Skill(Box::new(plan)))
    }

    fn prepared(campaign: u128) -> State {
        let s = State::new(NonZeroU128::new(campaign).unwrap(), "test", "А", "Б").unwrap();
        let s = pay(&win(send(&s, 0, 0, false), 30), Research::Training);
        let first = s.last.unwrap().reward.unwrap().id;
        let s = win(send(&s, 0, 0, false), 30);
        let second = s.last.unwrap().reward.unwrap().id;
        let s = win(send(&s, 4, 0, false), 30);
        let review = Review::new(&s, &[first, second]).unwrap();
        let s = step(&s, Command::Salvage(Box::new(review)));
        focus::pin(s, "watch").unwrap().unwrap()
    }

    fn route(s: &State, difficulty: u8) -> Value {
        view(s, "map").unwrap()["routes"]
            .as_array()
            .unwrap()
            .iter()
            .find(|row| row["id"] == 4 && row["difficulty"] == difficulty)
            .unwrap()
            .clone()
    }

    fn result(s: &State, difficulty: u8) -> State {
        let row = route(s, difficulty);
        let cmd = depart(s, "map", row["loot"][1]["goal_key"].as_str().unwrap(), None).unwrap();
        copy(&win(step(s, cmd), 30))
    }

    fn receipt(s: &State, n: u64) -> Value {
        let mut v = views::archived(s, n).unwrap();
        focus::attach(s, FOUNDER, "", &mut v).unwrap();
        attach_salvage(s, n, &mut v);
        v
    }

    #[test]
    fn карта_должна_различать_две_доли_и_не_обещать_металл() {
        let mut s = prepared(4);
        let st = Research::Watch.status(&s);
        assert_eq!(st.have, Amount { gold: 12, metal: 2 });
        assert_eq!(st.missing, Amount { gold: 6, metal: 1 });
        for (difficulty, other, wanted) in [(0, 65, 35), (1, 50, 50)] {
            let v = route(&s, difficulty);
            assert_eq!(v["loot"][0]["percent"], other);
            assert_eq!(v["loot"][1]["percent"], wanted);
            assert_eq!(v["payout"]["check_salvage"], true);
            assert_eq!(v["payout"]["metal"], 0);
            assert_eq!(v["payout"]["missing_after"], json!({"gold":0,"metal":1}));
        }
        s.sort_rules.automatic = true;
        assert!(route(&s, 0)["payout"].get("check_salvage").is_none());
    }

    #[test]
    fn промах_должен_предложить_только_новый_номер_и_сохранить_две_отдельные_оплаты() {
        for (campaign, difficulty, left) in [(4, 0, 1), (42, 1, 3)] {
            let s = prepared(campaign);
            let old = s.last.unwrap().reward.unwrap();
            let s = result(&s, difficulty);
            let item = s.last.unwrap().reward.unwrap();
            if difficulty == 0 {
                assert_eq!(old.spec, item.spec);
                assert_ne!(old.id, item.id);
            }
            let before = s.clone();
            let v = receipt(&s, 4);
            let find = &v["salvage_find"];
            assert_eq!(v["goal_met"], false);
            assert_eq!(
                find,
                &json!({"focus_id":"watch","item_id":item.id.get().to_string(),"metal":1,
                "remaining":{"gold":left.to_string(),"metal":"0"}})
            );
            let review = Review::new(&s, &[item.id]).unwrap();
            assert_eq!(s, before);
            let freed = step(&s, Command::Salvage(Box::new(review)));
            assert!(freed.inventory.item(item.id).is_none());
            assert_eq!(freed.inventory.item(old.id), s.inventory.item(old.id));
            assert!(Research::Watch.status(&freed).funded);
            assert!(receipt(&freed, 4).get("salvage_find").is_none());
            let paid = pay(&freed, Research::Watch);
            assert_eq!(
                paid.treasury.balance(),
                Amount {
                    gold: left,
                    metal: 0
                }
            );
        }
    }

    #[test]
    fn совпадение_не_должно_предлагать_даже_разрешённый_ручной_разбор() {
        let s = result(&prepared(1), 0);
        let v = receipt(&s, 4);
        assert_eq!(v["goal_met"], true);
        assert!(v.get("salvage_find").is_none());
        let id = s.last.unwrap().reward.unwrap().id;
        assert!(Review::new(&s, &[id]).is_ok());
    }

    #[test]
    fn защита_после_просмотра_должна_отменить_разбор_без_подмены_двойником() {
        let s = result(&prepared(4), 0);
        let id = s.last.unwrap().reward.unwrap().id;
        let review = Review::new(&s, &[id]).unwrap();
        let pinned = step(&s, Command::Pin(id, true));
        assert!(receipt(&pinned, 4).get("salvage_find").is_none());
        assert!(
            pinned
                .apply(pinned.revision, Command::Salvage(Box::new(review)))
                .is_err()
        );
        assert_eq!(pinned.treasury, s.treasury);
    }

    #[test]
    fn другая_цель_должна_закрыть_переход_без_запрета_ручного_разбора() {
        let s = result(&prepared(4), 0);
        let id = s.last.unwrap().reward.unwrap().id;
        let review = Review::new(&s, &[id]).unwrap();
        let changed = focus::pin(s, "guild_drill").unwrap().unwrap();
        assert!(receipt(&changed, 4).get("salvage_find").is_none());
        assert!(
            changed
                .apply(changed.revision, Command::Salvage(Box::new(review)))
                .is_err()
        );
        assert!(Review::new(&changed, &[id]).is_ok());
    }

    #[test]
    fn квитанция_с_номером_старого_двойника_не_должна_разрешать_переход() {
        let previous = prepared(4);
        let old = previous.last.unwrap().reward.unwrap();
        let mut s = result(&previous, 0);
        s.trails.history.last_grant.as_mut().unwrap().item_id = old.id;
        assert!(super::salvage_find(&s, 4).is_none());
    }

    #[test]
    fn новая_попытка_должна_закрыть_ссылку_на_прошлый_промах() {
        let s = result(&prepared(4), 0);
        let newer = win(send(&s, 4, 0, false), 30);
        assert!(receipt(&newer, 4).get("salvage_find").is_none());
    }
}

mod party_swap {
    use super::*;
    use guild_systems::{
        ids::HeroId,
        roster::company::Change,
        skills::{Action, Passive, Plan, Secondary},
    };

    fn equipped() -> State {
        let s = win(send(&start(), 0, 0, false), 30);
        let mut s = step(&s, Command::Equip(s.last.unwrap().reward.unwrap().id));
        for action in [
            Action::Training,
            Action::Secondary(Secondary::Sweep),
            Action::Passive(Passive::Momentum),
        ] {
            let plan = Plan::new(&s, &s.skills, FOUNDER, action).unwrap();
            s = step(&s, Command::Skill(Box::new(plan)));
        }
        step(&s, Command::Company(Change::Join(HeroId::new(2).unwrap())))
    }

    #[test]
    fn обмен_должен_сравнивать_надетое_с_той_же_целью_без_смены_строя() {
        let s = equipped();
        let before = encode(&s).unwrap();
        let o = offer(
            &s,
            "map",
            guild_systems::drops::atlas_data::get(1, 0).unwrap(),
        )
        .unwrap();
        let key = &o.loot[4].goal_key;
        let mut slots = ["1", "", "2", "", ""].map(str::to_owned);
        for front in [true, false] {
            let result = compare(&s, "map", key, slots.clone(), "1", 1, None).unwrap();
            assert_eq!(result["slots"], json!(slots));
            assert_eq!(result["revision"], s.revision.to_string());
            assert_eq!(result["campaign_id"], s.campaign.to_string());
            assert_eq!(result["grant_version"], o.grant.version);
            assert_eq!(result["goal_index"], 4);
            assert_eq!(result["hero_id"], "1");
            assert_eq!(result["room"], 1);
            assert!(result.get("clip").is_none());
            let preview = &result["current"];
            assert_eq!(preview["opening"]["targets"], 2);
            if front {
                assert_eq!(preview["sweep"]["hero_id"], "1");
                assert_eq!(preview["sweep"]["tick"], 76);
                assert_eq!(preview["sweep"]["hits"][1]["hp"], 3);
            } else {
                assert!(preview.get("sweep").is_none());
            }
            slots.swap(0, 2);
        }
        assert_eq!(before, encode(&s).unwrap());
    }

    #[test]
    fn для_той_же_вещи_другой_путь_должен_требовать_свой_ключ() {
        let s = equipped();
        let mut wanted: Option<(_, String)> = None;
        for (route, index, percent, gold, xp, shield) in
            [(3, 1, 30, 6, 30, 24), (1, 4, 20, 7, 40, 32)]
        {
            let o = offer(
                &s,
                "map",
                guild_systems::drops::atlas_data::get(route, 0).unwrap(),
            )
            .unwrap();
            let item = &o.loot[index];
            assert_eq!(item.percent, percent);
            assert_eq!((o.reward.gold, o.reward.experience), (gold, xp));
            assert_eq!(
                crate::company::targets::risk(&o).unwrap()["final_shield"],
                shield
            );
            if let Some((spec, old)) = wanted.take() {
                assert_eq!(item.spec, spec);
                assert!(o.select(&old).is_none());
            }
            wanted = Some((item.spec, item.goal_key.clone()));
            let slots = ["2", "", "1", "", ""].map(str::to_owned);
            let result = compare(&s, "map", &item.goal_key, slots, "1", 1, None).unwrap();
            assert_eq!(result["route_id"], route);
            assert_eq!(result["goal_index"], index);
            assert!(result["current"].is_object());
        }
    }
}

mod exchange_preview {
    use super::*;
    use crate::session::company::exchange_offer;
    use guild_systems::{
        forge::{self, Action::Sharpen},
        ids::{HeroId, ItemId},
        loadouts::{Plan as Outfit, Preset},
        roster::company::{Change, Exchange},
        salvage::Review,
        skills::{Action, Pair, Plan},
        treasury::Amount,
    };

    fn companion() -> HeroId {
        HeroId::new(2).unwrap()
    }

    fn preview(s: &State, to: HeroId, item: ItemId) -> (Value, Command) {
        let plan = Exchange::new(
            &s.roster().unwrap(),
            &s.inventory,
            &s.locks().unwrap(),
            s.revision,
            to,
            item,
        )
        .unwrap();
        let initial = s.clone();
        let offer = exchange_offer(s, &plan, "map:exchange").unwrap();
        assert_eq!(s, &initial);
        assert_eq!(
            offer["transfer"]["item_id"],
            offer["impact"]["items"][0]["id"]
        );
        assert_eq!(
            offer["transfer"]["recipient"]["hero_id"],
            offer["impact"]["hero_id"]
        );
        (offer, Command::Company(Change::Exchange(plan)))
    }

    #[test]
    fn обмен_клинками_должен_показать_обычный_удар_обоих_до_вступления_связок() {
        let s = win(send(&start(), 0, 0, false), 30);
        let blade = s.last.unwrap().reward.unwrap().id;
        let s = step(&s, Command::Company(Change::Join(companion())));
        let s = step(&s, Command::Equip(blade));
        let (offer, cmd) = preview(&s, companion(), blade);
        let t = &offer["transfer"];
        assert_eq!(t["replaced_id"], offer["impact"]["items"][1]["id"]);
        for (side, hero, from, to) in [("donor", "1", 11, 3), ("recipient", "2", 3, 11)] {
            assert_eq!(t[side]["hero_id"], hero);
            assert_eq!(t[side]["group_before"], from);
            assert_eq!(t[side]["group_after"], to);
            assert_eq!(t[side]["pair_before"]["id"], "none");
            assert_eq!(t[side]["pair_after"]["id"], "none");
        }
        let after = step(&s, cmd);
        let (back, _) = preview(&after, FOUNDER, blade);
        assert_eq!(back["transfer"]["donor"]["group_before"], 11);
        assert_eq!(back["transfer"]["recipient"]["group_before"], 3);
    }

    fn guard() -> (State, ItemId) {
        let mut s = start();
        let mut keep = Vec::new();
        let mut spare = Vec::new();
        for r in [0, 1, 7, 4, 8, 3, 0, 0, 0, 0] {
            s = win(send(&s, r, 0, false), 30);
            let id = s.last.unwrap().reward.unwrap().id;
            if r == 0 && matches!(s.trails.completed(0, 0), Some(1 | 3 | 5)) {
                keep.push(id);
            } else {
                spare.push(id);
            }
        }
        assert_eq!(s.treasury.balance(), Amount { gold: 65, metal: 2 });
        s = step(&s, Command::Company(Change::Join(companion())));
        for &id in &keep {
            s = step(&s, Command::Equip(id));
        }
        let review = Review::new(&s, &spare).unwrap();
        s = step(&s, Command::Salvage(Box::new(review)));
        let study = |s: &State, action| {
            let plan = Plan::new(s, &s.skills, FOUNDER, action).unwrap();
            step(s, Command::Skill(Box::new(plan)))
        };
        s = study(&s, Action::Training);
        s = study(&s, Action::PairStudy);
        for &id in &keep[1..] {
            let p = forge::preview(&s.inventory, &s.treasury, s.revision, id, Sharpen).unwrap();
            s = step(&s, Command::Forge(Box::new(p)));
        }
        assert_eq!(s.treasury.balance(), Amount { gold: 30, metal: 0 });
        let preset = Preset::First;
        let save = Outfit::new(&s, FOUNDER, preset, Some("А")).unwrap();
        s = step(&s, Command::Loadout(Box::new(save)));
        s = study(&s, Action::ChoosePair(preset, Some(Pair::Guard)));
        let apply = Outfit::new(&s, FOUNDER, preset, None).unwrap();
        s = step(&s, Command::Loadout(Box::new(apply)));
        (s, keep[2])
    }

    #[test]
    fn передача_обуви_должна_приостановить_защиту_до_возврата_того_же_номера() {
        let (s, boots) = guard();
        let (offer, cmd) = preview(&s, companion(), boots);
        let t = &offer["transfer"];
        assert_eq!(t["replaced_id"], "");
        assert_eq!(offer["impact"]["items"].as_array().unwrap().len(), 1);
        assert_eq!(t["donor"]["pair_before"]["id"], "guard");
        assert_eq!(t["donor"]["pair_after"]["id"], "none");
        assert_eq!(t["recipient"]["pair_before"]["id"], "none");
        assert_eq!(t["recipient"]["pair_after"]["id"], "none");
        let changed = copy(&step(&s, cmd));
        assert_eq!(changed.loadouts, s.loadouts);
        let (back, restore) = preview(&changed, FOUNDER, boots);
        for (a, b, from, to) in [
            ("donor", "recipient", 34, 32),
            ("recipient", "donor", 30, 32),
        ] {
            let reverse = &back["transfer"][b];
            assert_eq!(t[a]["hp_before"], from);
            assert_eq!(t[a]["hp_after"], to);
            assert_eq!(reverse["hp_before"], to);
            assert_eq!(reverse["hp_after"], from);
            assert_eq!(reverse["pair_before"], t[a]["pair_after"]);
            assert_eq!(reverse["pair_after"], t[a]["pair_before"]);
        }
        let restored = step(&changed, restore);
        assert_eq!(restored.inventory, s.inventory);
        assert_eq!(restored.loadouts, s.loadouts);
        assert_eq!(restored.treasury, s.treasury);
        assert_eq!(
            restored.loadouts[0].effective_pair(&restored),
            Ok(Some(Pair::Guard))
        );
    }
}
