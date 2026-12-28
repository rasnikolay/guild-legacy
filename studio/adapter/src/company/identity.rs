//! Боевой класс описывает текущий выбор приёма для следующего похода.
//! Имя и положение в гильдии на него не влияют.
use guild_systems::{
    campaign::{FOUNDER, State},
    ids::HeroId,
    skills::Secondary,
};
use serde_json::{Value, json};

pub fn role(s: &State, hero: HeroId) -> Value {
    let Some(sets) = s.loadouts.iter().find(|sets| sets.owner() == hero) else {
        return Value::Null;
    };
    let (id, title, effect) = match sets.selection().secondary {
        None => (
            "swordsman",
            "Мечник",
            "Бьёт клинком и наносит мощный удар по одной цели.",
        ),
        Some(Secondary::Sweep) => (
            "sweeper",
            "Рубака",
            "Размах задевает второго противника, пока в строю врага есть двое.",
        ),
        Some(Secondary::BraceHit) => (
            "defender",
            "Защитник",
            "Защитный удар ослабляет ответный удар врага.",
        ),
        Some(Secondary::Cover) => (
            "guard",
            "Страж",
            "Прикрывает союзника или себя от следующих попаданий.",
        ),
        Some(Secondary::Sunder) => (
            "breaker",
            "Пробойник",
            "Пробой снимает дополнительную прочность щита.",
        ),
        Some(Secondary::Mend) => (
            "healer",
            "Лекарь",
            "Вместо удара лечит раненого союзника или себя.",
        ),
    };
    let active = sets
        .effective(s)
        .ok()
        .flatten()
        .map(|mode| super::specialties::labels(Some(mode)).1)
        .unwrap_or_default();
    json!({"id":id,"title":title,"effect":effect,"active_specialty":active,
        "guild_role":if hero == FOUNDER {"Основатель"} else {"Участник гильдии"}})
}
