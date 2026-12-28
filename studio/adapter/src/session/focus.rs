use super::{STALE, Session, State, Value, skills};
use guild_systems::{ids::HeroId, skills::focus::Research};

pub(super) fn pin(mut s: State, id: &str) -> Result<Option<State>, String> {
    let choice = if id.is_empty() {
        None
    } else if skills::can_focus(&s, id) {
        Some(Research::parse(id).ok_or(STALE)?)
    } else {
        return Err(STALE.into());
    };
    if choice == s.trails.company.focus {
        return Ok(None);
    }
    s.trails.company.focus = choice;
    s.trails.company.tracking = None;
    s.revision = s.revision.checked_add(1).ok_or(STALE)?;
    s.validate()?;
    Ok(Some(s))
}
impl Session {
    pub(super) fn set_focus(&mut self, id: &str) -> Result<Value, String> {
        if let Some(next) = pin(self.live.snapshot(&self.state)?, id)? {
            self.persist(next)?;
        }
        self.development("")
    }
}
pub(super) fn attach(s: &State, hero: HeroId, prefix: &str, v: &mut Value) -> Result<(), String> {
    v["contribution_enabled"] = true.into();
    v["focus"] = Value::Null;
    v["suggested"] = Value::Null;
    if s.trails.company.focus.is_some() {
        v["focus"] = current(s, hero, prefix)?;
        if !prefix.is_empty() {
            v["skills"]["suggested_id"] = Value::Null;
        }
    } else {
        v["suggested"] = skills::suggested(s, hero)?;
    }
    Ok(())
}

pub(super) fn home(s: &State, hero: HeroId, page: &str, home: &mut Value) {
    if !matches!(page, "home" | "run_ack" | "progress") || home.get("revision").is_none() {
        return;
    }
    // У разных кампаний могут совпасть и номер героя, и ревизия.
    home["campaign_id"] = s.campaign.to_string().into();
    if page == "progress" {
        return;
    }
    home["focus"] = current(s, hero, "").unwrap_or(Value::Null);
    home["suggested"] = if s.trails.company.focus.is_none() && s.treasury.wins() > 0 {
        skills::suggested(s, hero).unwrap_or(Value::Null)
    } else {
        Value::Null
    };
}

pub(super) fn current(s: &State, hero: HeroId, prefix: &str) -> Result<Value, String> {
    let Some(node) = s.trails.company.focus else {
        return Ok(Value::Null);
    };
    let mut row = skills::focus(s, hero, node.id(), prefix)?;
    if let Some(plan) = crate::wire::tracking(s)? {
        plan.attach(s, &mut row);
    }
    Ok(row)
}

pub(super) fn bind(before: &State, after: &mut State, key: &str) -> Result<(), &'static str> {
    let prior = crate::wire::tracking(before)?;
    let plan = crate::company::income::Tracking::start(before, after, key, prior.as_ref())?;
    crate::wire::set_tracking(after, plan)
}

pub(super) fn scope(
    s: &State,
    prefix: &str,
    repeat: bool,
    id: Option<&str>,
) -> Result<(Option<Research>, String), String> {
    let Some(id) = id else {
        return Ok((None, prefix.to_owned()));
    };
    let node = Research::parse(id).ok_or(STALE)?;
    let status = node.status(s);
    if !repeat
        || s.trails.company.focus != Some(node)
        || !status.ready
        || status.selected
        || status.funded
    {
        return Err(STALE.into());
    }
    Ok((Some(node), format!("{prefix}:until:{id}")))
}

use guild_systems::skills::milestones::{Goal, Milestone};
#[derive(serde::Deserialize)]
#[serde(deny_unknown_fields)]
pub(super) struct Personal {
    hero_id: String,
    id: String,
}

pub(super) fn personal(
    s: &State,
    prefix: String,
    repeat: bool,
    cmd: &super::Command,
    choice: Option<Personal>,
) -> Result<(Option<Goal>, String), String> {
    let Some(choice) = choice else {
        return Ok((None, prefix));
    };
    let super::Command::Dispatch(_, slots) = cmd else {
        return Err(STALE.into());
    };
    if !repeat {
        return Err(STALE.into());
    }
    let hero = choice
        .hero_id
        .parse()
        .ok()
        .and_then(HeroId::new)
        .filter(|id| id.get().to_string() == choice.hero_id)
        .ok_or(STALE)?;
    let milestone = Milestone::parse(&choice.id).ok_or(STALE)?;
    let goal = Goal { hero, milestone };
    let (formation, _) = s.locks()?.prepare(&s.roster()?, &s.inventory, *slots)?;
    goal.admit(s, &formation)?;
    Ok((
        Some(goal),
        format!("{prefix}:personal:{}:{}", hero.get(), milestone.id()),
    ))
}
