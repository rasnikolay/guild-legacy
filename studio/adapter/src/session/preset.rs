use super::{Page, STALE, Session, State, Value, room};
use crate::company::preset::{Input, Review, remember};

fn save(mut draft: State, prefix: &str, input: Input) -> Result<Option<State>, String> {
    let plan = remember(&draft, prefix, input)?;
    if draft.trails.company.preset.as_ref() == Some(&plan) {
        return Ok(None);
    }
    draft.trails.company.preset = Some(plan);
    draft.revision = draft.revision.checked_add(1).ok_or(STALE)?;
    draft.validate()?;
    Ok(Some(draft))
}
fn confirm(
    s: &State,
    prefix: &str,
    review: Option<Review>,
    key: &str,
    background: bool,
) -> Result<State, String> {
    let plan = s.trails.company.preset.as_ref().ok_or(STALE)?;
    let (mut next, target) = review
        .ok_or(STALE)?
        .confirm(s, prefix, plan, key, background)?;
    if let Some(t) = target {
        let n = next.active.ok_or(STALE)?.attempt;
        next.trails.company.serial = n;
        next.trails.company.targets.insert(n, t);
    }
    room::check_start(&next)?;
    next.validate()?;
    Ok(next)
}
impl Session {
    pub(super) fn preset_page(&mut self, message: &str) -> Result<Value, String> {
        self.retry = None;
        self.target = None;
        let mut reply = self.map_page()?;
        reply["view"]["message"] = message.into();
        Ok(reply)
    }
    pub(super) fn preset_save(&mut self, input: Input) -> Result<Value, String> {
        let draft = self.live.snapshot(&self.state)?;
        match save(draft, &self.prefix, input) {
            Ok(Some(saved)) => {
                self.persist(saved)?;
            }
            Ok(None) => {}
            Err(e) => return self.preset_page(&e),
        }
        self.preset_page("Связка сохранена.")
    }
    pub(super) fn preset_depart(&mut self, key: String, background: bool) -> Result<Value, String> {
        let review = self.preset_offer.take();
        let draft = self.live.snapshot(&self.state)?;
        let next = match confirm(&draft, &self.prefix, review, &key, background) {
            Ok(next) => next,
            Err(e) => return self.preset_page(&e),
        };
        let id = next.active.ok_or(STALE)?.attempt;
        self.persist(next)?;
        if background {
            self.open_page(Page::Home)?;
            Ok(self.reply("home", Value::Null))
        } else {
            self.observe(id)
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{
        session::{atlas, recover_write, views},
        wire::{decode, encode},
    };
    use serde_json::json;
    fn copy(s: &State) -> State {
        decode(&encode(s).unwrap()).unwrap()
    }
    fn start() -> State {
        State::new(std::num::NonZeroU128::MIN, "test", "А", "Б").unwrap()
    }
    fn input(s: &State) -> Input {
        let key = atlas::view(s, "a").unwrap()["routes"][0]["loot"][0]["goal_key"].clone();
        serde_json::from_value(json!({"key":key,"slots":["1","","","",""],"choices":[{"hero_id":"1","choice":"first"}],"target":{"hero_id":"1","preset":1,"stop":true}})).unwrap()
    }
    fn stored() -> State {
        let s = start();
        copy(&save(s.clone(), "a", input(&s)).unwrap().unwrap())
    }
    #[test]
    fn запись_должна_перенести_ссылки_без_отправления() {
        let s = stored();
        assert_eq!(views::home(&start())["has_preset"], false);
        assert_eq!(views::home(&s)["has_preset"], true);
        assert_eq!(s.revision, start().revision + 1);
        assert!(s.active.is_none());
        assert!(save(s.clone(), "a", input(&s)).unwrap().is_none());
    }
    #[test]
    fn подтверждение_должно_сохранить_цель_и_отправление_одной_ревизией() {
        let s = stored();
        let r = Review::open(&s, "b", s.trails.company.preset.as_ref().unwrap());
        let v = r.view();
        let key = v["apply_key"].as_str().unwrap();
        let next = confirm(&s, "b", Some(r), key, true).unwrap();
        let mut current = s.clone();
        recover_write(&mut current, &next, copy(&s));
        assert_eq!(current, s);
        recover_write(&mut current, &next, copy(&next));
        assert_eq!(current.revision, s.revision + 1);
        assert_eq!(current.trails.company.targets.len(), 1);
        assert!(current.trails.company.series.orders.is_empty());
        assert!(confirm(&current, "b", None, key, true).is_err());
        let fresh = Review::open(
            &current,
            "c",
            current.trails.company.preset.as_ref().unwrap(),
        );
        assert_eq!(fresh.view()["apply_key"], "");
    }
}
