//! One timing reference for sound and animation. Time zero is the first windup.
use guild_core::{
    Campaign, Encounter, Playback,
    battle::{BattleCommand, BattleEvent, Enemy},
};
use std::num::NonZeroU128;

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let speed = match std::env::args().nth(1).as_deref() {
        None | Some("1") => Playback::Normal,
        Some("2") => Playback::Double,
        Some("4") => Playback::Quad,
        _ => return Err("expected 1, 2 or 4".into()),
    };
    let campaign = Campaign::new(NonZeroU128::MIN, "sample", "Маяк")?;
    let targets = [1, 2].map(|id| Enemy {
        id,
        hp: 2,
        damage: 1,
    });
    let mut run = Encounter::new(campaign.start_battle(10, targets.to_vec())?, 17);
    run.issue(BattleCommand::Select(2));

    // Limit this example to six seconds of encounter time at 60 ticks per second.
    while run.next_tick().0 < 360 {
        let start = run.next_tick().0;
        for (offset, batch) in run.pulse(speed).into_iter().enumerate() {
            for event in batch {
                println!("{} {event:?}", start + offset as u64);
                if matches!(event, BattleEvent::Finished(_)) {
                    return Ok(());
                }
            }
        }
    }
    Err("encounter outlasted the sample".into())
}
