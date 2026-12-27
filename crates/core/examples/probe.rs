//! Headless reference. The Godot test drives the same inputs with different pacing.
use guild_core::{Encounter, Playback, diagnostics::Probe};

fn main() {
    let mut encounter = Encounter::new(Probe::default(), 17);
    for tick in 0..8 {
        match tick {
            0 => encounter.issue(1),
            4 => encounter.issue(2),
            _ => {}
        }
        let trace = encounter.pulse(Playback::Normal);
        println!("{:016x}", trace[0]);
    }
}
