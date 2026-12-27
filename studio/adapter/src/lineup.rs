//! Сеанс задаёт новый префикс при открытии и отзывает его при закрытии экрана.
use guild_systems::{
    formation::{Actor, Change, FormationError, Selection, Slots},
    ids::HeroId,
    party_state::{Error, PartyState, Snapshot},
    roster::{Busy, PARTY_LIMIT},
};
use serde_json::{Value, json};

const STALE: &str = "Состав изменился. Откройте строй заново.";

fn key(data: &Snapshot, prefix: &str, hero: HeroId) -> String {
    format!(
        "lineup:{prefix}:{}:{}:{}:{}",
        data.campaign,
        data.version.generation,
        data.version.revision,
        hero.get()
    )
}

fn available(data: &Snapshot, prefix: &str) -> Result<Vec<HeroId>, &'static str> {
    if prefix.trim().is_empty() || prefix.contains(char::is_control) {
        return Err(STALE);
    }
    // Экран не может показать больше двух участников. Не разрешаем менять
    // строй по неполному списку, даже если запрос пришёл в обход экрана.
    if data.roster.heroes().len() > PARTY_LIMIT {
        return Err("Список участников не помещается на экране строя.");
    }
    data.roster
        .available(&data.inventory, Busy::default())
        .map_err(|_| STALE)
}

fn lock_reason(data: &Snapshot) -> Option<&'static str> {
    if data.assignments.active.is_some() {
        Some("Изменить строй можно после завершения похода.")
    } else if data.version.revision == u64::MAX {
        Some("Сохранить новый строй больше нельзя.")
    } else {
        None
    }
}

pub fn view(party: &PartyState, prefix: &str) -> Value {
    let data = party.snapshot();
    let heroes = match available(data, prefix) {
        Ok(heroes) => heroes,
        Err(reason) => {
            return json!({
                "available": [], "slots": [null, null, null, null, null],
                "limit": PARTY_LIMIT, "locked": true, "reason": reason,
            });
        }
    };
    let members: Vec<_> = heroes
        .into_iter()
        .map(|id| {
            let role = if id == data.roster.founder() {
                "Основатель"
            } else {
                "Спутник"
            };
            json!({"key": key(data, prefix, id), "role": role})
        })
        .collect();
    let slots = data
        .formation
        .slots()
        .map(|slot| slot.map(|id| key(data, prefix, id)));
    let reason = lock_reason(data);
    json!({
        "available": members, "slots": slots, "limit": PARTY_LIMIT,
        "locked": reason.is_some(), "reason": reason.unwrap_or_default(),
    })
}

pub fn apply(party: &mut PartyState, prefix: &str, keys: &[Option<String>]) -> Result<(), String> {
    let data = party.snapshot();
    if let Some(reason) = lock_reason(data) {
        return Err(reason.into());
    }
    let mut proposed = Slots::default();
    if keys.len() != proposed.len() {
        return Err("В строю должно быть ровно пять мест.".into());
    }
    let heroes = available(data, prefix)?;
    for (slot, input) in proposed.iter_mut().zip(keys) {
        if let Some(input) = input {
            let id = heroes
                .iter()
                .copied()
                .find(|&id| key(data, prefix, id) == *input)
                .ok_or(STALE)?;
            *slot = Some(id);
        }
    }
    // У каждого принятого ключа та же ревизия. Любая смена мест её увеличивает.
    let selection = Selection {
        actor: Actor::Player,
        expected: data.formation.slots(),
        proposed,
    };
    match party.select(data.version, selection) {
        Ok(Change::Changed) => Ok(()),
        Ok(Change::Unchanged) => Err("Строй не изменился.".into()),
        Err(Error::Formation(FormationError::InvalidSize)) => {
            Err("Выберите одного или двух участников.".into())
        }
        Err(Error::Formation(FormationError::Duplicate(_))) => {
            Err("Один участник не может занять два места.".into())
        }
        Err(_) => Err(STALE.into()),
    }
}

#[cfg(test)]
mod tests;
