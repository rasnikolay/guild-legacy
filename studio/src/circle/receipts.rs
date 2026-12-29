//! Поступления от круга отделены от неизменяемой награды за маршрут.
//! Ключ отдельной выплаты — номер попытки, ключ серии остаётся у задания.
use super::{BTreeMap, Circle, INVALID, State, TALENTS};
use crate::campaign::Error;

pub(super) fn read(rows: &[(u64, u64)], limit: usize) -> Result<BTreeMap<u64, u64>, &'static str> {
    if rows.len() > limit
        || rows.iter().any(|&(n, v)| n == 0 || v == 0)
        || rows.windows(2).any(|p| p[0].0 >= p[1].0)
    {
        return Err(INVALID);
    }
    Ok(rows.iter().copied().collect())
}

impl Circle {
    pub fn payout(&self, attempt: u64) -> u64 {
        self.payouts.get(&attempt).copied().unwrap_or_default()
    }

    pub fn series_income(&self, assignment: u64) -> u64 {
        self.series.get(&assignment).copied().unwrap_or_default()
    }

    pub fn payouts(&self) -> impl Iterator<Item = (u64, u64)> + '_ {
        self.payouts.iter().map(|(&n, &v)| (n, v))
    }

    pub fn series(&self) -> impl Iterator<Item = (u64, u64)> + '_ {
        self.series.iter().map(|(&n, &v)| (n, v))
    }
}

impl State {
    pub(crate) fn note_circle_reward(&mut self, n: u64, metal: u64) -> Result<(), Error> {
        if self.circle.payouts.insert(n, metal).is_some() {
            return Err(Error::StaleResult);
        }
        if let Some(order) = self.trails.company.series.orders.get(&n) {
            let sum = self.circle.series.entry(order.id).or_default();
            *sum = sum.checked_add(metal).ok_or(Error::Overflow)?;
        }
        Ok(())
    }

    /// Между двумя попытками повтора герои ещё заняты тем же заданием.
    /// Применяем выросший уровень после остановки последнего повтора.
    pub fn align_guild_level(&mut self) {
        if super::locked(self).is_none()
            && self
                .trails
                .company
                .series
                .orders
                .values()
                .all(|o| o.halt.is_some())
        {
            self.circle.align(self.treasury.wins());
        }
    }

    pub(crate) fn refresh_circle(&mut self) {
        self.align_guild_level();
        let c = &self.trails.company;
        self.circle.payouts.retain(|&n, _| {
            self.last.is_some_and(|e| e.attempt == n)
                || c.previous.iter().any(|r| r.end.attempt == n)
        });
        self.circle
            .series
            .retain(|&id, _| c.series.orders.values().any(|o| o.id == id));
    }

    pub(crate) fn check_circle_receipts(&self) -> Result<(), &'static str> {
        let c = &self.trails.company;
        if self.circle.payouts.is_empty() && self.circle.series.is_empty() {
            return Ok(());
        }
        let max = TALENTS
            .iter()
            .filter(|t| t.group == 3)
            .map(|&t| u64::from(t.value()) * u64::from(t.max))
            .sum::<u64>()
            .div_ceil(100);
        for (n, v) in self.circle.payouts() {
            let won = self
                .last
                .iter()
                .chain(c.previous.iter().map(|r| &r.end))
                .any(|e| e.attempt == n && e.reward.is_some());
            if !won
                || v > max
                || c.series
                    .orders
                    .get(&n)
                    .is_some_and(|o| self.circle.series_income(o.id) < v)
            {
                return Err(INVALID);
            }
        }
        for (id, v) in self.circle.series() {
            let o = c
                .series
                .orders
                .values()
                .find(|o| o.id == id)
                .ok_or(INVALID)?;
            let income = o.income.snapshot();
            if v > income.wins.saturating_mul(max) || income.metal.checked_add(v).is_none() {
                return Err(INVALID);
            }
        }
        Ok(())
    }
}
