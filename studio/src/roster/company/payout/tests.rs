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
            focused_power: true,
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

fn parallel(target: bool) -> State {
    let mut s = trio();
    assign(&mut s, 1, [1, 0, 0, 0, 0], 0, false);
    assign(&mut s, 2, [0, 2, 0, 0, 0], 1, target);
    s.active = Some(crate::campaign::Checkpoint {
        attempt: 2,
        encounter: ENCOUNTERS,
        completed_steps: 180,
    });
    s.sort_history = crate::sorting::History::new(s.latest_attempt());
    s.sort_rules = Rules {
        automatic: true,
        gray: Rule::Salvage,
        green: Rule::Salvage,
        blue: Rule::Salvage,
    };
    s
}

fn payout(s: &mut State, id: u64) -> Payout {
    let Some(Cycle::Won(p)) = settle(s, id, 1, true).unwrap() else {
        panic!()
    };
    s.last = Some(crate::campaign::Outcome {
        attempt: id,
        encounter: ENCOUNTERS,
        steps: 270,
        reward: Some(p.issued),
        salvaged: false,
    });
    p
}

#[test]
fn возврат_ранней_находки_должен_сохранить_последний_итог_другого_отряда() {
    use crate::{
        salvage::Review,
        sorting::{History, automatic::Change as Sort},
    };
    let mut s = parallel(false);
    let earlier = payout(&mut s, 2);
    s.sort_payouts(&[earlier]).unwrap();
    let later = payout(&mut s, 1);
    s.sort_payouts(&[later]).unwrap();
    assert!(s.last.unwrap().salvaged);
    let last = s.last;
    let counter = s.inventory.last_item_id();
    let older = earlier.issued.id;
    let saved = s.sort_history.snapshot();
    assert_eq!(saved.entries.len(), 2);
    s.sort_history = History::restore(s.latest_attempt(), &s.inventory, saved).unwrap();
    let restore = Sort::restore(&s, &s.sort_history, older).unwrap();
    let before = s.treasury.balance();
    restore.apply(&mut s).unwrap();
    assert_eq!(s.last, last);
    assert_eq!(s.treasury.balance().metal, before.metal - 1);
    assert_eq!(s.inventory.item(older).unwrap().issued(), earlier.issued);
    assert_eq!(s.inventory.last_item_id(), counter);
    assert!(s.sort_history.entry(older).unwrap().returned);
    assert!(!s.sort_history.entry(later.issued.id).unwrap().returned);
    Review::new(&s, &[older]).unwrap().apply(&mut s).unwrap();
    let after = s.clone();
    assert!(restore.apply(&mut s).is_err());
    assert!(Sort::restore(&s, &s.sort_history, older).is_err());
    assert_eq!(s, after);
    assert_eq!(s.last, last);
}

#[test]
fn одна_партия_должна_различать_цель_и_чужую_выдачу_по_номеру() {
    let mut s = parallel(true);
    let protected = payout(&mut s, 2);
    let unknown = s.inventory.issue(protected.issued.spec).unwrap();
    let ordinary = payout(&mut s, 1);
    let report = s.sort_payouts(&[ordinary, protected]).unwrap();
    assert_eq!(report.summary().salvaged, 1);
    assert_eq!(report.rows()[0].decision, Decision::Keep(Keep::Target));
    assert_eq!(report.rows()[1].decision, Decision::Keep(Keep::Unknown));
    assert_eq!(s.inventory.item(unknown.id).unwrap().issued(), unknown);
    assert_eq!(
        s.inventory.item(protected.issued.id).unwrap().issued(),
        protected.issued
    );
    assert!(s.inventory.item(ordinary.issued.id).is_none());
    let after = s.clone();
    assert_eq!(
        s.sort_payouts(&[ordinary, protected])
            .unwrap()
            .summary()
            .salvaged,
        0
    );
    assert_eq!(s, after);
}

#[test]
fn повтор_одной_выдачи_в_партии_должен_отклоняться_до_разбора() {
    let mut s = parallel(false);
    let p = payout(&mut s, 1);
    let before = s.clone();
    assert!(s.sort_payouts(&[p, p]).is_err());
    assert_eq!(s, before);
}

#[test]
fn смена_ревизии_не_должна_разрешать_разбор_прежней_выдачи() {
    let mut s = parallel(false);
    let p = payout(&mut s, 1);
    s.revision += 1;
    let before = s.clone();
    assert!(s.sort_payouts(&[p]).is_err());
    assert_eq!(s, before);
}

#[test]
fn два_отряда_должны_блокировать_свои_наборы_и_умения_оставляя_свободного_героя() {
    use crate::{
        loadouts::{Plan as Outfit, Preset},
        skills::{Action, Plan as Skill, Secondary},
    };
    let mut s = parallel(false);
    s.skills.training = true;
    for n in 1..=3 {
        let hero = HeroId::new(n).unwrap();
        let skill = Skill::new(&s, &s.skills, hero, Action::Secondary(Secondary::Sweep)).unwrap();
        let outfit = Outfit::new(&s, hero, Preset::Second, Some("Запас"));
        assert_eq!(skill.reason().is_none(), n == 3);
        assert_eq!(outfit.is_ok(), n == 3);
    }
}

#[test]
fn расхождение_занятости_после_просмотра_должно_сохранить_вещи_и_казну() {
    use crate::salvage::Review;
    let mut s = parallel(false);
    let p = payout(&mut s, 1);
    let review = Review::new(&s, &[p.issued.id]).unwrap();
    s.trails
        .company
        .runs
        .get_mut(&2)
        .unwrap()
        .item_ids
        .push(p.issued.id);
    let before = s.clone();
    assert!(review.apply(&mut s).is_err());
    assert_eq!(
        s.sort_payouts(&[p]).unwrap().rows()[0].decision,
        Decision::Keep(Keep::Unknown)
    );
    assert_eq!(s, before);
}

#[test]
fn ручной_разбор_из_двух_приходов_должен_изменить_только_совпавший_итог() {
    use crate::salvage::Review;
    let mut s = parallel(false);
    let earlier = payout(&mut s, 2);
    let later = payout(&mut s, 1);
    let last = s.last;
    Review::new(&s, &[earlier.issued.id])
        .unwrap()
        .apply(&mut s)
        .unwrap();
    assert_eq!(s.last, last);
    Review::new(&s, &[later.issued.id])
        .unwrap()
        .apply(&mut s)
        .unwrap();
    assert!(s.last.unwrap().salvaged);
    assert!(s.sort_history.snapshot().entries.is_empty());
}

#[test]
fn занятые_вещи_двух_отрядов_не_должны_переходить_к_свободному_герою() {
    use crate::roster::company::Exchange;
    let s = parallel(false);
    let locks = s.locks().unwrap();
    let roster = s.roster().unwrap();
    for run in s.trails.company.runs.values() {
        let item = run.item_ids[0];
        assert!(
            Exchange::new(
                &roster,
                &s.inventory,
                &locks,
                s.revision,
                HeroId::new(3).unwrap(),
                item
            )
            .is_err()
        );
    }
}

#[test]
fn сводка_должна_различать_цель_и_личное_владение_двух_отрядов() {
    use crate::skills::Selection;
    use income::Income;
    let mut s = parallel(true);
    let first = s.trails.company.runs[&1].formation.clone();
    let second = s.trails.company.runs[&2].formation.clone();
    let mut a = Income::start(&first, &s).unwrap();
    let mut b = Income::start(&second, &s).unwrap();
    let other = HeroId::new(2).unwrap();
    s.skills
        .credit(HeroId::FIRST, 1, 1, [3, 0, 0, 0], Selection::default())
        .unwrap();
    s.skills
        .credit(other, 2, 1, [0, 1, 0, 0], Selection::default())
        .unwrap();
    let target = payout(&mut s, 2);
    let plain = payout(&mut s, 1);
    s.sort_payouts(&[target, plain]).unwrap();
    let before = s.clone();
    assert!(a.record(1, &Cycle::Won(target), &first, &s).is_err());
    a.record(1, &Cycle::Won(plain), &first, &s).unwrap();
    b.record(1, &Cycle::Won(target), &second, &s).unwrap();
    let (a, b) = (a.snapshot(), b.snapshot());
    assert_eq!(
        (a.xp, a.gold, a.metal, a.auto_metal, a.salvaged, a.targets),
        (25, 5, 1, 1, 1, 0)
    );
    assert_eq!(
        (b.xp, b.gold, b.metal, b.auto_metal, b.salvaged, b.targets),
        (40, 7, 2, 0, 0, 1)
    );
    assert_eq!(a.mastery.as_ref().unwrap()[0].gained, [3, 0, 0, 0, 0, 0]);
    assert_eq!(b.mastery.as_ref().unwrap()[0].gained, [0, 1, 0, 0, 0, 0]);
    assert_eq!(s, before);
}

#[test]
fn сводка_должна_отвергать_пропуск_и_игнорировать_повтор_после_переноса() {
    let mut s = parallel(false);
    let formation = s.trails.company.runs[&1].formation.clone();
    let mut income = income::Income::default();
    let p = payout(&mut s, 1);
    let won = Cycle::Won(p);
    assert!(income.record(2, &won, &formation, &s).is_err());
    assert!(income.record(1, &won, &formation, &s).unwrap());
    let mut loaded = income::Income::restore(income.snapshot().clone()).unwrap();
    assert!(!loaded.record(1, &won, &formation, &s).unwrap());
    assert!(loaded.record(2, &won, &formation, &s).is_err());
    assert_eq!(loaded, income);
    assert!(loaded.record(2, &Cycle::Lost, &formation, &s).unwrap());
    assert_eq!(
        (
            loaded.cycles(),
            loaded.snapshot().losses,
            loaded.snapshot().gold
        ),
        (2, 1, 5)
    );
}

#[test]
fn сводка_должна_ограничивать_список_номеров_без_потери_суммы() {
    let mut s = parallel(false);
    let formation = s.trails.company.runs[&1].formation.clone();
    let mut income = income::Income::default();
    let count = income::RECENT as u64 + 1;
    for cycle in 1..=count {
        let won = settle(&mut s, 1, cycle, true).unwrap().unwrap();
        income.record(cycle, &won, &formation, &s).unwrap();
    }
    let snap = income.snapshot();
    assert_eq!(snap.recent_ids.len(), income::RECENT);
    assert_eq!(
        snap.recent_ids.last().copied(),
        Some(s.inventory.last_item_id())
    );
    assert_eq!(
        (snap.wins, snap.gold, snap.xp),
        (count, count * 5, count * 25)
    );
}

#[test]
fn цель_набора_должна_закрепить_только_первую_выдачу_даже_при_одинаковых_вещах() {
    use crate::loadouts::{Preset, target::Target};
    let mut s = trio();
    let mut d = Departure {
        key: CURRENT.latest(0, 0).unwrap(),
        completed: 0,
        goal: None,
    };
    d.goal = Some(d.draw(s.campaign, 1).unwrap());
    let mut target = Target::new(&s, HeroId::FIRST, Preset::Second, d, true).unwrap();
    assign(&mut s, 1, [1, 0, 0, 0, 0], 0, true);
    let Some(Cycle::Won(first)) = settle(&mut s, 1, 1, true).unwrap() else {
        panic!()
    };
    let Some(Cycle::Won(second)) = settle(&mut s, 1, 2, true).unwrap() else {
        panic!()
    };
    assert_eq!(first.issued.spec, second.issued.spec);
    assert!(target.record(&mut s, &Cycle::Won(first)).unwrap());
    assert!(!target.record(&mut s, &Cycle::Won(second)).unwrap());
    assert_eq!(target.found, Some(first.issued.id));
    assert!(s.inventory.item(first.issued.id).unwrap().pinned());
    assert!(!s.inventory.item(second.issued.id).unwrap().pinned());
    assert!(target.plan(&s).is_err());
    s.sort_rules = Rules {
        automatic: true,
        green: Rule::Salvage,
        ..Rules::default()
    };
    s.sort_payouts(&[first, second]).unwrap();
    assert!(s.inventory.item(first.issued.id).is_some());
    assert!(s.inventory.item(second.issued.id).is_some());
}

#[test]
fn сводка_должна_разрешать_только_один_резерв_на_зал() {
    let mut s = parallel(false);
    let formation = s.trails.company.runs[&1].formation.clone();
    let mut income = income::Income::start(&formation, &s).unwrap();
    let won = Cycle::Won(payout(&mut s, 1));
    income.record(1, &won, &formation, &s).unwrap();
    let mut snap = income.snapshot().clone();
    snap.mastery.as_mut().unwrap()[0].gained = [0, 0, 9, 3, 0, 0];
    assert!(income::Income::restore(snap.clone()).is_ok());
    snap.mastery.as_mut().unwrap()[0].gained = [0, 0, 9, 4, 0, 0];
    assert!(income::Income::restore(snap.clone()).is_err());
    snap.mastery.as_mut().unwrap()[0].gained = [0, 0, 9, 0, 1, 0];
    assert!(income::Income::restore(snap).is_err());
}

#[test]
fn один_приём_не_должен_производить_избыточное_владение() {
    let mut s = parallel(false);
    let formation = s.trails.company.runs[&1].formation.clone();
    let mut income = income::Income::start(&formation, &s).unwrap();
    let won = Cycle::Won(payout(&mut s, 1));
    income.record(1, &won, &formation, &s).unwrap();
    let mut snap = income.snapshot().clone();
    let row = &mut snap.mastery.as_mut().unwrap()[0];
    row.gained = [0, 0, 9, 0, 0, 0];
    row.extra = [0, 1];
    assert!(income::Income::restore(snap).is_err());
}

#[test]
fn сводка_не_должна_создавать_зачёты_сверх_сохранённых_у_героя() {
    let mut s = parallel(false);
    let formation = s.trails.company.runs[&1].formation.clone();
    let mut income = income::Income::start(&formation, &s).unwrap();
    let won = Cycle::Won(payout(&mut s, 1));
    income.record(1, &won, &formation, &s).unwrap();
    let mut snap = income.snapshot().clone();
    snap.mastery.as_mut().unwrap()[0].extra = [1, 0];
    assert!(
        income::Income::restore(snap)
            .unwrap()
            .validate(&formation, &s)
            .is_err()
    );
}
