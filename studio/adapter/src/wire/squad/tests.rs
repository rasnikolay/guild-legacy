use super::*;
use guild_systems::campaign::{Command, ENCOUNTERS};
use std::num::NonZeroU128;

// Данные прошли контроль целостности, но два раздела противоречат друг другу.
fn inconsistent(edit: impl FnOnce(&mut Contents)) -> String {
    let source = State::new(NonZeroU128::MIN, "test", "Гильдия", "Участник 1").unwrap();
    let mut s = source.apply(1, Command::Begin).unwrap().unwrap();
    for _ in 0..ENCOUNTERS {
        let finish = Command::Finish {
            point: s.active.unwrap(),
            won: true,
            steps: 240,
        };
        s = s.apply(s.revision, finish).unwrap().unwrap();
    }
    let bytes = Campaign::migrate(&s, 2).unwrap().encode().unwrap();
    let mut packet: Envelope = serde_json::from_slice(&bytes).unwrap();
    edit(&mut packet.body);
    packet.checksum = packet.body.digest().unwrap();
    Campaign::decode(&serde_json::to_vec(&packet).unwrap(), 3).unwrap_err()
}

#[test]
fn перенос_не_должен_принимать_казну_из_будущего() {
    let reason = inconsistent(|body| body.funds.2 += 1);
    assert!(reason.contains("побед"), "{reason}");
}

#[test]
fn перенос_не_должен_терять_признак_выданной_вещи() {
    let reason = inconsistent(|body| body.last.as_mut().unwrap().4 = true);
    assert!(reason.contains("имуществ"), "{reason}");
}
