//! Круг гильдии. Идентификаторы закреплены в каталоге и переживают перестановку узлов на экране.
use crate::{
    campaign::{FOUNDER, State},
    ids::HeroId,
};
use std::collections::{BTreeMap, BTreeSet};

mod graph;
mod receipts;
pub use graph::{LINKS, TALENTS};

pub const COUNT: usize = 373;
pub const ALL_POINTS: u16 = 3168;
pub const ALL_RANKS: u16 = 3072;
const START: u16 = 4;
const INVALID: &str = "Некорректное состояние круга гильдии.";
const ROUTE: &str = "Выберите непрерывный путь от изученного таланта.";
const COST: &str = "Для этого пути не хватает очков гильдии.";
const RANK: &str = "Проверьте выбранное число рангов.";

#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct Circle {
    ranks: BTreeMap<u16, u8>,
    // Уровень фиксируется до возвращения последней группы, чтобы не менять начатые бои.
    attuned: u8,
    metal_parts: u8,
    /// Отдельные записи позволяют показать доход отчёта после перенастройки круга.
    payouts: BTreeMap<u64, u64>,
    series: BTreeMap<u64, u64>,
}

#[derive(Clone, Debug, Eq, PartialEq)]
pub enum Change {
    Learn { path: Vec<u16>, quantity: u8 },
    Reset,
}

#[derive(Clone, Copy, Default, Debug, Eq, PartialEq)]
pub struct Bonuses {
    pub attack: u32,
    pub health: u32,
    pub single: u32,
    pub group: u32,
    pub shield: u32,
    pub pace: u8,
    pub echo: bool,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Gift {
    Heart,
    Attack,
    Health,
    Single,
    Group,
    Shield,
    Vanguard,
    Duel,
    Guard,
    Volley,
    Echo,
    Rally,
    Metal,
    Alone,
    Together,
    Leader,
    Escort,
    Caravan,
    Watch,
    Exchange,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct Talent {
    pub group: i8,
    pub tier: i8,
    pub max: u8,
    pub cost: u8,
    pub gift: Gift,
}

impl Talent {
    const fn new(group: i8, tier: i8, max: u8, cost: u8, gift: Gift) -> Self {
        Self {
            group,
            tier,
            max,
            cost,
            gift,
        }
    }

    pub fn value(self) -> u32 {
        if self.group == 3 {
            return match self.gift {
                Gift::Metal => {
                    if self.tier < 0 {
                        5
                    } else {
                        20
                    }
                }
                Gift::Caravan => 100,
                Gift::Watch | Gift::Exchange => 200,
                _ => {
                    if self.tier < 0 {
                        10
                    } else {
                        50
                    }
                }
            };
        }
        let base = if self.tier == 3 {
            4
        } else if self.tier > 0 {
            2
        } else {
            1
        };
        if self.gift == Gift::Health {
            base * 2
        } else {
            base
        }
    }
}

pub fn level(wins: u64) -> u8 {
    1 + wins.div_ceil(5).min(99) as u8
}

pub fn earned(wins: u64) -> u16 {
    START + wins.min(u64::from(ALL_POINTS - START)) as u16
}

pub fn locked(state: &State) -> Option<&'static str> {
    let c = &state.trails.company;
    if state.active.is_some() || !c.runs.is_empty() || !c.bonuses.is_empty() {
        Some("Изменить круг можно после возвращения всех отрядов.")
    } else if !state.trails.chapters.farms.is_empty() {
        Some("Отзовите отряды с фарма перед изменением круга.")
    } else {
        None
    }
}

pub(crate) fn apply(state: &mut State, change: Change) -> Result<(), &'static str> {
    if let Some(reason) = locked(state) {
        return Err(reason);
    }
    let wins = state.treasury.wins();
    let circle = &mut state.circle;
    match change {
        Change::Learn { path, quantity } => circle.learn(wins, &path, quantity),
        Change::Reset => {
            if circle.ranks.is_empty() {
                return Err("В круге пока нет изученных талантов.");
            }
            circle.ranks.clear();
            circle.attuned = 0;
            // Доли уже выданы за победы, сброс рангов их не аннулирует.
            Ok(())
        }
    }
}

fn linked(a: u16, b: u16) -> bool {
    adjacent(a).contains(&b)
}

fn adjacent(id: u16) -> &'static [u16] {
    use std::sync::OnceLock;
    static GRAPH: OnceLock<[Vec<u16>; COUNT]> = OnceLock::new();
    let graph = GRAPH.get_or_init(|| {
        let mut rows = std::array::from_fn(|_| Vec::new());
        for &(a, b, _) in &LINKS {
            rows[a as usize].push(b);
            rows[b as usize].push(a);
        }
        rows
    });
    &graph[id as usize]
}

impl Circle {
    pub fn is_empty(&self) -> bool {
        self.ranks.is_empty()
            && self.attuned == 0
            && self.metal_parts == 0
            && self.payouts.is_empty()
            && self.series.is_empty()
    }

    pub fn restore(
        rows: &[(u16, u8)],
        attuned: u8,
        metal_parts: u8,
        wins: u64,
    ) -> Result<Self, &'static str> {
        Self::restore_with_receipts(rows, attuned, metal_parts, wins, &[], &[])
    }

    pub fn restore_with_receipts(
        rows: &[(u16, u8)],
        attuned: u8,
        metal_parts: u8,
        wins: u64,
        payouts: &[(u64, u64)],
        series: &[(u64, u64)],
    ) -> Result<Self, &'static str> {
        if rows.len() >= COUNT || rows.windows(2).any(|w| w[0].0 >= w[1].0) {
            return Err(INVALID);
        }
        let circle = Self {
            ranks: rows.iter().copied().collect(),
            attuned,
            metal_parts,
            payouts: receipts::read(payouts, 3)?,
            series: receipts::read(series, 6)?,
        };
        circle.validate(wins)?;
        if circle.is_empty() {
            return Err(INVALID);
        }
        Ok(circle)
    }

    pub fn ranks(&self) -> impl Iterator<Item = (u16, u8)> + '_ {
        self.ranks.iter().map(|(&id, &rank)| (id, rank))
    }

    pub fn attuned(&self) -> u8 {
        self.attuned
    }
    pub fn metal_parts(&self) -> u8 {
        self.metal_parts
    }

    pub fn rank(&self, id: u16) -> u8 {
        if id == 0 {
            1
        } else {
            self.ranks.get(&id).copied().unwrap_or_default()
        }
    }

    pub fn spent(&self) -> u16 {
        self.ranks()
            .map(|(id, r)| u16::from(TALENTS[id as usize].cost) * u16::from(r))
            .sum()
    }

    pub fn points(&self, wins: u64) -> u16 {
        earned(wins).saturating_sub(self.spent())
    }

    pub(crate) fn align(&mut self, wins: u64) {
        if !self.ranks.is_empty() {
            self.attuned = level(wins);
        }
    }

    fn learn(&mut self, wins: u64, path: &[u16], quantity: u8) -> Result<(), &'static str> {
        if path.is_empty() || path.len() >= COUNT || quantity == 0 {
            return Err(RANK);
        }
        let mut seen = BTreeSet::new();
        let mut price = 0;
        for (i, &id) in path.iter().enumerate() {
            let Some(t) = TALENTS.get(id as usize) else {
                return Err(ROUTE);
            };
            if id == 0 || !seen.insert(id) {
                return Err(ROUTE);
            }
            let old = self.rank(id);
            if old > 0 {
                if path.len() != 1 {
                    return Err(ROUTE);
                }
            } else if i > 0 {
                if !linked(path[i - 1], id) {
                    return Err(ROUTE);
                }
            } else if !adjacent(id).iter().any(|&v| self.rank(v) > 0) {
                return Err(ROUTE);
            }
            let add = if i + 1 == path.len() { quantity } else { 1 };
            if add > t.max - old {
                return Err(RANK);
            }
            price += u16::from(add) * u16::from(t.cost);
        }
        if price > self.points(wins) {
            return Err(COST);
        }
        for (i, &id) in path.iter().enumerate() {
            *self.ranks.entry(id).or_default() += if i + 1 == path.len() { quantity } else { 1 };
        }
        self.align(wins);
        Ok(())
    }

    pub(crate) fn validate(&self, wins: u64) -> Result<(), &'static str> {
        if self.ranks.is_empty() != (self.attuned == 0)
            || self.attuned > level(wins)
            || self.metal_parts >= 100
            || (wins == 0 && self.metal_parts != 0)
            || self.ranks().any(|(id, r)| {
                id == 0 || r == 0 || TALENTS.get(id as usize).is_none_or(|t| r > t.max)
            })
            || self.spent() > earned(wins)
        {
            return Err(INVALID);
        }
        if self.ranks.is_empty() {
            return Ok(());
        }
        let mut reached = [false; COUNT];
        reached[0] = true;
        let mut stack = vec![0];
        while let Some(at) = stack.pop() {
            for &other in adjacent(at) {
                if !reached[other as usize] && self.rank(other) > 0 {
                    reached[other as usize] = true;
                    stack.push(other);
                }
            }
        }
        if self.ranks.keys().any(|&id| !reached[id as usize]) {
            return Err(INVALID);
        }
        Ok(())
    }

    pub fn bonuses(&self, hero: HeroId) -> Bonuses {
        let mut out = Bonuses {
            health: self.attuned.into(),
            pace: self.attuned.min(25),
            ..Default::default()
        };
        for (id, r) in self.ranks() {
            let t = TALENTS[id as usize];
            if !(t.group == 2 || t.group == i8::from(hero != FOUNDER)) {
                continue;
            }
            let n = t.value() * u32::from(r);
            match t.gift {
                Gift::Attack => out.attack += n,
                Gift::Health => out.health += n,
                Gift::Single => out.single += n,
                Gift::Group => out.group += n,
                Gift::Shield => out.shield += n,
                Gift::Vanguard => {
                    out.attack += n;
                    out.health += 3 * n;
                }
                Gift::Duel => {
                    out.shield += n;
                    out.single += n;
                }
                Gift::Guard => {
                    out.health += 4 * n;
                    out.shield += n;
                }
                Gift::Volley => {
                    out.attack += n;
                    out.group += n;
                }
                Gift::Rally => {
                    out.group += n;
                    out.single += n;
                    out.health += 2 * n;
                }
                Gift::Echo => out.echo = true,
                _ => unreachable!("Неверная группа боевого усиления"),
            }
        }
        out
    }

    /// Выдача идёт только при расчёте победы. Предпросмотр и чтение истории её не повторяют.
    pub fn harvest(&self, heroes: usize, founder: bool) -> u32 {
        self.ranks()
            .filter_map(|(id, r)| {
                let t = TALENTS[id as usize];
                let applies = match t.gift {
                    Gift::Metal | Gift::Caravan => true,
                    Gift::Alone | Gift::Watch => heroes == 1,
                    Gift::Exchange => heroes > 1 && founder,
                    Gift::Together => heroes > 1,
                    Gift::Leader => founder,
                    Gift::Escort => heroes > usize::from(founder),
                    _ => false,
                };
                applies.then(|| t.value() * u32::from(r))
            })
            .sum()
    }

    pub(crate) fn award(&mut self, heroes: usize, founder: bool) -> u64 {
        let total = u32::from(self.metal_parts) + self.harvest(heroes, founder);
        self.metal_parts = (total % 100) as u8;
        u64::from(total / 100)
    }
}

#[cfg(test)]
mod tests;
