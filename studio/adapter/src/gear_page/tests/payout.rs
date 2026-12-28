use super::*;
use guild_systems::{
    campaign::{Command, mission::Mission},
    drops::atlas_data::{Departure, latest},
    room::Summary,
    roster::company::Change,
    skills::{Action, Plan, Secondary},
};

fn step(s: &State, command: Command) -> State {
    s.apply(s.revision, command).unwrap().unwrap()
}

fn first_win() -> State {
    let mut s = step(&state(), Command::Begin);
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
    s
}

#[test]
fn надевание_находки_должно_вернуть_точного_владельца_и_сохранить_казну() {
    let s = first_win();
    let find = s.last.unwrap().reward.unwrap();
    let mut s = step(&s, Command::Company(Change::Join(HeroId::new(2).unwrap())));
    let twin = s.inventory.issue(find.spec).unwrap();
    let hero = HeroId::new(2).unwrap();
    let attack = |s: &State| {
        stats(
            s.inventory.equipped(hero).unwrap(),
            &s.roster().unwrap().hero(hero).unwrap().progress,
        )
        .attack()
    };
    let after = step(&s, Command::Company(Change::Equip(hero, find.id)));
    assert_eq!((attack(&s), attack(&after)), (3, 8));
    assert_eq!(s.treasury, after.treasury);
    let id = find.id.get().to_string();
    let page = view_for(&after, hero, "fresh", Some(find.id), None).unwrap();
    let data = &page["find_compare"];
    assert_eq!(page["focus_id"], id);
    assert_eq!(data["hero_id"], "2");
    assert_eq!(data["focus_id"], id);
    assert_eq!(data["worn_id"], id);
    assert_eq!(data["items"].as_array().unwrap().len(), 1);
    assert_eq!(data["items"][0]["id"], id);
    assert_eq!(data["items"][0]["owner_id"], "2");
    assert_eq!(after.inventory.location(twin.id), Some(Location::Storage));
    assert!(
        after
            .apply(after.revision, Command::Equip(find.id))
            .is_err()
    );
    assert!(view(&after, "other", Some(find.id), None).is_err());
}

fn trained() -> State {
    let mut s = first_win();
    // В замере атака 8 без свойства первого трофея.
    let blade = issue(&mut s, ItemDef::Blade);
    s = step(&s, Command::Equip(blade));
    for id in 2..=3 {
        s = step(&s, Command::Company(Change::Join(HeroId::new(id).unwrap())));
    }
    let plan = Plan::new(&s, &s.skills, FOUNDER, Action::Training).unwrap();
    step(&s, Command::Skill(Box::new(plan)))
}

fn win(mut s: State, route: u8, size: usize, skill: Secondary, gold: u64, xp: u64) -> State {
    let plan = Plan::new(&s, &s.skills, FOUNDER, Action::Secondary(skill)).unwrap();
    s = step(&s, Command::Skill(Box::new(plan)));
    let before = s.clone();
    let departure = Departure {
        key: latest(route, 0).unwrap(),
        completed: 0,
        goal: None,
    };
    let slots = std::array::from_fn(|i| {
        if i < size {
            HeroId::new(i as u64 + 1)
        } else {
            None
        }
    });
    s = step(
        &s,
        Command::Dispatch(Mission::new(departure).unwrap(), slots),
    );
    assert!(s.run().unwrap().focused_power);
    let formation = &s.run().unwrap().formation;
    let members =
        crate::company::members(&s.roster().unwrap(), &s.inventory, &s.loadouts, formation)
            .unwrap();
    assert_eq!(
        members.iter().map(|m| m.0.attack()).collect::<Vec<_>>(),
        [8, 3, 3][..size]
    );
    for (i, (stats, build)) in members.iter().enumerate() {
        assert_eq!(stats.properties().count(), 0);
        assert!(build.passive.is_none() && build.branch.is_none());
        assert_eq!(build.secondary.is_some(), i == 0);
    }
    let scenario = crate::company::comparison::manual_scenario(departure).unwrap();
    for room in 1..=3 {
        let plan = crate::arena::Plan::with_scenario(
            scenario.clone(),
            room,
            17,
            &s.run().unwrap().formation,
            members.clone(),
        )
        .unwrap();
        let battle = crate::arena::advance(&plan, plan.start().unwrap(), 2500)
            .unwrap()
            .state;
        let (won, steps) = battle.result().unwrap();
        assert!(won);
        let rows = battle.member_reports();
        let command = Command::TeamReport {
            point: s.active.unwrap(),
            won,
            steps,
            threats: battle.threat_reports(),
            healing: rows
                .iter()
                .map(|r| {
                    let h = r.healing;
                    [h.given, h.received, h.uses, h.mastery]
                })
                .collect(),
            school_uses: rows.iter().map(|r| r.school_uses).collect(),
            reports: rows
                .iter()
                .map(|r| {
                    (
                        r.hero_id,
                        Summary {
                            hero_hp: r.hero_hp,
                            damage_taken: r.damage_taken,
                            blocked: r.blocked,
                            brace_blocked: r.brace_blocked,
                            interrupted: r.interrupted,
                            useful: r.useful.counts(),
                        },
                    )
                })
                .collect(),
        };
        s = step(&s, command.clone());
        assert!(s.apply(s.revision, command).is_err());
        if room < 3 {
            assert_eq!(s.treasury, before.treasury);
        }
    }
    let grant = s.trails.history.last_grant.unwrap();
    assert_eq!(
        (grant.key, grant.gold, grant.xp, grant.metal),
        (departure.key, gold, xp, 0)
    );
    assert_eq!(
        s.treasury.balance().gold,
        before.treasury.balance().gold + gold
    );
    assert_eq!(s.treasury.balance().metal, before.treasury.balance().metal);
    assert_eq!(s.last.unwrap().reward.unwrap().id, grant.item_id);
    for hero in slots.into_iter().flatten() {
        let total = |s: &State| {
            s.roster()
                .unwrap()
                .hero(hero)
                .unwrap()
                .progress
                .total_experience()
        };
        assert_eq!(total(&s), total(&before) + xp);
    }
    s
}

#[test]
fn смена_приёма_должна_сохранить_одну_выплату_и_личный_опыт_тройки() {
    let s = win(trained(), 1, 3, Secondary::Sweep, 7, 40);
    win(s, 2, 3, Secondary::BraceHit, 10, 60);
}

#[test]
fn одиночная_выплата_не_должна_дать_опыт_оставшимся_дома() {
    let s = win(trained(), 1, 1, Secondary::BraceHit, 7, 40);
    for id in 2..=3 {
        assert_eq!(
            s.roster()
                .unwrap()
                .hero(HeroId::new(id).unwrap())
                .unwrap()
                .progress
                .total_experience(),
            0
        );
    }
}
