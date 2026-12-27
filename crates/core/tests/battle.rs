use guild_core::{
    Encounter,
    Playback::*,
    battle::{
        Attack::*,
        Battle, BattleCommand,
        BattleEvent::{self, *},
        BattleOutcome::*,
        Enemy, InvalidBattle,
        Rejection::*,
        WINDUP_TICKS,
    },
};

fn enemy(id: u32, hp: u32) -> Enemy {
    Enemy { id, hp, damage: 2 }
}

fn run(hp: u32, enemies: Vec<Enemy>) -> Encounter<Battle> {
    Encounter::new(Battle::new(hp, 3, enemies).unwrap(), 17)
}

#[test]
fn приказ_с_паузы_должен_однократно_выбрать_цель() {
    let mut battle = run(10, vec![enemy(90, 6), enemy(7, 5)]);
    battle.issue(BattleCommand::Select(7));
    assert!(battle.pulse(Paused).is_empty());
    assert!(battle.pulse(Paused).is_empty());
    let events: Vec<_> = (0..=WINDUP_TICKS / 2)
        .flat_map(|_| battle.pulse(Double))
        .flatten()
        .collect();
    assert_eq!(
        events,
        [
            Selected(7),
            Started(Basic(7)),
            Contact {
                attack: Basic(7),
                damage: 3,
                hp: 2
            }
        ]
    );
}

#[test]
fn ход_боя_должен_совпадать_на_всех_скоростях() {
    let trace = |speed, pulses| {
        let mut battle = run(10, vec![enemy(8, 3), enemy(2, 8)]);
        battle.issue(BattleCommand::PowerStrike(2));
        (0..pulses)
            .flat_map(|_| battle.pulse(speed))
            .collect::<Vec<_>>()
    };
    let normal = trace(Normal, 144);
    assert!(normal.iter().flatten().any(|e| *e == Finished(Victory)));
    assert_eq!(normal, trace(Double, 72));
    assert_eq!(normal, trace(Quad, 36));
}

#[test]
fn победа_на_первом_шаге_ускорения_должна_завершить_бой_один_раз() {
    let mut battle = run(1, vec![enemy(42, 1)]);
    for _ in 0..WINDUP_TICKS {
        battle.pulse(Normal);
    }
    let frames = battle.pulse(Quad);
    assert_eq!(
        frames[0],
        [
            Contact {
                attack: Basic(42),
                damage: 1,
                hp: 0
            },
            Finished(Victory)
        ]
    );
    assert!(frames[1..].iter().all(Vec::is_empty));
    battle.issue(BattleCommand::PowerStrike(42));
    assert!(battle.pulse(Quad).iter().all(Vec::is_empty));
}

#[test]
fn ответ_противника_должен_завершить_бой_при_поражении() {
    let mut battle = run(2, vec![enemy(7, 5)]);
    let events: Vec<BattleEvent> = (0..24).flat_map(|_| battle.pulse(Quad)).flatten().collect();
    assert_eq!(
        events,
        [
            Started(Basic(7)),
            Contact {
                attack: Basic(7),
                damage: 3,
                hp: 2
            },
            Started(Counter(7)),
            Contact {
                attack: Counter(7),
                damage: 2,
                hp: 0
            },
            Finished(Defeat)
        ]
    );
}

#[test]
fn гибель_цели_во_время_замаха_не_должна_расходовать_отложенное_умение() {
    let mut battle = run(10, vec![enemy(4, 3), enemy(8, 9)]);
    battle.pulse(Normal);
    let stale = BattleCommand::PowerStrike(4);
    battle.issue(stale);
    let events: Vec<_> = (0..WINDUP_TICKS)
        .flat_map(|_| battle.pulse(Normal))
        .flatten()
        .collect();
    assert_eq!(
        events,
        [
            QueuedPowerStrike(4),
            Contact {
                attack: Basic(4),
                damage: 3,
                hp: 0
            },
            Rejected(stale, TargetUnavailable),
            Selected(8)
        ]
    );
    battle.issue(stale);
    battle.issue(BattleCommand::PowerStrike(8));
    let events: Vec<_> = (0..20).flat_map(|_| battle.pulse(Quad)).flatten().collect();
    assert_eq!(
        events[..2],
        [Rejected(stale, TargetUnavailable), QueuedPowerStrike(8)]
    );
    assert!(events.contains(&Contact {
        attack: PowerStrike(8),
        damage: 6,
        hp: 3
    }));
}

#[test]
fn повторный_приказ_не_должен_дать_второй_усиленный_удар() {
    let mut battle = run(10, vec![enemy(5, 12)]);
    let cmd = BattleCommand::PowerStrike(5);
    battle.issue(cmd);
    battle.issue(cmd);
    assert_eq!(
        battle.pulse(Normal)[0],
        [
            QueuedPowerStrike(5),
            Rejected(cmd, AbilityUnavailable),
            Started(PowerStrike(5))
        ]
    );
    battle.issue(cmd);
    assert_eq!(battle.pulse(Normal)[0], [Rejected(cmd, AbilityUnavailable)]);
}

#[test]
fn бой_не_должен_принимать_совпадающие_идентификаторы() {
    assert_eq!(
        Battle::new(1, 1, vec![enemy(2, 1), enemy(2, 3)]).err(),
        Some(InvalidBattle::DuplicateId(2))
    );
}
