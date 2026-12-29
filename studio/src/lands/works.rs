//! Одна стройка на двор. Дата готовности выводится из той же записи,
//! что и расход, а добавочная добыча зависит от секунд караула после неё.
use super::{Error, INVALID, Lands, RATES, State};

const PRICE: [u64; 6] = [18, 12, 0, 0, 0, 0];
const UNKNOWN: &str = "Неизвестная постройка.";
const NOT_RUNNING: &str = "На этом месте нет текущей стройки.";

struct Plan {
    key: &'static str,
    name: &'static str,
    duration: u64,
    bonus: u64,
}

// Индекс совпадает с участком, получающим прибавку.
const PLANS: [Plan; 2] = [
    Plan {
        key: "sawmill",
        name: "Лесопилка",
        duration: 30,
        bonus: 6,
    },
    Plan {
        key: "stoneworks",
        name: "Камнерезная мастерская",
        duration: 35,
        bonus: 4,
    },
];

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct Work {
    pub ordered_at: u64,
    pub assists: u8,
    /// Часть improved_secs после завершения этой стройки.
    pub guarded_secs: u64,
}

impl Work {
    fn ready_at(self, i: usize) -> u64 {
        // Проверяем представимость исходного срока даже после помощи.
        self.ordered_at
            .saturating_add(PLANS[i].duration)
            .saturating_sub(self.assists.into())
    }
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct YardWork {
    pub index: usize,
    pub key: &'static str,
    pub name: &'static str,
    pub resource_index: usize,
    pub cost: [u64; 6],
    pub deficit: [u64; 6],
    pub duration_secs: u64,
    pub remaining_secs: u64,
    pub built: bool,
    pub can_build: bool,
    pub can_assist: bool,
    pub reason: &'static str,
    pub bonus_rate: u64,
    pub rate: u64,
    pub future_rate: u64,
}

impl Lands {
    pub(super) fn work_pending(&self) -> bool {
        self.works
            .iter()
            .enumerate()
            .any(|(i, w)| w.is_some_and(|w| w.ready_at(i) > self.through))
    }

    fn improved_pair(&self, at: u64) -> bool {
        self.holdings[..2].iter().all(|p| {
            p.and_then(|p| p.upgrade)
                .is_some_and(|u| u.ready_at() <= at)
        })
    }

    pub(super) fn validate_works(&self, revision: u64) -> Result<(), &'static str> {
        if self.works == [None; 2] {
            return Ok(());
        }
        if let [Some(a), Some(b)] = self.works
            && a.ready_at(0) > b.ordered_at
            && b.ready_at(1) > a.ordered_at
        {
            return Err(INVALID);
        }
        // Как минимум два назначения и две оплаты улучшений. Помощь, стройки
        // и сдачи не могут занимать одну и ту же ревизию.
        let mut writes = 4 + self
            .order_commands
            .map(u128::from)
            .unwrap_or_else(|| self.completed.into_iter().map(u128::from).sum::<u128>());
        for (i, w) in self.works.iter().enumerate() {
            let Some(w) = w else { continue };
            let u = self.holdings[i].and_then(|p| p.upgrade).ok_or(INVALID)?;
            let duration = PLANS[i].duration;
            if w.ordered_at > self.through
                || !self.improved_pair(w.ordered_at)
                || w.ordered_at.checked_add(duration).is_none()
                || u64::from(w.assists) > duration
                || w.guarded_secs > self.through.saturating_sub(w.ready_at(i))
                || w.guarded_secs > u.improved_secs
                || u.improved_secs - w.guarded_secs > w.ready_at(i) - u.ready_at()
            {
                return Err(INVALID);
            }
            writes += 1 + u128::from(w.assists);
            self.after_upgrades(w.ordered_at).ok_or(INVALID)?;
        }
        if writes > u128::from(revision) {
            return Err(INVALID);
        }
        Ok(())
    }

    // Числитель в тех же долях (1/120), что и у обычной добычи.
    pub(super) fn work_production(&self, i: usize, at: u64) -> u128 {
        let Some(Some(w)) = self.works.get(i) else {
            return 0;
        };
        let secs = w.guarded_secs.min(at.saturating_sub(w.ready_at(i)));
        u128::from(secs) * 2 * u128::from(PLANS[i].bonus)
    }

    pub(super) fn charge_works(&self, stock: &mut [u64; 6], at: u64) -> Option<()> {
        for w in self.works.iter().flatten() {
            if w.ordered_at <= at {
                for (value, price) in stock.iter_mut().zip(PRICE) {
                    *value = value.checked_sub(price)?;
                }
            }
        }
        Some(())
    }

    pub(super) fn advance_works(&mut self, credited: u64) {
        for (i, w) in self.works.iter_mut().enumerate() {
            if let Some(w) = w
                && self.holdings[i].is_some_and(|p| p.guard.is_some())
            {
                let wait = w.ready_at(i).saturating_sub(self.through);
                w.guarded_secs += credited.saturating_sub(wait);
            }
        }
    }

    pub(super) fn bonus_rate(&self, i: usize) -> u64 {
        match self.works.get(i) {
            Some(Some(w)) if w.ready_at(i) <= self.through => PLANS[i].bonus,
            _ => 0,
        }
    }

    fn build_check(&self, i: usize, stock: [u64; 6]) -> Result<(), &'static str> {
        let plan = PLANS.get(i).ok_or(UNKNOWN)?;
        if let Some(w) = self.works[i] {
            return Err(if w.ready_at(i) <= self.through {
                "Уже построено."
            } else {
                "Стройка уже идёт."
            });
        }
        if self.work_pending() {
            return Err("Дождитесь окончания другой стройки.");
        }
        if !self.improved_pair(self.through) {
            return Err("Завершите улучшения леса и каменоломни.");
        }
        if stock.into_iter().zip(PRICE).any(|(have, need)| have < need) {
            return Err("Для стройки не хватает материалов.");
        }
        self.through
            .checked_add(plan.duration)
            .ok_or("Не удалось определить срок стройки.")?;
        Ok(())
    }

    pub(super) fn build(&mut self, i: usize) -> Result<(), Error> {
        self.build_check(i, self.stock().ok_or(Error::Invalid(INVALID))?)
            .map_err(Error::Invalid)?;
        self.works[i] = Some(Work {
            ordered_at: self.through,
            assists: 0,
            guarded_secs: 0,
        });
        Ok(())
    }

    pub(super) fn assist(&mut self, i: usize) -> Result<(), Error> {
        let w = self
            .works
            .get_mut(i)
            .ok_or(Error::Invalid(UNKNOWN))?
            .as_mut()
            .ok_or(Error::Invalid(NOT_RUNNING))?;
        if w.ready_at(i) <= self.through {
            return Err(Error::Invalid(NOT_RUNNING));
        }
        w.assists += 1;
        Ok(())
    }
}

impl State {
    pub fn yard_works(&self, now: u64) -> [YardWork; 2] {
        let mut lands = self.trails.lands;
        lands.advance(now);
        let stock = lands.stock().unwrap_or_default();
        let writable = self.revision.checked_add(1).is_some_and(|r| {
            self.run_ids().into_iter().all(|id| {
                self.context(id)
                    .and_then(|c| c.point.remaining_writes())
                    .and_then(|n| r.checked_add(n))
                    .is_some()
            })
        });
        std::array::from_fn(|i| {
            let plan = &PLANS[i];
            let work = lands.works[i];
            let remaining_secs = work.map_or(0, |w| w.ready_at(i).saturating_sub(lands.through));
            let guarded = lands.holdings[i].is_some_and(|p| p.guard.is_some());
            let reason = if !writable {
                "Нельзя сохранить следующую запись."
            } else {
                lands.build_check(i, stock).err().unwrap_or_default()
            };
            let rate = if guarded { lands.plot_rate(i) } else { 0 };
            YardWork {
                index: i,
                key: plan.key,
                name: plan.name,
                resource_index: i,
                cost: PRICE,
                deficit: std::array::from_fn(|j| {
                    if work.is_some() {
                        0
                    } else {
                        PRICE[j].saturating_sub(stock[j])
                    }
                }),
                duration_secs: plan.duration,
                remaining_secs,
                built: work.is_some() && remaining_secs == 0,
                can_build: reason.is_empty(),
                can_assist: writable && remaining_secs > 0,
                reason,
                bonus_rate: plan.bonus,
                rate,
                future_rate: if guarded {
                    RATES[i] * 3 / 2 + plan.bonus
                } else {
                    0
                },
            }
        })
    }
}
