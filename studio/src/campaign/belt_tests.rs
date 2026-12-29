use super::*;
use crate::{
    campaign::{Command, FOUNDER, mission::Mission},
    drops::atlas_data::{Departure, latest},
    room::{Fatal, Impact, ThreatReport},
};
use std::num::NonZeroU128;

const SOLO: [Option<HeroId>; 5] = [Some(FOUNDER), None, None, None, None];

fn state() -> State {
    let mut s = State::new(NonZeroU128::MIN, "test", "Г", "А").unwrap();
    s.skills.training = true;
    s.skills.schools.nodes = [true; 2];
    s.skills.support.infirmary = true;
    s
}

fn select(s: &mut State, slots: [u8; 5]) {
    s.loadouts[0].set_selection(Selection::default().with_slots(slots).unwrap());
}

fn dispatch(s: &mut State) -> u64 {
    dispatch_team(s, SOLO)
}

fn dispatch_team(s: &mut State, team: [Option<HeroId>; 5]) -> u64 {
    let mission = Mission::new(Departure {
        key: latest(0, 0).unwrap(),
        completed: s.trails.completed(0, 0).unwrap(),
        goal: None,
    })
    .unwrap();
    *s = s
        .apply(s.revision, Command::Dispatch(mission, team))
        .unwrap()
        .unwrap();
    s.active.unwrap().attempt
}

// Один закрытый зал без награды. Условные данные не зависят от баланса арены.
fn loss(useful: [u32; 4], received: u32) -> (Summary, ThreatReport) {
    let loss = 30 + received;
    let report = Summary {
        hero_hp: 0,
        damage_taken: loss,
        blocked: 0,
        brace_blocked: 0,
        interrupted: 0,
        useful,
    };
    let threat = ThreatReport {
        pressure: Impact {
            contacts: 3,
            hp_loss: loss,
            ..Default::default()
        },
        flank: Default::default(),
        heavy: Default::default(),
        fatal: Some(Fatal {
            actor_id: 1,
            action_id: 12,
            tick: 360,
            threat: "pressure".into(),
            phase: "opening".into(),
        }),
    };
    (report, threat)
}

fn finish(s: &mut State, useful: [u32; 4], school: [u32; 2], healing: [u32; 4]) {
    let (report, threat) = loss(useful, healing[1]);
    let command = Command::TeamReport {
        point: s.active.unwrap(),
        won: false,
        steps: 361,
        reports: vec![(FOUNDER, report)],
        school_uses: vec![school],
        healing: vec![healing],
        threats: vec![threat],
    };
    *s = s.apply(s.revision, command).unwrap().unwrap();
}

fn mixed() -> (State, u64) {
    let mut s = state();
    select(&mut s, [2, 3, 4, 5, 6]);
    let n = dispatch(&mut s);
    finish(&mut s, [1, 0, 1, 1], [1, 1], [3, 3, 1, 1]);
    select(&mut s, [1, 0, 0, 0, 0]);
    (s, n)
}

#[test]
fn история_должна_сохранить_пять_полезных_приёмов_после_смены_набора() {
    let (mut s, n) = mixed();
    s.validate().unwrap();
    dispatch(&mut s);
    finish(&mut s, [1, 1, 0, 0], [0; 2], [0; 4]);
    assert_eq!(s.trails.company.previous[0].end.attempt, n);
    assert_eq!(s.trails.company.belts[&(n, FOUNDER)], [2, 3, 4, 5, 6]);
    s.validate().unwrap();
}

#[test]
fn отправление_должно_сохранить_даже_полностью_пустой_явный_набор() {
    let mut s = state();
    select(&mut s, [0; 5]);
    let s = s
        .apply(s.revision, Command::SendParty(0, SOLO))
        .unwrap()
        .unwrap();
    assert_eq!(
        s.trails.company.belts[&(s.active.unwrap().attempt, FOUNDER)],
        [0; 5]
    );
}

#[test]
fn изменение_порядка_заблокированных_мест_должно_быть_отклонено() {
    let mut s = state();
    select(&mut s, [2, 1, 8, 3, 7]);
    let n = dispatch(&mut s);
    s.trails.company.belts.insert((n, FOUNDER), [2, 1, 8, 7, 3]);
    assert!(s.validate().is_err());
}

#[test]
fn активная_вылазка_не_должна_терять_явные_пустые_места() {
    let mut s = state();
    select(&mut s, [0; 5]);
    let n = dispatch(&mut s);
    s.trails.company.belts.remove(&(n, FOUNDER));
    assert!(s.validate().is_err());
}

#[test]
fn лечение_на_пятом_месте_должно_включать_поддержку() {
    let mut s = state();
    select(&mut s, [2, 1, 8, 7, 6]);
    let n = dispatch(&mut s);
    assert!(s.support_run(n));
}

#[test]
fn получатель_лечения_не_должен_занимать_им_место_в_своём_наборе() {
    use crate::roster::company::Change;
    let mut s = state();
    let other = HeroId::new(2).unwrap();
    s = s
        .apply(s.revision, Command::Company(Change::Join(other)))
        .unwrap()
        .unwrap();
    select(&mut s, [2, 0, 0, 0, 6]);
    s.loadouts[1].set_selection(Selection::default().with_slots([0; 5]).unwrap());
    dispatch_team(&mut s, [Some(FOUNDER), Some(other), None, None, None]);
    let (a, first) = loss([1, 0, 1, 0], 0);
    let (b, second) = loss([1, 0, 0, 0], 3);
    let command = Command::TeamReport {
        point: s.active.unwrap(),
        won: false,
        steps: 361,
        reports: vec![(FOUNDER, a), (other, b)],
        school_uses: vec![[0; 2]; 2],
        healing: vec![[3, 0, 1, 1], [0, 3, 0, 0]],
        threats: vec![first, second],
    };
    s = s.apply(s.revision, command).unwrap().unwrap();
    select(&mut s, [1, 0, 0, 0, 0]);
    s.validate().unwrap();
}

#[test]
fn отчёт_без_снимка_не_должен_разрешать_несколько_обычных_приёмов() {
    let (mut s, n) = mixed();
    s.trails.company.belts.remove(&(n, FOUNDER));
    assert!(s.validate().is_err());
}

#[test]
fn прежний_набор_не_должен_создавать_новую_запись() {
    let mut s = state();
    select(&mut s, [1, 2, 8, 0, 0]);
    dispatch(&mut s);
    finish(&mut s, [1, 1, 1, 0], [0; 2], [0; 4]);
    assert!(s.trails.company.belts.is_empty());
}

#[test]
fn прежний_отчёт_не_должен_получить_право_на_второй_приём_из_текущего_набора() {
    let mut s = state();
    select(&mut s, [1, 2, 0, 0, 0]);
    dispatch(&mut s);
    finish(&mut s, [1, 0, 1, 0], [0; 2], [0; 4]);
    select(&mut s, [2, 3, 0, 0, 0]);
    s.trails.company.last_team.as_mut().unwrap().1[0].useful[3] = 1;
    assert!(s.validate().is_err());
}

#[test]
fn отчёт_не_должен_засчитать_снятое_усиление() {
    let mut s = state();
    select(&mut s, [0, 0, 0, 0, 1]);
    let n = dispatch(&mut s);
    finish(&mut s, [0, 1, 0, 0], [0; 2], [0; 4]);
    s.trails.company.belts.insert((n, FOUNDER), [0; 5]);
    assert!(s.validate().is_err());
}

#[test]
fn история_не_должна_принимать_лечение_без_навыка_у_автора() {
    let (mut s, n) = mixed();
    s.trails.company.belts.insert((n, FOUNDER), [2, 3, 4, 5, 0]);
    assert!(s.validate().is_err());
}

#[test]
fn архив_не_должен_принимать_невыбранный_приём_школы() {
    let (mut s, n) = mixed();
    dispatch(&mut s);
    finish(&mut s, [1, 0, 0, 0], [0; 2], [0; 4]);
    s.trails.company.belts.insert((n, FOUNDER), [2, 3, 0, 5, 6]);
    assert!(s.validate().is_err());
}

#[test]
fn архив_не_должен_принимать_лишний_зачёт_выбранной_школы() {
    let (mut s, _) = mixed();
    dispatch(&mut s);
    finish(&mut s, [1, 0, 0, 0], [0; 2], [0; 4]);
    s.trails.company.previous[0].schools[0][1] = 2;
    assert!(s.validate().is_err());
}

#[test]
fn отчёт_не_должен_принимать_лишний_зачёт_выбранного_приёма() {
    let (mut s, _) = mixed();
    s.trails.company.last_team.as_mut().unwrap().1[0].useful[2] = 2;
    assert!(s.validate().is_err());
}

#[test]
fn дополнительное_снятие_щита_должно_требовать_пробой_в_снимке() {
    let mut s = state();
    select(&mut s, [3, 0, 0, 0, 0]);
    let n = dispatch(&mut s);
    finish(&mut s, [1, 0, 0, 1], [0; 2], [0; 4]);
    s.trails.company.shield_bonus.insert(n, vec![1]);
    assert!(s.validate().is_err());
}

#[test]
fn история_должна_проверять_доступность_даже_неиспользованных_мест() {
    let mut s = state();
    select(&mut s, [0; 5]);
    let n = dispatch(&mut s);
    finish(&mut s, [1, 0, 0, 0], [0; 2], [0; 4]);
    s.skills.schools.nodes[0] = false;
    s.trails.company.belts.insert((n, FOUNDER), [0, 0, 0, 0, 9]);
    assert!(s.validate().is_err());
}

#[test]
fn недопустимые_места_и_дублирование_прежнего_формата_должны_быть_отклонены() {
    let mut s = state();
    select(&mut s, [0; 5]);
    let n = dispatch(&mut s);
    finish(&mut s, [1, 0, 0, 0], [0; 2], [0; 4]);
    for slots in [[2, 0, 0, 2, 0], [0, 0, 0, 0, 255], [1, 2, 8, 0, 0]] {
        s.trails.company.belts.insert((n, FOUNDER), slots);
        assert!(s.validate().is_err());
    }
}

#[test]
fn резерв_должен_оставить_место_для_другого_приёма_школы() {
    let mut s = state();
    s.progress.gain_experience(100).unwrap();
    select(&mut s, [2, 5, 8, 0, 7]);
    s.loadouts[0].restore_reserves([2, 0, 0]).unwrap();
    let n = dispatch(&mut s);
    finish(&mut s, [0, 0, 1, 1], [0, 1], [0; 4]);
    select(&mut s, [0; 5]);
    s.validate().unwrap();
    s.trails.company.belts.insert((n, FOUNDER), [2, 5, 8, 1, 7]);
    assert!(s.validate().is_err());
}

#[test]
fn реакция_должна_остаться_привязанной_к_первому_приёму_снимка() {
    let mut s = state();
    s.progress.gain_experience(400).unwrap();
    s.skills.guild_drill = true;
    select(&mut s, [2, 3, 4, 0, 0]);
    for _ in 0..4 {
        dispatch(&mut s);
        finish(&mut s, [0, 0, 3, 0], [0; 2], [0; 4]);
    }
    let mut choice = s.loadouts[0].selection();
    choice.branch = Some(Branch::Assault);
    s.loadouts[0].set_selection(choice);
    s.loadouts[0].restore_reactions([1, 0, 0]).unwrap();
    let n = dispatch(&mut s);
    finish(&mut s, [0, 0, 1, 1], [1, 0], [0; 4]);
    select(&mut s, [0; 5]);
    s.validate().unwrap();
    s.trails.company.belts.insert((n, FOUNDER), [3, 2, 4, 0, 0]);
    assert!(s.validate().is_err());
}

#[test]
fn чужая_запись_не_должна_прикрепляться_к_отчёту() {
    let (mut s, n) = mixed();
    s.trails
        .company
        .belts
        .insert((n, HeroId::new(2).unwrap()), [0; 5]);
    assert!(s.validate().is_err());
}

#[test]
fn отзыв_должен_освободить_только_снимок_отозванной_попытки() {
    let (mut s, first) = mixed();
    select(&mut s, [0; 5]);
    let recalled = dispatch(&mut s);
    s.recall_for_chapter(&[FOUNDER], 100).unwrap();
    assert!(s.trails.company.belts.contains_key(&(first, FOUNDER)));
    assert!(!s.trails.company.belts.contains_key(&(recalled, FOUNDER)));
}

#[test]
fn вытеснение_отчёта_должно_освободить_его_снимок() {
    let mut s = state();
    select(&mut s, [0; 5]);
    for _ in 0..4 {
        dispatch(&mut s);
        finish(&mut s, [1, 0, 0, 0], [0; 2], [0; 4]);
    }
    let ids = s
        .trails
        .company
        .belts
        .keys()
        .map(|(n, _)| *n)
        .collect::<Vec<_>>();
    assert_eq!(ids, [2, 3, 4]);
}
