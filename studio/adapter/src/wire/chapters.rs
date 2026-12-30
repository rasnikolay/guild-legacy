use guild_systems::{
    chapters::{Farm, INVALID, Road, Stage},
    ids::HeroId,
};
use serde::{Deserialize, Deserializer, Serialize};

// Первые пять полей входят в контрольную сумму прежних снимков.
#[derive(Serialize, Deserialize)]
pub(super) struct Saved(
    u8,
    Vec<u32>,
    [u8; 2],
    bool,
    Vec<u64>,
    #[serde(
        default,
        skip_serializing_if = "Parties::empty",
        deserialize_with = "parties"
    )]
    Parties,
);

#[derive(Default, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
struct Parties {
    farms: Vec<SavedFarm>,
    away: Vec<(u16, Vec<u64>, u32)>,
}

// Только профиль текущих версий. Новая шкала требует своего писателя.
const FILE_LENGTH: u8 = 40;
const FILE_CHAPTERS: u8 = 5;
const FILE_END: u16 = FILE_LENGTH as u16 * FILE_CHAPTERS as u16;
// Даже при прежнем общем числе строк другой размер раздела изменит адрес победы.
const _: () = assert!(guild_systems::chapters::LENGTH == FILE_LENGTH);
const _: () = assert!(guild_systems::chapters::END <= FILE_END);
fn saved_stage(n: u16) -> Result<Stage, &'static str> {
    if n > FILE_END {
        return Err(INVALID);
    }
    Stage::new(n)
}
impl Parties {
    fn empty(&self) -> bool {
        self.farms.is_empty() && self.away.is_empty()
    }
}

fn parties<'de, D: Deserializer<'de>>(d: D) -> Result<Parties, D::Error> {
    let value = Parties::deserialize(d)?;
    if value.empty() {
        return Err(serde::de::Error::custom(INVALID));
    }
    Ok(value)
}

#[derive(Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
struct SavedFarm {
    stage: u16,
    slots: [u64; 5],
    started_at_ms: u64,
    next_at_ms: u64,
    attempts: u64,
    wins: u64,
    gold: u64,
    items: u64,
    xp: u64,
}

impl SavedFarm {
    fn capture(farm: &Farm) -> Self {
        Self {
            stage: farm.stage.number(),
            slots: farm.slots.map(|id| id.map_or(0, HeroId::get)),
            started_at_ms: farm.started_at_ms,
            next_at_ms: farm.next_at_ms,
            attempts: farm.attempts,
            wins: farm.wins,
            gold: farm.gold,
            items: farm.items,
            xp: farm.xp,
        }
    }

    fn restore(self) -> Result<Farm, &'static str> {
        Ok(Farm {
            stage: saved_stage(self.stage)?,
            slots: self.slots.map(HeroId::new),
            started_at_ms: self.started_at_ms,
            next_at_ms: self.next_at_ms,
            attempts: self.attempts,
            wins: self.wins,
            gold: self.gold,
            items: self.items,
            xp: self.xp,
        })
    }
}

pub(super) fn present<'de, D: Deserializer<'de>>(d: D) -> Result<Option<Saved>, D::Error> {
    Saved::deserialize(d).map(Some)
}
impl Saved {
    pub fn capture(r: &Road) -> Option<Self> {
        (*r != Road::default()).then(|| {
            Self(
                r.entered,
                r.wins.clone(),
                r.lessons,
                r.guard,
                r.line.iter().map(|id| id.get()).collect(),
                Parties {
                    farms: r.farms.iter().map(SavedFarm::capture).collect(),
                    away: r
                        .away
                        .iter()
                        .map(|((stage, party), count)| {
                            (
                                stage.number(),
                                party.iter().map(|id| id.get()).collect(),
                                *count,
                            )
                        })
                        .collect(),
                },
            )
        })
    }
    pub fn restore(self) -> Result<Road, &'static str> {
        if self.0 > FILE_CHAPTERS || self.1.len() > usize::from(FILE_END) {
            return Err(INVALID);
        }
        let mut road = Road {
            entered: self.0,
            wins: self.1,
            lessons: self.2,
            guard: self.3,
            line: self
                .4
                .into_iter()
                .map(|n| HeroId::new(n).ok_or(INVALID))
                .collect::<Result<_, _>>()?,
            farms: self
                .5
                .farms
                .into_iter()
                .map(SavedFarm::restore)
                .collect::<Result<_, _>>()?,
            away: Default::default(),
        };
        for (stage, party, count) in self.5.away {
            let ids = party
                .into_iter()
                .map(|id| HeroId::new(id).ok_or(INVALID))
                .collect::<Result<_, _>>()?;
            let key = (saved_stage(stage)?, ids);
            if road
                .away
                .last_key_value()
                .is_some_and(|(last, _)| last >= &key)
            {
                return Err(INVALID);
            }
            road.away.insert(key, count);
        }
        (road != Road::default()).then_some(road).ok_or(INVALID)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::wire::{Envelope, decode, encode};
    use guild_systems::{
        campaign::{Command, FOUNDER, State},
        chapters::FARM_INTERVAL_MS,
        roster::company::Change,
    };

    fn joined() -> State {
        let mut s = State::new(1.try_into().unwrap(), "test", "А", "Б").unwrap();
        s.earn_road(Stage::new(1).unwrap()).unwrap();
        s.finish_road_change().unwrap();
        let ally = HeroId::new(2).unwrap();
        s.apply(s.revision, Command::Company(Change::Join(ally)))
            .unwrap()
            .unwrap()
    }

    #[test]
    fn прежняя_запись_без_отрядов_должна_дать_те_же_байты() {
        let prior = b"[1,[1],[0,0],false,[1]]";
        let saved: Saved = serde_json::from_slice(prior).unwrap();
        let road = saved.restore().unwrap();
        assert_eq!(road, joined().trails.chapters);
        assert_eq!(serde_json::to_vec(&Saved::capture(&road)).unwrap(), prior);
        assert!(Saved::capture(&Road::default()).is_none());
    }

    #[test]
    fn независимые_отряды_должны_сохранить_сроки_места_и_личный_опыт() {
        let mut s = joined();
        let stage = Stage::new(1).unwrap();
        let slots = [None, None, None, None, HeroId::new(2)];
        let mut farm = Farm::new(stage, slots, 100_000).unwrap();
        let reward = s.earn_road_for(stage, slots).unwrap();
        farm.next_at_ms += FARM_INTERVAL_MS;
        farm.attempts = 1;
        farm.wins = 1;
        farm.gold = reward.gold;
        farm.xp = reward.xp;
        s.trails.chapters.farms.push(farm);
        let slots = [None, Some(FOUNDER), None, None, None];
        s.trails
            .chapters
            .farms
            .push(Farm::new(stage, slots, 160_000).unwrap());
        s.finish_road_change().unwrap();
        let bytes = encode(&s).unwrap();
        let restored = decode(&bytes).unwrap();
        assert_eq!(restored, s);
        assert_eq!(encode(&restored).unwrap(), bytes);
        s.trails.chapters.farms.clear();
        s.finish_road_change().unwrap();
        assert_eq!(decode(&encode(&s).unwrap()).unwrap(), s);
    }

    #[test]
    fn запись_должна_восстановить_номер_и_адрес_занятой_строки() {
        let bytes = include_bytes!("../../tests/fixtures/route.json");
        for n in [1, 40, 41, 200] {
            let mut s = decode(bytes).unwrap();
            let slots = [Some(FOUNDER), None, None, None, None];
            let stage = saved_stage(n).unwrap();
            s.trails
                .chapters
                .farms
                .push(Farm::new(stage, slots, 100_000).unwrap());
            s.finish_road_change().unwrap();
            let prior = encode(&s).unwrap();
            let restored = decode(&prior).unwrap();
            let read = restored.trails.chapters.farms[0].stage;
            assert_eq!(read.number(), n);
            assert_eq!(read.index(), usize::from(n - 1));
            assert_eq!(encode(&restored).unwrap(), prior);
        }
    }

    #[test]
    fn прежняя_запись_не_должна_принимать_лишний_номер_ни_в_одном_источнике() {
        let s = joined();
        let data = &s.trails.chapters;
        let saved = || Saved::capture(data).unwrap();
        let mut extra = saved();
        extra.1.resize(201, 1);
        assert!(extra.restore().is_err());
        let mut extra = saved();
        extra.5.away.push((201, vec![2], 1));
        assert!(extra.restore().is_err());
        let mut s = joined();
        let slots = [Some(FOUNDER), None, None, None, None];
        s.trails
            .chapters
            .farms
            .push(Farm::new(Stage::new(1).unwrap(), slots, 100_000).unwrap());
        s.finish_road_change().unwrap();
        let mut envelope: Envelope = serde_json::from_slice(&encode(&s).unwrap()).unwrap();
        envelope.body.chapters.as_mut().unwrap().5.farms[0].stage = 201;
        envelope.checksum = envelope.body.checksum().unwrap();
        assert!(decode(&serde_json::to_vec(&envelope).unwrap()).is_err());
    }

    #[test]
    fn восстановление_не_должно_пропускать_неверный_срок_при_верной_сумме() {
        let mut s = joined();
        let slots = [None, None, HeroId::new(2), None, None];
        s.trails
            .chapters
            .farms
            .push(Farm::new(Stage::new(1).unwrap(), slots, 100_000).unwrap());
        s.finish_road_change().unwrap();
        let mut envelope: Envelope = serde_json::from_slice(&encode(&s).unwrap()).unwrap();
        envelope.body.chapters.as_mut().unwrap().5.farms[0].next_at_ms -= 1;
        envelope.checksum = envelope.body.checksum().unwrap();
        assert!(decode(&serde_json::to_vec(&envelope).unwrap()).is_err());
    }
}

#[test]
fn прежняя_шкала_должна_сохранить_каждый_номер_награду_и_байты() {
    let bytes = include_bytes!("../../tests/fixtures/route.json");
    let original = super::decode(bytes).unwrap();
    assert_eq!(super::encode(&original).unwrap(), bytes);
    let rows: Vec<_> = (1..=FILE_END)
        .map(|id| {
            let s = saved_stage(id).unwrap();
            assert_eq!(original.trails.chapters.wins[s.index()], 1);
            (
                s.number(),
                s.chapter(),
                s.local(),
                s.prize(true),
                s.prize(false),
            )
        })
        .collect();
    assert_eq!(
        serde_json::to_vec(&rows).unwrap(),
        include_bytes!("../../tests/fixtures/coords.json")
    );
}
#[test]
fn старый_формат_не_должен_принимать_расширенную_шкалу() {
    for n in [0, 201, 255, 256, 1600] {
        assert!(saved_stage(n).is_err());
    }
}
