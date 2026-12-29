//! У каждой земли один ресурс и одно место караула. Время в секундах
//! с той же шкалы, что у походов. Снимок для экрана не двигает границу.
use crate::{
    campaign::{Error, FOUNDER, State},
    elapsed::{Elapsed, Event},
    ids::HeroId,
};

const KEYS: [&str; 6] = ["wood", "stone", "wheat", "marble", "silver_ore", "gold_ore"];
// Пробные ставки в минуту. Версия правил входит в запись земель.
const RATES: [u64; 6] = [12, 8, 10, 6, 4, 2];
const INVALID: &str = "Проверьте владения и время караула.";
const BUSY: &str = "Для караула нужен свободный спутник.";

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Action {
    Assign(usize, HeroId),
    Recall(usize),
    Settle,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct Plot {
    pub index: usize,
    pub key: &'static str,
    pub owned: bool,
    pub guard: Option<HeroId>,
    pub stock: u64,
    pub rate: u64,
    pub base_rate: u64,
}

#[derive(Clone, Copy, Debug, Default, Eq, PartialEq)]
pub struct Lands {
    pub through: u64,
    pub holdings: [Option<Holding>; 6],
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct Holding {
    pub since: u64,
    pub guard: Option<HeroId>,
    /// Полное время под защитой. Доли единицы остаются в числителе
    /// даже при замене караула каждую секунду.
    pub worked: u64,
}

impl Lands {
    pub(crate) fn guards(&self) -> impl Iterator<Item = HeroId> + '_ {
        self.holdings.iter().flatten().filter_map(|p| p.guard)
    }

    pub(crate) fn validate(&self, state: &State) -> Result<(), &'static str> {
        if self.holdings.iter().all(Option::is_none) {
            return if self.through == 0 {
                Ok(())
            } else {
                Err(INVALID)
            };
        }
        let mut first = self.through;
        let mut total = 0u128;
        for p in self.holdings.iter().flatten() {
            if p.since > self.through || p.worked > self.through - p.since {
                return Err(INVALID);
            }
            first = first.min(p.since);
            total += u128::from(p.worked);
        }
        let companions = &state.trails.company.companions;
        if companions.is_empty()
            || total > u128::from(self.through - first) * companions.len() as u128
            || self.guards().any(|id| {
                id == FOUNDER
                    || !companions.iter().any(|h| h.id == id)
                    || state.trails.chapters.line.contains(&id)
            })
        {
            return Err(INVALID);
        }
        Ok(())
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
            }
        }
        self.through = tick.next.confirmed_through();
    }
}

impl State {
    pub fn on_guard(&self, hero: HeroId) -> bool {
        self.trails.lands.guards().any(|id| id == hero)
    }

    pub fn land_views(&self, now: u64) -> [Plot; 6] {
        let mut lands = self.trails.lands;
        lands.advance(now);
        std::array::from_fn(|index| {
            let holding = lands.holdings[index];
            let guard = holding.and_then(|p| p.guard);
            let base_rate = RATES[index];
            let worked = holding.map_or(0, |p| p.worked);
            Plot {
                index,
                key: KEYS[index],
                owned: holding.is_some(),
                guard,
                stock: (u128::from(worked) * u128::from(base_rate) / 60) as u64,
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
            Action::Settle => {
                if lands.holdings == self.trails.lands.holdings {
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
