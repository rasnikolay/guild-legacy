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
        _ => return Err(INVALID),
    };
    if let Some(Point(attempt, route, room, tick, gear, choice)) = point {
        if gear.len() > 4 {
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
