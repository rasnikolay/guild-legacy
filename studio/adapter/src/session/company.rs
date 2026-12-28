use super::{Command, Page, STALE, Session, Value, atlas};
use crate::company;
use guild_systems::{loadouts::Plan, roster::company::Change};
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

impl Session {
    pub(super) fn map_page(&mut self) -> Result<Value, String> {
        self.open_page(Page::Map)?;
        let mut view = atlas::view(&self.state, &self.prefix)?;
        let s = &self.state;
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
            let describe = |set| {
                let mut lines = company::set_items(&s.inventory, set).to_vec();
                lines.push(company::set_skills(set));
                lines
            };
            let mut offer = json!({"before":describe(plan.before()),"after":describe(plan.after()),
                "save":plan.saving(),"impact":company::impact::loadout(s,&plan)?});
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
        reply["view"]["company_offer"] = company::offer(&exchange, &token);
        reply["view"]["company_offer"]["impact"] =
            company::impact::exchange(&self.state, &exchange)?;
        self.company_offer = Some((token, exchange));
        Ok(reply)
    }

    pub(super) fn confirm_company(&mut self, key: String) -> Result<Value, String> {
        if let Some((token, plan)) = self.outfit_offer.take() {
            if key != token {
                return Err(STALE.into());
            }
            self.commit(Command::Loadout(Box::new(plan)))?;
            return self.map_page();
        }
        let (token, exchange) = self.company_offer.take().ok_or(STALE)?;
        if key != token || exchange.revision() != self.state.revision {
            return Err(STALE.into());
        }
        self.commit(Command::Company(Change::Exchange(exchange)))?;
        self.map_page()
    }
}

#[cfg(test)]
mod tests;
