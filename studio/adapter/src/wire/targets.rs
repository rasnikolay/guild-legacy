use super::{Deserialize, INVALID, Serialize, State};
use guild_systems::{
    ids::HeroId,
    loadouts::{Preset, target::Target},
};

// Маршрут и описание вещи читаем из назначения или исходной квитанции.
#[derive(Serialize, Deserialize)]
pub(super) struct Saved(u64, u64, u8, Option<String>, bool, Option<String>);
pub(super) fn capture(s: &State) -> Vec<Saved> {
    s.trails
        .company
        .targets
        .iter()
        .map(|(&n, t)| {
            Saved(
                n,
                t.hero.get(),
                t.preset as u8,
                t.previous.map(|id| id.get().to_string()),
                t.stop,
                t.found.map(|id| id.get().to_string()),
            )
        })
        .collect()
}
pub(super) fn restore(s: &mut State, rows: Vec<Saved>) -> Result<(), &'static str> {
    for Saved(n, h, p, previous, stop, found) in rows {
        let d = s.target_departure(n).ok_or(INVALID)?;
        let item = |v: String| super::item_id(&v);
        let t = Target {
            hero: HeroId::new(h).ok_or(INVALID)?,
            preset: match p {
                0 => Preset::First,
                1 => Preset::Second,
                _ => return Err(INVALID),
            },
            previous: previous.map(item).transpose()?,
            key: d.key,
            spec: d.goal.ok_or(INVALID)?,
            stop,
            found: found.map(item).transpose()?,
        };
        if s.trails.company.targets.insert(n, t).is_some() {
            return Err(INVALID);
        }
    }
    Ok(())
}
