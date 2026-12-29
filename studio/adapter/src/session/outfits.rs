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
            let mut row = crate::company::comparison::set_row(state, sets, preset);
            row["item_ids"] = json!(set.slots.map(|slot| slot.map(|id| id.get().to_string())));
            row["specialization"] = json!(crate::company::specialties::title(sets, preset));
            row["pair"] = json!(crate::company::pairs::id(sets.pair(preset)));
            row["reserve"] = json!(crate::company::options::reserve_id(set.reserve));
            row["reaction"] = json!(crate::company::options::reaction_id(set.reaction));
            // Ключи смены и сохранения действуют только на странице снаряжения.
            if self.page == Page::Progress {
                row["targets"] = Value::Array(crate::company::targets::choices(
                    state,
                    &self.prefix,
                    self.selected_hero,
                    preset,
                ));
                return row;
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
            row["save_key"] = save_key.into();
            row["apply_key"] = apply_key.into();
            row["save_reason"] = save_reason.into();
            row["reason"] = reason.into();
            // Даже при одинаковых приёмах активная связка может принадлежать
            // другому набору. Из итога тогда оставляем полное сравнение.
            if self.find_retry.is_some() {
                row["mode_change"] = json!(sets.mode_change(preset));
            }
            row["replacements"] =
                reference::rows(state, &self.prefix, self.selected_hero, preset, set);
            row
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
        let (hero, preset) = plan.destination();
        let mut next = state.clone();
        plan.apply(&mut next)?;
        offer["preset"] = json!(preset as usize);
        crate::company::pairs::attach_change(state, &next, hero, &mut offer)?;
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

    #[test]
    fn находка_должна_перенести_защиту_только_после_проверки() {
        let mut s = State::new(std::num::NonZeroU128::MIN, "test", "Г", "А").unwrap();
        let step = |s: &State, cmd| s.apply(s.revision, cmd).unwrap().unwrap();
        s = step(&s, Command::Begin);
        for _ in 0..3 {
            s = step(
                &s,
                Command::Finish {
                    point: s.active.unwrap(),
                    won: true,
                    steps: 30,
                },
            );
        }
        let item = s.last.unwrap().reward.unwrap().id;
        s = step(&s, Command::Equip(item));
        let before = s.clone();
        let rows = |p| reference::rows(&s, "gear", FOUNDER, p, s.loadouts[0].get(p));
        assert_eq!(rows(Preset::Second), json!([]));
        let first = rows(Preset::First);
        let link = &first[0];
        assert_eq!(link["item_id"], "1");
        assert_eq!(link["new_id"], item.get().to_string());
        assert!(!s.loadouts[0].mode_change(Preset::First));
        let key = link["key"].as_str().unwrap();
        assert!(reference::preview(&s, "refreshed", FOUNDER, key).is_err());
        let plan = reference::preview(&s, "gear", FOUNDER, key).unwrap();
        let offer = loadout_offer(&s, &plan, "token", true).unwrap();
        let impact = &offer["impact"];
        assert_eq!(impact["hero_id"], "1");
        assert_eq!(impact["preset"], "first");
        assert_eq!(offer["before_skills"], offer["after_skills"]);
        let items = impact["items"].as_array().unwrap();
        assert_eq!(items.len(), 2);
        for (index, entry) in items.iter().enumerate() {
            assert_eq!(entry["id"], link[["item_id", "new_id"][index]]);
            assert_eq!(entry["owner_before"], entry["owner_after"]);
            assert_eq!(entry["sets_before"].as_array().unwrap().len(), 1 - index);
            assert_eq!(entry["sets_after"].as_array().unwrap().len(), index);
        }
        assert_eq!(s, before);
        reference::recheck(&s, FOUNDER, &plan).unwrap();
        let after = step(&s, Command::Loadout(Box::new(plan)));
        assert_eq!(after.inventory, before.inventory);
        assert_eq!(after.treasury, before.treasury);
        assert_eq!(after.loadouts[0].get(Preset::First).slots[0], Some(item));
        assert_eq!(
            after.loadouts[0].get(Preset::Second),
            before.loadouts[0].get(Preset::Second)
        );
    }
}

#[cfg(test)]
mod pair_try {
    use super::*;
    use crate::{
        company::pairs,
        session::{company::pair_tests::prepared, focus},
    };
    use guild_systems::{
        campaign::{FOUNDER, State},
        inventory::Slot,
        skills::focus::Research,
    };

    fn rows(s: &State) -> Value {
        pairs::view(s, FOUNDER, "progress").unwrap()
    }

    #[test]
    fn примерка_из_развития_должна_изменить_только_действующую_связку_после_подтверждения() {
        let mut s = prepared();
        s.trails.company.focus = Some(Research::Watch);
        let original = s.clone();
        let before = rows(&s);
        assert_eq!(before[0]["can_try"], false);
        assert_eq!(before[1]["can_try"], true);
        let plan = Plan::new(&s, FOUNDER, Preset::Second, None).unwrap();
        let offer = loadout_offer(&s, &plan, "gear", false).unwrap();
        assert_eq!(offer["preset"], before[1]["preset"]);
        assert_eq!(offer["pair_before"]["id"], before[0]["selected"]);
        assert_eq!(offer["pair_after"]["id"], before[1]["selected"]);
        assert_ne!(offer["pair_before"], offer["pair_after"]);
        assert_eq!(offer["role_before"], offer["role_after"]);
        assert_eq!(offer["before"], offer["after"]);
        assert_eq!(offer["before_skills"], offer["after_skills"]);
        assert_eq!(s, original);
        let mut next = s;
        assert!(plan.apply(&mut next).unwrap());
        let after = rows(&next);
        assert_eq!(after[1]["active"], true);
        assert_eq!(after[1]["can_try"], false);
        assert_eq!(after[0]["can_try"], true);
        assert_eq!(next.trails.company.focus, original.trails.company.focus);
        assert_eq!(next.inventory, original.inventory);
        assert_eq!(next.treasury, original.treasury);
        assert_eq!(next.skills, original.skills);
    }

    #[test]
    fn занятость_должна_закрыть_переход_к_сохранённой_связке() {
        let mut busy = prepared();
        busy.active = Some(guild_systems::campaign::Checkpoint {
            attempt: 2,
            encounter: 1,
            completed_steps: 0,
        });
        assert_eq!(rows(&busy)[1]["can_try"], false);
    }

    #[test]
    fn целая_связка_не_должна_открывать_примерку_при_утрате_другой_вещи_набора() {
        let mut s = prepared();
        let plan = Plan::new(&s, FOUNDER, Preset::Second, None).unwrap();
        let id = s.loadouts[0].get(Preset::Second).slots[Slot::Chest as usize].unwrap();
        s.inventory.unequip(FOUNDER, id).unwrap();
        s.inventory.remove_from_storage(id).unwrap();
        let row = &rows(&s)[1];
        assert_eq!(row["reason"], "");
        assert_eq!(row["can_try"], false);
        assert!(loadout_offer(&s, &plan, "old", false).is_err());
    }

    #[test]
    fn утрата_части_должна_оставить_снятие_выбора_без_примерки() {
        let mut s = prepared();
        let id = s.loadouts[0].get(Preset::Second).slots[Slot::Gloves as usize].unwrap();
        s.inventory.unequip(FOUNDER, id).unwrap();
        s.inventory.remove_from_storage(id).unwrap();
        let row = &rows(&s)[1];
        assert_eq!(row["can_try"], false);
        assert_ne!(row["reason"], "");
        let key = row["choices"][0]["key"].as_str().unwrap();
        let (remove, _, _) = pairs::preview(&s, FOUNDER, "progress", key).unwrap();
        let inventory = s.inventory.clone();
        remove.apply(&mut s).unwrap();
        assert_eq!(rows(&s)[1]["selected"], "none");
        assert_eq!(rows(&s)[0]["active"], true);
        assert_eq!(s.inventory, inventory);
    }

    #[test]
    fn примерка_должна_различать_кампании_при_одинаковой_ревизии() {
        let s = prepared();
        let mut home = json!({"revision":s.revision.to_string()});
        focus::home(&s, FOUNDER, "gear", &mut home);
        assert_eq!(home["campaign_id"], s.campaign.to_string());
        assert!(home.get("focus").is_none());
        let plan = Plan::new(&s, FOUNDER, Preset::Second, None).unwrap();
        let mut other = s.clone();
        other.campaign = std::num::NonZeroU128::new(2).unwrap();
        assert!(loadout_offer(&other, &plan, "old", false).is_err());
    }
}
