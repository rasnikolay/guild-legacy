//! У каждой земли один ресурс и одно место караула. Время в секундах
//! с той же шкалы, что у походов. Снимок для экрана не двигает границу.
mod orders;
mod works;
pub use orders::GuildOrder;
pub use works::{Work, YardWork};

use crate::{
    campaign::{Error, FOUNDER, State},
    elapsed::{Elapsed, Event},
    ids::HeroId,
};

/// Название участка и причина отказа относятся к одному месту в сохранении.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct Site {
    pub key: &'static str,
    pub name: &'static str,
    pub guard_reason: &'static str,
}

macro_rules! site {
    ($key:literal, $name:literal) => {
        Site {
            key: $key,
            name: $name,
            guard_reason: concat!("Караул · ", $name),
        }
    };
}

const SITES: [Site; 6] = [
    site!("wood", "Лес"),
    site!("stone", "Каменоломня"),
    site!("wheat", "Поля"),
    site!("marble", "Мраморный карьер"),
    site!("silver_ore", "Серебряный рудник"),
    site!("gold_ore", "Золотой рудник"),
];

/// Снимок для проверки занятости без часов, ставок и запасов.
#[derive(Default, Debug, Eq, PartialEq)]
pub(crate) struct Guards([Option<HeroId>; 6]);

impl Guards {
    pub(crate) fn heroes(&self) -> impl Iterator<Item = HeroId> + '_ {
        self.0.iter().flatten().copied()
    }

    pub(crate) fn site(&self, hero: HeroId) -> Option<Site> {
        self.0
            .iter()
            .position(|&id| id == Some(hero))
            .map(|i| SITES[i])
    }
}

// Пробные ставки в минуту. Версия правил входит в запись земель.
const RATES: [u64; 6] = [12, 8, 10, 6, 4, 2];
const DURATION: u64 = 30;
const COST: [[u64; 6]; 6] = [
    [6, 4, 0, 0, 0, 0],
    [6, 4, 0, 0, 0, 0],
    [0, 0, 5, 0, 0, 0],
    [0, 0, 0, 3, 0, 0],
    [0, 0, 0, 0, 2, 0],
    [0, 0, 0, 0, 0, 1],
];
const INVALID: &str = "Проверьте владения и время караула.";
const BUSY: &str = "Для караула нужен свободный спутник.";

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Action {
    Assign(usize, HeroId),
    Recall(usize),
    Upgrade(usize),
    Build(usize),
    Assist(usize),
    Fulfill(usize),
    FulfillBatch { index: usize, count: u8 },
    Settle,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct Plot {
    pub index: usize,
    pub name: &'static str,
    pub key: &'static str,
    pub owned: bool,
    pub guard: Option<HeroId>,
    pub stock: u64,
    pub rate: u64,
    pub base_rate: u64,
    pub upgraded_rate: u64,
    pub level: u8,
    pub cost: [u64; 6],
    pub duration_secs: u64,
    pub remaining_secs: u64,
    pub can_upgrade: bool,
}

#[derive(Clone, Copy, Debug, Default, Eq, PartialEq)]
pub struct Lands {
    pub through: u64,
    pub holdings: [Option<Holding>; 6],
    /// Число сдач по каждому рецепту в порядке версии земель.
    pub completed: [u64; 4],
    /// С первой партии считаем отдельно команды и комплекты. До неё
    /// каждой единице completed соответствовала одна команда.
    pub order_commands: Option<u64>,
    pub works: [Option<Work>; 2],
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct Holding {
    pub since: u64,
    pub guard: Option<HeroId>,
    /// Полное время под защитой. Доли единицы остаются в числителе
    /// даже при замене караула каждую секунду.
    pub worked: u64,
    pub upgrade: Option<Upgrade>,
}

/// У земли один заказ. Его наличие одновременно означает оплату. Срок и
/// новая ставка определяются версией правил, повторного списания при входе нет.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct Upgrade {
    pub ordered_at: u64,
    pub improved_secs: u64,
}

impl Upgrade {
    fn ready_at(self) -> u64 {
        // При создании и чтении снимка проверяем, что срок представим.
        self.ordered_at.saturating_add(DURATION)
    }
}

impl Holding {
    // На текущей границе это точная добыча. Для проверки прежнего платежа
    // считаем верхнюю границу, как если бы караул начинался без простоя.
    fn production(self, index: usize, at: u64, bonus: u128) -> u64 {
        let improved = self.upgrade.map_or(0, |u| u.improved_secs);
        let normal = (self.worked - improved).min(at.saturating_sub(self.since));
        let extra = self
            .upgrade
            .map_or(0, |u| improved.min(at.saturating_sub(u.ready_at())));
        // Ставки ниже 60 в минуту. Итог за u64 секунд помещается в u64.
        let units = u128::from(normal) * 2 + u128::from(extra) * 3;
        ((units * u128::from(RATES[index]) + bonus) / 120) as u64
    }
}

fn affordable(stock: [u64; 6], i: usize) -> bool {
    stock
        .into_iter()
        .zip(COST[i])
        .all(|(have, need)| have >= need)
}

impl Lands {
    pub(crate) fn guards(&self) -> Guards {
        Guards(self.holdings.each_ref().map(|p| p.and_then(|h| h.guard)))
    }

    pub(crate) fn validate(&self, state: &State) -> Result<(), &'static str> {
        if self.holdings.iter().all(Option::is_none) {
            return if *self == Self::default() {
                Ok(())
            } else {
                Err(INVALID)
            };
        }
        let mut first = self.through;
        let mut total = 0u128;
        for p in self.holdings.iter().flatten() {
            if p.since > self.through
                || p.worked > self.through - p.since
                || p.worked > state.revision.saturating_mul(crate::elapsed::LIMIT_SECS)
            {
                return Err(INVALID);
            }
            if let Some(u) = p.upgrade
                && (u.ordered_at < p.since
                    || u.ordered_at > self.through
                    || u.ordered_at.checked_add(DURATION).is_none()
                    || u.improved_secs > self.through.saturating_sub(u.ready_at())
                    || u.improved_secs > p.worked
                    || p.worked - u.improved_secs > u.ready_at() - p.since)
            {
                return Err(INVALID);
            }
            first = first.min(p.since);
            total += u128::from(p.worked);
        }
        let companions = &state.trails.company.companions;
        if companions.is_empty()
            || total > u128::from(self.through - first) * companions.len() as u128
            || self.guards().heroes().any(|id| {
                id == FOUNDER
                    || !companions.iter().any(|h| h.id == id)
                    || state.trails.chapters.line.contains(&id)
            })
        {
            return Err(INVALID);
        }
        for u in self.holdings.iter().flatten().filter_map(|p| p.upgrade) {
            self.after_upgrades(u.ordered_at).ok_or(INVALID)?;
        }
        self.validate_works(state.revision)?;
        self.validate_orders(state)
    }

    // У сдач нет дат. Не относим их задним числом к моменту стройки.
    // На текущей границе вычитаем и стройки, и все сдачи (см. stock).
    fn after_upgrades(&self, at: u64) -> Option<[u64; 6]> {
        let mut stock = std::array::from_fn(|i| {
            self.holdings[i].map_or(0, |p| p.production(i, at, self.work_production(i, at)))
        });
        for (i, plot) in self.holdings.iter().enumerate() {
            if plot
                .and_then(|p| p.upgrade)
                .is_some_and(|u| u.ordered_at <= at)
            {
                for (value, price) in stock.iter_mut().zip(COST[i]) {
                    *value = value.checked_sub(price)?;
                }
            }
        }
        self.charge_works(&mut stock, at)?;
        Some(stock)
    }

    fn order(&mut self, i: usize) -> Result<(), Error> {
        let stock = self.stock().ok_or(Error::Invalid(INVALID))?;
        let p = self
            .holdings
            .get_mut(i)
            .and_then(Option::as_mut)
            .ok_or(Error::Invalid("Сначала возьмите землю под защиту."))?;
        if p.upgrade.is_some() {
            return Err(Error::Invalid("Улучшение уже оплачено."));
        }
        if !affordable(stock, i) {
            return Err(Error::Invalid("Для улучшения не хватает материалов."));
        }
        self.through.checked_add(DURATION).ok_or(Error::Overflow)?;
        p.upgrade = Some(Upgrade {
            ordered_at: self.through,
            improved_secs: 0,
        });
        Ok(())
    }

    fn plot_rate(&self, index: usize) -> u64 {
        let upgraded = self.holdings[index]
            .and_then(|p| p.upgrade)
            .is_some_and(|u| u.ready_at() <= self.through);
        if upgraded {
            RATES[index] * 3 / 2 + self.bonus_rate(index)
        } else {
            RATES[index]
        }
    }

    fn advance(&mut self, now: u64) {
        // Один интервал между подтверждёнными записями. Излишек за пределом
        // пропускаем навсегда, при откате граница остаётся прежней.
        let clock = Elapsed::default().propose(self.through, Event::Enable).next;
        let tick = clock.propose(now, Event::NextInterval);
        for p in self.holdings.iter_mut().flatten() {
            if p.guard.is_some() {
                // Проверено worked <= through - since, кредит не больше now - through.
                p.worked += tick.credited_secs;
                if let Some(u) = &mut p.upgrade {
                    let wait = u.ready_at().saturating_sub(self.through);
                    u.improved_secs += tick.credited_secs.saturating_sub(wait);
                }
            }
        }
        self.advance_works(tick.credited_secs);
        self.through = tick.next.confirmed_through();
    }
}

impl State {
    pub fn on_guard(&self, hero: HeroId) -> bool {
        self.guard_site(hero).is_some()
    }

    pub fn guard_site(&self, hero: HeroId) -> Option<Site> {
        self.trails.lands.guards().site(hero)
    }

    pub fn land_views(&self, now: u64) -> [Plot; 6] {
        let mut lands = self.trails.lands;
        lands.advance(now);
        let stock = lands.stock().unwrap_or_default();
        std::array::from_fn(|index| {
            let holding = lands.holdings[index];
            let guard = holding.and_then(|p| p.guard);
            let upgrade = holding.and_then(|p| p.upgrade);
            let remaining_secs = upgrade.map_or(0, |u| u.ready_at().saturating_sub(lands.through));
            let complete = upgrade.is_some() && remaining_secs == 0;
            let upgraded_rate = RATES[index] * 3 / 2 + lands.bonus_rate(index);
            let base_rate = lands.plot_rate(index);
            Plot {
                index,
                key: SITES[index].key,
                name: SITES[index].name,
                owned: holding.is_some(),
                guard,
                stock: stock[index],
                upgraded_rate,
                duration_secs: DURATION,
                remaining_secs,
                cost: if upgrade.is_some() {
                    [0; 6]
                } else {
                    COST[index]
                },
                level: u8::from(complete),
                can_upgrade: holding.is_some()
                    && upgrade.is_none()
                    && affordable(stock, index)
                    && lands.through.checked_add(DURATION).is_some(),
                rate: if guard.is_some() { base_rate } else { 0 },
                base_rate,
            }
        })
    }

    pub fn apply_land(
        &self,
        revision: u64,
        now: u64,
        action: Action,
    ) -> Result<Option<Self>, Error> {
        if revision != self.revision {
            return Err(Error::StaleRevision);
        }
        self.validate().map_err(Error::Invalid)?;
        let mut next = self.clone();
        let lands = &mut next.trails.lands;
        lands.advance(now);
        match action {
            Action::Upgrade(i) => lands.order(i)?,
            Action::Build(i) => lands.build(i)?,
            Action::Assist(i) => lands.assist(i)?,
            Action::Fulfill(index) => next.fulfill_order(index, 1)?,
            Action::FulfillBatch { index, count } => {
                if count < 2 {
                    return Err(Error::Invalid(
                        "Для партии нужно не меньше двух комплектов.",
                    ));
                }
                next.fulfill_order(index, count)?;
            }
            Action::Settle => {
                let prior = &self.trails.lands;
                let pending = prior.work_pending()
                    || prior
                        .holdings
                        .iter()
                        .flatten()
                        .any(|p| p.upgrade.is_some_and(|u| u.ready_at() > prior.through));
                if lands.through == prior.through || (!pending && lands.holdings == prior.holdings)
                {
                    return Ok(None);
                }
            }
            Action::Assign(i, hero) => {
                if hero == FOUNDER
                    || !self.trails.company.companions.iter().any(|h| h.id == hero)
                    || self
                        .locks()
                        .map_err(Error::Invalid)?
                        .busy()
                        .heroes
                        .contains(&hero)
                {
                    return Err(Error::Invalid(BUSY));
                }
                let plot = lands.holdings.get_mut(i).ok_or(Error::Invalid(INVALID))?;
                plot.get_or_insert(Holding {
                    since: lands.through,
                    guard: None,
                    worked: 0,
                    upgrade: None,
                })
                .guard = Some(hero);
                next.trails.chapters.line.retain(|&id| id != hero);
            }
            Action::Recall(i) => {
                lands
                    .holdings
                    .get_mut(i)
                    .and_then(Option::as_mut)
                    .and_then(|p| p.guard.take())
                    .ok_or(Error::Invalid("На земле нет караула."))?;
            }
        }
        next.revision = revision.checked_add(1).ok_or(Error::Overflow)?;
        next.check_remaining_writes()?;
        next.validate().map_err(Error::Invalid)?;
        Ok(Some(next))
    }
}

#[cfg(test)]
mod tests;
