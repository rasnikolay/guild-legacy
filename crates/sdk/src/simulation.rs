use rand_chacha::{
    ChaCha12Rng,
    rand_core::{RngCore, SeedableRng},
};

/// Zero-based simulation time. Never wall-clock time or a rendered frame.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, PartialOrd, Ord)]
pub struct Tick(pub u64);

pub struct Step<'a> {
    pub tick: Tick,
    rng: &'a mut ChaCha12Rng,
}

impl Step<'_> {
    /// This stream belongs to one run. Draw order is part of the rules version.
    pub fn draw(&mut self) -> u32 {
        self.rng.next_u32()
    }
}

/// A typed, statically linked rule. The ordered command batch belongs to exactly one tick.
pub trait Mechanic {
    type Command;
    type Output;
    fn step(&mut self, step: &mut Step<'_>, commands: &[Self::Command]) -> Self::Output;
}

pub struct Simulation<M> {
    mechanic: M,
    tick: Tick,
    rng: ChaCha12Rng,
}

impl<M: Mechanic> Simulation<M> {
    pub fn new(mechanic: M, seed: u64) -> Self {
        Self {
            mechanic,
            tick: Tick::default(),
            rng: ChaCha12Rng::seed_from_u64(seed),
        }
    }

    pub fn next_tick(&self) -> Tick {
        self.tick
    }

    pub fn advance(&mut self, commands: &[M::Command]) -> M::Output {
        let mut step = Step {
            tick: self.tick,
            rng: &mut self.rng,
        };
        let output = self.mechanic.step(&mut step, commands);
        self.tick.0 += 1;
        output
    }
}
