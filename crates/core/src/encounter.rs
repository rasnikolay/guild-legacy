use guild_sdk::{Mechanic, Simulation, Tick};

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Playback {
    Paused,
    Normal,
    Double,
    Quad,
}

/// Host input is queued until the next fixed physics pulse. This clock is local to one encounter.
pub struct Encounter<M: Mechanic> {
    simulation: Simulation<M>,
    pending: Vec<M::Command>,
}

impl<M: Mechanic> Encounter<M> {
    pub fn new(mechanic: M, seed: u64) -> Self {
        Self {
            simulation: Simulation::new(mechanic, seed),
            pending: Vec::new(),
        }
    }

    pub fn next_tick(&self) -> Tick {
        self.simulation.next_tick()
    }

    pub fn issue(&mut self, command: M::Command) {
        self.pending.push(command);
    }

    /// One pulse, zero to four ordered results. No catch-up is accumulated during pause.
    pub fn pulse(&mut self, playback: Playback) -> Vec<M::Output> {
        let steps = match playback {
            Playback::Paused => 0,
            Playback::Normal => 1,
            Playback::Double => 2,
            Playback::Quad => 4,
        };
        let mut results = Vec::with_capacity(steps);
        for _ in 0..steps {
            results.push(self.simulation.advance(&self.pending));
            self.pending.clear();
        }
        results
    }
}
