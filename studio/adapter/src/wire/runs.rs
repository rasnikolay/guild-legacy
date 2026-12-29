//! У старого v7 одна точка в основной записи. Добавляем только остальные
//! точки и монотонный счётчик, когда кампания впервые разделяет отряды.
use super::{INVALID, Point, SavedRun, atlas::Selection};
use guild_systems::{
    campaign::{Checkpoint, State, mission::Mission, runs::Context},
    grants::Key,
    room::Rules,
    tempo::Playback,
};
use serde::{Deserialize, Serialize};

#[derive(Serialize, Deserialize)]
struct Other(
    Point,
    u8,
    SavedRun,
    (u8, u8, u16),
    Option<(Selection, u8, u8, u8, String)>,
);
#[derive(Serialize, Deserialize)]
pub(super) struct Runs(u64, Vec<Other>);

impl Runs {
    pub(super) fn capture(s: &State) -> Option<Self> {
        let c = &s.trails.company;
        if c.serial == 0 {
            return None;
        }
        Some(Self(
            c.serial,
            c.others
                .iter()
                .map(|(&id, ctx)| {
                    let p = ctx.point;
                    let k = ctx.key;
                    let rules = match ctx.rules {
                        Rules::Party => 4,
                        Rules::Scenario => 5,
                        Rules::Tactics => 6,
                        _ => 0,
                    };
                    Other(
                        Point(id, p.encounter, p.completed_steps),
                        rules,
                        ctx.playback.into(),
                        (k.route, k.difficulty, k.version),
                        c.runs.get(&id).and_then(|r| r.mission.as_ref()).map(|m| {
                            (
                                m.departure.into(),
                                m.location,
                                m.scene,
                                m.battle,
                                m.title.clone(),
                            )
                        }),
                    )
                })
                .collect(),
        ))
    }
    pub(super) fn restore(self, s: &mut State) -> Result<(), &'static str> {
        if self.0 == 0 || self.1.len() >= super::limits::RUNS {
            return Err(INVALID);
        }
        let c = &mut s.trails.company;
        c.serial = self.0;
        for Other(
            Point(attempt, encounter, completed_steps),
            rules,
            SavedRun(speed, paused),
            (route, difficulty, version),
            mission,
        ) in self.1
        {
            let run = c.runs.get_mut(&attempt).ok_or(INVALID)?;
            if run.mission.is_some() {
                return Err(INVALID);
            }
            run.mission = mission.map(|(d, location, scene, battle, title)| Mission {
                departure: d.into(),
                location,
                scene,
                battle,
                title,
            });
            let context = Context {
                point: Checkpoint {
                    attempt,
                    encounter,
                    completed_steps,
                },
                rules: match rules {
                    4 => Rules::Party,
                    5 => Rules::Scenario,
                    6 => Rules::Tactics,
                    _ => return Err(INVALID),
                },
                key: Key {
                    route,
                    difficulty,
                    version,
                },
                playback: Playback {
                    speed: speed.try_into()?,
                    paused,
                },
            };
            if c.others.insert(attempt, context).is_some() {
                return Err(INVALID);
            }
        }
        Ok(())
    }
}

use super::{Issue, ResultRecord, room::SavedBattle, threat::SavedThreat};
use guild_systems::{
    campaign::{Outcome, runs::Archive},
    grants::Grant,
    ids::HeroId,
    roster::company::Locks,
};

#[derive(Serialize, Deserialize)]
pub(super) struct Report(
    ResultRecord,
    (u8, u8, u16),
    Option<(u64, u64, u64)>,
    Option<Selection>,
    [u64; 5],
    Vec<SavedBattle>,
    Vec<SavedThreat>,
    Vec<[u32; 2]>,
);
impl Report {
    pub(super) fn capture(a: &Archive) -> Self {
        let e = a.end;
        Self(
            ResultRecord(
                e.attempt,
                e.encounter,
                e.steps,
                e.reward.map(Issue::from),
                e.salvaged,
            ),
            (a.key.route, a.key.difficulty, a.key.version),
            a.grant.map(|g| (g.xp, g.gold, g.metal)),
            a.selection.map(Into::into),
            a.team.0.slots().map(|h| h.map_or(0, HeroId::get)),
            a.team.1.iter().copied().map(Into::into).collect(),
            a.threats.iter().map(Into::into).collect(),
            a.schools.clone(),
        )
    }
    pub(super) fn restore(self, s: &State) -> Result<Archive, &'static str> {
        let Self(
            ResultRecord(attempt, encounter, steps, item, salvaged),
            (route, difficulty, version),
            g,
            d,
            slots,
            rows,
            threats,
            schools,
        ) = self;
        if rows.len() > super::limits::TEAM
            || threats.len() > super::limits::TEAM
            || schools.len() > super::limits::TEAM
        {
            return Err(INVALID);
        }
        let key = Key {
            route,
            difficulty,
            version,
        };
        let reward = item.map(Issue::reward).transpose()?;
        let grant = match g {
            Some((xp, gold, metal)) => Some(Grant {
                key,
                xp,
                gold,
                metal,
                item_id: reward.ok_or(INVALID)?.id,
            }),
            None => None,
        };
        let formation = Locks::default()
            .prepare(&s.roster()?, &s.inventory, slots.map(HeroId::new))?
            .0;
        Ok(Archive {
            end: Outcome {
                attempt,
                encounter,
                steps,
                reward,
                salvaged,
            },
            key,
            grant,
            selection: d.map(Into::into),
            team: (formation, rows.into_iter().map(Into::into).collect()),
            threats: threats.into_iter().map(Into::into).collect(),
            schools,
        })
    }
}
