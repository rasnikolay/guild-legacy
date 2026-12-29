use super::*;
use guild_systems::chapters::{FARM_INTERVAL_MS, LENGTH};

const SECOND_ENTRY: u8 = LENGTH + 1;

fn two_chapters() -> (TempDir, Session) {
    let mut state = with_companion();
    for n in 10..=LENGTH {
        state.earn_road(Stage::new(n).unwrap()).unwrap();
    }
    state.trails.chapters.advance().unwrap();
    for _ in 1..state.trails.chapters.limit() {
        state.train_road(0).unwrap();
    }
    state.finish_road_change().unwrap();
    let (dir, mut game) = open(&state);
    let first_win = order(&mut game, json!({"kind":"fight","stage":SECOND_ENTRY}));
    assert_eq!(first_win["wins"], 1);
    farm(&mut game, 1, 2);
    farm(&mut game, SECOND_ENTRY, 1);
    let farms = &game.state.trails.chapters.farms;
    assert_eq!(farms.len(), 2);
    assert_eq!(farms[0].stage.number(), 1);
    assert_eq!(farms[0].slots[0], Some(HeroId::new(2).unwrap()));
    assert_eq!(farms[1].stage.number(), u16::from(SECOND_ENTRY));
    assert_eq!(farms[1].slots[0], Some(FOUNDER));
    (dir, game)
}

#[test]
fn перезапуск_должен_досчитать_пропущенные_минуты_обоих_отрядов_один_раз() {
    let (dir, game) = two_chapters();
    let start = game.state.clone();
    let initial = &start.trails.chapters.farms;
    // Шестнадцать попыток не помещаются в одну порцию расчёта.
    let now = initial[0].next_at_ms.max(initial[1].next_at_ms) + 7 * FARM_INTERVAL_MS;
    drop(game);
    let mut resumed = Session::open(dir.path()).unwrap();
    assert!(resumed.state == start);
    assert!(resumed.settle_farms(now).unwrap());
    let partial = resumed.state.clone();
    let pending = &partial.trails.chapters.farms;
    assert!(
        pending
            .iter()
            .all(|f| f.attempts > 0 && f.next_at_ms <= now)
    );
    drop(resumed);

    let mut done = Session::open(dir.path()).unwrap();
    assert!(done.state == partial);
    assert!(done.settle_farms(now).unwrap());
    assert!(!done.settle_farms(now).unwrap());
    let road = &done.state.trails.chapters;
    assert_eq!(road.farms.len(), 2);
    let mut wins = start.trails.chapters.wins.clone();
    let mut balance = start.treasury.balance().gold;
    for (before, after) in initial.iter().zip(&road.farms) {
        let turns = (now - before.next_at_ms) / FARM_INTERVAL_MS + 1;
        let (gold, xp) = before.stage.prize(false);
        assert_eq!(after.stage, before.stage);
        assert_eq!(after.slots, before.slots);
        assert_eq!(
            after.next_at_ms,
            before.next_at_ms + turns * FARM_INTERVAL_MS
        );
        assert_eq!((after.attempts, after.wins), (turns, turns));
        assert_eq!((after.gold, after.xp), (turns * gold, turns * xp));
        wins[usize::from(before.stage.number() - 1)] += turns as u32;
        balance += turns * gold;
    }
    assert_eq!(road.wins, wins);
    assert_eq!(done.state.treasury.balance().gold, balance);
    assert_eq!(
        done.state.progress.total_experience(),
        start.progress.total_experience() + road.farms[1].xp
    );
    assert_eq!(
        done.state.trails.company.companions[0]
            .progress
            .total_experience(),
        start.trails.company.companions[0]
            .progress
            .total_experience()
            + road.farms[0].xp
    );
    assert!(Session::open(dir.path()).unwrap().state == done.state);
}

#[test]
fn отзыв_на_бой_должен_сохранить_срок_и_награды_другого_отряда() {
    let (dir, mut game) = two_chapters();
    let farms = &game.state.trails.chapters.farms;
    let now = farms[0].next_at_ms.max(farms[1].next_at_ms);
    assert!(game.settle_farms(now).unwrap());
    let other = game.state.trails.chapters.farms[1].clone();
    chapters_view(&mut game);
    let receipt = order(
        &mut game,
        json!({"kind":"deploy","stage":1,"slots":[0,2,0,0,0],"confirmed":true}),
    );
    assert_eq!(receipt["wins"], 1);
    drop(game);
    let mut resumed = Session::open(dir.path()).unwrap();
    assert_eq!(resumed.state.trails.chapters.farms, [other.clone()]);
    assert_eq!(resumed.state.locks().unwrap().busy().heroes, [FOUNDER]);
    let companion = resumed.state.trails.company.companions[0].progress.clone();
    let mut wins = resumed.state.trails.chapters.wins.clone();
    assert!(!resumed.settle_farms(other.next_at_ms - 1).unwrap());
    assert!(resumed.settle_farms(other.next_at_ms).unwrap());
    wins[usize::from(SECOND_ENTRY - 1)] += 1;
    assert_eq!(resumed.state.trails.chapters.wins, wins);
    assert_eq!(
        resumed.state.trails.company.companions[0].progress,
        companion
    );
    let continued = &resumed.state.trails.chapters.farms[0];
    assert_eq!(continued.next_at_ms, other.next_at_ms + FARM_INTERVAL_MS);
    assert_eq!(continued.wins, other.wins + 1);
    assert_eq!(continued.gold, other.gold + other.stage.prize(false).0);
}

#[test]
fn поражение_должно_сдвинуть_срок_и_учесть_попытку_без_награды() {
    let (dir, mut game) = open(&with_companion());
    assert_eq!(first(&mut game)["wins"], 1);
    let due = farm(&mut game, 10, 2);
    let mut expected = game.state.clone();
    assert!(game.settle_farms(due).unwrap());
    assert_eq!(game.state.trails.chapters.farms[0].wins, 0);
    expected.revision += 1;
    expected.trails.chapters.farms[0].attempts += 1;
    expected.trails.chapters.farms[0].next_at_ms += FARM_INTERVAL_MS;
    assert!(game.state == expected);
    assert!(Session::open(dir.path()).unwrap().state == expected);
}
