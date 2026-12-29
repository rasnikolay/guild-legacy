use super::*;
use forge::workshop::Review;

pub(super) fn pay(mut draft: State, review: Review) -> Result<State, String> {
    let mut wallet = draft.trails.company.workshop;
    review.confirm(&mut draft, &mut wallet)?;
    draft.trails.company.workshop = wallet;
    draft.revision = draft.revision.checked_add(1).ok_or(STALE)?;
    draft.validate()?;
    Ok(draft)
}

impl Session {
    pub(super) fn reforge_preview(&mut self, key: String) -> Result<Value, String> {
        let id = self.gear_focus.ok_or(STALE)?;
        let (review, mut offer) = smith::workshop::preview(
            &self.state,
            self.state.trails.company.workshop,
            self.selected_hero,
            id,
            &self.prefix,
            &key,
        )?;
        let mut reply = self.workshop(id, None)?;
        let token = format!("{}:payment", self.prefix);
        offer["key"] = token.clone().into();
        reply["view"]["reforge_offer"] = offer;
        self.reforge_offer = Some((token, review));
        Ok(reply)
    }
    pub(super) fn confirm_reforge(&mut self, key: String) -> Result<Value, String> {
        let (token, review) = self.reforge_offer.take().ok_or(STALE)?;
        let id = self.gear_focus.ok_or(STALE)?;
        if token != key || id != review.before().id() {
            return Err(STALE.into());
        }
        let draft = pay(self.live.snapshot(&self.state)?, review)?;
        self.persist(draft)?;
        let mut reply = self.workshop(id, None)?;
        reply["view"]["confirmed_token"] = token.into();
        reply["view"]["message"] = "Изменения сохранены.".into();
        Ok(reply)
    }
}
