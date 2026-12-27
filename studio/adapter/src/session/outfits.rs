//! Наборы используют обычный экран снаряжения и его срок действия ключей.
use super::{Page, STALE, Session};
use crate::names::title;
use guild_systems::{
    campaign::{Command, State},
    loadouts::{Loadout, Plan, Preset},
};
use serde_json::{Value, json};

fn skills(set: &Loadout) -> String {
    use guild_systems::loadouts::skills::{Branch, Passive, Secondary};
    let mut names = vec!["Мощный удар"];
    if let Some(value) = set.selection.secondary {
        names.push(match value {
            Secondary::Sweep => "Размах",
            Secondary::BraceHit => "Защитный удар",
        });
    }
    if let Some(value) = set.selection.passive {
        names.push(match value {
            Passive::Momentum => "Напор",
            Passive::Vigor => "Стойкость",
        });
    }
    if let Some(value) = set.selection.branch {
        names.push(match value {
            Branch::Assault => "Натиск",
            Branch::Defense => "Оборона",
        });
    }
    if set.slots == [None; 4] {
        String::new()
    } else {
        names.join(" · ")
    }
}

const PRESETS: [Preset; 2] = [Preset::First, Preset::Second];

fn items(state: &State, set: &Loadout) -> [String; 4] {
    set.slots.map(|slot| match slot {
        None => "—".into(),
        Some(id) => match state.inventory.item(id) {
            Some(item) => format!("{} +{} №{}", title(item), item.level(), id.get()),
            None => format!("Утрачено №{}", id.get()),
        },
    })
}

impl Session {
    pub(super) fn add_outfits(&self, view: &mut Value) -> Result<(), String> {
        let state = &self.state;
        let sets = state
            .loadouts
            .iter()
            .find(|sets| sets.owner() == self.selected_hero)
            .ok_or(STALE)?;
        let rows = PRESETS.map(|preset| {
            let set = sets.get(preset);
            let key = |save: bool| {
                let name = save.then_some(set.name.as_str());
                match Plan::new(state, self.selected_hero, preset, name) {
                    Ok(_) => {
                        let action = if save { "save" } else { "apply" };
                        (format!("{}:{action}:{}", self.prefix, preset as usize), "")
                    }
                    Err(reason) => (String::new(), reason),
                }
            };
            let (save_key, save_reason) = key(true);
            let (apply_key, reason) = key(false);
            json!({"name":set.name,"save_key":save_key,"apply_key":apply_key,
                "save_reason":save_reason,"reason":reason,"items":items(state,set),"skills":skills(set)})
        });
        view["loadouts"] = Value::Array(rows.into());
        Ok(())
    }

    pub(super) fn loadout_preview(
        &mut self,
        key: String,
        name: Option<String>,
    ) -> Result<Value, String> {
        if self.page != Page::Gear {
            return Err(STALE.into());
        }
        self.outfit_offer = None;
        let preset = match (self.suffix(&key)?, name.is_some()) {
            ("save:0", true) | ("apply:0", false) => Preset::First,
            ("save:1", true) | ("apply:1", false) => Preset::Second,
            _ => return Err(STALE.into()),
        };
        let plan = Plan::new(&self.state, self.selected_hero, preset, name.as_deref())?;
        let mut reply = self.stock(None, "")?;
        let token = format!("{}:outfit", self.prefix);
        reply["view"]["loadout_offer"] = json!({
            "key":token,"name":plan.after().name,"save":plan.saving(),
            "before_skills":skills(plan.before()),"after_skills":skills(plan.after()),
            "before":items(&self.state,plan.before()),"after":items(&self.state,plan.after())
        });
        self.outfit_offer = Some((token, plan));
        Ok(reply)
    }

    pub(super) fn confirm_loadout(&mut self, key: String) -> Result<Value, String> {
        if self.page != Page::Gear
            || self
                .outfit_offer
                .as_ref()
                .is_none_or(|(issued, _)| *issued != key)
        {
            return Err(STALE.into());
        }
        let (_, plan) = self.outfit_offer.take().ok_or(STALE)?;
        let saving = plan.saving();
        let changed = self.commit(Command::Loadout(Box::new(plan)))?;
        let message = match (changed, saving) {
            (false, _) => "Без изменений.",
            (true, true) => "Набор сохранён.",
            (true, false) => "Набор надет.",
        };
        self.stock(None, message)
    }
}
