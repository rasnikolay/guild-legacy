use super::*;
use guild_systems::{campaign::Command, tempo::Speed};

fn campaign(id: u128) -> State {
    State::new(NonZeroU128::new(id).unwrap(), "test", "Гильдия", "А").unwrap()
}

fn step(state: &State, command: Command) -> State {
    state.apply(state.revision, command).unwrap().unwrap()
}

fn reopen(state: &State) -> State {
    decode(&encode(state).unwrap()).unwrap()
}

fn finish(state: &State, won: bool) -> State {
    step(
        state,
        Command::Finish {
            point: state.active.unwrap(),
            won,
            steps: 10,
        },
    )
}

const CUSTOM: Defaults = Defaults {
    new: Speed::Double,
    cleared: Speed::Quad,
};

#[test]
fn настройки_должны_принадлежать_одной_кампании() {
    let a = reopen(&step(&campaign(1), Command::SetDefaults(CUSTOM)));
    let b = reopen(&campaign(2));
    assert!(a.active.is_none());
    assert_eq!(a.trails.defaults, CUSTOM);
    assert_eq!(b.trails.defaults, Defaults::default());
    assert!(
        a.apply(a.revision, Command::SetDefaults(CUSTOM))
            .unwrap()
            .is_none()
    );
}

#[test]
fn только_полная_победа_должна_изменить_старт_на_этом_маршруте() {
    let mut s = step(&campaign(1), Command::SetDefaults(CUSTOM));
    s = finish(&step(&s, Command::Begin), false);
    s = step(&s, Command::Begin);
    assert_eq!(s.playback().unwrap().rate(), 2);
    for _ in 0..3 {
        s = finish(&s, true);
    }
    let saved = reopen(&s);
    assert_eq!(
        step(&saved, Command::Depart(0)).playback().unwrap().rate(),
        4
    );
    assert_eq!(
        step(&saved, Command::Depart(1)).playback().unwrap().rate(),
        2
    );
}

#[test]
fn пауза_и_скорость_должны_пережить_смену_зала_и_списков() {
    let s = step(&campaign(1), Command::Begin);
    let paused = Playback {
        speed: Speed::Quad,
        paused: true,
    };
    let s = step(&s, Command::SetPlayback(paused));
    let s = reopen(&finish(&s, true));
    let s = step(&s, Command::SetDefaults(CUSTOM));
    assert!(s.apply(s.revision, Command::Begin).unwrap().is_none());
    assert_eq!(s.playback(), Some(paused));
    assert_eq!(s.playback().unwrap().rate(), 0);
}

#[test]
fn старая_активная_точка_должна_продолжиться_на_единице() {
    let mut old = step(&campaign(1), Command::Begin);
    for _ in 0..3 {
        old = finish(&old, true);
    }
    old = step(&old, Command::Begin);
    old.trails.playback = None;
    let bytes = encode(&old).unwrap();
    assert!(!std::str::from_utf8(&bytes).unwrap().contains("tempo"));
    let saved = decode(&bytes).unwrap();
    assert_eq!(saved.playback().unwrap().rate(), 1);
    assert_eq!(saved.trails.defaults, Defaults::default());
    assert_eq!(saved.trails.counts(saved.treasury.wins()), Some([1, 0, 0]));
}

#[test]
fn неверная_скорость_не_должна_попасть_в_кампанию() {
    let mut body = Body::capture(&campaign(1)).unwrap();
    body.tempo = SavedTempo(0, 4);
    assert!(body.restore().is_err());
}

#[test]
fn темп_без_похода_не_должен_загружаться() {
    let mut body = Body::capture(&campaign(1)).unwrap();
    body.run_tempo = Some(SavedRun(2, false));
    assert!(body.restore().is_err());
}
