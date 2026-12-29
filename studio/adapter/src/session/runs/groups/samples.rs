use super::*;
use crate::session::{atlas, recover_write};

fn copy(s: &State) -> State {
    decode(&encode(s).unwrap()).unwrap()
}
fn add(s: State, hero: u64) -> State {
    let mut next = assign(s.clone(), hero);
    cycles::start(&s, &mut next).unwrap();
    copy(&next)
}
fn query(s: &State, hero: u64) -> Value {
    let map = atlas::view(s, "q").unwrap();
    let route = map["routes"]
        .as_array()
        .unwrap()
        .iter()
        .find(|r| r["id"] == 3 && r["difficulty"] == 0)
        .unwrap();
    let slots = [hero.to_string(), "".into(), "".into(), "".into(), "".into()];
    cycles::view(s, "q", route["key"].as_str().unwrap(), slots).unwrap()
}
fn timed(s: &State) -> Live {
    let mut live = results(s);
    for row in &mut live.pending {
        row.used = row.tick;
    }
    live.time.add(s, 60, live.pending.iter());
    live
}
fn finish(mut s: State) -> State {
    for _ in 0..3 {
        s = copy(&timed(&s).settle(&s).unwrap());
    }
    s
}
#[test]
fn полные_циклы_должны_сохранить_общее_окно_и_личные_зачёты() {
    let mut s = add(add(recruited(), 1), 2);
    s.trails.playback = Some(Playback::BACKGROUND);
    let mut delta = cycles::Time::default();
    delta.add(&s, 12, std::iter::empty());
    delta.apply(&mut s);
    let gold = s.treasury.balance().gold;
    let end = finish(s);
    let v = query(&end, 1);
    let groups = v["groups"].as_array().unwrap();
    assert_eq!(groups.len(), 2);
    for g in groups {
        assert_eq!(g["elapsed_units"], "192");
        assert_eq!(g["steps"], "45");
        assert_eq!(g["cycles"], "1");
        assert_eq!(g["loot"], "1");
        assert_eq!(g["members"][0]["mastery"]["basic"], "3");
    }
    assert_ne!(groups[0]["active_units"], groups[1]["active_units"]);
    assert_eq!(
        groups
            .iter()
            .map(|g| g["gold"].as_str().unwrap().parse::<u64>().unwrap())
            .sum::<u64>(),
        end.treasury.balance().gold - gold
    );
}
#[test]
fn разные_начала_не_должны_склеиваться_при_одинаковых_выплатах() {
    let mut s = add(recruited(), 1);
    let mut delta = cycles::Time::default();
    delta.add(&s, 4, std::iter::empty());
    delta.apply(&mut s);
    let end = finish(add(s, 2));
    let v = query(&end, 1);
    assert_eq!(v["matched"], true);
    assert_eq!(v["groups"].as_array().unwrap().len(), 1);
    assert_eq!(v["groups"][0]["slots"], json!(["1", "", "", "", ""]));
}
#[test]
fn неполный_цикл_и_смена_выбора_не_должны_давать_факт() {
    let s = add(recruited(), 1);
    let s = copy(&timed(&s).settle(&s).unwrap());
    assert_eq!(s.trails.company.samples.values().next().unwrap().ticks, 0);
    let mut end = copy(&timed(&s).settle(&s).unwrap());
    end = copy(&timed(&end).settle(&end).unwrap());
    assert_eq!(query(&end, 1)["matched"], true);
    end.skills.training = true;
    end.loadouts[0].set_selection(guild_systems::skills::Selection::from_ids([1, 0, 0]).unwrap());
    assert_eq!(query(&end, 1)["matched"], false);
    assert_eq!(query(&end, 1)["groups"], json!([]));
}
#[test]
fn потеря_ответа_не_должна_повторить_наблюдение() {
    let mut s = add(recruited(), 1);
    s.enable_series(Some(100)).unwrap();
    let id = s.active.unwrap().attempt;
    let mut before = copy(&timed(&s).settle(&s).unwrap());
    before = copy(&timed(&before).settle(&before).unwrap());
    let mut stale = timed(&before);
    let next = timed(&before).settle(&before).unwrap();
    let mut current = before.clone();
    recover_write(&mut current, &next, copy(&before));
    assert_eq!(current, before);
    recover_write(&mut current, &next, copy(&next));
    assert!(stale.settle(&current).is_err());
    let after = part(&current, 101);
    let a = &after.trails.company.samples[&id];
    assert_eq!((a.wins, a.elapsed), (1, 420));
    assert_eq!(part(&after, 101).trails.company.samples[&id].elapsed, 420);
}

#[test]
fn один_зал_двух_героев_должен_считать_время_группы_один_раз() {
    let before = recruited();
    let map = atlas::view(&before, "q").unwrap();
    let key = map["routes"]
        .as_array()
        .unwrap()
        .iter()
        .find(|r| r["id"] == 3 && r["difficulty"] == 0)
        .unwrap()["key"]
        .as_str()
        .unwrap();
    let cmd = atlas::depart(
        &before,
        "q",
        key,
        Some(["1", "2", "", "", ""].map(str::to_string)),
    )
    .unwrap();
    let mut s = before.apply(before.revision, cmd).unwrap().unwrap();
    cycles::start(&before, &mut s).unwrap();
    for _ in 0..3 {
        let mut live = timed(&s);
        let row = &mut live.pending[0];
        let mut other = row.member_reports[0];
        other.hero_id = HeroId::new(2).unwrap();
        other.useful.basic = 5;
        other.mastery = other.useful.mastery();
        row.member_reports.push(other);
        row.threats.push(row.threats[0].clone());
        s = copy(&live.settle(&s).unwrap());
    }
    let a = s.trails.company.samples.values().next().unwrap();
    assert_eq!((a.ticks, a.wins), (45, 1));
    assert_eq!(a.members[0].earned[0], 3);
    assert_eq!(a.members[1].earned[0], 9);
    assert_eq!(a.gold, s.trails.history.last_grant.unwrap().gold);
}

#[test]
fn поражение_должно_остаться_без_выдуманной_выдачи() {
    let s = add(recruited(), 1);
    let mut live = timed(&s);
    let row = &mut live.pending[0];
    let r = &mut row.member_reports[0];
    r.won = false;
    r.hero_hp = 0;
    r.damage_taken = 25;
    row.threats[0].pressure.contacts = 1;
    row.threats[0].pressure.hp_loss = 25;
    row.threats[0].fatal = Some(guild_systems::room::Fatal {
        actor_id: 1,
        action_id: 1,
        tick: 14,
        threat: "pressure".into(),
        phase: "opening".into(),
    });
    let end = copy(&live.settle(&s).unwrap());
    let a = end.trails.company.samples.values().next().unwrap();
    assert_eq!((a.losses, a.wins, a.gold, a.metal, a.xp), (1, 0, 0, 0, 0));
    assert_eq!(a.members[0].earned[0], 1);
}

#[test]
fn закрытое_окно_должно_различать_движение_паузу_и_остаток() {
    let mut s = add(recruited(), 1);
    s.trails.playback = Some(Playback {
        speed: guild_systems::tempo::Speed::Normal,
        paused: true,
    });
    let mut live = results(&s);
    let row = &mut live.pending[0];
    row.used = 0;
    row.pause_window_units = 2400;
    let mut delta = cycles::Time::default();
    delta.add(&s, 2400, std::iter::once(&*row));
    s.trails.playback.as_mut().unwrap().paused = false;
    row.remaining_budget = Budget::live(0, s.playback().unwrap()).unwrap();
    row.used = 2655;
    row.pause_window_units = 0;
    delta.add(&s, 11820, std::iter::once(&*row));
    delta.apply(&mut s);
    let mut end = finish(copy(&s));
    assert_eq!(
        query(&end, 1)["groups"][0]["activity"],
        json!({"active_units":"10800","paused_units":"2400","other_units":"1200"})
    );
    end.trails
        .company
        .samples
        .values_mut()
        .next()
        .unwrap()
        .paused = None;
    assert!(query(&copy(&end), 1)["groups"][0].get("activity").is_none());
}

#[test]
fn отказ_трёх_групп_должен_сохранить_общую_границу_и_личные_паузы() {
    let mut s = add(add(add(recruited(), 1), 2), 3);
    s.trails.playback = Some(Playback {
        speed: guild_systems::tempo::Speed::Normal,
        paused: true,
    });
    let id = s.active.unwrap().attempt;
    let mut live = results(&s);
    for row in &mut live.pending {
        row.used = row.tick;
        if row.run_id == id {
            row.member_reports.clear();
            row.used = 0;
            row.pause_window_units = 60;
        }
    }
    live.time.add(&s, 60, live.pending.iter());
    let next = copy(&live.settle(&s).unwrap());
    assert_eq!(next.revision, s.revision + 1);
    for (&n, a) in &next.trails.company.samples {
        assert_eq!(
            (a.elapsed, a.paused),
            (60, Some(if n == id { 60 } else { 0 }))
        );
    }
    let mut current = s.clone();
    recover_write(&mut current, &next, copy(&s));
    assert_eq!(current, s);
}

#[test]
fn две_серии_должны_сохранить_свои_версии_после_смены_зала_и_цикла() {
    let mut s = assign(recruited(), 1);
    let first = s.sequence();
    s.trails.company.runs.get_mut(&first).unwrap().focused_power = false;
    s.enable_series(None).unwrap();
    s = assign(copy(&s), 2);
    let second = s.sequence();
    s.enable_series(None).unwrap();
    for room in [2, 3, 1] {
        s = copy(&results(&s).settle(&s).unwrap());
        let live = Live::restore(&s).unwrap();
        for (id, focused) in [(first, false), (second, true)] {
            let n = s.attempt_for(id).unwrap();
            let run = &s.trails.company.runs[&n];
            assert_eq!((run.room, run.focused_power), (room, focused));
            assert_eq!(s.cycle(n), if room == 1 { 2 } else { 1 });
            let point = live.fleet.get(id).unwrap().checkpoint();
            let expected =
                crate::arena::Scenario::for_departure(run.mission.as_ref().unwrap().departure)
                    .unwrap()
                    .with_tactics();
            let expected = if focused {
                expected.with_focused_power()
            } else {
                expected
            };
            assert_eq!(point.scenario().unwrap(), &expected);
        }
    }
}

#[test]
fn итог_должен_брать_версию_удара_из_завершённого_назначения() {
    for focused in [false, true] {
        let mut s = assign(recruited(), 1);
        let id = s.sequence();
        s.trails.company.runs.get_mut(&id).unwrap().focused_power = focused;
        let done = finish(s);
        let archived = crate::session::views::archived(&done, id).unwrap();
        assert_eq!(archived["battle"]["focused_power"], focused);
    }
}

fn report_time(s: &State, n: u64) -> Value {
    let mut report = crate::session::views::archived(s, n).unwrap();
    rotation::describe(&mut report, s, n);
    cycles::attach_timing(&mut report, s, n);
    report
}

#[test]
fn время_отчёта_должно_остаться_личным_пока_вторая_группа_на_паузе() {
    let mut before = recruited();
    before.sort_rules = Rules {
        automatic: true,
        gray: Rule::Salvage,
        green: Rule::Salvage,
        blue: Rule::Salvage,
    };
    let path = atlas::offer(
        &before,
        "map",
        guild_systems::drops::atlas_data::get(4, 0).unwrap(),
    )
    .unwrap();
    let slots = ["1", "", "", "", ""].map(str::to_string);
    let cmd = atlas::depart(&before, "map", &path.key, Some(slots)).unwrap();
    let mut s = before.apply(before.revision, cmd).unwrap().unwrap();
    cycles::start(&before, &mut s).unwrap();
    let first = s.sequence();
    s = add(s, 2);
    let second = s.sequence();
    for _ in 0..3 {
        s.focus_run(second).unwrap();
        s.trails.playback = Some(Playback {
            speed: Speed::Normal,
            paused: true,
        });
        let mut live = results(&s);
        for row in &mut live.pending {
            if row.run_id == second {
                row.used = 0;
                row.pause_window_units = 60;
                row.member_reports.clear();
            } else {
                row.used = row.tick;
            }
        }
        live.time.add(&s, 60, live.pending.iter());
        s = copy(&live.settle(&s).unwrap());
    }
    let initial = report_time(&s, first);
    assert!(initial["income"].is_null());
    assert_eq!(initial["timing"]["cycles"], "1");
    assert_eq!(initial["timing"]["steps"], initial["steps"]);
    assert!(initial["timing"].get("activity").is_none());
    let saved = s.trails.company.samples[&first].clone();
    assert_eq!(saved.metal, 1);
    s.focus_run(second).unwrap();
    s.trails.playback = Some(Playback::BACKGROUND);
    s = copy(&timed(&s).settle(&s).unwrap());
    assert_eq!(report_time(&s, first)["timing"], initial["timing"]);
    for _ in 0..2 {
        s = copy(&timed(&s).settle(&s).unwrap());
    }
    let reopened = report_time(&s, first);
    assert_eq!(reopened["timing"]["active_units"], saved.active.to_string());
    assert_eq!(reopened["timing"]["activity"]["paused_units"], "0");
    assert_eq!(reopened["gold"], initial["gold"]);
    assert_eq!(reopened["auto_metal"], initial["auto_metal"]);
    assert_eq!(
        report_time(&s, second)["timing"]["activity"]["paused_units"],
        "180"
    );
    assert_eq!(s.trails.company.samples[&first].elapsed, 360);
    assert_eq!(s.trails.company.samples[&second].elapsed, 360);
    s.trails.company.samples.remove(&first);
    let missing = report_time(&s, first);
    assert!(missing.get("timing").is_none());
    assert_eq!(missing["gold"], initial["gold"]);
}

#[test]
fn время_отчёта_должно_включать_поражение_после_выдачи_серии() {
    let mut s = add(recruited(), 1);
    let id = s.sequence();
    s.trails.playback = Some(Playback {
        speed: Speed::Normal,
        paused: false,
    });
    s.enable_series(None).unwrap();
    s = finish(s);
    let n = s.attempt_for(id).unwrap();
    let mut live = timed(&s);
    let row = &mut live.pending[0];
    let r = &mut row.member_reports[0];
    r.won = false;
    r.hero_hp = 0;
    r.damage_taken = 25;
    row.threats[0].pressure.contacts = 1;
    row.threats[0].pressure.hp_loss = 25;
    row.threats[0].fatal = Some(guild_systems::room::Fatal {
        actor_id: 1,
        action_id: 1,
        tick: 14,
        threat: "pressure".into(),
        phase: "opening".into(),
    });
    let mut end = copy(&live.settle(&s).unwrap());
    let report = report_time(&end, n);
    assert_eq!(report["steps"], "15");
    assert_eq!(
        report["timing"],
        json!({"cycles":"2","steps":"60","active_units":"240",
        "activity":{"active_units":"240","paused_units":"0","other_units":"0"}})
    );
    assert_eq!(report["income"]["wins"], "1");
    assert_eq!(report["income"]["losses"], "1");
    assert_eq!(report["income"]["gold"], "6");
    assert_eq!(report["income"]["members"][0]["xp"], "30");
    end.trails.company.samples.get_mut(&id).unwrap().metal += 1;
    let mismatched = report_time(&end, n);
    assert!(mismatched.get("timing").is_none());
    assert_eq!(mismatched["income"], report["income"]);
}

#[test]
fn прошлый_выход_должен_совпасть_по_обоим_отрядам_и_закрытому_окну() {
    use crate::{company::teams::Review, session::teams::presentation};
    use guild_systems::drops::atlas_data;
    let mut s = add(add(recruited(), 1), 2);
    s.trails.playback = Some(Playback::BACKGROUND);
    let mut end = finish(s);
    let view = |s: &State, road| {
        let [a, b] =
            [3, road].map(|id| atlas::offer(s, "map", atlas_data::get(id, 0).unwrap()).unwrap());
        let places = [1, 2].map(|id| [id, 0, 0, 0, 0].map(HeroId::new));
        presentation(s, &Review::pair(s, [&a, &b], places).unwrap())
    };
    let v = view(&end, 3);
    let last = &v["last_split"];
    assert_eq!(last[0]["won"], true, "{v}");
    assert_eq!(last[1]["room"], 3);
    assert_eq!(last[0]["active_units"], "180");
    assert_eq!(last[1]["active_units"], "90");
    assert_eq!(last[1]["slots"], v["teams"][1]["slots"]);
    let other = view(&end, 0);
    assert_eq!(other["allowed"], true);
    assert!(other.get("last_split").is_none());
    assert!(other["teams"][1]["if_won"].is_object());
    let second = end.sequence();
    let mut changed = end.clone();
    changed.trails.company.samples.get_mut(&second).unwrap().key[0] ^= 1;
    assert!(view(&changed, 3).get("last_split").is_none());
    end.trails.company.samples.get_mut(&second).unwrap().window = second;
    assert!(view(&end, 3).get("last_split").is_none());
}

#[test]
fn прежнее_наблюдение_должно_завершиться_без_обещания_точного_совпадения() {
    let mut s = add(recruited(), 1);
    let n = s.active.unwrap().attempt;
    let a = crate::session::room::open(&s).unwrap();
    let old = a.legacy_key();
    assert_ne!(old, a.comparison_key().unwrap());
    s.trails.company.samples.get_mut(&n).unwrap().key = old;
    let end = finish(copy(&s));
    let sample = &end.trails.company.samples[&n];
    assert_eq!(sample.wins, 1);
    assert_eq!(sample.key, old);
    assert!(
        query(&end, 1)["groups"]
            .as_array()
            .is_none_or(|a| a.is_empty())
    );
}
