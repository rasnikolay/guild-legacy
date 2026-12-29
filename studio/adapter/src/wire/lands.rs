//! Порядок шести позиций, ставки и единицы времени закреплены версией.
use super::INVALID;
use guild_systems::{
    ids::HeroId,
    lands::{Holding, Lands, Upgrade, Work},
};
use serde::{Deserialize, Deserializer, Serialize};

const BEFORE_ORDERS: u8 = 1;
const WITH_ORDERS: u8 = 2;
const WITH_BATCHES: u8 = 3;
const WITH_WORKS: u8 = 4;

// Две постоянные позиции. У оплаченной работы храним момент заказа,
// число ускорений и секунды добычи после завершения под караулом.
type Works = [Option<(u64, u8, u64)>; 2];

#[derive(Serialize, Deserialize)]
struct Record(
    u64,
    Option<u64>,
    u64,
    #[serde(default, skip_serializing_if = "Option::is_none")] Option<(u64, u64)>,
);

#[derive(Serialize, Deserialize)]
pub(super) struct Saved(
    u8,
    u64,
    [Option<Record>; 6],
    #[serde(
        default,
        deserialize_with = "counts",
        skip_serializing_if = "Option::is_none"
    )]
    Option<[u64; 4]>,
    #[serde(
        default,
        deserialize_with = "commands",
        skip_serializing_if = "Option::is_none"
    )]
    Option<u64>,
    #[serde(
        default,
        deserialize_with = "works",
        skip_serializing_if = "Option::is_none"
    )]
    Option<Works>,
);

fn works<'de, D: Deserializer<'de>>(d: D) -> Result<Option<Works>, D::Error> {
    Works::deserialize(d).map(Some)
}

fn commands<'de, D: Deserializer<'de>>(d: D) -> Result<Option<u64>, D::Error> {
    u64::deserialize(d).map(Some)
}

fn counts<'de, D: Deserializer<'de>>(d: D) -> Result<Option<[u64; 4]>, D::Error> {
    <[u64; 4]>::deserialize(d).map(Some)
}

pub(super) fn present<'de, D: Deserializer<'de>>(d: D) -> Result<Option<Saved>, D::Error> {
    Saved::deserialize(d).map(Some)
}

impl Saved {
    pub(super) fn capture(lands: Lands) -> Option<Self> {
        (lands != Lands::default()).then(|| {
            let works = (lands.works != [None; 2]).then(|| {
                lands
                    .works
                    .map(|work| work.map(|w| (w.ordered_at, w.assists, w.guarded_secs)))
            });
            let completed =
                (works.is_some() || lands.completed != [0; 4]).then_some(lands.completed);
            Self(
                if works.is_some() {
                    WITH_WORKS
                } else if lands.order_commands.is_some() {
                    WITH_BATCHES
                } else if completed.is_some() {
                    WITH_ORDERS
                } else {
                    BEFORE_ORDERS
                },
                lands.through,
                lands.holdings.map(|p| {
                    p.map(|p| {
                        Record(
                            p.since,
                            p.guard.map(HeroId::get),
                            p.worked,
                            p.upgrade.map(|u| (u.ordered_at, u.improved_secs)),
                        )
                    })
                }),
                completed,
                // В v4 обе позиции обязательны даже до первой сдачи и партии.
                lands.order_commands.or(works.map(|_| 0)),
                works,
            )
        })
    }

    pub(super) fn restore(self) -> Result<Lands, &'static str> {
        if self.2.iter().all(Option::is_none) {
            return Err(INVALID);
        }
        let (completed, order_commands, works) = match (self.0, self.3, self.4, self.5) {
            (BEFORE_ORDERS, None, None, None) => ([0; 4], None, [None; 2]),
            (WITH_ORDERS, Some(counts), None, None)
            | (WITH_BATCHES, Some(counts), Some(_), None)
                if counts != [0; 4] =>
            {
                (counts, self.4, [None; 2])
            }
            (WITH_WORKS, Some(counts), Some(n), Some(rows)) if rows != [None; 2] => (
                counts,
                (n != 0).then_some(n),
                rows.map(|row| {
                    row.map(|(ordered_at, assists, guarded_secs)| Work {
                        ordered_at,
                        assists,
                        guarded_secs,
                    })
                }),
            ),
            _ => return Err(INVALID),
        };
        let mut lands = Lands {
            through: self.1,
            completed,
            order_commands,
            works,
            ..Default::default()
        };
        for (slot, record) in lands.holdings.iter_mut().zip(self.2) {
            if let Some(Record(since, guard, worked, upgrade)) = record {
                *slot = Some(Holding {
                    since,
                    guard: guard.map(|id| HeroId::new(id).ok_or(INVALID)).transpose()?,
                    worked,
                    upgrade: upgrade.map(|(ordered_at, improved_secs)| Upgrade {
                        ordered_at,
                        improved_secs,
                    }),
                });
            }
        }
        Ok(lands)
    }
}

#[cfg(test)]
mod tests {
    mod orders;
    mod works;
    use super::*;
    use crate::{
        store::Store,
        transfer,
        wire::{Envelope, decode, encode},
    };
    use guild_systems::{
        campaign::{Command, State},
        lands::Action::{self, Assign, Settle},
        roster::company::Change,
    };
    use std::{fs, num::NonZeroU128};

    fn base() -> State {
        let s = State::new(NonZeroU128::MIN, "test", "А", "Б").unwrap();
        s.apply(
            s.revision,
            Command::Company(Change::Join(HeroId::new(2).unwrap())),
        )
        .unwrap()
        .unwrap()
    }

    fn guarded(s: &State) -> State {
        s.apply_land(s.revision, 100, Assign(0, HeroId::new(2).unwrap()))
            .unwrap()
            .unwrap()
    }

    #[test]
    fn старый_снимок_должен_остаться_без_нового_поля() {
        let bytes = encode(&base()).unwrap();
        let data: serde_json::Value = serde_json::from_slice(&bytes).unwrap();
        assert!(data["body"].get("lands").is_none());
        assert_eq!(encode(&decode(&bytes).unwrap()).unwrap(), bytes);
    }

    #[test]
    fn первый_караул_должен_оставить_отдельный_резерв_до_земель() {
        let dir = tempfile::tempdir().unwrap();
        let store = Store::open(dir.path()).unwrap();
        let s = base();
        store.initialize(&s).unwrap();
        let before = fs::read(dir.path().join("studio-current.bin")).unwrap();
        let active = guarded(&s);
        store.commit(&s, &active).unwrap();
        let changed = active
            .apply_land(active.revision, 109, Settle)
            .unwrap()
            .unwrap();
        store.commit(&active, &changed).unwrap();
        let backup = dir.path().join("studio-before-lands.glstudio");
        assert_eq!(fs::read(&backup).unwrap(), before);
        assert_eq!(transfer::preview(&backup).unwrap().0, s);
        assert_eq!(
            Store::open(dir.path()).unwrap().read().unwrap(),
            Some(changed)
        );
    }

    #[test]
    fn перенос_должен_сохранить_доли_и_границу_при_повторном_входе() {
        let dir = tempfile::tempdir().unwrap();
        let path = dir.path().join("test.glstudio");
        let s = guarded(&base());
        let s = s.apply_land(s.revision, 109, Settle).unwrap().unwrap();
        transfer::export_new(&path, &s).unwrap();
        for _ in 0..2 {
            let restored = transfer::preview(&path).unwrap().0;
            assert_eq!(restored, s);
            assert_eq!(restored.land_views(90)[0].stock, 1);
            assert_eq!(restored.land_views(110)[0].stock, 2);
        }
    }

    fn reject(edit: impl FnOnce(&mut Saved)) {
        let mut env: Envelope =
            serde_json::from_slice(&encode(&guarded(&base())).unwrap()).unwrap();
        edit(env.body.lands.as_mut().unwrap());
        env.checksum = env.body.checksum().unwrap();
        assert!(decode(&serde_json::to_vec(&env).unwrap()).is_err());
    }

    #[test]
    fn перенос_должен_отвергнуть_неизвестную_версию_земель() {
        reject(|p| p.0 = 99);
    }

    #[test]
    fn перенос_должен_отвергнуть_невозможное_время() {
        reject(|p| p.2[0].as_mut().unwrap().2 = u64::MAX);
    }

    #[test]
    fn перенос_должен_отвергнуть_двойной_караул() {
        reject(|p| p.2[1] = Some(Record(100, Some(2), 0, None)));
    }

    #[test]
    fn перенос_должен_отвергнуть_чужого_защитника() {
        reject(|p| p.2[0].as_mut().unwrap().1 = Some(3));
    }

    #[test]
    fn повреждение_не_должно_пройти_предпросмотр() {
        let dir = tempfile::tempdir().unwrap();
        let path = dir.path().join("broken.glstudio");
        let mut env: Envelope =
            serde_json::from_slice(&encode(&guarded(&base())).unwrap()).unwrap();
        env.body.lands.as_mut().unwrap().1 += 1;
        fs::write(&path, serde_json::to_vec(&env).unwrap()).unwrap();
        assert!(transfer::preview(&path).is_err());
    }

    #[test]
    fn сохранение_должно_перенести_оплаченный_заказ_и_последующие_доли() {
        let dir = tempfile::tempdir().unwrap();
        let path = dir.path().join("test.glstudio");
        let s = base();
        let s = s
            .apply_land(s.revision, 100, Assign(2, HeroId::new(2).unwrap()))
            .unwrap()
            .unwrap();
        let paid = s
            .apply_land(s.revision, 130, Action::Upgrade(2))
            .unwrap()
            .unwrap();
        transfer::export_new(&path, &paid).unwrap();
        let copy = transfer::preview(&path).unwrap().0;
        assert_eq!(copy, paid);
        assert_eq!(copy.land_views(159)[2].remaining_secs, 1);
        let done = copy
            .apply_land(copy.revision, 163, Settle)
            .unwrap()
            .unwrap();
        let resumed = decode(&encode(&done).unwrap()).unwrap();
        assert_eq!(resumed, done);
        assert_eq!(resumed.land_views(163)[2].stock, 5);
        assert_eq!(resumed.land_views(164)[2].stock, 6);
        assert!(
            resumed
                .apply_land(resumed.revision, 164, Action::Upgrade(2))
                .is_err()
        );
    }

    #[test]
    fn импорт_не_должен_принять_заказ_до_появления_материалов() {
        reject(|p| {
            p.1 = 180;
            p.2[0] = None;
            p.2[2] = Some(Record(100, Some(2), 80, Some((105, 45))));
        });
    }

    #[test]
    fn импорт_должен_отвергнуть_новую_ставку_до_срока() {
        reject(|p| {
            p.1 = 145;
            p.2[0] = None;
            p.2[2] = Some(Record(100, Some(2), 45, Some((130, 1))));
        });
    }

    #[test]
    fn импорт_не_должен_совмещать_поход_и_караул() {
        let s = base();
        let command = Command::SendParty(0, [HeroId::new(2), None, None, None, None]);
        let active = s.apply(s.revision, command).unwrap().unwrap();
        let mut env: Envelope = serde_json::from_slice(&encode(&active).unwrap()).unwrap();
        env.body.lands = Saved::capture(guarded(&s).trails.lands);
        env.checksum = env.body.checksum().unwrap();
        assert!(decode(&serde_json::to_vec(&env).unwrap()).is_err());
    }

    #[test]
    fn повтор_после_потери_ответа_не_должен_дублировать_заказ() {
        let dir = tempfile::tempdir().unwrap();
        let store = Store::open(dir.path()).unwrap();
        let s = base();
        let s = s
            .apply_land(s.revision, 100, Assign(5, HeroId::new(2).unwrap()))
            .unwrap()
            .unwrap();
        store.initialize(&s).unwrap();
        let paid = s
            .apply_land(s.revision, 160, Action::Upgrade(5))
            .unwrap()
            .unwrap();
        store.commit(&s, &paid).unwrap();
        let reopened = Store::open(dir.path()).unwrap();
        assert!(reopened.commit(&s, &paid).is_err());
        let current = reopened.read().unwrap().unwrap();
        assert_eq!(current, paid);
        assert_eq!(current.land_views(160)[5].stock, 1);
    }
}
