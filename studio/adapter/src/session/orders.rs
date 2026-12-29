//! Проверяем выбор по предложению текущего экрана.
use super::*;
pub(crate) use crate::contracts::{begin, choice, describe, finish_bonus, secure, update};
use crate::{arena::Order, smith::workshop};
use guild_systems::{
    drops::atlas_data::{self, Offer},
    formation::Formation,
};
pub(super) const ENABLED: bool = true;
const BONUS_ENABLED: bool = true;
pub(super) fn options(
    s: &State,
    prefix: &str,
    cmd: &Command,
) -> Result<(Offer, Formation), String> {
    let Command::Dispatch(mission, slots) = cmd else {
        return Err(STALE.into());
    };
    let k = mission.departure.key;
    let mut offer = atlas::offer(
        s,
        prefix,
        atlas_data::get(k.route, k.difficulty).ok_or(STALE)?,
    )?;
    if let Some(spec) = mission.departure.goal {
        offer.key = offer
            .loot
            .iter()
            .find(|row| row.spec == spec)
            .ok_or(STALE)?
            .goal_key
            .clone();
    }
    let (formation, _) = s.locks()?.prepare(&s.roster()?, &s.inventory, *slots)?;
    Ok((offer, formation))
}
pub(super) fn rows(o: &Offer, f: &Formation, repeat: bool, away: bool) -> Value {
    let mut list = workshop::orders(o, f, repeat, away);
    if !BONUS_ENABLED && let Some(rows) = list.as_array_mut() {
        rows.retain(|v| v["id"] != "blueprint");
    }
    list
}
pub(super) fn select(
    s: &State,
    prefix: &str,
    cmd: &Command,
    repeat: bool,
    away: bool,
    key: &str,
) -> Result<Order, String> {
    let (o, f) = options(s, prefix, cmd)?;
    let choice = workshop::order(&o, &f, repeat, away, key)?;
    if !ENABLED || choice == Order::Blueprint && (!BONUS_ENABLED || repeat || away) {
        return Err(STALE.into());
    }
    Ok(choice)
}
