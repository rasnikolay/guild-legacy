//! Родитель сохраняет предложение перед показом и выдаёт непустой `prefix`
//! для текущего сеанса, показа и ревизии. При повторном открытии нужен новый
//! префикс. Ответ передают целиком, с актуальным префиксом родителя.
//! Результат `choose` родитель сохраняет до перехода к следующему экрану.

use guild_systems::journey::{Choice, Fork, Journey, Offer};
use serde_json::{Value, json};
use std::num::NonZeroU32;

const STALE: &str = "Выбор устарел. Откройте предложение ещё раз.";

/// Данные для present в исходном порядке. Пустой словарь означает отсутствие выбора.
pub fn view(journey: &Journey, prefix: &str) -> Result<Value, String> {
    let Some(offer) = journey.pending() else {
        return Ok(json!({}));
    };
    let key = offer_key(journey, prefix)?;
    let previous = journey
        .snapshot()
        .stops
        .iter()
        .rev()
        .find_map(|stop| stop.choice);
    let context = match previous {
        Some(Choice::Path(_, id)) => format!("Выбран путь «{}».", path_title(id)),
        Some(Choice::Effect(id)) => format!("Действует усиление «{}».", effect_title(id)),
        None => String::new(),
    };

    let (kind, options) = match offer {
        Offer::Paths(fork, paths) => {
            let summary = match fork {
                Fork::First => "Первая развилка",
                Fork::Second => "Вторая развилка",
            };
            let options = paths.map(|id| json!({
                "token": option_token(&key, id),
                "title": path_title(id),
                "summary": summary,
                "consequence": "После подтверждения сменить направление на этой развилке нельзя.",
            }));
            ("paths", Value::Array(options.into()))
        }
        Offer::Effects(effects) => {
            let options = effects.map(|effect| {
                json!({
                    "token": option_token(&key, effect.id),
                    "title": effect_title(effect.id),
                    "summary": format!("Изменение {:+}", effect.magnitude),
                    "duration": "До конца вылазки",
                    "consequence": "Действовать будет только выбранное усиление.",
                })
            });
            ("effects", Value::Array(options.into()))
        }
    };
    Ok(json!({"kind": kind, "previous": context, "options": options}))
}

/// Сверяем ответ с текущими вариантами. Из строки клиента данные не извлекаем.
pub fn choose(journey: &mut Journey, prefix: &str, token: &str) -> Result<(), String> {
    let offer = journey.pending().ok_or(STALE)?;
    let key = offer_key(journey, prefix)?;
    let matches = |id| option_token(&key, id) == token;
    let choice = match offer {
        Offer::Paths(fork, paths) => paths
            .into_iter()
            .find(|&id| matches(id))
            .map(|id| Choice::Path(fork, id)),
        Offer::Effects(effects) => effects
            .into_iter()
            .find(|effect| matches(effect.id))
            .map(|effect| Choice::Effect(effect.id)),
    }
    .ok_or(STALE)?;
    journey
        .choose(journey.snapshot().attempt, choice)
        .map_err(|_| STALE.to_owned())
}

// В снимке не более трёх остановок. После маркера :path: идут только
// фиксированные метки и целые числа, включая параметры всех вариантов.
fn offer_key(journey: &Journey, prefix: &str) -> Result<String, String> {
    if prefix.trim().is_empty() || prefix.contains(char::is_control) {
        return Err(STALE.to_owned());
    }
    let state = journey.snapshot();
    let mut key = format!("{prefix}:path:{}", state.attempt);
    for stop in &state.stops {
        match stop.offer {
            Offer::Paths(fork, [a, b]) => {
                let at = match fork {
                    Fork::First => 1,
                    Fork::Second => 2,
                };
                key.push_str(&format!(":p{at}:{a}:{b}"));
            }
            Offer::Effects(effects) => {
                key.push_str(":e");
                for effect in effects {
                    key.push_str(&format!(":{}:{}", effect.id, effect.magnitude));
                }
            }
        }
        if let Some(Choice::Path(_, id) | Choice::Effect(id)) = stop.choice {
            key.push_str(&format!(":c:{id}"));
        }
    }
    Ok(key)
}

fn option_token(key: &str, id: NonZeroU32) -> String {
    format!("{key}:pick:{id}")
}

// Учебные подписи привязаны к номеру из предложения, а не к позиции карточки.
fn path_title(id: NonZeroU32) -> String {
    match id.get() {
        1 => "Прямой".into(),
        2 => "Обходной".into(),
        _ => format!("Путь №{id}"),
    }
}

fn effect_title(id: NonZeroU32) -> String {
    match id.get() {
        1 => "Атака".into(),
        2 => "Защита".into(),
        3 => "Здоровье".into(),
        4 => "Скорость".into(),
        5 => "Выносливость".into(),
        6 => "Восстановление".into(),
        _ => format!("Усиление №{id}"),
    }
}

#[cfg(test)]
mod tests;
