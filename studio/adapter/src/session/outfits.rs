//! Наборы используют обычный экран снаряжения и его срок действия ключей.
pub(super) mod reference;
use super::{Page, STALE, Session};
use crate::company::{set_items, set_skills};
use guild_systems::{
    campaign::Command,
    loadouts::{Plan, Preset},
};
use serde_json::{Value, json};

const PRESETS: [Preset; 2] = [Preset::First, Preset::Second];

impl Session {
    pub(super) fn add_outfits(&self, view: &mut Value) -> Result<(), String> {
        let state = &self.state;
        let sets = state
            .loadouts
            .iter()
            .find(|sets| sets.owner() == self.selected_hero)
            .ok_or(STALE)?;
        view["pairs_enabled"] = json!(crate::company::pairs::ENABLED);
        let rows = PRESETS.map(|preset| {
            let set = sets.get(preset);
            let specialization=crate::company::specialties::title(sets,preset);
            // В развитии наборы нужны только для сравнения. Ключи смены
            // и сохранения действуют исключительно на странице снаряжения.
            if self.page == Page::Progress {
                let targets=crate::company::targets::choices(state,&self.prefix,self.selected_hero,preset);
                return json!({"targets":targets,"specialization":specialization,"pair":crate::company::pairs::id(sets.pair(preset)),"reserve":crate::company::options::reserve_id(set.reserve),"reaction":crate::company::options::reaction_id(set.reaction),"name":set.name,"items":set_items(&state.inventory,set),
                    "skills":set_skills(set)});
            }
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
            json!({"name":set.name,"specialization":specialization,"pair":crate::company::pairs::id(sets.pair(preset)),"reserve":crate::company::options::reserve_id(set.reserve),"reaction":crate::company::options::reaction_id(set.reaction),"save_key":save_key,"apply_key":apply_key,
                "replacements":reference::rows(state,&self.prefix,self.selected_hero,preset,set),
                "save_reason":save_reason,"reason":reason,"items":set_items(&state.inventory,set),"skills":set_skills(set)})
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
        let suffix = self.suffix(&key)?;
        let replacement = suffix.starts_with("reference:") && name.is_none();
        let plan = if replacement {
            reference::preview(&self.state, &self.prefix, self.selected_hero, &key)?
        } else {
            let preset = match (suffix, name.is_some()) {
                ("save:0", true) | ("apply:0", false) => Preset::First,
                ("save:1", true) | ("apply:1", false) => Preset::Second,
                _ => return Err(STALE.into()),
            };
            Plan::new(&self.state, self.selected_hero, preset, name.as_deref())?
        };
        let mut reply = self.stock(None, "")?;
        let token = if replacement {
            format!("{}:replace", self.prefix)
        } else {
            format!("{}:outfit", self.prefix)
        };
        reply["view"]["loadout_offer"] = loadout_offer(&self.state, &plan, &token, replacement)?;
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
        if self.suffix(&key)? == "replace" {
            reference::recheck(&self.state, self.selected_hero, &plan)?;
        }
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

fn loadout_offer(
    state: &guild_systems::campaign::State,
    plan: &Plan,
    token: &str,
    replacement: bool,
) -> Result<Value, String> {
    let mut offer = json!({
        "key":token,"replacement":replacement,"name":plan.after().name,"save":plan.saving(),
        "impact":crate::company::impact::loadout(state,plan)?,
        "before_skills":set_skills(plan.before()),"after_skills":set_skills(plan.after()),
        "before":set_items(&state.inventory,plan.before()),"after":set_items(&state.inventory,plan.after())
    });
    if !plan.saving() {
        let (hero, _) = plan.destination();
        let mut next = state.clone();
        plan.apply(&mut next)?;
        offer["role_before"] = crate::company::identity::role(state, hero);
        offer["role_after"] = crate::company::identity::role(&next, hero);
    }
    Ok(offer)
}

#[cfg(test)]
mod role_tests {
    use super::*;
    use guild_systems::{
        campaign::{FOUNDER, State},
        loadouts::Loadout,
        skills::Secondary,
    };

    fn trained() -> State {
        let mut s = State::new(std::num::NonZeroU128::MIN, "test", "Г", "А").unwrap();
        s.skills.training = true;
        for (preset, name, skill) in [
            (Preset::First, "А", Secondary::Sweep),
            (Preset::Second, "Б", Secondary::BraceHit),
        ] {
            let mut set = Loadout::capture(name, s.inventory.equipped(FOUNDER).unwrap());
            set.selection.secondary = Some(skill);
            s.loadouts[0].save(preset, set, &s.inventory).unwrap();
        }
        s.loadouts[0].activate(Preset::First);
        s
    }

    #[test]
    fn примерка_должна_совпасть_с_применением_в_обе_стороны() {
        let mut s = trained();
        let initial = s.clone();
        for (preset, before, after) in [
            (Preset::Second, "sweeper", "defender"),
            (Preset::First, "defender", "sweeper"),
        ] {
            let plan = Plan::new(&s, FOUNDER, preset, None).unwrap();
            let original = s.clone();
            let offer = loadout_offer(&s, &plan, "test", false).unwrap();
            assert_eq!(s, original);
            assert_eq!(offer["role_before"]["id"], before);
            assert_eq!(offer["role_after"]["id"], after);
            assert_eq!(offer["before"], offer["after"]);
            assert_ne!(offer["before_skills"], offer["after_skills"]);
            s = s
                .apply(s.revision, Command::Loadout(Box::new(plan.clone())))
                .unwrap()
                .unwrap();
            assert_eq!(
                offer["role_after"],
                crate::company::identity::role(&s, FOUNDER)
            );
            assert_eq!(s.inventory, initial.inventory);
            assert_eq!(s.skills, initial.skills);
            assert_eq!(s.treasury, initial.treasury);
            assert!(loadout_offer(&s, &plan, "old", false).is_err());
        }
    }

    #[test]
    fn запись_не_должна_предлагать_смену_роли() {
        let mut s = trained();
        let plan = Plan::new(&s, FOUNDER, Preset::Second, Some("В")).unwrap();
        let offer = loadout_offer(&s, &plan, "test", false).unwrap();
        assert_eq!(offer["save"], true);
        assert!(offer.get("role_before").is_none() && offer.get("role_after").is_none());
        let current = crate::company::identity::role(&s, FOUNDER);
        assert!(plan.apply(&mut s).unwrap());
        assert_eq!(current, crate::company::identity::role(&s, FOUNDER));
        assert_eq!(s.loadouts[0].get(Preset::Second).name, "В");
    }

    #[test]
    fn занятость_должна_отменить_примерку() {
        let s = trained();
        let plan = Plan::new(&s, FOUNDER, Preset::Second, None).unwrap();
        let busy = s.apply(s.revision, Command::Begin).unwrap().unwrap();
        assert!(Plan::new(&busy, FOUNDER, Preset::Second, None).is_err());
        assert!(loadout_offer(&busy, &plan, "old", false).is_err());
    }
}
