//! Два независимых локальных боя. В выдаче один полный снимок на сторону,
//! затем изменения и события именно этого шага, включая пустой список.
use super::*;

const LAST: u64 = 87;
const INCOMPATIBLE: &str = "Для сравнения нужен один зал и одинаковый строй.";

impl Plan {
    pub(crate) fn comparison_clip(&self, other: &Plan) -> Result<Value, String> {
        if self.scenario.is_none()
            || self.scenario != other.scenario
            || self.order.is_some()
            || other.order.is_some()
            || self.room != other.room
            || self.route != other.route
            || self.rules_version != other.rules_version
            || self.first_slot.is_none()
            || self.first_slot != other.first_slot
            || self.build.is_none()
            || self.build.map(|b| b.hero_id) != other.build.map(|b| b.hero_id)
            || !self
                .allies
                .iter()
                .map(|a| (a.slot, a.build.hero_id))
                .eq(other.allies.iter().map(|a| (a.slot, a.build.hero_id)))
        {
            return Err(INCOMPATIBLE.into());
        }
        let mut right = other.clone();
        right.seed = self.seed;
        let mut clip = json!({"room": self.room});
        clip["left"] = frames(self)?;
        clip["right"] = frames(&right)?;
        Ok(clip)
    }
}

fn frames(plan: &Plan) -> Result<Value, String> {
    let mut battle = plan.start()?;
    let mut previous = battle.pulse(0)?;
    let mut result = vec![previous.clone()];
    while battle.tick() < LAST && battle.result().is_none() {
        let current = battle.pulse(1)?;
        let mut delta = changes(&previous, &current, &["tick", "finished", "events"])?;
        for (key, id) in [("heroes", "actor_id"), ("targets", "id")] {
            if delta.get(key).is_none() {
                continue;
            }
            let before = previous[key].as_array().ok_or(INCOMPATIBLE)?;
            let after = current[key].as_array().ok_or(INCOMPATIBLE)?;
            if before.len() != after.len() {
                return Err(INCOMPATIBLE.into());
            }
            let mut rows = Vec::with_capacity(after.len());
            for (a, b) in before.iter().zip(after) {
                if a[id].is_null() || a[id] != b[id] {
                    return Err(INCOMPATIBLE.into());
                }
                rows.push(changes(a, b, &[id])?);
            }
            delta[key] = Value::Array(rows);
        }
        result.push(delta);
        previous = current;
    }
    Ok(Value::Array(result))
}

// Пропуск сохраняет поле, null удаляет исчезнувшее. Вложенные значения
// заменяются целиком, кроме упорядоченных рядов участников и целей.
fn changes(before: &Value, after: &Value, keep: &[&str]) -> Result<Value, String> {
    let mut delta = serde_json::Map::new();
    for (key, value) in after.as_object().ok_or(INCOMPATIBLE)? {
        if matches!(key.as_str(), "heroes" | "targets") && before.get(key) != Some(value) {
            delta.insert(key.clone(), Value::Null);
            continue;
        }
        if keep.contains(&key.as_str()) || before.get(key) != Some(value) {
            delta.insert(key.clone(), value.clone());
        }
    }
    for key in before.as_object().ok_or(INCOMPATIBLE)?.keys() {
        if after.get(key).is_none() {
            delta.insert(key.clone(), Value::Null);
        }
    }
    Ok(Value::Object(delta))
}
