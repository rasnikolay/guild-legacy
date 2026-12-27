//! Результаты трёх маршрутов. Исторические победы v1–v4 относятся к первому.
//! До подтверждения перехода карта читает только снимок.
use crate::{
    campaign::{ENCOUNTERS, Outcome},
    grants::{Catalogue, History},
};

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct Reward {
    pub gold: u64,
    pub experience: u64,
}

#[derive(Default, Debug, Clone, Eq, PartialEq)]
pub struct Trails {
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
    pub extra_wins: [u64; 2],
    /// Ноль означает, что подтверждённого замера пока нет.
    pub best: [u64; 3],
}

impl Trails {
    pub fn counts(&self, total: u64) -> Option<[u64; 3]> {
        let [b, c] = self.extra_wins;
        let a = total.checked_sub(b)?.checked_sub(c)?;
        Some([a, b, c])
    }

    pub fn open(&self, total: u64, route: u8) -> bool {
        let Some([a, b, _]) = self.counts(total) else {
            return false;
        };
        match route {
            0 => true,
            1 => a > 0,
            2 => a > 0 && b > 0,
            _ => false,
        }
    }

    pub(crate) fn validate(
        &self,
        catalogue: Catalogue<'_>,
        total: u64,
        last: Option<Outcome>,
        active: bool,
    ) -> Option<(u128, u128)> {
        let wins = self.counts(total)?;
        if (!active && self.playback.is_some())
            || !self.open(total, self.current)
            || !self.open(total, self.last)
            || (!active && self.last != self.current)
            || (wins[0] == 0 && total > 0)
            || (wins[1] == 0 && wins[2] > 0)
        {
            return None;
        }
        for (i, count) in wins.into_iter().enumerate() {
            if (self.best[i] > 0 && (count == 0 || self.best[i] < u64::from(ENCOUNTERS)))
                || (i != 0 && count > 0 && self.best[i] == 0)
            {
                return None;
            }
        }
        if let Some(result) = last
            && result.reward.is_some()
        {
            let route = usize::from(self.last);
            if wins[route] == 0 || self.best[route] > result.steps {
                return None;
            }
        }
        self.history.validate(
            catalogue,
            wins,
            total,
            self.current,
            self.last,
            last,
            active,
        )
    }

    pub(crate) fn complete(&mut self, won: bool, steps: u64) -> Option<()> {
        self.playback = None;
        self.rules = Default::default();
        self.last = self.current;
        if won {
            let id = usize::from(self.current);
            if id > 0 {
                let count = self.extra_wins.get_mut(id - 1)?;
                *count = count.checked_add(1)?;
            }
            let best = self.best.get_mut(id)?;
            if *best == 0 || steps < *best {
                *best = steps;
            }
        }
        Some(())
    }
}
