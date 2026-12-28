use super::*;
use guild_systems::{
    campaign::{Command, FOUNDER, mission::Mission, series::Halt},
    drops::atlas_data::{Departure, latest},
    elapsed::Event,
    room::{Impact, Summary, ThreatReport},
    roster::company::Change,
    skills::{Branch, Healing, Plan, Secondary, Selection, milestones::Goal},
};

fn state() -> State {
    State::new(std::num::NonZeroU128::MIN, "test", "Г", "А").unwrap()
}
fn apply(s: &State, cmd: Command) -> State {
    s.apply(s.revision, cmd).unwrap().unwrap()
}
fn path(s: &State, hero: HeroId, goal: Milestone) -> Value {
    view(s, hero).unwrap()["alternatives"]
        .as_array()
        .unwrap()
        .iter()
        .find(|p| p["id"] == goal.id())
        .unwrap()
        .clone()
}

#[test]
fn два_получателя_должны_оставить_один_зачёт_только_лекарю() {
    let second = HeroId::new(2).unwrap();
    let third = HeroId::new(3).unwrap();
    let mut s = state();
    for hero in [second, third] {
        s = apply(&s, Command::Company(Change::Join(hero)));
    }
    s.skills.training = true;
    s.skills.guild_drill = true;
    s.skills.support.infirmary = true;
    s.progress.gain_experience(400).unwrap();
    let medic = Selection {
        secondary: Some(Secondary::Mend),
        branch: Some(Branch::Medic),
        passive: None,
    };
    s.loadouts[0].set_selection(medic);
    // Распределять остаток уже может только герой с открытой ветвью.
    s.skills
        .support
        .by_hero
        .insert(FOUNDER, Healing::from_counts([36, 36, 12, 12]));
    for (hero, selection, counts) in [
        (FOUNDER, medic, [5, 0, 1, 1]),
        (second, Selection::default(), [0, 3, 0, 0]),
        (third, Selection::default(), [0, 2, 0, 0]),
    ] {
        assert!(
            s.skills
                .credit_with_healing(hero, 3, 1, [0; 4], [0; 2], counts, selection)
                .unwrap()
        );
    }
    s.skills.support.validate(&s.skills).unwrap();
    for (hero, received) in [(second, 3), (third, 2)] {
        let p = path(&s, hero, Milestone::Medic);
        assert_eq!(s.skills.support.healing(hero).received, received);
        assert_eq!(p["uses"], 0);
        assert_eq!(p["return_step"]["hero_id"], hero.get().to_string());
        assert_eq!(p["return_step"]["action_id"], "mend");
        assert_eq!(p["return_step"]["reached"], false);
    }
    let p = path(&s, FOUNDER, Milestone::Medic);
    assert_eq!(p["uses"], 13);
    assert_eq!(p["return_step"]["status"], "done");
}

#[test]
fn возврат_из_перерыва_должен_предложить_ещё_не_выбранную_ветвь() {
    let mut s = state();
    for _ in 0..2 {
        s = apply(&s, Command::Begin);
        for _ in 0..3 {
            s = apply(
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
    s.skills.guild_drill = true;
    s.progress.gain_experience(400).unwrap();
    s.loadouts[0].set_selection(Selection::from_ids([2, 0, 0]).unwrap());
    let record = s.skills.heroes.entry(FOUNDER).or_default();
    record.last = Some((2, 3));
    record.mastery[3] = 11;
    let mission = Mission::new(Departure {
        key: latest(0, 0).unwrap(),
        completed: 2,
        goal: None,
    })
    .unwrap();
    s = apply(
        &s,
        Command::Dispatch(mission, [Some(FOUNDER), None, None, None, None]),
    );
    s.enable_series(Some(100)).unwrap();
    let id = s.active.unwrap().attempt;
    let goal = Goal {
        hero: FOUNDER,
        milestone: Milestone::Defense,
    };
    goal.admit(&s, &s.run().unwrap().formation).unwrap();
    let order = s.trails.company.series.orders.get_mut(&id).unwrap();
    order.until_personal = Some(goal);
    let elapsed = order.clock.propose(103, Event::Continue);
    order.clock = elapsed.next;
    order.away_units = elapsed.credited_secs * 240;
    order.last_away_units = order.away_units;
    let read = |s: &State| crate::wire::decode(&crate::wire::encode(s).unwrap()).unwrap();
    let action = |s: &State| path(s, FOUNDER, goal.milestone)["return_step"].clone();
    s = read(&s);
    assert_eq!(action(&s)["status"], "busy");
    // Подтверждённые итоги залов, без продвижения арены.
    for room in 1..=3 {
        s = apply(
            &s,
            Command::TeamReport {
                point: s.active.unwrap(),
                won: true,
                steps: 100,
                healing: vec![[0; 4]],
                school_uses: vec![[0; 2]],
                reports: vec![(
                    FOUNDER,
                    Summary {
                        hero_hp: 30,
                        damage_taken: 0,
                        blocked: 0,
                        brace_blocked: 0,
                        interrupted: 0,
                        useful: [0, 0, 0, u32::from(room == 3)],
                    },
                )],
                threats: vec![ThreatReport {
                    pressure: Impact {
                        contacts: 1,
                        ..Default::default()
                    },
                    flank: Default::default(),
                    heavy: Default::default(),
                    fatal: None,
                }],
            },
        );
    }
    let mut restored = read(&s);
    let order = &restored.trails.company.series.orders[&id];
    assert_eq!(order.halt, Some(Halt::Personal));
    assert_eq!(order.until_personal, Some(goal));
    let choice = action(&restored);
    assert_eq!(choice["reached"], true);
    assert_eq!(choice["status"], "ready");
    assert_eq!(choice["action_id"], "defense");
    assert_eq!(choice["hero_id"], FOUNDER.get().to_string());
    assert_eq!(restored, s);
    Plan::new(
        &restored,
        &restored.skills,
        FOUNDER,
        Action::Branch(Branch::Defense),
    )
    .unwrap()
    .apply(&mut restored)
    .unwrap();
    assert_eq!(action(&restored)["status"], "done");
}

#[test]
fn достигнутый_рубеж_должен_сохранить_ожидание_недостающего_металла() {
    use guild_systems::treasury::{Amount, Treasury};
    let mut s = state();
    s.skills.training = true;
    s.progress.gain_experience(400).unwrap();
    s.skills.heroes.entry(FOUNDER).or_default().mastery[2] = 12;
    s.loadouts[0].set_selection(Selection::from_ids([1, 0, 0]).unwrap());
    s.treasury = Treasury::from_validated(Amount { gold: 60, metal: 5 }, 5);
    let before = s.clone();
    let pending = path(&s, FOUNDER, Milestone::Assault);
    assert_eq!(pending["return_step"]["reached"], true);
    assert_eq!(pending["return_step"]["status"], "pending");
    assert_eq!(pending["return_step"]["action_id"], "guild_drill");
    assert_eq!(pending["missing"]["metal"], 1);
    assert_eq!(s, before);
    s.treasury = s.treasury.after_salvage(1).unwrap();
    let ready = path(&s, FOUNDER, Milestone::Assault);
    assert_eq!(ready["return_step"]["status"], "ready");
    assert_eq!(ready["return_step"]["action_id"], "guild_drill");
    assert!(!s.skills.guild_drill);
}
