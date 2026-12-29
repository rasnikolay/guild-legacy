//! Выбор линии и точек возврата. Файловые операции выполняет Store.
use crate::wire::{self, outfits::implicit};
use guild_systems::campaign::State;
pub(crate) const BEFORE_ATLAS: &str = "studio-before-atlas.glstudio";
pub(crate) const BEFORE_TEMPO: &str = "studio-before-tempo.glstudio";
pub(crate) const BEFORE_LOADOUTS: &str = "studio-before-loadouts.glstudio";
pub(crate) const BEFORE_BATTLE_SETS: &str = "studio-before-battle-sets.glstudio";
pub(crate) const BEFORE_CATALOGUE: &str = "studio-before-catalogue.glstudio";
pub(crate) const BEFORE_EQUIPMENT: &str = "studio-before-equipment.glstudio";
pub(crate) const BEFORE_GRANTS: &str = "studio-before-grants.glstudio";
pub(crate) const BEFORE_CHAPTER_BATTLES: &str = "studio-before-chapter-battles.glstudio";
pub(crate) const BEFORE_COLLECTIONS: &str = "studio-before-collections.glstudio";
pub(crate) const BEFORE_WORKS: &str = "studio-before-works.glstudio";
// До версии каталога 7 прежняя студия знает все ключи. Строка плана
// может ссылаться на второй путь ещё до отправки второй группы.
pub(crate) fn needs_current(s: &State) -> Result<bool, String> {
    let t = &s.trails;
    let c = &t.company;
    Ok(s.inventory.extended()
        || wire::extended_skills(s)
        || !s.circle.is_empty()
        || t.lands != Default::default()
        || t.chapters != Default::default()
        || t.history.started.is_some_and(|k| k.version > 6)
        || t.history.wins.keys().any(|k| k.version > 6)
        || t.loss.is_some_and(|k| k.version > 6)
        || c.targets.values().any(|target| target.key.version > 6)
        || c.others.values().any(|ctx| ctx.key.version > 6)
        || c.previous.iter().any(|row| row.key.version > 6)
        || c.preset.as_ref().is_some_and(|p| {
            guild_systems::drops::atlas_data::latest(p.route, p.difficulty)
                .is_some_and(|k| k.version > 6)
        })
        || wire::tracking(s)?.is_some_and(|plan| plan.groups.iter().any(|g| g.key().version > 6)))
}

pub(crate) enum Policy {
    Exact,
    Compatible(fn(&State) -> bool),
    Format(u32),
    BeforeExtended,
}

pub(crate) struct Preservation {
    pub name: &'static str,
    policy: Policy,
}
impl Preservation {
    pub fn accepts(&self, old: &State, previous: &[u8], source: &[u8]) -> bool {
        match self.policy {
            Policy::Exact => previous == source,
            Policy::Compatible(check) => check(old),
            Policy::Format(v) => wire::version(previous) == Some(v),
            Policy::BeforeExtended => matches!(wire::version(previous), Some(4 | 6 | wire::FORMAT)),
        }
    }
}

fn legacy(s: &State) -> bool {
    implicit(s) && s.trails.defaults == Default::default() && s.trails.playback.is_none()
}

/// Исходная версия определяется по прочитанным байтам, даже если сегодня
/// кодирование того же состояния выбрало бы другой формат.
pub(crate) fn plan_write(source: u32, current: &State, next: &State) -> Vec<Preservation> {
    use Policy::*;
    let mut plan = Vec::new();
    let mut keep = |name, policy| plan.push(Preservation { name, policy });
    match source {
        4 => keep(BEFORE_GRANTS, Format(source)),
        6 => keep(BEFORE_CATALOGUE, Format(source)),
        _ => {}
    }
    if source != wire::EXTENDED_FORMAT && wire::write_format(next) == wire::EXTENDED_FORMAT {
        keep(BEFORE_EQUIPMENT, BeforeExtended);
    }
    if current.circle.is_empty() && !next.circle.is_empty() {
        keep(
            "studio-before-circle.glstudio",
            Compatible(|s| s.circle.is_empty()),
        );
    }
    if !wire::extended_skills(current) && wire::extended_skills(next) {
        keep(
            BEFORE_BATTLE_SETS,
            Compatible(|s| !wire::extended_skills(s)),
        );
    }
    let (a, b) = (&current.trails.lands, &next.trails.lands);
    if *a == Default::default() && *b != Default::default() {
        keep(
            "studio-before-lands.glstudio",
            Compatible(|s| s.trails.lands == Default::default()),
        );
    }
    if a.works == [None; 2] && b.works != [None; 2] {
        keep(BEFORE_WORKS, Exact);
    }
    // При прямом v1 → v3 уже сохранена копия до первой сдачи.
    if a.completed == [0; 4] && b.completed != [0; 4] {
        keep("studio-before-orders.glstudio", Exact);
    } else if a.order_commands.is_none() && b.order_commands.is_some() {
        keep("studio-before-batch.glstudio", Exact);
    }
    if current.trails.chapters == Default::default() && next.trails.chapters != Default::default() {
        keep(
            "studio-before-chapters.glstudio",
            Compatible(|s| s.trails.chapters == Default::default()),
        );
    }
    if implicit(current) && current.trails == Default::default() {
        keep(
            BEFORE_ATLAS,
            Compatible(|s| implicit(s) && s.trails == Default::default()),
        );
    }
    if legacy(current)
        && (next.trails.defaults != Default::default() || next.trails.playback.is_some())
    {
        keep(BEFORE_TEMPO, Compatible(legacy));
    }
    if implicit(current) && !implicit(next) {
        keep(BEFORE_LOADOUTS, Compatible(implicit));
    }
    if current.skills.chapter_battles.is_empty() && !next.skills.chapter_battles.is_empty() {
        keep(BEFORE_CHAPTER_BATTLES, Exact);
    }
    if current.inventory.first_part().is_none() && next.inventory.first_part().is_some() {
        keep(BEFORE_COLLECTIONS, Exact);
    }
    plan
}
