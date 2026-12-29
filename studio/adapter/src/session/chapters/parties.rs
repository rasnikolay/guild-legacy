//! Перед стартом игрок видит все места и последствия отзыва. Ключ
//! главы привязывает подтверждение к одному составу и одной ревизии.
use super::{FOUNDER, HeroId, INVALID, STALE, Slots, State, Value, json};
use crate::company::identity;
use guild_systems::{campaign::recall::ChapterRecall, roster::Roster};
use std::collections::BTreeSet;

pub(super) fn names(roster: &Roster, slots: Slots) -> String {
    slots
        .iter()
        .flatten()
        .filter_map(|&id| roster.hero(id).ok())
        .map(identity::name)
        .collect::<Vec<_>>()
        .join(", ")
}

fn assignment(s: &State, roster: &Roster, id: HeroId) -> (String, String) {
    if let Some(farm) = s
        .trails
        .chapters
        .farms
        .iter()
        .find(|f| f.slots.contains(&Some(id)))
    {
        let stage = super::farms::label(farm.stage);
        let team = names(roster, farm.slots);
        return (
            format!("Фарм · {stage}"),
            format!(
                "Фарм на {stage} остановится. Вернутся все участники отряда ({team}). Добыча останется у гильдии."
            ),
        );
    }
    match s.chapter_recall(id) {
        Some(ChapterRecall::Guard { index }) => {
            let place = s.land_views(s.trails.lands.through)[index].name;
            let name = roster.hero(id).map(identity::name).unwrap_or_default();
            (
                format!("Караул · {place}"),
                format!("{name} покинет караул. Добыча на участке «{place}» остановится."),
            )
        }
        Some(ChapterRecall::Expedition { slots, bonus, .. }) => {
            let team = names(roster, slots);
            let activity = if bonus {
                "Дополнительный бой"
            } else {
                "Вылазка"
            };
            (
                activity.to_owned(),
                format!(
                    "{activity} завершится. Весь отряд ({team}) вернётся без награды за текущий бой."
                ),
            )
        }
        None => Default::default(),
    }
}

pub(super) fn heroes(s: &State) -> Result<Value, String> {
    let roster = s.roster()?;
    Ok(Value::Array(
        roster
            .heroes()
            .iter()
            .map(|h| {
                let (busy, warning) = assignment(s, &roster, h.id);
                let role = identity::role(s, h.id);
                json!({"id":h.id.get(),"name":identity::name(h),"level":h.progress.level(),
          "role":role["title"].as_str().unwrap_or(if h.id==FOUNDER {"Основатель"} else {"Спутник"}),
          "busy":busy,"warning":warning})
            })
            .collect(),
    ))
}

pub(super) fn prepare(
    s: &mut State,
    ids: [u64; 5],
    confirmed: bool,
    at_ms: u64,
) -> Result<Slots, String> {
    let slots = ids.map(HeroId::new);
    let heroes: Vec<_> = slots.iter().flatten().copied().collect();
    let roster = s.roster()?;
    if heroes.is_empty()
        || heroes
            .iter()
            .enumerate()
            .any(|(i, id)| heroes[..i].contains(id) || roster.hero(*id).is_err())
    {
        return Err(INVALID.into());
    }
    let busy = s.locks()?.busy().heroes.to_vec();
    let needs_recall = heroes.iter().any(|id| busy.contains(id));
    if needs_recall != confirmed {
        return Err(if needs_recall {
            "Подтвердите отзыв занятых героев."
        } else {
            STALE
        }
        .into());
    }
    if confirmed {
        super::farms::check_recall(s, &heroes, at_ms)?;
        let bonuses = heroes
            .iter()
            .filter_map(|&hero| match s.chapter_recall(hero) {
                Some(ChapterRecall::Expedition {
                    attempt,
                    bonus: true,
                    ..
                }) => Some(attempt),
                _ => None,
            })
            .collect::<BTreeSet<_>>();
        s.trails
            .chapters
            .farms
            .retain(|f| !f.slots.iter().flatten().any(|id| heroes.contains(id)));
        for attempt in bonuses {
            super::super::orders::finish_bonus(s, attempt, false)?;
        }
        s.recall_for_chapter(&heroes, at_ms / 1000)?;
    }
    Ok(slots)
}
