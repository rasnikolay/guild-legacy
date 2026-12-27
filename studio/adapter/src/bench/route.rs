//! Один учебный маршрут. Номера вариантов и величины условны.
use crate::route_memory::{self, Owner};
use guild_systems::journey::{Effect, Fork, Journey, Offer, Route};
use serde_json::{Value, json};
use std::num::{NonZeroU32, NonZeroU64, NonZeroU128};

const OWNER: Owner = Owner {
    campaign: NonZeroU128::MIN,
    attempt: NonZeroU64::MIN,
    route: Route::Branching,
};
const PATHS: [NonZeroU32; 2] = [NonZeroU32::MIN, NonZeroU32::new(2).unwrap()];

pub struct Demo {
    bytes: Vec<u8>,
    shown: Option<String>,
}

impl Demo {
    pub fn new() -> Result<Self, String> {
        let journey = Journey::start(OWNER.attempt, OWNER.route);
        Ok(Self {
            bytes: advance(journey)?,
            shown: None,
        })
    }

    pub fn view(&mut self, prefix: &str) -> Result<Value, String> {
        let mut page = route_memory::view(OWNER, &self.bytes, prefix)?;
        if page == json!({}) {
            return Ok(json!({
                "_done": true,
                "_status": "Маршрут завершён. Временное усиление больше не действует."
            }));
        }
        page["_status"] = json!("Учебный маршрут. От первого выбора зависит набор усилений.");
        self.shown = Some(prefix.to_owned());
        Ok(page)
    }

    pub fn apply(&mut self, prefix: &str, action: &Value) -> Result<(), String> {
        if self.shown.as_deref() != Some(prefix) {
            return Err("Выбор устарел. Откройте предложение ещё раз.".into());
        }
        let key = action
            .as_object()
            .filter(|fields| fields.len() == 1)
            .and_then(|fields| fields.get("key"))
            .and_then(Value::as_str)
            .ok_or("Выберите один из предложенных вариантов.")?;
        let answered = route_memory::choose(OWNER, &self.bytes, prefix, key)?;
        self.bytes = advance(route_memory::decode(OWNER, &answered)?)?;
        self.shown = None;
        Ok(())
    }
}

// Открываем предложение ровно один раз, до первого показа. При повторном
// показе route_memory читает из снимка и порядок, и параметры вариантов.
fn advance(mut journey: Journey) -> Result<Vec<u8>, String> {
    let next = match journey.path(Fork::First) {
        None => Some(Offer::Paths(Fork::First, PATHS)),
        Some(first) if journey.effect().is_none() => {
            let options = if first == PATHS[0] {
                [(1, 5), (2, 5), (3, 10)]
            } else {
                [(4, 10), (5, 15), (6, 5)]
            };
            Some(Offer::Effects(options.map(|(id, magnitude)| Effect {
                id: NonZeroU32::new(id).unwrap(),
                magnitude,
            })))
        }
        Some(_) if journey.path(Fork::Second).is_none() => Some(Offer::Paths(Fork::Second, PATHS)),
        Some(_) => None,
    };
    match next {
        Some(offer) => journey.open(OWNER.attempt, offer),
        None => journey.finish(OWNER.attempt),
    }
    .map_err(|_| "Не удалось продолжить маршрут.")?;

    let bytes = route_memory::encode(OWNER, &journey)?;
    if route_memory::decode(OWNER, &bytes)? != journey {
        return Err("Не удалось восстановить маршрут без изменений.".into());
    }
    Ok(bytes)
}

#[cfg(test)]
mod tests;
