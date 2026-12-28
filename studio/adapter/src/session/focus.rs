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
    if !matches!(
        page,
        "home" | "run_ack" | "progress" | "map" | "bag" | "forge" | "receipt" | "gear"
    ) || home.get("revision").is_none()
    {
        return;
    }
    // У разных кампаний могут совпасть и номер героя, и ревизия.
    home["campaign_id"] = s.campaign.to_string().into();
    if matches!(
        page,
        "progress" | "map" | "bag" | "forge" | "receipt" | "gear"
    ) {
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

#[cfg(test)]
mod tests {
    use super::*;
    use crate::session::views;
    use guild_systems::{
        campaign::FOUNDER,
        drops::atlas_data,
        treasury::{Amount, Treasury},
    };
    use serde_json::json;
    use std::num::NonZeroU128;

    fn sample() -> State {
        State::new(NonZeroU128::MIN, "test", "Г", "А").unwrap()
    }

    fn snapshot(s: &State, page: &str) -> Value {
        let mut v = views::home(s);
        home(s, FOUNDER, page, &mut v);
        v
    }

    #[test]
    fn цель_двора_должна_предложить_первый_доступный_шаг_без_закрепления_и_оплаты() {
        let mut s = sample();
        assert!(snapshot(&s, "home")["suggested"].is_null());
        s.treasury = s.treasury.after_victory(5).unwrap();
        let before = s.clone();
        let v = snapshot(&s, "home");
        assert!(v["focus"].is_null());
        let suggested = &v["suggested"];
        assert_eq!(suggested["id"], "training");
        assert_eq!(suggested["available"], true);
        assert_eq!(suggested["key"], "");
        assert_eq!(suggested["cost"], suggested["have"]);
        let mut progress = json!({});
        attach(&s, FOUNDER, "fresh", &mut progress).unwrap();
        assert_eq!(progress["suggested"], *suggested);
        assert_eq!(s, before);
    }

    #[test]
    fn цель_двора_должна_сохранить_выбор_при_переходе_через_порог_цены() {
        let mut s = sample();
        s.skills.training = true;
        s.trails.company.focus = Some(Research::GuildDrill);
        let start = Treasury::from_validated(Amount { gold: 52, metal: 6 }, 3);
        for (difficulty, gold, missing) in [(0, 59, 1), (1, 61, 0)] {
            let key = atlas_data::latest(4, difficulty).unwrap();
            s.treasury = start
                .after_victory(atlas_data::reward(key).unwrap().gold)
                .unwrap();
            let v = snapshot(&s, "run_ack");
            assert!(v["suggested"].is_null());
            let row = &v["focus"];
            assert_eq!(row["key"], "");
            assert_eq!(row["id"], "guild_drill");
            assert_eq!(row["cost"], json!({"gold":60,"metal":6}));
            assert_eq!(row["have"], json!({"gold":gold,"metal":6}));
            assert_eq!(row["missing"], json!({"gold":missing,"metal":0}));
            assert_eq!(row["available"], missing == 0);
            let fresh = current(&s, FOUNDER, "fresh").unwrap();
            assert_eq!(fresh["cost"], row["cost"]);
            assert_eq!(fresh["key"].as_str().unwrap().is_empty(), missing != 0);
            assert!(!s.skills.guild_drill);
        }
    }

    #[test]
    fn итог_должен_сохранить_адрес_кампании_без_подсказок_двора() {
        let s = sample();
        let receipt = snapshot(&s, "receipt");
        assert_eq!(receipt["campaign_id"], s.campaign.to_string());
        assert!(receipt.get("focus").is_none());
        assert!(receipt.get("suggested").is_none());
    }

    #[test]
    fn возврат_к_клинку_должен_различать_кампании_на_всём_пути() {
        let mut s = sample();
        for page in ["forge", "bag"] {
            let item = snapshot(&s, page);
            assert_eq!(item["campaign_id"], snapshot(&s, "map")["campaign_id"]);
            assert!(item.get("suggested").is_none());
            s.campaign = NonZeroU128::new(s.campaign.get() + 1).unwrap();
            assert_ne!(item["campaign_id"], snapshot(&s, page)["campaign_id"]);
        }
    }

    #[test]
    fn цель_двора_должна_различать_кампании_при_одинаковой_ревизии() {
        let mut s = sample();
        let home_page = snapshot(&s, "home");
        assert_eq!(
            home_page["campaign_id"],
            snapshot(&s, "progress")["campaign_id"]
        );
        assert_eq!(home_page["campaign_id"], snapshot(&s, "map")["campaign_id"]);
        s.campaign = NonZeroU128::new(2).unwrap();
        let other = snapshot(&s, "progress");
        assert_eq!(home_page["revision"], other["revision"]);
        assert_ne!(home_page["campaign_id"], other["campaign_id"]);
        let mut empty = json!({});
        home(&s, FOUNDER, "home", &mut empty);
        assert_eq!(empty, json!({}));
        assert!(snapshot(&s, "saves").get("campaign_id").is_none());
    }
}
