use super::*;
use guild_systems::{
    campaign::{Command, FOUNDER, mission::Mission, series::Halt},
    drops::atlas_data::{Departure, latest},
    room::{Fatal, Impact, Summary, ThreatReport},
    roster::company::Change,
    skills::{Action, Plan},
    treasury::{Amount, Treasury},
};
use std::num::NonZeroU128;

fn step(s: &State, cmd: Command) -> State {
    s.apply(s.revision, cmd).unwrap().unwrap()
}

fn send(s: &State, route: u8, difficulty: u8, hero: u64) -> State {
    let mission = Mission::new(Departure {
        key: latest(route, difficulty).unwrap(),
        completed: s.trails.completed(route, difficulty).unwrap(),
        goal: None,
    })
    .unwrap();
    step(
        s,
        Command::Dispatch(mission, [HeroId::new(hero), None, None, None, None]),
    )
}

// Только готовые вымышленные итоги, без запуска арены.
fn finish(mut s: State, won: bool) -> State {
    let id = s.active.unwrap().attempt;
    while let Some(point) = s.active.filter(|p| p.attempt == id) {
        let hero = s.run().unwrap().formation.participants().next().unwrap();
        let damage_taken = if won { 0 } else { 30 };
        s = step(
            &s,
            Command::TeamReport {
                point,
                won,
                steps: 30,
                healing: vec![[0; 4]],
                school_uses: vec![[0; 2]],
                reports: vec![(
                    hero,
                    Summary {
                        hero_hp: 30 - damage_taken,
                        damage_taken,
                        blocked: 0,
                        brace_blocked: 0,
                        interrupted: 0,
                        useful: [1, 0, 0, 0],
                    },
                )],
                threats: vec![ThreatReport {
                    pressure: Impact {
                        contacts: 1,
                        hp_loss: damage_taken,
                        ..Default::default()
                    },
                    flank: Default::default(),
                    heavy: Default::default(),
                    fatal: (!won).then(|| Fatal {
                        actor_id: 1,
                        action_id: 1,
                        tick: 20,
                        threat: "pressure".into(),
                        phase: "opening".into(),
                    }),
                }],
            },
        );
    }
    s
}

fn setup() -> State {
    let mut s = State::new(NonZeroU128::MIN, "test", "Г", "А").unwrap();
    for _ in 0..9 {
        s = step(&s, Command::Begin);
        for _ in 0..3 {
            s = step(
                &s,
                Command::Finish {
                    point: s.active.unwrap(),
                    won: true,
                    steps: 30,
                },
            );
        }
    }
    s.skills.training = true;
    s = finish(send(&s, 6, 0, 1), true);
    s = step(&s, Command::Company(Change::Join(HeroId::new(2).unwrap())));
    s.treasury = Treasury::from_validated(Amount { gold: 45, metal: 6 }, s.treasury.wins());
    s.trails.company.focus = Some(Research::GuildDrill);
    s.validate().unwrap();
    s
}

#[test]
fn посторонняя_победа_должна_пополнить_казну_без_вклада_в_выбранные_отряды() {
    let s = setup();
    let first = send(&s, 3, 0, 1);
    let mut tracking = Tracking::new(
        &s,
        Research::GuildDrill,
        [
            Group::new(
                latest(3, 0).unwrap(),
                [Some(FOUNDER), None, None, None, None],
                6,
            ),
            Group::new(
                latest(6, 1).unwrap(),
                [HeroId::new(2), None, None, None, None],
                9,
            ),
        ],
    );
    tracking.groups[0].bind(&first, first.sequence()).unwrap();
    let second = send(&first, 6, 1, 2);
    tracking.groups[1].bind(&second, second.sequence()).unwrap();
    let mut s = finish(second, false);
    s = finish(s, true);
    s = finish(send(&s, 6, 1, 1), true);
    let bytes = serde_json::to_vec(&tracking).unwrap();
    let restored: Tracking = serde_json::from_slice(&bytes).unwrap();
    let before = s.clone();
    let total = restored.contribution(&s);
    assert_eq!(total["gold"], "6");
    assert_eq!(total["expected_gold"], "15");
    assert_eq!(total["groups"][1]["losses"], "1");
    assert_eq!(total["complete"], true);
    assert_eq!(tracking.contribution(&s), total);
    assert_eq!(s, before);
    assert_eq!(s.treasury.balance(), Amount { gold: 60, metal: 6 });
    let plan = Plan::new(&s, &s.skills, FOUNDER, Action::GuildDrill).unwrap();
    let paid = step(&s, Command::Skill(Box::new(plan)));
    assert_eq!(paid.treasury.balance(), Amount::default());
    assert_eq!(restored.contribution(&paid), Value::Null);
    s.trails.company.previous.remove(0);
    let partial = restored.contribution(&s);
    assert_eq!(partial["complete"], false);
    assert_eq!(partial["groups"][0]["gold"], Value::Null);
    s.trails.company.previous.clear();
    assert!(restored.validate(&s).is_ok());
    let absent = restored.contribution(&s);
    assert_eq!(absent["gold"], Value::Null);
    assert_eq!(absent["groups"][1]["status"], "unknown");
}

fn with_remainder() -> State {
    use guild_systems::circle::{Circle, level};
    let mut s = setup();
    let wins = s.treasury.wins();
    s.circle = Circle::restore(&[(178, 4)], level(wins), 80, wins).unwrap();
    s.validate().unwrap();
    s
}

#[test]
fn вклад_должен_совпасть_с_начислением_и_отчётом_после_открытия() {
    use crate::{library::Library, session::Session, wire};
    let s = with_remainder();
    let before = s.treasury.balance().metal;
    let first = send(&s, 3, 0, 1);
    let id = first.sequence();
    let mut plan = Tracking::new(
        &s,
        Research::GuildDrill,
        [
            Group::new(
                latest(3, 0).unwrap(),
                first.run().unwrap().formation.slots(),
                6,
            ),
            Group::new(
                latest(6, 1).unwrap(),
                [HeroId::new(2), None, None, None, None],
                9,
            ),
        ],
    );
    plan.groups[0].bind(&first, id).unwrap();
    let second = send(&first, 6, 1, 2);
    plan.groups[1].bind(&second, second.sequence()).unwrap();
    let mut paid = finish(finish(second, false), true);
    wire::set_tracking(&mut paid, plan).unwrap();
    let bytes = wire::encode(&paid).unwrap();
    let saved = wire::decode(&bytes).unwrap();
    let dir = tempfile::tempdir().unwrap();
    let library = Library::open(dir.path()).unwrap();
    library.insert_next("next-1", &saved).unwrap();
    library.select("next-1").unwrap();
    let mut game = Session::open(dir.path()).unwrap();
    let report = game.request(json!({"op":"report","run_id":id.to_string()}));
    assert_eq!(report["view"]["circle_metal"], "1");
    assert_eq!(saved.treasury.balance().metal, before + 1);
    let plan = wire::tracking(&saved).unwrap().unwrap();
    let total = plan.contribution(&saved);
    assert_eq!(total["groups"][1]["metal"], "0");
    assert_eq!(total["groups"][0]["metal"], "1");
    assert_eq!(total["metal"], "1");
    assert!(wire::encode(&saved).unwrap() == bytes);
}

#[test]
fn серия_должна_учесть_только_прирост_без_второго_зачёта_последней_квитанции() {
    let s = with_remainder();
    let mut s = send(&s, 6, 0, 1);
    let first = s.sequence();
    s.enable_series(None).unwrap();
    let mut group = Group::new(latest(6, 0).unwrap(), s.run().unwrap().formation.slots(), 6);
    group.bind(&s, first).unwrap();
    let ctx = s.context(first).unwrap();
    let mut d = s.target_departure(first).unwrap();
    let mut s = finish(s, true);
    let base = Totals::read(
        &s.trails.company.series.orders[&first].income,
        s.circle.series_income(first),
    )
    .unwrap();
    d.completed += 1;
    s.repeat_cycle(first, Mission::new(d).unwrap(), ctx.playback, ctx.rules)
        .unwrap();
    let next = s.sequence();
    s.trails
        .company
        .series
        .orders
        .get_mut(&next)
        .unwrap()
        .stop(Halt::Manual);
    let s = finish(s, true);
    let mut start = group.start.unwrap();
    assert_eq!(group.credit(&s, start).unwrap().0.gold, 12);
    assert_eq!(group.credit(&s, start).unwrap().0.metal, 1);
    assert_eq!(base.metal, 1);
    start.baseline = Some(base);
    let (delta, running) = group.credit(&s, start).unwrap();
    assert_eq!(running, Credit::Done);
    assert_eq!((delta.wins, delta.gold, delta.metal), (1, 6, 0));
    start.baseline.as_mut().unwrap().gold = 13;
    assert!(group.credit(&s, start).is_none());
}

#[test]
fn перестановка_до_старта_должна_закрепить_фактические_места_для_дохода() {
    let s = setup();
    let mut group = Group::new(
        latest(6, 0).unwrap(),
        [Some(FOUNDER), HeroId::new(2), None, None, None],
        6,
    );
    let unrelated = send(&s, 6, 0, 1);
    assert!(group.bind(&unrelated, unrelated.sequence()).is_err());
    let slots = [None, HeroId::new(2), None, Some(FOUNDER), None];
    let d = Departure {
        key: group.key(),
        completed: 1,
        goal: None,
    };
    let mut after = step(&s, Command::Dispatch(Mission::new(d).unwrap(), slots));
    after.enable_series(None).unwrap();
    let id = after.sequence();
    group.bind(&after, id).unwrap();
    assert_eq!(group.slots(), slots);
    assert_eq!(
        group.credit(&after, group.start.unwrap()),
        Some((Totals::default(), Credit::Running))
    );
    group.slots.swap(1, 3);
    assert!(group.credit(&after, group.start.unwrap()).is_none());
}

#[test]
fn цена_возврата_не_должна_переносить_пополнение_между_сериями() {
    use guild_systems::sorting::{Rule, Rules, automatic::Change as Sort};
    let mut s = setup();
    s.sort_rules = Rules {
        automatic: true,
        gray: Rule::Salvage,
        green: Rule::Salvage,
        blue: Rule::Salvage,
    };
    s.treasury = Treasury::from_validated(Amount { gold: 45, metal: 0 }, s.treasury.wins());
    let mut s = send(&s, 6, 0, 2);
    s.enable_series(None).unwrap();
    let other = s.sequence();
    let mut s = send(&s, 3, 0, 1);
    s.enable_series(None).unwrap();
    let first = s.sequence();
    let mut plan = Tracking::new(
        &s,
        Research::GuildDrill,
        [
            Group::new(
                latest(3, 0).unwrap(),
                [Some(FOUNDER), None, None, None, None],
                6,
            ),
            Group::new(
                latest(6, 0).unwrap(),
                [HeroId::new(2), None, None, None, None],
                6,
            ),
        ],
    );
    plan.groups[0].bind(&s, first).unwrap();
    let mut s = finish(s, true);
    let item = s.last.unwrap().reward.unwrap().id;
    let income =
        |s: &State, n| crate::company::income::view(&s.trails.company.series.orders[&n].income, s);
    let earned = income(&s, first);
    assert_eq!(earned["auto_metal"], "1");
    s.treasury = s.treasury.pay(Amount { gold: 0, metal: 1 }).unwrap();
    s.revision += 1;
    assert!(Sort::restore(&s, &s.sort_history, item).is_err());
    let mut s = finish(s, true);
    let other_earned = income(&s, other);
    assert_eq!(other_earned["auto_metal"], "1");
    assert_eq!(s.treasury.balance().metal, 1);
    let change = Sort::restore(&s, &s.sort_history, item).unwrap();
    let credit = plan.contribution(&s);
    assert_eq!(credit["metal"], "1");
    assert_eq!(credit["groups"][1]["status"], "unstarted");
    s = step(&s, Command::Sorting(Box::new(change)));
    assert_eq!(s.treasury.balance().metal, 0);
    assert_eq!(income(&s, first), earned);
    assert_eq!(income(&s, other), other_earned);
    assert_eq!(plan.contribution(&s), credit);
    s.trails.company.focus = Some(Research::Watch);
    assert!(plan.contribution(&s).is_null());
}

#[test]
fn новая_отправка_должна_оставить_металл_без_квитанции_неизвестным() {
    use guild_systems::sorting::{Rule, Rules};
    let mut s = setup();
    s.sort_rules = Rules {
        automatic: true,
        gray: Rule::Salvage,
        green: Rule::Salvage,
        blue: Rule::Salvage,
    };
    let first = send(&s, 3, 0, 1);
    let mut plan = Tracking::new(
        &s,
        Research::GuildDrill,
        [
            Group::new(
                latest(3, 0).unwrap(),
                first.run().unwrap().formation.slots(),
                6,
            ),
            Group::new(
                latest(6, 1).unwrap(),
                [HeroId::new(2), None, None, None, None],
                9,
            ),
        ],
    );
    plan.groups[0].bind(&first, first.sequence()).unwrap();
    let paid = finish(first, true);
    let id = paid.last.unwrap().reward.unwrap().id;
    assert_eq!(plan.contribution(&paid)["metal"], "1");
    let started = send(&paid, 6, 1, 2);
    assert!(started.sort_history.entry(id).is_none());
    let restored: Tracking = serde_json::from_slice(&serde_json::to_vec(&plan).unwrap()).unwrap();
    let after = finish(started.clone(), true);
    for state in [started, after] {
        let saved = state.clone();
        let data = restored.contribution(&state);
        assert_eq!(data["complete"], false);
        assert_eq!(data["metal"], Value::Null);
        assert_eq!(data["groups"][0]["metal"], Value::Null);
        assert_eq!(data["groups"][0]["wins"], "1");
        assert_eq!(data["groups"][1]["status"], "unstarted");
        assert_eq!(data["gold"], "6");
        assert_eq!(restored.contribution(&state), data);
        assert_eq!(state, saved);
    }
}

#[test]
fn отмена_разбора_не_должна_отменять_отдельное_начисление() {
    use guild_systems::sorting::{Rule, Rules, automatic::Change as Sort};
    let mut s = with_remainder();
    s.sort_rules = Rules {
        automatic: true,
        gray: Rule::Salvage,
        green: Rule::Salvage,
        blue: Rule::Salvage,
    };
    let before = s.treasury.balance().metal;
    let first = send(&s, 3, 0, 1);
    let mut group = Group::new(
        latest(3, 0).unwrap(),
        first.run().unwrap().formation.slots(),
        6,
    );
    group.bind(&first, first.sequence()).unwrap();
    let paid = finish(first, true);
    let item = paid.last.unwrap().reward.unwrap().id;
    let start = group.start.unwrap();
    let metal = |s: &State| group.credit(s, start).unwrap().0.metal;
    assert_eq!(metal(&paid), 2);
    let undo = Sort::restore(&paid, &paid.sort_history, item).unwrap();
    let returned = step(&paid, Command::Sorting(Box::new(undo)));
    assert_eq!(metal(&returned), 1);
    assert_eq!(returned.treasury.balance().metal, before + 1);
}
