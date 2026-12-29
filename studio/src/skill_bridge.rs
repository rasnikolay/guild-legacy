//! Оплата и выбор входят в ту же запись, что состояние героя и гильдии.
use crate::{campaign::State, loadouts::skills::Plan};

impl Plan {
    pub fn apply(&self, next: &mut State) -> Result<(), &'static str> {
        let mut book = std::mem::take(&mut next.skills);
        let result = self.confirm(next, &mut book);
        next.skills = book;
        result
    }
}
