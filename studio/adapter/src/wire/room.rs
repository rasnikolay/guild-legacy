use super::{Choice, Equipment, INVALID, SavedItem};
use guild_systems::{
    room::{Resume, Rules},
    trails::Trails,
};
use serde::{Deserialize, Serialize};

#[derive(Serialize, Deserialize)]
struct Point(u64, u8, u8, u64, Vec<SavedItem>, Option<Choice>);

#[derive(Serialize, Deserialize)]
pub(super) struct SavedRoom(u8, Option<Point>);

pub(super) fn present<'de, D: serde::Deserializer<'de>>(
    d: D,
) -> Result<Option<SavedRoom>, D::Error> {
    SavedRoom::deserialize(d).map(Some)
}

pub(super) fn capture(trails: &Trails) -> Option<SavedRoom> {
    let rules = match trails.rules {
        Rules::Classic if trails.resume.is_none() => return None,
        Rules::Classic => 1,
        Rules::Build => 3,
        Rules::Party => 4,
        Rules::Scenario => 5,
        Rules::Tactics => 6,
    };
    Some(SavedRoom(
        rules,
        trails.resume.as_ref().map(|r| {
            Point(
                r.attempt,
                r.route,
                r.room,
                r.tick,
                r.gear.items().map(SavedItem::from).collect(),
                r.choice.map(Choice),
            )
        }),
    ))
}

pub(super) fn restore(saved: Option<SavedRoom>, trails: &mut Trails) -> Result<(), &'static str> {
    let Some(SavedRoom(version, point)) = saved else {
        return Ok(());
    };
    trails.rules = match version {
        1 => Rules::Classic,
        3 => Rules::Build,
        4 => Rules::Party,
        5 => Rules::Scenario,
        6 => Rules::Tactics,
        _ => return Err(INVALID),
    };
    if let Some(Point(attempt, route, room, tick, gear, choice)) = point {
        if gear.len() > super::Slot::COUNT {
            return Err(INVALID);
        }
        let items = gear
            .into_iter()
            .map(SavedItem::restore)
            .collect::<Result<Vec<_>, _>>()?;
        let gear = Equipment::restore(items.into_iter().map(|item| (item.slot(), item)))
            .map_err(|_| INVALID)?;
        trails.resume = Some(Resume {
            attempt,
            route,
            room,
            tick,
            gear,
            choice: choice.map(|c| c.0),
        });
    }
    Ok(())
}

use guild_systems::room::Summary;

#[derive(Serialize, Deserialize)]
pub(super) struct SavedBattle(u32, u32, u32, u32, u32, [u32; 4]);

impl From<Summary> for SavedBattle {
    fn from(s: Summary) -> Self {
        Self(
            s.hero_hp,
            s.damage_taken,
            s.blocked,
            s.brace_blocked,
            s.interrupted,
            s.useful,
        )
    }
}
impl From<SavedBattle> for Summary {
    fn from(
        SavedBattle(hero_hp,damage_taken,blocked,brace_blocked,interrupted,useful):SavedBattle,
    ) -> Self {
        Self {
            hero_hp,
            damage_taken,
            blocked,
            brace_blocked,
            interrupted,
            useful,
        }
    }
}
pub(super) fn battle<'de, D: serde::Deserializer<'de>>(
    d: D,
) -> Result<Option<SavedBattle>, D::Error> {
    SavedBattle::deserialize(d).map(Some)
}
