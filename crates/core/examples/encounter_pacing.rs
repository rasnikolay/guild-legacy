//! One encounter at ×1. Measure contacts in simulation time, independent of rendering.
use guild_core::{
    Encounter, Playback,
    battle::{Attack, Battle, BattleCommand, BattleEvent, Enemy},
};

const TICKS_PER_SECOND: u64 = 60;

fn measure(damage: u32, order: Option<BattleCommand>) -> Result<(), Box<dyn std::error::Error>> {
    let enemies = vec![
        Enemy {
            id: 1,
            hp: 18,
            damage: 2,
        },
        Enemy {
            id: 2,
            hp: 18,
            damage: 1,
        },
    ];
    let mut run = Encounter::new(Battle::new(30, damage, enemies)?, 17);
    if let Some(command) = order {
        run.issue(command);
    }

    let (mut basic, mut power, mut counter_1, mut counter_2, mut taken) = (0, 0, 0, 0, 0);
    let mut previous = None;
    let mut min_gap = None;
    while run.next_tick().0 < 30 * TICKS_PER_SECOND {
        let tick = run.next_tick().0;
        for event in run.pulse(Playback::Normal).into_iter().flatten() {
            match event {
                BattleEvent::Contact {
                    attack,
                    damage: loss,
                    ..
                } => {
                    if let Some(last) = previous.replace(tick) {
                        let gap = tick - last;
                        min_gap = Some(min_gap.unwrap_or(gap).min(gap));
                    }
                    match attack {
                        Attack::Basic(_) => basic += 1,
                        Attack::PowerStrike(_) => power += 1,
                        Attack::Counter(1) => counter_1 += 1,
                        Attack::Counter(2) => counter_2 += 1,
                        Attack::Counter(_) => return Err("unexpected enemy".into()),
                    }
                    if matches!(attack, Attack::Counter(_)) {
                        taken += loss;
                    }
                }
                BattleEvent::Finished(outcome) => {
                    let steps = run.next_tick().0;
                    let min_gap = min_gap.ok_or("fewer than two contacts")?;
                    let seconds = tick as f64 / TICKS_PER_SECOND as f64;
                    let mode = order.map_or_else(|| "Авто".into(), |cmd| format!("{cmd:?}"));
                    println!(
                        "| {damage} | {mode} | {outcome:?} | {steps} | {seconds:.2} | {basic}+{power} | {counter_1}/{counter_2} | {taken} | {min_gap} |"
                    );
                    return Ok(());
                }
                BattleEvent::Rejected(..) => return Err("order rejected".into()),
                _ => {}
            }
        }
    }
    Err("encounter exceeded 30 seconds".into())
}

fn main() -> Result<(), Box<dyn std::error::Error>> {
    println!(
        "| Урон | Приказ | Исход | Шаги | Секунды | Обычн.+усил. | Ответы 1/2 | Получено | Мин. интервал |"
    );
    println!("|---:|---|---|---:|---:|---:|---:|---:|---:|");
    for damage in [3, 5, 7] {
        measure(damage, None)?;
        measure(damage, Some(BattleCommand::PowerStrike(1)))?;
    }
    measure(3, Some(BattleCommand::Select(2)))
}
