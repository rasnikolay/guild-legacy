//! Ключ таблицы и выданные суммы входят в контрольную сумму нового формата.
use super::{INVALID, item_id};
use guild_systems::grants::{Grant, History, Key};
use serde::{Deserialize, Serialize};

#[derive(Serialize, Deserialize)]
struct SavedKey(u8, u8, u16);

impl From<Key> for SavedKey {
    fn from(k: Key) -> Self {
        Self(k.route, k.difficulty, k.version)
    }
}
impl From<SavedKey> for Key {
    fn from(k: SavedKey) -> Self {
        Self {
            route: k.0,
            difficulty: k.1,
            version: k.2,
        }
    }
}

#[derive(Serialize, Deserialize)]
struct SavedGrant(SavedKey, u64, u64, u64, String);

#[derive(Serialize, Deserialize)]
pub(super) struct SavedHistory(Vec<(SavedKey, u64)>, Option<SavedKey>, Option<SavedGrant>);

pub(super) fn present<'de, D: serde::Deserializer<'de>>(
    d: D,
) -> Result<Option<SavedHistory>, D::Error> {
    SavedHistory::deserialize(d).map(Some)
}

impl SavedHistory {
    pub(super) fn capture(history: &History) -> Self {
        Self(
            history.wins.iter().map(|(&k, &n)| (k.into(), n)).collect(),
            history.started.map(Into::into),
            history.last_grant.map(|g| {
                SavedGrant(
                    g.key.into(),
                    g.xp,
                    g.gold,
                    g.metal,
                    g.item_id.get().to_string(),
                )
            }),
        )
    }

    pub(super) fn restore(self) -> Result<History, &'static str> {
        let mut history = History::default();
        for (key, n) in self.0 {
            if n == 0 || history.wins.insert(key.into(), n).is_some() {
                return Err(INVALID);
            }
        }
        history.started = self.1.map(Into::into);
        if let Some(SavedGrant(key, xp, gold, metal, id)) = self.2 {
            history.last_grant = Some(Grant {
                key: key.into(),
                xp,
                gold,
                metal,
                item_id: item_id(&id)?,
            });
        }
        Ok(history)
    }
}

#[cfg(test)]
mod tests {
    use crate::wire::{Body, Envelope, KIND, decode, decode_in, encode_in};
    use guild_systems::{
        campaign::{Command, State},
        grants::{CURRENT, Catalogue, Key},
        trails::Reward,
    };
    use std::num::NonZeroU128;

    const UPDATED: Catalogue<'static> = Catalogue {
        additions: &[(
            Key {
                route: 0,
                difficulty: 0,
                version: 2,
            },
            Reward {
                experience: 30,
                gold: 6,
            },
        )],
    };

    fn start() -> State {
        State::new(NonZeroU128::MIN, "test", "А", "Б").unwrap()
    }

    fn step(state: &State, command: Command, catalogue: Catalogue<'_>) -> State {
        state
            .apply_in(state.revision, command, catalogue)
            .unwrap()
            .unwrap()
    }

    fn finish(state: &State) -> Command {
        Command::Finish {
            point: state.active.unwrap(),
            won: true,
            steps: 10,
        }
    }

    fn win(mut state: State, catalogue: Catalogue<'_>) -> State {
        if state.active.is_none() {
            state = step(&state, Command::Begin, catalogue);
        }
        for _ in 0..3 {
            state = step(&state, finish(&state), catalogue);
        }
        state
    }

    fn old(state: &State) -> Vec<u8> {
        let mut body = Body::capture(state).unwrap();
        body.grants = None;
        body.atlas = None;
        body.trails = super::super::SavedTrails::capture(&state.trails);
        body.room = None;
        let envelope = Envelope {
            kind: KIND.into(),
            format: 4,
            checksum: body.checksum().unwrap(),
            body,
        };
        serde_json::to_vec(&envelope).unwrap()
    }

    #[test]
    fn новая_цена_должна_дать_пятьдесят_пять_без_пересчёта_первой_победы() {
        let previous = decode(&old(&win(start(), CURRENT))).unwrap();
        assert_eq!(previous.progress.total_experience(), 25);
        assert_eq!(previous.trails.history.last_grant.unwrap().xp, 25);
        let next = win(previous, UPDATED);
        let bytes = encode_in(&next, UPDATED).unwrap();
        for _ in 0..2 {
            let saved = decode_in(&bytes, UPDATED).unwrap();
            assert_eq!(saved, next);
            assert_eq!(saved.progress.total_experience(), 55);
            assert_eq!(saved.treasury.balance().gold, 11);
            assert_eq!(saved.trails.history.last_grant.unwrap().xp, 30);
            assert_eq!(saved.trails.history.wins.len(), 2);
        }
    }

    #[test]
    fn старый_поход_должен_завершиться_по_цене_отправления() {
        let active = decode(&old(&step(&start(), Command::Begin, CURRENT))).unwrap();
        assert_eq!(active.reward_for(0, UPDATED).unwrap().1.experience, 25);
        let saved = win(active, UPDATED);
        assert_eq!(saved.progress.total_experience(), 25);
        assert_eq!(saved.reward_for(0, UPDATED).unwrap().1.experience, 30);
    }

    #[test]
    fn отказ_записи_должен_оставить_подтверждённую_точку_без_награды() {
        let mut current = step(&start(), Command::Begin, CURRENT);
        for _ in 0..2 {
            current = step(&current, finish(&current), CURRENT);
        }
        let bytes = encode_in(&current, CURRENT).unwrap();
        let command = finish(&current);
        let draft = step(&current, command.clone(), CURRENT);
        crate::session::recover_write(&mut current, &draft, decode(&bytes).unwrap());
        assert_eq!(current.treasury.wins(), 0);
        assert_eq!(step(&current, command, CURRENT), draft);
    }

    #[test]
    fn потеря_ответа_не_должна_позволить_повторную_выдачу() {
        let mut current = step(&start(), Command::Begin, CURRENT);
        for _ in 0..2 {
            current = step(&current, finish(&current), CURRENT);
        }
        let command = finish(&current);
        let draft = step(&current, command.clone(), CURRENT);
        let bytes = encode_in(&draft, CURRENT).unwrap();
        crate::session::recover_write(&mut current, &draft, decode(&bytes).unwrap());
        assert_eq!(current, draft);
        assert!(current.apply(current.revision, command).is_err());
    }

    #[test]
    fn подмена_суммы_последней_выдачи_не_должна_проходить_проверку() {
        let mut state = win(start(), CURRENT);
        state.trails.history.last_grant.as_mut().unwrap().xp += 1;
        assert!(state.validate().is_err());
    }

    #[test]
    fn новая_история_не_должна_приниматься_под_номером_старого_формата() {
        let mut envelope: Envelope =
            serde_json::from_slice(&encode_in(&start(), CURRENT).unwrap()).unwrap();
        envelope.format = 4;
        assert!(decode(&serde_json::to_vec(&envelope).unwrap()).is_err());
    }
}
