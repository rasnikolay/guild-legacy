use super::*;
use crate::session::{focus, recover_write};
use guild_systems::{campaign::series::Halt, skills::focus::Research, treasury::Amount};

fn linked() -> State {
    let mut s = away_order();
    s.skills.training = true;
    s.trails.company.focus = Some(Research::Watch);
    let balance = s.treasury.balance();
    s.treasury = s
        .treasury
        .pay(Amount {
            gold: balance.gold - 10,
            metal: balance.metal - 3,
        })
        .unwrap();
    s = assign(s, 3);
    s.enable_series(None).unwrap();
    for o in s.trails.company.series.orders.values_mut() {
        o.until_focus = Some(Research::Watch);
    }
    decode(&encode(&s).unwrap()).unwrap()
}
#[test]
fn одна_граница_должна_остановить_оба_старта_по_сумме_выдач() {
    let mut s = linked();
    for _ in 0..2 {
        s = results(&s).settle(&s).unwrap();
    }
    let before = s.clone();
    let next = results(&s).settle(&s).unwrap();
    recover_write(&mut s, &next, before.clone());
    assert_eq!(s, before);
    recover_write(&mut s, &next, decode(&encode(&next).unwrap()).unwrap());
    assert_eq!(s.sequence(), before.sequence());
    assert_eq!(s.treasury.balance().gold, 22);
    assert!(s.run_ids().is_empty());
    assert!(
        s.trails
            .company
            .series
            .orders
            .values()
            .all(|o| o.halt == Some(Halt::Funded) && o.income.cycles() == 1)
    );
}
#[test]
fn смена_выбора_не_должна_переназначить_серию_в_перерыве() {
    let s = linked();
    assert!(focus::scope(&s, "map", false, Some("watch")).is_err());
    let saved = focus::pin(s, "breach").unwrap().unwrap();
    assert!(focus::scope(&saved, "map", true, Some("watch")).is_err());
    let saved = part(&saved, 101);
    assert!(!saved.trails.company.series.pending.is_empty());
    assert_eq!(saved.trails.company.focus, Some(Research::Breach));
    assert!(
        saved
            .trails
            .company
            .series
            .orders
            .values()
            .all(|o| o.until_focus == Some(Research::Watch))
    );
}
#[test]
fn расход_после_достижения_не_должен_возобновить_следующий_старт() {
    let mut s = linked();
    s.treasury = guild_systems::treasury::Treasury::from_validated(
        Amount { gold: 18, metal: 3 },
        s.treasury.wins(),
    );
    s.stop_funded();
    s.treasury = s.treasury.pay(Amount { gold: 8, metal: 2 }).unwrap();
    let restored = part(&s, 101);
    assert_eq!(restored.run_ids().len(), 2);
    assert!(
        restored
            .trails
            .company
            .series
            .orders
            .values()
            .all(|o| o.halt == Some(Halt::Funded))
    );
}

#[test]
fn суммарный_расчёт_должен_учесть_только_действительно_полученный_металл() {
    use guild_systems::treasury::Treasury;
    // Условный баланс для проверки решения на границе, без выдачи вещей.
    let mut s = linked();
    s.skills.guild_drill = true;
    s.skills.schools.nodes[0] = true;
    s.skills.studies[0] = true;
    for o in s.trails.company.series.orders.values_mut() {
        o.until_focus = Some(Research::Joint);
    }
    s.treasury = Treasury::from_validated(Amount { gold: 75, metal: 8 }, s.treasury.wins())
        .after_victory(6)
        .unwrap()
        .after_salvage(1)
        .unwrap()
        .after_victory(9)
        .unwrap();
    s.stop_funded();
    assert_eq!(
        Research::Joint.status(&s).missing,
        Amount { gold: 0, metal: 1 }
    );
    assert!(
        s.trails
            .company
            .series
            .orders
            .values()
            .all(|o| o.halt.is_none())
    );
    s.treasury = s.treasury.after_salvage(1).unwrap();
    s.stop_funded();
    assert_eq!(
        s.treasury.balance(),
        Amount {
            gold: 90,
            metal: 10
        }
    );
    assert!(
        s.trails
            .company
            .series
            .orders
            .values()
            .all(|o| o.halt == Some(Halt::Funded))
    );
}

fn personal() -> State {
    use guild_systems::skills::{
        Selection,
        milestones::{Goal, Milestone},
    };
    let mut s = away_order();
    s.progress.gain_experience(400).unwrap();
    s.skills.training = true;
    s.skills.schools.nodes[0] = true;
    s.skills.schools.uses_by_hero.insert(FOUNDER, [9, 0]);
    s.loadouts[0].set_selection(Selection::from_ids([3, 0, 0]).unwrap());
    let mut s = assign(s, 1);
    let goal = Goal {
        hero: FOUNDER,
        milestone: Milestone::Warden,
    };
    goal.admit(&s, &s.run().unwrap().formation).unwrap();
    s.enable_series(Some(100)).unwrap();
    let n = s.active.unwrap().attempt;
    s.trails
        .company
        .series
        .orders
        .get_mut(&n)
        .unwrap()
        .until_personal = Some(goal);
    decode(&encode(&s).unwrap()).unwrap()
}
fn credit(s: &State) -> State {
    let mut live = results(s);
    for row in &mut live.pending {
        let r = &mut row.member_reports[0];
        if r.hero_id == FOUNDER {
            r.school_uses = [1, 0];
            r.school_mastery = [1, 0];
        }
    }
    let next = live.settle(s).unwrap();
    decode(&encode(&next).unwrap()).unwrap()
}

#[test]
fn личный_рубеж_должен_остановить_только_свою_серию_после_выдачи() {
    let s = personal();
    let id = s.active.unwrap().attempt;
    let mut s = credit(&credit(&s));
    let before = s.clone();
    let after = credit(&s);
    recover_write(&mut s, &after, before.clone());
    assert_eq!(s, before);
    recover_write(&mut s, &after, after.clone());
    assert_eq!(s.treasury.wins(), before.treasury.wins() + 2);
    assert_eq!(s.skills.schools.uses(FOUNDER), [12, 0]);
    assert_eq!(
        s.trails.company.series.orders[&id].halt,
        Some(Halt::Personal)
    );
    assert_eq!(s.sequence(), before.sequence() + 1);
    assert_eq!(list(&s).len(), 1);
    let s = part(&s, 101);
    assert_eq!(list(&s)[0]["cycle"], 2);
    assert_eq!(s.treasury, after.treasury);
    assert_eq!(
        reports(&s)
            .iter()
            .find(|r| r["id"] == id.to_string())
            .unwrap()["until_personal"]["id"],
        "warden"
    );
}

#[test]
fn чужой_рубеж_должен_отклоняться_при_переносе() {
    let mut s = personal();
    let n = s.active.unwrap().attempt;
    s.trails
        .company
        .series
        .orders
        .get_mut(&n)
        .unwrap()
        .until_personal
        .as_mut()
        .unwrap()
        .hero = HeroId::new(2).unwrap();
    assert!(encode(&s).is_err());
}

#[test]
fn пауза_соседа_должна_пережить_личную_остановку() {
    let mut s = personal();
    let n = s.active.unwrap().attempt;
    let other = s.run_ids().into_iter().find(|&id| id != n).unwrap();
    s.trails
        .company
        .others
        .get_mut(&other)
        .unwrap()
        .playback
        .paused = true;
    for _ in 0..3 {
        let mut live = results(&s);
        live.pending.retain(|r| r.run_id == n);
        let mut paused = results(&s)
            .pending
            .into_iter()
            .find(|r| r.run_id == other)
            .unwrap();
        paused.member_reports.clear();
        paused.threats.clear();
        paused.used = 0;
        paused.tick = 0;
        live.pending.push(paused);
        live.pending[0].member_reports[0].school_uses = [1, 0];
        live.pending[0].member_reports[0].school_mastery = [1, 0];
        s = live.settle(&s).unwrap();
    }
    let restored = part(&s, 101);
    assert_eq!(restored.run_ids(), vec![other]);
    assert!(restored.context(other).unwrap().playback.paused);
    assert_eq!(restored.trails.company.runs[&other].tick, 0);
    assert_eq!(
        restored.trails.company.series.orders[&n].halt,
        Some(Halt::Personal)
    );
}

#[test]
fn сумка_должна_разделять_выданные_номера_между_сериями() {
    let mut s = linked();
    for _ in 0..3 {
        s = results(&s).settle(&s).unwrap();
    }
    let groups = bag_groups(&decode(&encode(&s).unwrap()).unwrap());
    assert_eq!(groups.as_array().unwrap().len(), 2);
    assert_ne!(groups[0]["assignment_id"], groups[1]["assignment_id"]);
    assert_ne!(groups[0]["recent_ids"], groups[1]["recent_ids"]);
    assert_eq!(groups[0]["total"], "1");
    assert!(groups[1]["recent_ids"][0].is_string());
}

#[test]
fn семь_личных_рубежей_должны_сохранить_свой_выбор_на_одном_формате() {
    use guild_systems::skills::{
        Selection,
        milestones::{Goal, Milestone},
    };
    let mut before = away_order();
    before.skills.training = true;
    before.skills.schools.nodes = [true, true];
    before.skills.support.infirmary = true;
    for milestone in Milestone::ALL {
        let mut s = before.clone();
        s.loadouts[0].set_selection(Selection {
            secondary: Some(milestone.secondary()),
            ..Default::default()
        });
        let mut s = assign(s, 1);
        let goal = Goal {
            hero: FOUNDER,
            milestone,
        };
        goal.admit(&s, &s.run().unwrap().formation).unwrap();
        s.enable_series(Some(100)).unwrap();
        let n = s.active.unwrap().attempt;
        s.trails
            .company
            .series
            .orders
            .get_mut(&n)
            .unwrap()
            .until_personal = Some(goal);
        let read = decode(&encode(&s).unwrap()).unwrap();
        assert_eq!(read, s, "{}", milestone.id());
        let mut row = serde_json::json!({});
        rotation::describe(&mut row, &read, n);
        assert_eq!(
            row["until_personal"],
            serde_json::json!({"hero_id":"1","id":milestone.id()})
        );
    }
}

fn funded_by_neighbor() -> State {
    let mut s = linked();
    s.treasury = guild_systems::treasury::Treasury::from_validated(
        Amount { gold: 12, metal: 3 },
        s.treasury.wins(),
    );
    let b = s.sequence();
    let a = b - 1;
    for _ in 0..2 {
        s = results(&s).settle(&s).unwrap();
    }
    let mut only_b = results(&s);
    let active = only_b.pending.iter_mut().find(|r| r.run_id == a).unwrap();
    active.member_reports.clear();
    active.tick = 0;
    active.used = 0;
    let funded = only_b.settle(&s).unwrap();
    assert_eq!(funded.run_ids(), [a]);
    assert_eq!(funded.treasury.wins(), s.treasury.wins() + 1);
    funded
}

#[test]
fn сводка_должна_различать_условие_паузы_и_выплату_соседа_после_смены_цели() {
    let mut s = focus::pin(funded_by_neighbor(), "breach").unwrap().unwrap();
    s.trails.playback.as_mut().unwrap().paused = true;
    s.treasury = s.treasury.pay(Amount { gold: 8, metal: 2 }).unwrap();
    let saved = part(&s, 101);
    let active = &list(&saved)[0];
    let ended = reports(&saved)
        .into_iter()
        .find(|row| row["attempt_id"] == saved.sequence().to_string())
        .unwrap();
    assert_eq!(saved.trails.company.focus, Some(Research::Breach));
    for row in [active, &ended] {
        assert_eq!(row["until_focus"], "watch");
        assert_eq!(
            row["series_focus"],
            json!({
                "id":"watch", "title":crate::session::skills::research_title(Research::Watch),
                "selected":false, "funded":false, "missing":{"gold":8,"metal":1}
            })
        );
        assert_eq!(row["repeat"], false);
        assert_eq!(row["stop_reason"], Halt::Funded.message());
    }
    assert_eq!(active["paused"], true);
    assert_eq!(active["last_away_units"], "0");
    assert_eq!(active["slots"][0], "2");
    assert_eq!(active["income"]["gold"], "0");
    let income = &ended["income"];
    assert_eq!(income["gold"], "6");
    assert_eq!(income["members"][0]["hero_id"], "3");
    assert_eq!(income["members"][0]["xp"], "30");
    assert_eq!(income["salvaged"], "1");
    assert_eq!(income["auto_metal"], "1");
    assert_eq!(income["metal"], "1");
}

#[test]
fn снятие_афк_после_обеспечения_цели_должно_сохранить_выход_без_нового_цикла() {
    let funded = funded_by_neighbor();
    let b = funded.sequence();
    let a = b - 1;
    let mut row = json!({});
    rotation::describe(&mut row, &funded, a);
    assert_eq!(row["repeat"], false);
    assert_eq!(row["away"], true);
    assert_eq!(row["stop_reason"], Halt::Funded.message());
    let mut draft = funded.clone();
    rotation::stop(&mut draft, a).unwrap();
    let mut reopened = decode(&encode(&draft).unwrap()).unwrap();
    assert!(!Live::restore(&reopened).unwrap().waiting());
    assert_eq!(reopened.trails.company.runs, funded.trails.company.runs);
    rotation::describe(&mut row, &reopened, a);
    assert_eq!(row["away"], false);
    assert_eq!(row["repeat"], false);
    assert_eq!(row["stop_reason"], Halt::Funded.message());
    assert!(rotation::stop(&mut reopened, a).is_err());
    assert_eq!(reopened, draft);
    let end = results(&reopened).settle(&reopened).unwrap();
    assert!(end.run_ids().is_empty());
    assert_eq!(end.sequence(), b);
    assert_eq!(end.treasury.wins(), funded.treasury.wins() + 1);
    assert_eq!(
        end.trails.company.series.orders[&a].halt,
        Some(Halt::Funded)
    );
}

#[test]
fn последний_зачёт_на_выбранном_пути_должен_остановить_серию_после_одной_выдачи() {
    use crate::session::atlas;
    use guild_systems::{drops, skills::Selection};
    let mut s = atlas::prepared_party();
    for n in 1..=3 {
        let item = s
            .inventory
            .issue(drops::for_win(std::num::NonZeroU64::MIN))
            .unwrap();
        s.inventory.equip(HeroId::new(n).unwrap(), item.id).unwrap();
    }
    s.skills.training = true;
    s.skills.guild_drill = true;
    s.skills.schools.nodes[0] = true;
    s.loadouts[0].set_selection(Selection::from_ids([3, 0, 0]).unwrap());
    s.skills.heroes.entry(FOUNDER).or_default().last = Some((s.sequence(), 3));
    s.skills.schools.uses_by_hero.insert(FOUNDER, [23, 0]);
    s.progress
        .gain_experience(600 - s.progress.total_experience())
        .unwrap();
    let s = decode(&encode(&s).unwrap()).unwrap();
    let slots = ["2", "1", "3", "", ""].map(String::from);
    let path = atlas::offer(&s, "map", drops::atlas_data::get(2, 0).unwrap()).unwrap();
    let plan = atlas::opening(&s, "map", &path.key, slots.clone()).unwrap();
    assert_eq!(plan["slots"], json!(slots));
    assert_eq!(
        plan["opening"]
            .as_array()
            .unwrap()
            .iter()
            .map(|r| r["targets"].as_u64().unwrap())
            .collect::<Vec<_>>(),
        [1, 4, 1]
    );
    let cmd = atlas::depart(&s, "map", &path.key, Some(slots)).unwrap();
    let Command::Dispatch(mission, _) = &cmd else {
        panic!()
    };
    crate::company::income::gate(&s, mission.departure).unwrap();
    let choice = json!({"hero_id":"1","id":"rally"});
    let goal = focus::personal(
        &s,
        "map".into(),
        true,
        &cmd,
        Some(serde_json::from_value(choice.clone()).unwrap()),
    )
    .unwrap()
    .0
    .unwrap();
    let mut next = s.apply(s.revision, cmd).unwrap().unwrap();
    next.enable_series(None).unwrap();
    let id = next.sequence();
    next.trails
        .company
        .series
        .orders
        .get_mut(&id)
        .unwrap()
        .until_personal = Some(goal);
    room::check_start(&next).unwrap();
    cycles::start(&s, &mut next).unwrap();
    let formation = next.run().unwrap().formation.clone();
    assert!(!goal.reached(&next, &formation).unwrap());
    let mut live = Live::restore(&next).unwrap();
    let mut contacts = Vec::new();
    for room in 1..=3 {
        live.observed = Some(id);
        assert_eq!(next.run().unwrap().room, room);
        assert!((0..4000).any(|_| {
            let frame = live.pulse(&next, 1).unwrap();
            for e in frame["events"].as_array().into_iter().flatten() {
                if e["kind"] == "contact" && e["attack"] == "cover" {
                    contacts.push((
                        room,
                        e["tick"].as_u64().unwrap(),
                        e["actor_id"].as_u64().unwrap(),
                    ));
                }
            }
            frame["settle"] == true
        }));
        live.leave();
        let result = live.settle(&next).unwrap();
        next = decode(
            &crate::store::encode_commit(&next, &encode(&next).unwrap(), &result, false).unwrap(),
        )
        .unwrap();
        assert_eq!(
            next.skills.schools.uses(FOUNDER),
            [if room == 1 { 23 } else { 24 }, 0]
        );
    }
    assert!(goal.reached(&next, &formation).unwrap());
    assert_eq!(
        next.trails.company.series.orders[&id].halt,
        Some(Halt::Personal)
    );
    assert_eq!(next.sequence(), id);
    assert_eq!(next.treasury.wins(), s.treasury.wins() + 1);
    assert!(next.active.is_none());
    let report = &reports(&next)[0];
    assert_eq!(contacts, [(2, 84, 101)]);
    assert_eq!(report["income"]["cycles"], "1");
    assert_eq!(report["income"]["kept"], "1");
    assert_eq!(report["income"]["gold"], "10");
    assert_eq!(next.treasury.balance().gold, s.treasury.balance().gold + 10);
    assert_eq!(report["until_personal"], choice);
    assert_eq!(report["repeat"], false);
    assert_eq!(
        Live::restore(&next).unwrap().pulse(&next, 1).unwrap()["settle"],
        Value::Null
    );
}

#[test]
fn цель_должна_учитывать_второй_выбранный_приём_при_отправке() {
    use guild_systems::skills::Selection;
    for (slots, allowed) in [
        ([1, 2, 3, 0, 0], true),
        ([1, 3, 2, 0, 0], true),
        ([1, 2, 0, 0, 0], false),
    ] {
        let before = boundary();
        let mut s = results(&before).settle(&before).unwrap();
        s.skills.training = true;
        s.skills.guild_drill = true;
        s.loadouts[0].set_selection(Selection::default().with_slots(slots).unwrap());
        let dir = tempfile::tempdir().unwrap();
        let library = crate::library::Library::open(dir.path()).unwrap();
        library.insert_next("next-1", &s).unwrap();
        library.select("next-1").unwrap();
        let mut game = Session::open(dir.path()).unwrap();
        let map = game.request(json!({"op":"map"}));
        let path = map["view"]["routes"]
            .as_array()
            .unwrap()
            .iter()
            .find(|r| r["id"] == 3 && r["difficulty"] == 0)
            .unwrap();
        let reply=game.request(json!({"op":"depart","key":path["key"],"slots":["1","","","",""],"background":true,"repeat":true,"until_personal":{"id":"defense","hero_id":"1"}}));
        assert_eq!(reply["ok"], allowed, "{}", reply["error"]);
        if allowed {
            let read = Session::open(dir.path()).unwrap();
            let id = read.state.active.unwrap().attempt;
            assert_eq!(
                read.state.trails.company.series.orders[&id]
                    .until_personal
                    .unwrap()
                    .milestone
                    .id(),
                "defense"
            );
        } else {
            assert_eq!(game.state, s);
        }
    }
}
