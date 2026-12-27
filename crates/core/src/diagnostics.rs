//! Technical fixture only. No campaign data or game rewards.
use guild_sdk::{Mechanic, Step};

/// A reproducible trace of the commands and random stream for every tick.
#[derive(Default)]
pub struct Probe(u64);

impl Mechanic for Probe {
    type Command = u32;
    type Output = u64;

    fn step(&mut self, step: &mut Step<'_>, commands: &[u32]) -> u64 {
        self.0 = self.0.rotate_left(7) ^ step.tick.0 ^ u64::from(step.draw());
        for command in commands {
            self.0 = self.0.rotate_left(11) ^ u64::from(*command);
        }
        self.0
    }
}
