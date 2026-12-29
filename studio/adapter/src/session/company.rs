use super::{Command, Page, STALE, Session, Value, atlas};
use crate::company;
use guild_systems::{
    loadouts::Plan,
    roster::company::{Change, Exchange},
};
use serde_json::json;

fn set_plan(s: &super::State, change: Change) -> Result<Plan, String> {
    let (hero, preset, save) = match change {
        Change::Apply(id, p) => (id, p, false),
        Change::Capture(id, p) => (id, p, true),
        _ => return Err(STALE.into()),
    };
    let pair = s.loadouts.iter().find(|p| p.owner() == hero).ok_or(STALE)?;
    let plan = Plan::new(
        s,
        hero,
        preset,
        save.then_some(pair.get(preset).name.as_str()),
    )?;
    if save && plan.before() == plan.after() {
        return Err("Состав набора не изменился.".into());
    }
    Ok(plan)
}

fn set_offer(s: &super::State, plan: &Plan) -> Result<Value, String> {
    let (hero, preset) = plan.destination();
    let mut draft = s.clone();
    plan.apply(&mut draft)?;
    let describe = |set| {
        let mut lines = company::set_items(&s.inventory, set).to_vec();
        lines.push(company::set_skills(set));
        lines
    };
    let mut offer = json!({"hero_id":hero.get().to_string(),"preset":preset as usize,
        "before":describe(plan.before()),"after":describe(plan.after()),
        "save":plan.saving(),"impact":company::impact::loadout(s,plan)?});
    company::pairs::attach_change(s, &draft, hero, &mut offer)?;
    Ok(offer)
}

pub(super) fn exchange_offer(
    s: &super::State,
    exchange: &Exchange,
    key: &str,
) -> Result<Value, String> {
    use guild_systems::{ids::HeroId, stats::stats};

    let mut offer = company::offer(exchange, key);
    offer["impact"] = company::impact::exchange(s, exchange)?;
    let preview = exchange.preview();
    let Some((from, _)) = preview.previous_owner() else {
        return Ok(offer);
    };
    let to = preview.recipient().0;
    let incoming = preview.incoming().id().get().to_string();
    let back = preview.replaced().map(|item| item.id().get().to_string());
    let items = offer["impact"]["items"].as_array().ok_or(STALE)?;
    if items.len() != 1 + usize::from(back.is_some())
        || items[0]["id"] != incoming
        || back
            .as_ref()
            .is_some_and(|id| items[1]["id"] != id.as_str())
    {
        return Err(STALE.into());
    }

    // У обеих сторон одна и та же примерка. Настройки остаются у героев.
    let draft = s
        .apply(
            s.revision,
            Command::Company(Change::Exchange(exchange.clone())),
        )
        .map_err(super::explain)?
        .ok_or(STALE)?;
    let roster = s.roster()?;
    let side = |hero: HeroId| -> Result<Value, String> {
        let progress = &roster.hero(hero).map_err(|_| STALE)?.progress;
        let selection = s
            .loadouts
            .iter()
            .find(|sets| sets.owner() == hero)
            .ok_or(STALE)?
            .selection();
        let build = crate::arena::Build::from_selection(hero, selection);
        let values = |state: &super::State| -> Result<_, String> {
            let current = stats(state.inventory.equipped(hero).ok_or(STALE)?, progress)
                .with_guild(state.circle.bonuses(hero));
            Ok((
                crate::arena::strike_preview(&current, build).group,
                current
                    .start_hp(30)
                    .saturating_add(selection.health_bonus()),
            ))
        };
        let (group_before, hp_before) = values(s)?;
        let (group_after, hp_after) = values(&draft)?;
        let mut row = json!({"hero_id":hero.get().to_string(),
            "group_before":group_before,"group_after":group_after,
            "hp_before":hp_before,"hp_after":hp_after});
        company::pairs::attach_change(s, &draft, hero, &mut row)?;
        Ok(row)
    };
    offer["transfer"] = json!({"item_id":incoming,"replaced_id":back.unwrap_or_default(),
        "donor":side(from)?,"recipient":side(to)?});
    Ok(offer)
}

pub(super) fn paths(s: &super::State, rows: &mut Value, id: &str) -> Result<(), String> {
    for row in rows.as_array_mut().ok_or(STALE)? {
        let hero = row[id]
            .as_str()
            .and_then(|value| value.parse().ok())
            .and_then(guild_systems::ids::HeroId::new)
            .ok_or(STALE)?;
        row["path"] = company::milestones::view(s, hero)?;
    }
    Ok(())
}

// Для карты проверяем как одноразовый ключ, так и текущий показ.
// У обновлённой карты другая метка даже без изменения ревизии профиля.
fn take_confirmation(
    prefix: &str,
    revision: u64,
    key: &str,
    outfit: &mut Option<(String, Plan)>,
    transfer: &mut Option<(String, Exchange)>,
) -> Result<Command, String> {
    match (outfit.take(), transfer.take()) {
        (Some((token, plan)), None) if token == key && key == format!("{prefix}:outfit") => {
            Ok(Command::Loadout(Box::new(plan)))
        }
        (None, Some((token, exchange)))
            if token == key
                && key == format!("{prefix}:exchange")
                && exchange.revision() == revision =>
        {
            Ok(Command::Company(Change::Exchange(exchange)))
        }
        _ => Err(STALE.into()),
    }
}

impl Session {
    pub(super) fn map_page(&mut self) -> Result<Value, String> {
        // open_page очищает gear_focus. На карте переносим только адрес
        // уже показанной подготовки, а сам план строим заново.
        let refresh_item =
            if self.page == Page::Map && self.target.is_none() && self.retry.is_none() {
                self.gear_focus
            } else {
                None
            };
        let workshop_item =
            if self.page == Page::Forge && self.target.is_none() && self.retry.is_none() {
                self.gear_focus
            } else {
                None
            };
        self.open_page(Page::Map)?;
        let mut view = atlas::view(&self.state, &self.prefix)?;
        let s = &self.state;
        if super::orders::ENABLED
            && let Some(id) = workshop_item
            && let Some(trip) =
                crate::smith::workshop::trip(s, self.selected_hero, id, &self.prefix)
        {
            view["workshop"] = trip;
        }
        if let Some(id) = workshop_item {
            crate::smith::workshop::attach_search(
                &mut view,
                s,
                self.selected_hero,
                id,
                &self.prefix,
                true,
            );
        }
        if let Some(id) = refresh_item
            && let Some(plan) =
                company::pairs::prepare(s, self.selected_hero, Some((id, &self.prefix)))
        {
            view["pair_plan"] = plan;
        }
        if view["pair_plan"].is_object() {
            self.gear_focus = workshop_item.or(refresh_item);
        }
        if let Some(retry) = &self.retry {
            view["retry"] = retry.view(s, &self.prefix)?;
        }
        if let Some(t) = self.target {
            view["set_target"] = company::targets::map(s, &self.prefix, &t);
        }
        view["until_focus_enabled"] = true.into();
        view["cycles_enabled"] = true.into();
        view["until_personal_enabled"] = true.into();
        view["preset_enabled"] = true.into();
        if let Some(plan) = &s.trails.company.preset {
            let review = company::preset::Review::open(s, &self.prefix, plan);
            view["preset"] = review.view();
            self.preset_offer = Some(review);
        }
        view["runs"] = Value::Array(super::runs::list(s));
        view["company"] = company::view(
            &s.roster()?,
            &s.inventory,
            &s.loadouts,
            &s.locks()?,
            &self.prefix,
        )?;
        paths(s, &mut view["company"]["heroes"], "id")?;
        view["company"]["slots"] = super::views::slots(s);
        super::focus::attach(&self.state, self.selected_hero, "", &mut view)?;
        Ok(self.reply("map", view))
    }

    pub(super) fn change_company(&mut self, key: String) -> Result<Value, String> {
        let change = company::command(&self.prefix, &key)?;
        self.commit(Command::Company(change))?;
        self.map_page()
    }

    pub(super) fn preview_company(&mut self, key: String) -> Result<Value, String> {
        let s = &self.state;
        if let Ok(change) = company::command(&self.prefix, &key) {
            let plan = set_plan(s, change)?;
            let mut offer = set_offer(s, &plan)?;
            let mut reply = self.map_page()?;
            let token = format!("{}:outfit", self.prefix);
            offer["key"] = json!(token);
            reply["view"]["company_offer"] = offer;
            self.outfit_offer = Some((token, plan));
            return Ok(reply);
        }
        let exchange = company::exchange(
            &self.prefix,
            &key,
            s.revision,
            &s.roster()?,
            &s.inventory,
            &s.locks()?,
        )?;
        let mut reply = self.map_page()?;
        let token = format!("{}:exchange", self.prefix);
        reply["view"]["company_offer"] = exchange_offer(&self.state, &exchange, &token)?;
        self.company_offer = Some((token, exchange));
        Ok(reply)
    }

    pub(super) fn confirm_company(&mut self, key: String) -> Result<Value, String> {
        let command = take_confirmation(
            &self.prefix,
            self.state.revision,
            &key,
            &mut self.outfit_offer,
            &mut self.company_offer,
        )?;
        self.commit(command)?;
        self.map_page()
    }
}

#[cfg(test)]
mod tests;

#[cfg(test)]
pub(super) mod pair_tests {
    use super::*;
    use guild_systems::{
        campaign::{FOUNDER, State},
        drops::atlas_data::{self, Offer},
        inventory::{ItemDef, ItemSpec, Quality},
        loadouts::{Loadout, Preset},
        skills::Pair,
    };

    pub(in crate::session) fn prepared() -> State {
        let mut s = State::new(std::num::NonZeroU128::MIN, "test", "Г", "А").unwrap();
        s.skills.pair_study = true;
        s.trails
            .history
            .wins
            .insert(atlas_data::latest(8, 0).unwrap(), 1);
        for def in [ItemDef::Chest, ItemDef::Boots, ItemDef::Gloves] {
            let id = s
                .inventory
                .issue(ItemSpec {
                    def,
                    base: 4,
                    quality: Quality::Blue,
                    property: None,
                })
                .unwrap()
                .id;
            s.inventory.equip(FOUNDER, id).unwrap();
        }
        let mut set = Loadout::capture("Один", s.inventory.equipped(FOUNDER).unwrap());
        for id in set.slots.into_iter().flatten() {
            s.inventory.sharpen(id).unwrap();
        }
        s.loadouts[0]
            .save(Preset::First, set.clone(), &s.inventory)
            .unwrap();
        set.name = "Два".into();
        s.loadouts[0]
            .save(Preset::Second, set, &s.inventory)
            .unwrap();
        s.loadouts[0]
            .restore_pairs([1, Pair::Guard as u8, Pair::Tempo as u8])
            .unwrap();
        s
    }

    #[test]
    fn одинаковые_вещи_должны_показать_смену_связки_до_подтверждения() {
        let mut s = prepared();
        let original = s.clone();
        let offer = Offer::with_training(
            "map",
            &s.trails.history.wins,
            atlas_data::get(0, 0).unwrap(),
            false,
            false,
            false,
        )
        .unwrap();
        let slots = [Some(FOUNDER), None, None, None, None];
        let v = company::comparison::view(&s, &offer, slots, FOUNDER, 1).unwrap();
        let columns = &v["sets"];
        assert_eq!(columns[0]["items"], columns[1]["items"]);
        assert_eq!(columns[0]["skills"], columns[1]["skills"]);
        assert_eq!(columns[0]["pair_after"]["id"], "guard");
        let map = company::view(
            &s.roster().unwrap(),
            &s.inventory,
            &s.loadouts,
            &s.locks().unwrap(),
            "map",
        )
        .unwrap();
        let key = map["heroes"][0]["sets"][1]["key"].as_str().unwrap();
        let plan = set_plan(&s, company::command("map", key).unwrap()).unwrap();
        let proposal = set_offer(&s, &plan).unwrap();
        assert_eq!(proposal["hero_id"], FOUNDER.get().to_string());
        assert_eq!(proposal["preset"], 1);
        for field in ["pair_before", "pair_after"] {
            assert_eq!(proposal[field], columns[1][field]);
        }
        assert_eq!(proposal["pair_before"]["id"], "guard");
        assert_eq!(proposal["pair_after"]["id"], "tempo");
        assert_eq!(s, original);
        assert!(plan.apply(&mut s).unwrap());
        assert_eq!(s.loadouts[0].effective_pair(&s), Ok(Some(Pair::Tempo)));
        assert_eq!(s.inventory, original.inventory);
        assert_eq!(s.treasury, original.treasury);
    }

    #[test]
    fn подмена_части_не_должна_оставлять_активной_сохранённую_связку() {
        let mut s = prepared();
        let spec = s
            .inventory
            .equipped(FOUNDER)
            .unwrap()
            .get(guild_systems::inventory::Slot::Chest)
            .unwrap()
            .issued()
            .spec;
        let id = s.inventory.issue(spec).unwrap().id;
        s.inventory.sharpen(id).unwrap();
        s.inventory.equip(FOUNDER, id).unwrap();
        let plan = set_plan(&s, Change::Apply(FOUNDER, Preset::First)).unwrap();
        let proposal = set_offer(&s, &plan).unwrap();
        assert_eq!(proposal["pair_before"]["id"], "none");
        assert_eq!(proposal["pair_after"]["id"], "guard");
    }
}
