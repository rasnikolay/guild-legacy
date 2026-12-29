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
const PRACTICE_VERSION: u16 = 3;
const APPROACH_VERSION: u16 = 5;
const RETINUE_VERSION: u16 = 6;
pub const RETINUE_ENABLED: bool = true;
pub const RETINUE: Variant = Variant {
    difficulty: 1,
    condition: "retinue",
    pool_id: 10,
    unlock: Some((2, 0)),
    danger: "В финале пять противников. После гибели свиты выживший предводитель один раз получает щит на 36. Важен порядок ударов отряда.",
    ..VARIANTS[2]
};
pub const APPROACHES_ENABLED: bool = true;

const APPROACH_WINS: [Route; 2] = [(7, 0), (4, 0)];

const fn approach(
    route: u8,
    condition: &'static str,
    title: &'static str,
    danger: &'static str,
) -> Variant {
    Variant {
        location_id: 14,
        location: "Речная застава",
        condition,
        ..original(route, title, danger, Some(APPROACH_WINS[0]))
    }
}
pub const APPROACHES: [Variant; 2] = [
    approach(
        8,
        "water",
        "У воды",
        "В первом зале обход на 6 и прямой удар на 2. В финале щит на 24.",
    ),
    approach(
        9,
        "workshop",
        "У мастерских",
        "В первом зале два прямых удара по 4. В финале щит на 24.",
    ),
];
pub fn approaches_open(wins: &Wins) -> bool {
    APPROACH_WINS
        .into_iter()
        .all(|(r, d)| completed(wins, r, d).is_some_and(|n| n > 0))
}

const CROSSFIRE_VERSION: u16 = 4;

pub const CROSSFIRE_ENABLED: bool = true;
pub const CROSSFIRE: Variant = Variant {
    location_id: 13,
    location: "Переправа",
    route: 7,
    difficulty: 0,
    condition: "crossfire",
    scene_id: 7,
    battle_id: 7,
    pool_id: 7,
    unlock: Some((1, 0)),
    repeat_gate: RepeatGate::Victory,
    title: "Переправа",
    danger: "Удар в тыл чередуется с парной атакой по переднему ряду. В финале щит на 38 ед.",
};

/// Включается вместе с проверкой тренировки в кампании и тактическим стартом.
pub const PRACTICE_ENABLED: bool = true;

const PRACTICE_BASE: Variant = Variant {
    location_id: 12,
    location: "Учебный двор",
    route: 6,
    difficulty: 0,
    condition: "practice",
    scene_id: 6,
    battle_id: 6,
    pool_id: 3,
    unlock: None,
    repeat_gate: RepeatGate::Victory,
    title: "Учебный двор",
    danger: "Две цели в первом зале. В третьем зале щит поглощает 36 ед. урона.",
};
pub const PRACTICE: [Variant; 2] = [
    PRACTICE_BASE,
    Variant {
        difficulty: 1,
        condition: "practice_hard",
        pool_id: 4,
        unlock: Some((6, 0)),
        danger: "Две цели в первом зале. В третьем зале щит поглощает 100 ед. урона.",
        ..PRACTICE_BASE
    },
];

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

// Дополнительные предложения используют существующие сцены и таблицы.
// Версию уже выданного назначения разрешаем только по полному ключу.
#[derive(Clone, Copy)]
struct Addition {
    variant: Variant,
    version: u16,
    reward: Reward,
    detail: &'static str,
}

impl Addition {
    fn pool(&self) -> Option<Table> {
        super::expansion_pool(self.variant.pool_id)
    }

    fn key(&self) -> Key {
        Key {
            route: self.variant.route,
            difficulty: self.variant.difficulty,
            version: self.version,
        }
    }
}

const ADDITIONS: &[Addition] = &[Addition {
    variant: Variant {
        route: 10,
        title: "Отборная партия",
        pool_id: 6,
        unlock: Some((4, 1)),
        ..VARIANTS[4]
    },
    version: 7,
    reward: Reward {
        gold: 6,
        experience: 30,
    },
    detail: "В тюках чаще попадаются редкие перчатки. Но плата ниже.",
}];

// Разрешены только ссылки назад. Если запись ошибочна, она не должна
// попасть на карту даже как закрытая строка или вытеснить прежнюю пару.
fn checked_additions(
    base: impl Iterator<Item = Variant>,
    reserved_through: u16,
    rows: &[Addition],
) -> Option<&[Addition]> {
    let mut pairs: std::collections::BTreeSet<_> = base.map(|v| (v.route, v.difficulty)).collect();
    for (index, row) in rows.iter().enumerate() {
        let v = row.variant;
        let known_scene = VARIANTS.iter().any(|base| {
            (
                base.location_id,
                base.scene_id,
                base.battle_id,
                base.condition,
                base.difficulty,
            ) == (
                v.location_id,
                v.scene_id,
                v.battle_id,
                v.condition,
                v.difficulty,
            )
        });
        if !known_scene
            || v.title.trim().is_empty()
            || row.version <= reserved_through
            || rows[..index]
                .iter()
                .any(|prior| prior.version == row.version)
            || !v.unlock.is_some_and(|required| pairs.contains(&required))
            || !pairs.insert((v.route, v.difficulty))
        {
            return None;
        }
        row.pool()?;
    }
    Some(rows)
}

fn additions() -> &'static [Addition] {
    static VALID: std::sync::LazyLock<&[Addition]> = std::sync::LazyLock::new(|| {
        checked_additions(base_variants(), RETINUE_VERSION, ADDITIONS).unwrap_or_default()
    });
    *VALID
}

fn resolve(rows: &[Addition], key: Key) -> Option<&Addition> {
    rows.iter().find(|row| row.key() == key)
}

fn base_variants() -> impl Iterator<Item = Variant> {
    VARIANTS
        .into_iter()
        .chain(PRACTICE.into_iter().filter(|_| PRACTICE_ENABLED))
        .chain(CROSSFIRE_ENABLED.then_some(CROSSFIRE))
        .chain(APPROACHES.into_iter().filter(|_| APPROACHES_ENABLED))
        .chain(RETINUE_ENABLED.then_some(RETINUE))
}

pub fn variants() -> impl Iterator<Item = Variant> {
    base_variants().chain(additions().iter().map(|row| row.variant))
}

/// На карте соединяются места, а не варианты сложности одного места.
/// Концы берём только из открытой части текущего снимка.
pub fn open_edges(open: &[Variant]) -> Vec<(u8, u8)> {
    let mut edges = Vec::new();
    for target in open {
        let required = if APPROACHES.contains(target) {
            APPROACH_WINS.as_slice()
        } else {
            target.unlock.as_slice()
        };
        for &pair in required {
            let Some(source) = open.iter().find(|v| (v.route, v.difficulty) == pair) else {
                continue;
            };
            let edge = (source.location_id, target.location_id);
            if edge.0 != edge.1 && !edges.contains(&edge) {
                edges.push(edge);
            }
        }
    }
    edges
}

pub fn get(route: u8, difficulty: u8) -> Option<Variant> {
    variants().find(|v| (v.route, v.difficulty) == (route, difficulty))
}

pub fn latest(route: u8, difficulty: u8) -> Option<Key> {
    get(route, difficulty).map(grant_key)
}

fn grant_key(v: Variant) -> Key {
    if let Some(row) = additions().iter().find(|row| row.variant == v) {
        return row.key();
    }
    let Variant {
        route, difficulty, ..
    } = v;
    Key {
        route,
        difficulty,
        version: match route {
            2 if difficulty == 1 => RETINUE_VERSION,
            0..=2 => grants::ORIGINAL,
            6 => PRACTICE_VERSION,
            7 => CROSSFIRE_VERSION,
            8 | 9 => APPROACH_VERSION,
            _ => EXPANSION,
        },
    }
}

pub fn reward(key: Key) -> Option<Reward> {
    if let Some(row) = resolve(additions(), key) {
        return Some(row.reward);
    }
    match (key.version, key.route, key.difficulty) {
        (grants::ORIGINAL, 0..=2, 0) => grants::V1.get(usize::from(key.route)).copied(),
        (RETINUE_VERSION, 2, 1) => Some(Reward {
            gold: 13,
            experience: 70,
        }),
        (APPROACH_VERSION, 8 | 9, 0) => Some(Reward {
            gold: 12,
            experience: 65,
        }),
        (CROSSFIRE_VERSION, 7, 0) => Some(Reward {
            gold: 8,
            experience: 45,
        }),
        (PRACTICE_VERSION, 6, 0) => Some(Reward {
            gold: 6,
            experience: 30,
        }),
        (PRACTICE_VERSION, 6, 1) => Some(Reward {
            gold: 9,
            experience: 50,
        }),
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
    if let Some(row) = resolve(additions(), key) {
        return row.pool();
    }
    reward(key)?;
    match key.version {
        grants::ORIGINAL => super::table(key.route, completed),
        EXPANSION => super::expansion_pool(get(key.route, key.difficulty)?.pool_id),
        RETINUE_VERSION => super::expansion_pool(RETINUE.pool_id),
        APPROACH_VERSION => super::expansion_pool(key.route),
        CROSSFIRE_VERSION => super::expansion_pool(CROSSFIRE.pool_id),
        PRACTICE_VERSION => {
            super::expansion_pool(PRACTICE.get(usize::from(key.difficulty))?.pool_id)
        }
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
    /// Временный запрет отправки не закрывает уже открытое место.
    pub unlocked: bool,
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
    /// Дополнительные работы не занимают строку карты до выполнения условия.
    pub fn visible_on_map(&self) -> bool {
        self.unlocked || resolve(additions(), self.grant).is_none()
    }

    pub fn detail(&self) -> Option<&'static str> {
        resolve(additions(), self.grant)
            .filter(|_| self.unlocked)
            .map(|row| row.detail)
    }

    pub fn new(
        prefix: &str,
        wins: &Wins,
        v: Variant,
        drill: bool,
        training_busy: bool,
    ) -> Result<Self, &'static str> {
        Self::with_training(prefix, wins, v, drill, training_busy, false)
    }

    /// Явный контекст для новых предложений. У старых вызовов нет сведений
    /// о тренировке, поэтому они не могут открыть испытание.
    pub fn with_training(
        prefix: &str,
        wins: &Wins,
        v: Variant,
        drill: bool,
        training_busy: bool,
        training: bool,
    ) -> Result<Self, &'static str> {
        let extra = additions().iter().find(|row| row.variant == v);
        if prefix.is_empty()
            || !(VARIANTS.contains(&v)
                || PRACTICE.contains(&v)
                || v == CROSSFIRE
                || APPROACHES.contains(&v)
                || v == RETINUE
                || extra.is_some())
        {
            return Err(INVALID);
        }
        Self::build(prefix, wins, v, drill, training_busy, training, extra)
    }

    fn build(
        prefix: &str,
        wins: &Wins,
        v: Variant,
        drill: bool,
        training_busy: bool,
        training: bool,
        extra: Option<&Addition>,
    ) -> Result<Self, &'static str> {
        let grant = extra.map_or_else(|| grant_key(v), Addition::key);
        let count = completed(wins, v.route, v.difficulty).ok_or(INVALID)?;
        let mut locked_reason = "";
        if APPROACHES.contains(&v) && !approaches_open(wins) {
            locked_reason = "Пройдите Переправу и Канатную мастерскую на обычной сложности.";
        } else if v.route == 6 && !training {
            locked_reason = "Сначала откройте тренировку.";
        } else if let Some((route, difficulty)) = v.unlock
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
            let pool = match extra {
                Some(row) => row.pool(),
                None => table(grant, count),
            }
            .ok_or(INVALID)?;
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
            reward: match extra {
                Some(row) => row.reward,
                None => reward(grant).ok_or(INVALID)?,
            },
            unlocked: !hidden,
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
    source_with_training(wins, missing, training_busy, variants, false)
}

pub fn source_with_training(
    wins: &Wins,
    missing: Amount,
    training_busy: bool,
    variants: impl IntoIterator<Item = Variant>,
    training: bool,
) -> Option<Route> {
    if missing == Amount::default() {
        return None;
    }
    variants
        .into_iter()
        .filter_map(|v| {
            let offer =
                Offer::with_training("source", wins, v, false, training_busy, training).ok()?;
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
