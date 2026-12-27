//! Версию выбираем при отправлении. Опубликованные таблицы остаются неизменными.
use crate::{campaign::Outcome, ids::ItemId, trails::Reward, treasury::FIRST_WIN_METAL};

pub const BASIC: u8 = 0;
pub const ORIGINAL: u16 = 1;

// Порядковый номер таблицы начинается с 1. Новые таблицы только добавляются.
pub const V1: [Reward; 3] = [
    Reward {
        gold: 5,
        experience: 25,
    },
    Reward {
        gold: 7,
        experience: 40,
    },
    Reward {
        gold: 10,
        experience: 60,
    },
];

#[derive(Clone, Copy)]
pub struct Catalogue<'a> {
    pub versions: &'a [[Reward; 3]],
}

pub const CURRENT: Catalogue<'static> = Catalogue { versions: &[V1] };

#[derive(Clone, Copy, Debug, Eq, Ord, PartialEq, PartialOrd)]
pub struct Key {
    pub route: u8,
    pub difficulty: u8,
    pub version: u16,
}

impl Catalogue<'_> {
    pub fn latest(self, route: u8, difficulty: u8) -> Option<Key> {
        let key = Key {
            route,
            difficulty,
            version: self.versions.len().try_into().ok()?,
        };
        self.reward(key)?;
        Some(key)
    }

    pub fn reward(self, key: Key) -> Option<Reward> {
        if key.difficulty != BASIC {
            return None;
        }
        self.versions
            .get(usize::from(key.version.checked_sub(1)?))?
            .get(usize::from(key.route))
            .copied()
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Grant {
    pub key: Key,
    pub xp: u64,
    pub gold: u64,
    pub metal: u64,
    pub item_id: ItemId,
}

impl Grant {
    pub fn new(key: Key, reward: Reward, total: u64, item_id: ItemId) -> Self {
        Self {
            key,
            xp: reward.experience,
            gold: reward.gold,
            metal: if total == 1 { FIRST_WIN_METAL } else { 0 },
            item_id,
        }
    }
}

#[derive(Default, Debug, Clone, Eq, PartialEq)]
pub struct History {
    pub wins: std::collections::BTreeMap<Key, u64>,
    pub started: Option<Key>,
    pub last_grant: Option<Grant>,
}

impl History {
    pub fn legacy(
        counts: [u64; 3],
        current: u8,
        last: u8,
        outcome: Option<Outcome>,
        active: bool,
        total: u64,
    ) -> Option<Self> {
        let key = |route| Key {
            route,
            difficulty: BASIC,
            version: ORIGINAL,
        };
        let wins = counts
            .into_iter()
            .enumerate()
            .filter(|(_, n)| *n != 0)
            .map(|(i, n)| (key(i as u8), n))
            .collect();
        let last_grant = match outcome.and_then(|end| end.reward) {
            Some(item) => Some(Grant::new(
                key(last),
                *V1.get(usize::from(last))?,
                total,
                item.id,
            )),
            None => None,
        };
        Some(Self {
            wins,
            started: active.then_some(key(current)),
            last_grant,
        })
    }

    pub(crate) fn validate(
        &self,
        catalogue: Catalogue<'_>,
        counts: [u64; 3],
        total: u64,
        current: u8,
        last: u8,
        outcome: Option<Outcome>,
        active: bool,
    ) -> Option<(u128, u128)> {
        if active != self.started.is_some() {
            return None;
        }
        if let Some(key) = self.started {
            if key.route != current {
                return None;
            }
            catalogue.reward(key)?;
        }
        let mut sums = [0u64; 3];
        let (mut gold, mut xp) = (0u128, 0u128);
        for (&key, &n) in &self.wins {
            if n == 0 {
                return None;
            }
            let reward = catalogue.reward(key)?;
            let sum = sums.get_mut(usize::from(key.route))?;
            *sum = sum.checked_add(n)?;
            gold = gold.checked_add(u128::from(n) * u128::from(reward.gold))?;
            xp = xp.checked_add(u128::from(n) * u128::from(reward.experience))?;
        }
        if sums != counts {
            return None;
        }
        match (self.last_grant, outcome.and_then(|end| end.reward)) {
            (None, None) => {}
            (Some(grant), Some(item))
                if grant.key.route == last
                    && self.wins.contains_key(&grant.key)
                    && grant
                        == Grant::new(grant.key, catalogue.reward(grant.key)?, total, item.id) => {}
            _ => return None,
        }
        Some((gold, xp))
    }
}
