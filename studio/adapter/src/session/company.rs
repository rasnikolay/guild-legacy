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
        reply["view"]["company_offer"] = company::offer(&exchange, &token);
        reply["view"]["company_offer"]["impact"] =
            company::impact::exchange(&self.state, &exchange)?;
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
