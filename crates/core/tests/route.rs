use guild_core::{
    Encounter, Playback,
    battle::{Battle, BattleEvent, BattleOutcome},
    expedition::ENCOUNTERS,
    route::encounter,
};

const TICKS_PER_SECOND: u64 = 60;

#[test]
fn маршрут_должен_принимать_только_номера_встреч_экспедиции() {
    for index in 0..=u8::MAX {
        assert_eq!(
            encounter(index).is_some(),
            (1..=ENCOUNTERS).contains(&index)
        );
    }
}

#[test]
fn первая_встреча_должна_совпадать_с_пробой_темпа() {
    let setup = encounter(1).unwrap();
    assert_eq!(setup.hero_hp, 30);
    let targets: Vec<_> = setup
        .enemies
        .iter()
        .map(|e| (e.id, e.hp, e.damage))
        .collect();
    assert_eq!(targets, [(1, 18, 2), (2, 18, 1)]);
}

#[test]
fn маршрут_должен_нумеровать_цели_заново_в_каждой_встрече() {
    for (index, count) in [(1, 2), (2, 2), (3, 1)] {
        let setup = encounter(index).unwrap();
        assert!(setup.enemies.iter().map(|e| e.id).eq(1..=count));
    }
}

fn fight(index: u8, damage: u32) -> (BattleOutcome, u64) {
    let setup = encounter(index).unwrap();
    let battle = Battle::new(setup.hero_hp, damage, setup.enemies).unwrap();
    let mut run = Encounter::new(battle, 17);
    while run.next_tick().0 <= 55 * TICKS_PER_SECOND {
        // As in r01-pacing.md, the first windup starts at tick zero.
        let tick = run.next_tick().0;
        for event in run.pulse(Playback::Normal).into_iter().flatten() {
            if let BattleEvent::Finished(outcome) = event {
                return (outcome, tick);
            }
        }
    }
    panic!("Встреча {index} не завершилась за время всего маршрута");
}

fn victory_ticks(damage: u32) -> Option<u64> {
    let mut total = 0;
    for index in 1..=ENCOUNTERS {
        let (outcome, ticks) = fight(index, damage);
        if outcome == BattleOutcome::Defeat {
            return None;
        }
        total += ticks;
    }
    Some(total)
}

#[test]
fn стартовый_клинок_должен_проходить_маршрут_за_35_55_секунд() {
    let ticks = victory_ticks(3).unwrap();
    assert!(
        (35 * TICKS_PER_SECOND..=55 * TICKS_PER_SECOND).contains(&ticks),
        "{ticks}"
    );
}

#[test]
fn усиленный_клинок_должен_сократить_время_до_победы() {
    let start = victory_ticks(3).unwrap();
    let upgraded = victory_ticks(5).unwrap();
    println!("Время боя на ×1 в шагах: {start} → {upgraded}");
    assert!(upgraded < start);
}

#[test]
fn автобой_со_слабым_клинком_должен_закончиться_поражением() {
    assert!(victory_ticks(2).is_none());
}
