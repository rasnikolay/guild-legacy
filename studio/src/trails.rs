//! Рекорды принадлежат маршруту и сложности. Исторические победы v1–v4 относятся к первому.
//! До подтверждения перехода карта читает только снимок.
use crate::{
    campaign::{ENCOUNTERS, Outcome},
    drops::atlas_data::{self, Records, completed},
    grants::{Catalogue, History, Key},
};

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct Reward {
    pub gold: u64,
    pub experience: u64,
}

#[derive(Default, Debug, Clone, Eq, PartialEq)]
pub struct Trails {
    pub lands: crate::lands::Lands,
    pub chapters: crate::chapters::Road,
    pub history: History,
    pub company: crate::campaign::company::Company,
    pub last_battle: Option<crate::room::Summary>,
    pub rules: crate::room::Rules,
    pub resume: Option<crate::room::Resume>,
    pub defaults: crate::tempo::Defaults,
    /// У старой точки без этого поля продолжение на ×1 без паузы.
    pub playback: Option<crate::tempo::Playback>,
    /// Текущий маршрут сохраняется при выходе в середине попытки.
    pub current: u8,
    /// Отдельно запоминаем маршрут последнего итога.
    pub last: u8,
    pub records: Records,
    pub loss: Option<Key>,
    pub last_selection: Option<atlas_data::Departure>,
}

impl Trails {
    pub fn completed(&self, route: u8, difficulty: u8) -> Option<u64> {
        completed(&self.history.wins, route, difficulty)
    }
    pub fn unlocked(&self, route: u8, difficulty: u8) -> bool {
        atlas_data::get(route, difficulty).is_some_and(|v| {
            (!matches!(route, 8 | 9) || atlas_data::approaches_open(&self.history.wins))
                && v.unlock
                    .is_none_or(|(r, d)| self.completed(r, d).is_some_and(|n| n > 0))
        })
    }
    pub fn last_key(&self) -> Option<Key> {
        self.history.last_grant.map(|g| g.key).or(self.loss)
    }

    pub(crate) fn validate(
        &self,
        catalogue: Catalogue<'_>,
        total: u64,
        last: Option<Outcome>,
        active: bool,
    ) -> Option<(u128, u128)> {
        let sums =
            self.history
                .validate(catalogue, total, self.current, self.last, last, active)?;
        if (!active && (self.playback.is_some() || self.last != self.current))
            || (last.is_none() && self.last != 0)
            || self.loss.is_some() != last.is_some_and(|end| end.reward.is_none())
        {
            return None;
        }
        for key in self
            .history
            .wins
            .keys()
            .copied()
            .chain(self.history.started)
            .chain(self.loss)
        {
            catalogue.reward(key)?;
            if !self.unlocked(key.route, key.difficulty) {
                return None;
            }
        }
        for (&(r, d), &steps) in &self.records {
            if steps < u64::from(ENCOUNTERS) || self.completed(r, d)? == 0 {
                return None;
            }
        }
        for key in self.history.wins.keys() {
            let pair = (key.route, key.difficulty);
            if pair != (0, 0) && !self.records.contains_key(&pair) {
                return None;
            }
        }
        if let Some(end) = last {
            let key = self.last_key()?;
            if key.route != self.last
                || (end.reward.is_some()
                    && self
                        .records
                        .get(&(key.route, key.difficulty))
                        .is_some_and(|&n| n > end.steps))
            {
                return None;
            }
        }
        Some(sums)
    }

    pub(crate) fn complete(&mut self, key: Key, won: bool, steps: u64) -> Option<()> {
        self.playback = None;
        self.rules = Default::default();
        self.last = self.current;
        self.loss = (!won).then_some(key);
        if won {
            // Рекорд общий для версий награды одной сложности.
            let variant = atlas_data::latest(key.route, key.difficulty)?;
            atlas_data::record_best(&mut self.records, variant, steps).ok()?;
        }
        Some(())
    }
}
