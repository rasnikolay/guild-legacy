use super::{INVALID, Outcome, SavedTrails, Trails};
use guild_systems::grants::{History, Key, ORIGINAL};
use serde::{Deserialize, Serialize};

#[derive(Serialize, Deserialize)]
pub(super) struct Atlas(u8, u8, Vec<(u8, u8, u64)>, Option<(u8, u8, u16)>);

impl Atlas {
    pub(super) fn capture(t: &Trails) -> Self {
        Self(
            t.current,
            t.last,
            t.records
                .iter()
                .map(|(&(r, d), &steps)| (r, d, steps))
                .collect(),
            t.loss.map(|k| (k.route, k.difficulty, k.version)),
        )
    }
    pub(super) fn restore(self, t: &mut Trails) -> Result<(), &'static str> {
        t.current = self.0;
        t.last = self.1;
        for (r, d, n) in self.2 {
            if t.records.insert((r, d), n).is_some() {
                return Err(INVALID);
            }
        }
        t.loss = self.3.map(|(route, difficulty, version)| Key {
            route,
            difficulty,
            version,
        });
        Ok(())
    }
}

impl SavedTrails {
    pub(super) fn history(
        &self,
        grants: Option<super::grants::SavedHistory>,
        total: u64,
        t: &mut Trails,
        last: Option<Outcome>,
        active: bool,
    ) -> Result<History, &'static str> {
        let [b, c] = self.2;
        let a = total
            .checked_sub(b)
            .and_then(|n| n.checked_sub(c))
            .ok_or(INVALID)?;
        if self.0 > 2 || self.1 > 2 {
            return Err(INVALID);
        }
        let legacy =
            History::legacy([a, b, c], self.0, self.1, last, active, total).ok_or(INVALID)?;
        if last.is_some_and(|end| end.reward.is_none()) {
            t.loss = Some(Key {
                route: self.1,
                difficulty: 0,
                version: ORIGINAL,
            });
        }
        if let Some(saved) = grants {
            let history = saved.restore()?;
            if history != legacy {
                return Err("История побед и выдач не совпадает с прежними счётчиками.");
            }
        }
        Ok(legacy)
    }
}

#[cfg(test)]
mod tests {
    use crate::wire::{Body, Envelope, KIND, SavedTrails, decode, encode};
    use guild_systems::campaign::{Command, State};
    use std::num::NonZeroU128;

    fn step(s: &State, c: Command) -> State {
        s.apply(s.revision, c).unwrap().unwrap()
    }
    fn old(s: &State) -> Body {
        let mut b = Body::capture(s).unwrap();
        b.atlas = None;
        b.trails = SavedTrails::capture(&s.trails);
        b
    }
    fn load(body: Body) -> Result<State, String> {
        let envelope = Envelope {
            kind: KIND.into(),
            format: 6,
            checksum: body.checksum()?,
            body,
        };
        decode(&serde_json::to_vec(&envelope).unwrap())
    }
    #[test]
    fn шестая_версия_должна_сохранить_выдачу_рекорд_и_открытую_попытку() {
        let mut s = State::new(NonZeroU128::MIN, "test", "А", "Б").unwrap();
        s = step(&s, Command::Begin);
        for _ in 0..3 {
            s = step(
                &s,
                Command::Finish {
                    point: s.active.unwrap(),
                    won: true,
                    steps: 50,
                },
            );
        }
        s = step(&s, Command::Depart(1));
        let copy = load(old(&s)).unwrap();
        assert_eq!(copy, s);
        assert_eq!(decode(&encode(&copy).unwrap()).unwrap(), s);
    }
    #[test]
    fn старые_счётчики_должны_совпасть_с_историей() {
        let s = State::new(NonZeroU128::MIN, "test", "А", "Б").unwrap();
        let mut body = old(&s);
        body.trails.2 = [1, 0];
        assert!(load(body).is_err());
    }
}

use super::{Definition, Effect, Grade, ItemDef, ItemSpec, Quality};
use guild_systems::{
    campaign::{State, mission::Mission},
    drops::atlas_data::Departure,
};

#[derive(Serialize, Deserialize)]
struct Goal(
    #[serde(with = "Definition")] ItemDef,
    u32,
    #[serde(with = "Grade")] Quality,
    Option<Effect>,
);

#[derive(Serialize, Deserialize)]
pub(super) struct Selection(u8, u8, u16, u64, Option<Goal>);
impl From<Departure> for Selection {
    fn from(d: Departure) -> Self {
        Self(
            d.key.route,
            d.key.difficulty,
            d.key.version,
            d.completed,
            d.goal
                .map(|s| Goal(s.def, s.base, s.quality, s.property.map(Effect))),
        )
    }
}
impl From<Selection> for Departure {
    fn from(Selection(route, difficulty, version, completed, goal): Selection) -> Self {
        Self {
            key: Key {
                route,
                difficulty,
                version,
            },
            completed,
            goal: goal.map(|Goal(def, base, quality, effect)| ItemSpec {
                def,
                base,
                quality,
                property: effect.map(|e| e.0),
            }),
        }
    }
}
#[derive(Serialize, Deserialize)]
struct Active(u64, Selection, u8, u8, u8, String);
#[derive(Serialize, Deserialize)]
pub(super) struct Plans(Option<Active>, Option<Selection>);
impl Plans {
    pub(super) fn capture(s: &State) -> Option<Self> {
        let active = s.trails.company.runs.iter().find_map(|(&attempt, run)| {
            if Some(attempt) != s.active.map(|p| p.attempt) {
                return None;
            }
            let m = run.mission.as_ref()?;
            Some(Active(
                attempt,
                m.departure.into(),
                m.location,
                m.scene,
                m.battle,
                m.title.clone(),
            ))
        });
        let previous = s.trails.last_selection.map(Into::into);
        (active.is_some() || previous.is_some()).then_some(Self(active, previous))
    }
    pub(super) fn restore(self, t: &mut Trails) -> Result<(), &'static str> {
        if let Some(Active(attempt, d, location, scene, battle, title)) = self.0 {
            let run = t.company.runs.get_mut(&attempt).ok_or(INVALID)?;
            run.mission = Some(Mission {
                departure: d.into(),
                location,
                scene,
                battle,
                title,
            });
        }
        t.last_selection = self.1.map(Into::into);
        Ok(())
    }
}
