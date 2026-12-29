use guild_systems::{
    campaign::{
        Command, FOUNDER, State,
        company::Bonus,
        measure::{Personal, Sample},
        mission::Mission,
        recall::ChapterRecall,
        series::Halt,
    },
    drops::atlas_data::{Departure, latest},
    ids::HeroId,
    lands::Action,
    room::{Rules, Summary, ThreatReport},
    roster::company::Change,
};
use std::num::NonZeroU128;

fn hero(n: u64) -> HeroId {
    HeroId::new(n).unwrap()
}

fn apply(s: &mut State, cmd: Command) {
    *s = s.apply(s.revision, cmd).unwrap().unwrap();
}

fn party() -> State {
    let mut s = State::new(NonZeroU128::MIN, "test", "А", "Б").unwrap();
    for n in [2, 3] {
        apply(&mut s, Command::Company(Change::Join(hero(n))));
    }
    s
}

fn mission(s: &State, route: u8) -> Mission {
    Mission::new(Departure {
        key: latest(route, 0).unwrap(),
        completed: s.trails.completed(route, 0).unwrap(),
        goal: None,
    })
    .unwrap()
}

fn dispatch(s: &mut State, route: u8, ids: [u64; 5]) -> u64 {
    apply(
        s,
        Command::Dispatch(mission(s, route), ids.map(HeroId::new)),
    );
    s.active.unwrap().attempt
}

fn room(s: &mut State) {
    let reports: Vec<_> = s
        .run()
        .unwrap()
        .formation
        .participants()
        .map(|id| {
            (
                id,
                Summary {
                    hero_hp: 1,
                    damage_taken: 0,
                    blocked: 0,
                    brace_blocked: 0,
                    interrupted: 0,
                    useful: [1, 0, 0, 0],
                },
            )
        })
        .collect();
    let threat = ThreatReport {
        pressure: Default::default(),
        flank: Default::default(),
        heavy: Default::default(),
        fatal: None,
    };
    apply(
        s,
        Command::TeamReport {
            point: s.active.unwrap(),
            won: true,
            steps: 10,
            school_uses: vec![[0; 2]; reports.len()],
            healing: vec![[0; 4]; reports.len()],
            threats: vec![threat; reports.len()],
            reports,
        },
    );
}

#[test]
fn караул_должен_сохранить_добычу_по_момент_отзыва() {
    let mut s = party();
    for i in [0, 1] {
        s = s
            .apply_land(s.revision, 100, Action::Assign(i, hero(i as u64 + 2)))
            .unwrap()
            .unwrap();
    }
    let revision = s.revision;
    assert_eq!(
        s.chapter_recall(hero(2)),
        Some(ChapterRecall::Guard { index: 0 })
    );
    let expected = s.land_views(160)[0].stock;
    let untouched = s.land_views(220)[1];
    s.recall_for_chapter(&[FOUNDER, hero(2)], 160).unwrap();
    let plots = s.land_views(220);
    assert!(plots[0].owned && expected > 0);
    assert_eq!(
        (plots[0].stock, plots[0].guard, plots[0].rate),
        (expected, None, 0)
    );
    assert_eq!(plots[1], untouched);
    assert_eq!(s.revision, revision);
    s.finish_road_change().unwrap();
    assert_eq!(s.revision, revision + 1);
}

#[test]
fn первая_вылазка_без_шагов_не_должна_дать_победу_или_зачёт() {
    let mut s = party();
    let slots = [0, 1, 0, 2, 0];
    let attempt = dispatch(&mut s, 0, slots);
    assert_eq!(
        s.chapter_recall(hero(2)),
        Some(ChapterRecall::Expedition {
            attempt,
            assignment: attempt,
            slots: slots.map(HeroId::new),
            bonus: false,
        })
    );
    let before = s.clone();
    s.recall_for_chapter(&[hero(2)], 100).unwrap();
    assert_eq!(s.sequence(), attempt);
    assert!(s.run_ids().is_empty() && s.locks().unwrap().busy().heroes.is_empty());
    let end = s.last.unwrap();
    assert_eq!((end.attempt, end.steps, end.reward), (attempt, 1, None));
    assert!(s.trails.last_battle.is_none() && s.trails.company.last_team.is_none());
    assert!(s.trails.company.bonuses.is_empty() && s.trails.history.wins.is_empty());
    assert_eq!(s.treasury, before.treasury);
    assert_eq!(s.inventory, before.inventory);
    assert_eq!(
        s.roster().unwrap().heroes(),
        before.roster().unwrap().heroes()
    );
    assert_eq!(s.skills, before.skills);
    assert_eq!(s.revision, before.revision);
}

#[test]
fn первый_отзыв_не_должен_разрешать_ответ_предыдущего_похода() {
    let mut s = party();
    apply(&mut s, Command::Begin);
    let point = s.active.unwrap();
    s.recall_for_chapter(&[FOUNDER], 100).unwrap();
    apply(&mut s, Command::Begin);
    assert!(s.active.unwrap().attempt > point.attempt);
    assert!(
        s.apply(
            s.revision,
            Command::Finish {
                point,
                won: true,
                steps: 1
            }
        )
        .is_err()
    );
}

fn parallel() -> State {
    let mut s = party();
    for _ in 0..2 {
        dispatch(&mut s, 0, [1, 0, 0, 0, 0]);
        for _ in 0..3 {
            room(&mut s);
        }
    }
    dispatch(&mut s, 0, [0, 2, 0, 0, 3]);
    room(&mut s);
    dispatch(&mut s, 1, [1, 0, 0, 0, 0]);
    s
}

#[test]
fn отзыв_двух_участников_фоновой_группы_не_должен_изменить_текущую() {
    let mut s = parallel();
    let active = s.active.unwrap().attempt;
    let before = s.clone();
    s.recall_for_chapter(&[hero(2), hero(3)], 100).unwrap();
    assert_eq!(s.run_ids(), [active]);
    assert_eq!(s.context(active), before.context(active));
    assert_eq!(s.run(), before.run());
    assert_eq!(s.skills, before.skills);
    assert_eq!(s.last, before.last);
    assert!(!before.trails.company.previous.is_empty());
    assert_eq!(s.trails.company.previous, before.trails.company.previous);
    assert_eq!(s.trails.company.last_team, before.trails.company.last_team);
    assert_eq!(s.trails.history, before.trails.history);
    assert_eq!(s.inventory, before.inventory);
}

#[test]
fn вызов_из_двух_групп_должен_освободить_обе_одной_операцией() {
    let mut s = parallel();
    let before = s.clone();
    s.recall_for_chapter(&[hero(2), FOUNDER], 100).unwrap();
    assert!(s.run_ids().is_empty() && s.locks().unwrap().busy().heroes.is_empty());
    assert_eq!(s.last, before.last);
    assert_eq!(s.sequence(), before.sequence());
    assert_eq!(s.revision, before.revision);
    assert_eq!(s.trails.current, before.trails.last);
    assert!(s.trails.history.started.is_none());
}

#[test]
fn отзыв_текущей_группы_должен_вернуть_прежнюю_точку_соседней() {
    let mut s = parallel();
    let other = s.run_ids()[0];
    let point = s.context(other).unwrap();
    s.recall_for_chapter(&[FOUNDER], 100).unwrap();
    assert_eq!(s.active, Some(point.point));
    assert_eq!(s.context(other), Some(point));
    room(&mut s);
    assert_eq!(s.active.unwrap().encounter, point.point.encounter + 1);
}

#[test]
fn прерывание_повтора_должно_сохранить_оплаченный_цикл() {
    let mut s = party();
    let first = dispatch(&mut s, 0, [1, 0, 0, 0, 0]);
    s.enable_series(Some(100)).unwrap();
    let playback = s.playback().unwrap();
    for _ in 0..3 {
        room(&mut s);
    }
    let paid = s.clone();
    s.repeat_cycle(first, mission(&s, 0), playback, Rules::Tactics)
        .unwrap();
    s.finish_road_change().unwrap();
    let next = s.active.unwrap().attempt;
    assert_ne!(next, first);
    assert_eq!(
        s.chapter_recall(FOUNDER),
        Some(ChapterRecall::Expedition {
            attempt: next,
            assignment: first,
            slots: s.run().unwrap().formation.slots(),
            bonus: false,
        })
    );
    room(&mut s);
    let key = s.context(next).unwrap().key;
    let income = paid.trails.company.series.orders[&first].income.snapshot();
    let mut member = Personal::default();
    member.earned[0] = 3;
    member.pending[0] = 1;
    s.trails.company.samples.insert(
        first,
        Sample {
            window: first,
            grant: (key.route, key.difficulty, key.version),
            slots: [1, 0, 0, 0, 0],
            ticks: 30,
            elapsed: 40,
            active: 40,
            wins: 1,
            xp: income.xp,
            gold: income.gold,
            metal: income.metal,
            members: vec![member],
            rooms: 1,
            pending_ticks: 10,
            ..Default::default()
        },
    );
    s.recall_for_chapter(&[FOUNDER], 120).unwrap();
    assert_eq!(s.last, paid.last);
    assert_eq!(s.inventory, paid.inventory);
    assert_eq!(s.treasury, paid.treasury);
    assert!(!s.trails.company.series.continuing);
    let order = &s.trails.company.series.orders[&first];
    assert_eq!(
        order.income,
        paid.trails.company.series.orders[&first].income
    );
    assert_eq!(order.halt, Some(Halt::Manual));
    assert!(order.clock.interval_start().is_none());
    let sample = &s.trails.company.samples[&first];
    assert_eq!(
        (sample.ticks, sample.wins, sample.members[0].earned[0]),
        (30, 1, 3)
    );
    assert_eq!(
        (
            sample.rooms,
            sample.pending_ticks,
            sample.members[0].pending
        ),
        (0, 0, [0; 7])
    );
}

#[test]
fn ожидание_расчёта_перерыва_не_должно_позволять_отзыв() {
    let mut s = party();
    let n = dispatch(&mut s, 0, [1, 0, 0, 0, 0]);
    s.enable_series(Some(100)).unwrap();
    s.trails
        .company
        .series
        .pending
        .insert(n, (Some(100), 2, 120, 1));
    let before = s.clone();
    assert!(s.recall_for_chapter(&[FOUNDER], 101).is_err());
    assert_eq!(s, before);
}

#[test]
fn отозванный_строй_не_должен_повторно_менять_земли_или_историю() {
    let mut s = party();
    s = s
        .apply_land(s.revision, 10, Action::Assign(0, hero(2)))
        .unwrap()
        .unwrap();
    dispatch(&mut s, 0, [0, 3, 0, 1, 0]);
    room(&mut s);
    let earned = s.skills.clone();
    s.recall_for_chapter(&[hero(2), hero(3)], 70).unwrap();
    assert!(s.locks().unwrap().busy().heroes.is_empty());
    assert_eq!(s.skills, earned);
    assert_eq!(s.last.unwrap().steps, 11);
    let after = s.clone();
    s.recall_for_chapter(&[hero(2), hero(3)], 140).unwrap();
    assert_eq!(s, after);
}

#[test]
fn ошибочная_точка_не_должна_исправляться_удалением_похода() {
    let mut s = party();
    let n = dispatch(&mut s, 0, [1, 0, 0, 0, 0]);
    s.trails.company.runs.get_mut(&n).unwrap().room = 2;
    let before = s.clone();
    assert!(s.recall_for_chapter(&[FOUNDER], 100).is_err());
    assert_eq!(s, before);
}

#[test]
fn уход_из_прежней_одиночной_точки_должен_сохранить_награду_и_номер() {
    let mut s = party();
    apply(&mut s, Command::Begin);
    for _ in 0..3 {
        let point = s.active.unwrap();
        apply(
            &mut s,
            Command::Finish {
                point,
                won: true,
                steps: 10,
            },
        );
    }
    let paid = s.last.unwrap();
    apply(&mut s, Command::Begin);
    let current = s.active.unwrap();
    let playback = s.playback().unwrap();
    apply(
        &mut s,
        Command::SaveRoom {
            point: current,
            tick: 4,
            playback,
        },
    );
    assert!(s.trails.resume.is_some());
    s.recall_for_chapter(&[FOUNDER], 100).unwrap();
    assert_eq!(s.last, Some(paid));
    assert!(s.trails.resume.is_none());
    assert_eq!(s.sequence(), current.attempt);
    // Как в session::atlas::begin, при отсутствии активной точки
    // следующая отправка использует текущую команду маршрута.
    let next = dispatch(&mut s, 0, [1, 0, 0, 0, 0]);
    assert!(next > current.attempt);
}

#[test]
fn незакрытый_бонус_не_должен_исчезнуть_без_подтверждения_контракта() {
    let mut s = party();
    let attempt = dispatch(&mut s, 0, [0, 2, 0, 0, 0]);
    let run = s.run().unwrap().clone();
    let playback = s.playback().unwrap();
    for _ in 0..3 {
        room(&mut s);
    }
    // Условный контракт. Содержимое читает только адаптер.
    s.trails.company.contracts.insert(
        attempt,
        guild_systems::campaign::company::Contract {
            bytes: vec![1],
            may_continue: true,
        },
    );
    s.trails.company.bonuses.insert(
        attempt,
        Bonus {
            formation: run.formation,
            item_ids: run.item_ids,
            playback,
            tick: 0,
            stamp: vec![],
        },
    );
    s.validate().unwrap();
    let before = s.clone();
    assert!(matches!(
        s.chapter_recall(hero(2)),
        Some(ChapterRecall::Expedition { bonus: true, .. })
    ));
    assert!(s.recall_for_chapter(&[hero(2)], 100).is_err());
    assert_eq!(s, before);
}

#[test]
fn неизвестный_герой_не_должен_снять_караул_остальных() {
    let mut s = party();
    s = s
        .apply_land(s.revision, 100, Action::Assign(0, hero(2)))
        .unwrap()
        .unwrap();
    let before = s.clone();
    assert!(s.recall_for_chapter(&[hero(2), hero(99)], 160).is_err());
    assert_eq!(s, before);
}
