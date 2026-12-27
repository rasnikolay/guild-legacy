//! Карта и выдача берут одну версию варианта. Новые записи не меняют
//! уже выданные предметы, старые ключи наград и порядок учебной серии.
use super::Table;
use crate::{
    grants::{self, Key},
    inventory::{IssuedItem, Item, ItemSpec},
    sorting::automatic::Evidence,
    tempo::{Defaults, Speed},
    trails::Reward,
    treasury::Amount,
};
use std::{collections::BTreeMap, num::NonZeroU128};

pub type Wins = BTreeMap<Key, u64>;
pub type Route = (u8, u8);
pub const INTRO_WINS: u64 = 6;

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum RepeatGate {
    Victory,
    GuildDrill,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct Variant {
    pub location_id: u8,
    pub location: &'static str,
    pub route: u8,
    pub difficulty: u8,
    pub condition: &'static str,
    pub scene_id: u8,
    pub battle_id: u8,
    pub pool_id: u8,
    pub unlock: Option<Route>,
    pub repeat_gate: RepeatGate,
    pub title: &'static str,
    pub danger: &'static str,
}

const fn original(
    id: u8,
    title: &'static str,
    danger: &'static str,
    unlock: Option<Route>,
) -> Variant {
    Variant {
        location_id: id,
        location: title,
        route: id,
        difficulty: 0,
        condition: "normal",
        scene_id: id,
        battle_id: id,
        pool_id: id,
        unlock,
        repeat_gate: RepeatGate::Victory,
        title,
        danger,
    }
}

const EXPANSION: u16 = 2;

const fn harbor(route: u8, title: &'static str, danger: &'static str) -> Variant {
    Variant {
        location_id: 10,
        location: "Соляная пристань",
        route,
        difficulty: 0,
        condition: "normal",
        scene_id: route,
        battle_id: route,
        pool_id: route,
        unlock: Some((0, 0)),
        repeat_gate: RepeatGate::Victory,
        title,
        danger,
    }
}

const fn fortified(route: u8, title: &'static str, pool_id: u8, danger: &'static str) -> Variant {
    Variant {
        condition: "fortified",
        difficulty: 1,
        pool_id,
        unlock: Some((route, 0)),
        ..harbor(route, title, danger)
    }
}

pub const VARIANTS: [Variant; 8] = [
    original(
        0,
        "Каменные своды",
        "В третьем зале щит поглощает 24 ед. урона.",
        None,
    ),
    original(
        1,
        "Высокий перевал",
        "В первом зале опаснее первая цель. В третьем щит поглощает 32 ед. урона.",
        Some((0, 0)),
    ),
    original(
        2,
        "Затопленная роща",
        "Во втором зале опаснее первая цель. В третьем щит поглощает 48 ед. урона.",
        Some((1, 0)),
    ),
    harbor(
        3,
        "Сортировочный двор",
        "В третьем зале щит поглощает 24 ед. урона.",
    ),
    harbor(
        4,
        "Канатная мастерская",
        "В третьем зале щит поглощает 32 ед. урона.",
    ),
    fortified(
        3,
        "Сортировочный двор",
        3,
        "Укрепление. Здоровье без щита +25% с округлением вверх. Финальный щит 32.",
    ),
    fortified(
        4,
        "Канатная мастерская",
        6,
        "Укрепление. Здоровье без щита +25% с округлением вверх. Финальный щит 40.",
    ),
    Variant {
        location_id: 11,
        location: "Меловой уступ",
        route: 5,
        difficulty: 0,
        condition: "trial",
        scene_id: 5,
        battle_id: 5,
        pool_id: 5,
        unlock: Some((4, 1)),
        repeat_gate: RepeatGate::GuildDrill,
        title: "Испытание",
        danger: "Дополнительная защита в третьем зале. Финальный щит 60.",
    },
];

pub fn get(route: u8, difficulty: u8) -> Option<Variant> {
    VARIANTS
        .into_iter()
        .find(|v| (v.route, v.difficulty) == (route, difficulty))
}

pub fn latest(route: u8, difficulty: u8) -> Option<Key> {
    get(route, difficulty)?;
    Some(Key {
        route,
        difficulty,
        version: if route <= 2 {
            grants::ORIGINAL
        } else {
            EXPANSION
        },
    })
}

pub fn reward(key: Key) -> Option<Reward> {
    match (key.version, key.route, key.difficulty) {
        (grants::ORIGINAL, 0..=2, 0) => grants::V1.get(usize::from(key.route)).copied(),
        (EXPANSION, 3, 0) => Some(Reward {
            gold: 6,
            experience: 30,
        }),
        (EXPANSION, 4, 0) => Some(Reward {
            gold: 7,
            experience: 40,
        }),
        (EXPANSION, 5, 0) => Some(Reward {
            gold: 12,
            experience: 70,
        }),
        (EXPANSION, 3 | 4, 1) => {
            let base = reward(Key {
                difficulty: 0,
                ..key
            })?;
            Some(Reward {
                gold: base.gold + 2,
                experience: base.experience + 10,
            })
        }
        _ => None,
    }
}

/// Позиция выдачи — число полных побед именно на этой сложности до отправки.
pub fn table(key: Key, completed: u64) -> Option<Table> {
    reward(key)?;
    match key.version {
        grants::ORIGINAL => super::table(key.route, completed),
        EXPANSION => super::expansion_pool(get(key.route, key.difficulty)?.pool_id),
        _ => None,
    }
}

pub fn completed(wins: &Wins, route: u8, difficulty: u8) -> Option<u64> {
    wins.iter()
        .filter(|(k, _)| (k.route, k.difficulty) == (route, difficulty))
        .try_fold(0u64, |sum, (_, n)| sum.checked_add(*n))
}

/// Время хранится в шагах, отдельно от версии награды. Первый результат
/// на новой сложности не сравнивается с рекордом обычной.
pub type Records = BTreeMap<Route, u64>;

pub fn record_best(records: &mut Records, key: Key, steps: u64) -> Result<bool, &'static str> {
    if steps < u64::from(crate::campaign::ENCOUNTERS) || reward(key).is_none() {
        return Err(INVALID);
    }
    let route = (key.route, key.difficulty);
    if records.get(&route).is_some_and(|&old| old <= steps) {
        return Ok(false);
    }
    records.insert(route, steps);
    Ok(true)
}

const INVALID: &str = "Проверьте выбранный маршрут и сложность.";

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct Departure {
    pub key: Key,
    pub completed: u64,
    pub goal: Option<ItemSpec>,
}

impl Departure {
    pub fn pool(self) -> Result<Table, &'static str> {
        let pool = table(self.key, self.completed).ok_or(INVALID)?;
        if let Some(goal) = self.goal
            && !pool.entries().iter().any(|(spec, _)| *spec == goal)
        {
            return Err("Цель не входит в таблицу этой отправки.");
        }
        Ok(pool)
    }

    pub fn draw(self, campaign: NonZeroU128, attempt: u64) -> Result<ItemSpec, &'static str> {
        if attempt == 0 {
            return Err(INVALID);
        }
        Ok(self.pool()?.draw(campaign, attempt, self.key.route))
    }

    /// Проверяем выдачу по полному описанию и номеру экземпляра. Для АФК
    /// передаём уже рассчитанные ограничения задания, включая его собственную цель.
    pub fn evidence(
        self,
        issued: IssuedItem,
        item: &Item,
        facts: Option<Evidence>,
    ) -> Option<Evidence> {
        if item.issued() != issued {
            return None;
        }
        let mut facts = facts?;
        if !self
            .pool()
            .ok()?
            .entries()
            .iter()
            .any(|(spec, _)| *spec == issued.spec)
        {
            return None;
        }
        facts.target |= self.goal == Some(issued.spec);
        Some(facts)
    }
}

/// Предложение вычисляется повторно из текущей ревизии и префикса карты.
/// В профиль уходит только Departure. Ключи интерфейса туда не попадают.
pub struct Offer {
    pub variant: Variant,
    pub grant: Key,
    pub wins: u64,
    pub reward: Reward,
    pub locked_reason: &'static str,
    pub repeat_reason: &'static str,
    pub key: String,
    pub loot: Vec<Loot>,
}

pub struct Loot {
    pub spec: ItemSpec,
    pub percent: u8,
    pub goal_key: String,
}

impl Offer {
    pub fn new(
        prefix: &str,
        wins: &Wins,
        v: Variant,
        drill: bool,
        training_busy: bool,
    ) -> Result<Self, &'static str> {
        if prefix.is_empty() || get(v.route, v.difficulty) != Some(v) {
            return Err(INVALID);
        }
        let grant = latest(v.route, v.difficulty).ok_or(INVALID)?;
        let count = completed(wins, v.route, v.difficulty).ok_or(INVALID)?;
        let mut locked_reason = "";
        if let Some((route, difficulty)) = v.unlock
            && completed(wins, route, difficulty).ok_or(INVALID)? == 0
        {
            locked_reason = match (route, difficulty) {
                (0, 0) => "Победите в первом походе.",
                (1, 0) => "Пройдите второй маршрут.",
                (_, 0) => "Победите на обычной сложности этого пути.",
                _ => "Завершите предыдущий путь на повышенной сложности.",
            };
        }
        let hidden = !locked_reason.is_empty();
        if (v.route, v.difficulty) == (0, 0) && count < INTRO_WINS && training_busy {
            locked_reason = "Сначала завершите начатый поход с гарантированной наградой.";
        }
        let repeat_reason = if !locked_reason.is_empty() {
            locked_reason
        } else if count == 0 {
            "Нужна победа на выбранной сложности."
        } else if v.repeat_gate == RepeatGate::GuildDrill && !drill {
            "Нужны учения гильдии."
        } else {
            ""
        };
        let key = if locked_reason.is_empty() {
            format!(
                "{prefix}:depart:{}:{}:{}:{count}",
                v.route, v.difficulty, grant.version
            )
        } else {
            String::new()
        };
        let mut loot = Vec::new();
        if !hidden {
            let pool = table(grant, count).ok_or(INVALID)?;
            for (index, &(spec, percent)) in pool.entries().iter().enumerate() {
                let goal_key = if key.is_empty() {
                    String::new()
                } else {
                    format!("{key}:goal:{index}")
                };
                loot.push(Loot {
                    spec,
                    percent,
                    goal_key,
                });
            }
        }
        Ok(Self {
            variant: v,
            grant,
            wins: count,
            reward: reward(grant).ok_or(INVALID)?,
            locked_reason,
            repeat_reason,
            key,
            loot,
        })
    }

    pub fn start_speed(&self, defaults: Defaults) -> Speed {
        defaults.watched(self.wins > 0).speed
    }

    pub fn select(&self, token: &str) -> Option<Departure> {
        if token.is_empty() || self.key.is_empty() {
            return None;
        }
        let goal = if token == self.key {
            None
        } else {
            Some(self.loot.iter().find(|row| row.goal_key == token)?.spec)
        };
        Some(Departure {
            key: self.grant,
            completed: self.wins,
            goal,
        })
    }
}

/// Выбор источника не отправляет героя. Учитываем только доступные варианты.
/// Если нужен металл, не считаем условную выручку гарантированной наградой.
pub fn source(wins: &Wins, missing: Amount, training_busy: bool) -> Option<Route> {
    source_from(wins, missing, training_busy, VARIANTS)
}

pub fn source_from(
    wins: &Wins,
    missing: Amount,
    training_busy: bool,
    variants: impl IntoIterator<Item = Variant>,
) -> Option<Route> {
    if missing == Amount::default() {
        return None;
    }
    variants
        .into_iter()
        .filter_map(|v| {
            let offer = Offer::new("source", wins, v, false, training_busy).ok()?;
            if offer.key.is_empty() {
                return None;
            }
            Some((
                (v.route, v.difficulty),
                missing.gold.saturating_sub(offer.reward.gold),
            ))
        })
        .min_by_key(|(_, shortage)| *shortage)
        .map(|(pair, _)| pair)
}

#[cfg(test)]
#[path = "atlas_tests.rs"]
mod tests;
