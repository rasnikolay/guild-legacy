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
    v["focus"] = Value::Null;
    v["suggested"] = Value::Null;
    if let Some(node) = s.trails.company.focus {
        v["focus"] = skills::focus(s, hero, node.id(), prefix)?;
        if !prefix.is_empty() {
            v["skills"]["suggested_id"] = Value::Null;
        }
    } else {
        v["suggested"] = skills::suggested(s, hero)?;
    }
    Ok(())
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
