use guild_core::{Encounter, Playback, diagnostics::Probe};
use guild_sdk::{Mechanic, Step, Tick};

struct Recorder;

impl Mechanic for Recorder {
    type Command = u8;
    type Output = (Tick, Vec<u8>);

    fn step(&mut self, step: &mut Step<'_>, commands: &[u8]) -> Self::Output {
        (step.tick, commands.to_vec())
    }
}

#[test]
fn пауза_должна_сохранить_очередь_до_первого_шага_после_возобновления() {
    let mut run = Encounter::new(Recorder, 1);
    run.pulse(Playback::Double);
    run.issue(7);
    assert!(run.pulse(Playback::Paused).is_empty());
    run.issue(9);
    assert!(run.pulse(Playback::Paused).is_empty());
    assert_eq!(run.next_tick(), Tick(2));
    assert_eq!(
        run.pulse(Playback::Quad),
        [
            (Tick(2), vec![7, 9]),
            (Tick(3), vec![]),
            (Tick(4), vec![]),
            (Tick(5), vec![]),
        ]
    );
}

#[test]
fn вторая_встреча_не_должна_менять_последовательность_первой() {
    let mut left = Encounter::new(Probe::default(), 42);
    let mut right = Encounter::new(Probe::default(), 42);
    let mut other = Encounter::new(Probe::default(), 42);
    let mut ticks = Vec::new();
    for _ in 0..4 {
        ticks.extend(left.pulse(Playback::Normal));
        other.issue(13);
        other.pulse(Playback::Double);
    }
    assert_eq!(ticks, right.pulse(Playback::Quad));
}
