//! Только подсказки после успешного подтверждения. Новые ключи берутся
//! на открытой странице героя, кузницы или снаряжения.
use super::{Action, HeroId, Research, State, Value, json, specialties};
use guild_systems::loadouts::{Plan, Preset};

fn saves(s: &State, hero: HeroId) -> Vec<Value> {
    let Some(sets) = s.loadouts.iter().find(|p| p.owner() == hero) else {
        return vec![];
    };
    let row_for = |preset| {
        let set = sets.get(preset);
        let mut row = json!({"preset":preset as usize,"name":set.name,"available":false,"same_items":false,
            "before":crate::company::set_items(&s.inventory,set),"after":[],
            "before_skills":crate::company::set_skills(set),"after_skills":"","reason":""});
        match Plan::new(s, hero, preset, Some(&set.name)) {
            Err(reason) => row["reason"] = json!(reason),
            Ok(plan) => {
                row["after"] = json!(crate::company::set_items(&s.inventory, plan.after()));
                row["same_items"] = json!(plan.before().slots == plan.after().slots);
                row["after_skills"] = json!(crate::company::set_skills(plan.after()));
                if plan.before() == plan.after() {
                    row["reason"] = json!("Набор уже совпадает с текущим выбором.");
                } else {
                    row["available"] = json!(true);
                }
            }
        }
        row
    };
    [Preset::First, Preset::Second].map(row_for).into()
}

fn preset_actions(s: &State, hero: HeroId, node: Research, view: &Value) -> Vec<Value> {
    let modes;
    let (kind, rows, ids): (_, _, &[&str]) = match node {
        Research::PairStudy => ("pair", &view["pairs"], &["guard", "tempo"]),
        Research::Rescue | Research::Finish | Research::Joint => {
            modes = specialties::view(s, hero, "").unwrap_or(Value::Null);
            let choices: &[&str] = match node {
                Research::Rescue => &["rescue", "rally"],
                Research::Finish => &["finish", "relay"],
                _ => &["rally", "relay"],
            };
            ("specialization", &modes, choices)
        }
        _ => return vec![],
    };
    let mut result = Vec::new();
    for row in rows.as_array().into_iter().flatten() {
        for choice in row["choices"].as_array().into_iter().flatten() {
            if choice["reason"] == ""
                && choice["selected"] == false
                && choice["id"].as_str().is_some_and(|id| ids.contains(&id))
            {
                result.push(json!({"kind":kind,"preset":row["preset"],"id":choice["id"],"title":choice["title"]}));
            }
        }
    }
    result
}

pub(super) fn view(s: &State, hero: HeroId, action: Action, page: &Value) -> Value {
    let mut result = json!({"hero_id":hero.get().to_string(),"research_id":"","action_ids":[],"preset_actions":[],"saves":[],"reason":""});
    if let Some(node) = action.research() {
        result["research_id"] = json!(node.id());
        let actions = page["skills"]["actions"]
            .as_array()
            .into_iter()
            .flatten()
            .filter(|row| {
                row["category"] != "guild"
                    && row["available"] == true
                    && row["selected"] == false
                    && row["key"].as_str().is_some_and(|k| !k.is_empty())
                    && row["all_of"]
                        .as_array()
                        .is_some_and(|req| req.iter().any(|id| id == node.id()))
            })
            .map(|r| r["id"].clone())
            .collect::<Vec<_>>();
        let presets = preset_actions(s, hero, node, page);
        if actions.is_empty() && presets.is_empty() {
            result["reason"] = json!(
                "Для этого героя пока нет доступных новых действий. Проверьте личные условия и снаряжение."
            );
        }
        result["action_ids"] = Value::Array(actions);
        result["preset_actions"] = Value::Array(presets);
    } else if matches!(action, Action::ChoosePair(..) | Action::Specialize(..)) {
        return Value::Null;
    } else {
        let rows = saves(s, hero);
        if !rows.iter().any(|r| r["available"] == true) {
            result["reason"] = json!("Нет доступных изменений наборов.");
        }
        result["saves"] = Value::Array(rows);
    }
    result
}

#[cfg(test)]
mod tests;
