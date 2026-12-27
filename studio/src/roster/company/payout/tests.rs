use super::*;
use crate::{
    campaign::{Command, company::Run, mission::Mission},
    growth::PersonalProgress,
    roster::company::Change,
    sorting::{Decision, Keep, Rule, Rules},
    treasury::Amount,
};
use std::num::NonZeroU128;

fn trio() -> State {
    let mut s = State::new(NonZeroU128::MIN, "test", "Г", "А").unwrap();
    for n in [2, 3] {
        s = s
            .apply(
                s.revision,
                Command::Company(Change::Join(HeroId::new(n).unwrap())),
            )
            .unwrap()
            .unwrap();
    }
    s
}

fn assign(s: &mut State, id: u64, slots: [u64; 5], route: u8, target: bool) {
    let mut departure = Departure {
        key: CURRENT.latest(route, 0).unwrap(),
        completed: 0,
        goal: None,
    };
    if target {
        departure.goal = Some(departure.draw(s.campaign, id).unwrap());
    }
    let (formation, item_ids) = s
        .locks()
        .unwrap()
        .prepare(&s.roster().unwrap(), &s.inventory, slots.map(HeroId::new))
        .unwrap();
    s.trails.company.runs.insert(
        id,
        Run {
            mission: Some(Mission::new(departure).unwrap()),
            formation,
            item_ids,
            tick: 0,
            route,
            room: ENCOUNTERS,
            paid_cycle: 0,
        },
    );
}

fn settle(s: &mut State, id: u64, cycle: u64, won: bool) -> Result<Option<Cycle>, &'static str> {
    let run = &s.trails.company.runs[&id];
    let formation = run.formation.clone();
    let departure = run.mission.as_ref().unwrap().departure;
    let members = formation
        .participants()
        .map(|hero| {
            (
                hero,
                Summary {
                    hero_hp: u32::from(won),
                    damage_taken: 10,
                    blocked: 0,
                    brace_blocked: 0,
                    interrupted: 0,
                    useful: [0; 4],
                },
            )
        })
        .collect::<Vec<_>>();
    apply_cycle(
        s,
        id,
        cycle,
        id,
        departure,
        &formation,
        Reports {
            won,
            steps: 90,
            members: &members,
        },
    )
}

#[test]
fn повтор_цикла_не_должен_менять_черновик() {
    let mut s = trio();
    assign(&mut s, 1, [1, 0, 2, 0, 0], 0, false);
    let after = s.inventory.last_item_id();
    let Some(Cycle::Won(p)) = settle(&mut s, 1, 1, true).unwrap() else {
        panic!()
    };
    assert_eq!(p.after, after);
    assert_eq!(p.grant.item_id, p.issued.id);
    assert_eq!(p.grant.metal, 2);
    let before = s.clone();
    assert_eq!(settle(&mut s, 1, 1, true), Ok(None));
    assert_eq!(s, before);
}

#[test]
fn пропуск_цикла_должен_отклоняться_до_выплаты() {
    let mut s = trio();
    assign(&mut s, 1, [1, 0, 0, 0, 0], 0, false);
    let before = s.clone();
    assert!(settle(&mut s, 1, 2, true).is_err());
    assert_eq!(s, before);
}

#[test]
fn переполнение_опыта_последнего_участника_должно_отменить_всю_выдачу() {
    let mut s = trio();
    assign(&mut s, 1, [2, 0, 0, 0, 3], 0, false);
    s.trails.company.companions[1].progress = PersonalProgress::restore(u64::MAX, None).unwrap();
    let before = s.clone();
    assert_eq!(
        settle(&mut s, 1, 1, true),
        Err("Не удалось начислить личный опыт.")
    );
    assert_eq!(s, before);
}

#[test]
fn авторазбор_должен_сохранить_цель_конкретной_отправки() {
    let mut s = trio();
    assign(&mut s, 1, [0, 2, 0, 0, 0], 0, true);
    s.sort_rules = Rules {
        automatic: true,
        green: Rule::Salvage,
        ..Rules::default()
    };
    let Some(Cycle::Won(p)) = settle(&mut s, 1, 1, true).unwrap() else {
        panic!()
    };
    let preview = s
        .sort_with_evidence(p.after, |item| p.evidence(item))
        .unwrap();
    assert_eq!(preview.rows().len(), 1);
    assert_eq!(preview.rows()[0].decision, Decision::Keep(Keep::Target));
    assert_eq!(s.inventory.item(p.issued.id).unwrap().issued(), p.issued);
}

#[test]
fn две_победы_и_поражение_должны_дать_две_выдачи_в_порядке_завершения() {
    let mut s = trio();
    for (id, route) in [(1, 0), (2, 1), (3, 2)] {
        assign(&mut s, id, [id, 0, 0, 0, 0], route, false);
    }
    let Some(Cycle::Won(first)) = settle(&mut s, 3, 1, true).unwrap() else {
        panic!()
    };
    assert_eq!(settle(&mut s, 2, 1, false), Ok(Some(Cycle::Lost)));
    assert_eq!(settle(&mut s, 2, 1, true), Ok(None));
    let Some(Cycle::Won(second)) = settle(&mut s, 1, 1, true).unwrap() else {
        panic!()
    };
    assert_eq!(second.after, first.issued.id);
    assert_eq!((first.grant.metal, second.grant.metal), (2, 0));
    assert_eq!(s.treasury.balance(), Amount { gold: 15, metal: 2 });
    assert_eq!(s.inventory.storage().len(), 2);
    assert_eq!(s.trails.company.away_xp, 60);
    let roster = s.roster().unwrap();
    assert_eq!(
        [1, 2, 3].map(|n| roster
            .hero(HeroId::new(n).unwrap())
            .unwrap()
            .progress
            .total_experience()),
        [25, 0, 60]
    );
}
