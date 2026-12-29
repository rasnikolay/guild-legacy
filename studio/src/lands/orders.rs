//! Одна подтверждённая сдача меняет счётчик и казну в одной ревизии.
//! Запас выводится из добычи и расходов. При чтении награду не выдаём.
use super::{Error, INVALID, Lands, State};
use crate::treasury::{Amount, Treasury};

// Восемь часов по одному комплекту за пять минут. Это предел одной
// команды, остаток можно потратить при следующем подтверждении.
const MAX_COUNT: u8 = 96;

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct GuildOrder {
    pub index: usize,
    pub name: &'static str,
    pub cost: [u64; 6],
    pub deficit: [u64; 6],
    pub gold: u64,
    pub metal: u64,
    pub completed: u64,
    /// Цены и выплата указаны за один комплект.
    pub max_count: u8,
    pub can_fulfill: bool,
    pub reason: &'static str,
}

struct Recipe {
    name: &'static str,
    cost: [u64; 6],
    gold: u64,
    metal: u64,
}

// Версия земель 2. Каждая пара улучшенных участков даёт комплект за 5 минут.
// Менять цену или выплату старых сдач при добавлении рецептов нельзя.
const RECIPES: [Recipe; 4] = [
    Recipe {
        name: "Укрепление",
        cost: [90, 60, 0, 0, 0, 0],
        gold: 0,
        metal: 1,
    },
    Recipe {
        name: "Провиант",
        cost: [90, 0, 75, 0, 0, 0],
        gold: 6,
        metal: 0,
    },
    Recipe {
        name: "Отделка",
        cost: [0, 0, 0, 45, 30, 0],
        gold: 6,
        metal: 0,
    },
    Recipe {
        name: "Ювелирный заказ",
        cost: [0, 0, 0, 45, 0, 15],
        gold: 6,
        metal: 0,
    },
];

impl Recipe {
    fn requirements(&self, lands: &Lands, treasury: Treasury) -> Result<(), &'static str> {
        for (price, plot) in self.cost.iter().zip(lands.holdings) {
            if *price != 0
                && plot
                    .and_then(|p| p.upgrade)
                    .is_none_or(|u| u.ready_at() > lands.through)
            {
                return Err("Завершите улучшения двух участков заказа.");
            }
        }
        if self.metal != 0 && !treasury.progress().forge_unlocked() {
            return Err("Для получения металла откройте кузницу.");
        }
        Ok(())
    }

    fn deficit(&self, stock: [u64; 6]) -> [u64; 6] {
        std::array::from_fn(|i| self.cost[i].saturating_sub(stock[i]))
    }

    fn capacity(&self, lands: &Lands, treasury: Treasury, stock: [u64; 6]) -> Result<u8, Error> {
        self.requirements(lands, treasury).map_err(Error::Invalid)?;
        let mut limit = u64::from(MAX_COUNT);
        for (have, price) in stock.into_iter().zip(self.cost) {
            if price > 0 {
                limit = limit.min(have / price);
            }
        }
        if limit == 0 {
            return Err(Error::Invalid("Для заказа не хватает материалов."));
        }
        let balance = treasury.balance();
        for (have, reward) in [(balance.gold, self.gold), (balance.metal, self.metal)] {
            if reward > 0 {
                limit = limit.min((u64::MAX - have) / reward);
            }
        }
        if limit == 0 {
            return Err(Error::Overflow);
        }
        Ok(limit as u8)
    }

    fn payout(&self, treasury: Treasury, count: u64) -> Result<Treasury, Error> {
        let credit = |have: u64, reward: u64| {
            reward
                .checked_mul(count)
                .and_then(|total| have.checked_add(total))
                .ok_or(Error::Overflow)
        };
        let balance = treasury.balance();
        let next = Amount {
            gold: credit(balance.gold, self.gold)?,
            metal: credit(balance.metal, self.metal)?,
        };
        Ok(Treasury::from_validated(next, treasury.wins()))
    }
}

impl Lands {
    pub(crate) fn order_gold(&self) -> u128 {
        RECIPES
            .iter()
            .zip(self.completed)
            .map(|(r, count)| u128::from(r.gold) * u128::from(count))
            .sum()
    }

    pub(super) fn stock(&self) -> Option<[u64; 6]> {
        let mut stock = self.after_upgrades(self.through)?;
        for (recipe, count) in RECIPES.iter().zip(self.completed) {
            for (have, price) in stock.iter_mut().zip(recipe.cost) {
                *have = have.checked_sub(price.checked_mul(count)?)?;
            }
        }
        Some(stock)
    }

    pub(super) fn validate_orders(&self, state: &State) -> Result<(), &'static str> {
        if self.completed == [0; 4] && self.order_commands.is_none() {
            return Ok(());
        }
        // Рецепты нельзя смешать в одной команде. До первой партии
        // число команд строго равно числу комплектов, после неё меньше.
        let mut total = 0u128;
        let mut minimum = 0u128;
        for (recipe, count) in RECIPES.iter().zip(self.completed) {
            if count > 0 {
                recipe.requirements(self, state.treasury)?;
                total += u128::from(count);
                minimum += u128::from(count.div_ceil(u64::from(MAX_COUNT)));
            }
        }
        let commands = match self.order_commands {
            None => total,
            Some(n) if u128::from(n) < total => u128::from(n),
            Some(_) => return Err(INVALID),
        };
        if commands < minimum || commands >= u128::from(state.revision) {
            return Err(INVALID);
        }
        self.stock().ok_or(INVALID)?;
        Ok(())
    }

    fn fulfill(&mut self, i: usize, count: u8, treasury: &mut Treasury) -> Result<(), Error> {
        let recipe = RECIPES
            .get(i)
            .ok_or(Error::Invalid("Неизвестный заказ гильдии."))?;
        let stock = self.stock().ok_or(Error::Invalid(INVALID))?;
        let limit = recipe.capacity(self, *treasury, stock)?;
        if count == 0 || count > limit {
            return Err(Error::Invalid("Выберите доступное количество комплектов."));
        }
        let count = u64::from(count);
        let next = recipe.payout(*treasury, count)?;
        if count > 1 || self.order_commands.is_some() {
            let previous = match self.order_commands {
                Some(n) => n,
                None => self
                    .completed
                    .into_iter()
                    .try_fold(0u64, u64::checked_add)
                    .ok_or(Error::Overflow)?,
            };
            self.order_commands = Some(previous.checked_add(1).ok_or(Error::Overflow)?);
        }
        self.completed[i] = self.completed[i]
            .checked_add(count)
            .ok_or(Error::Overflow)?;
        *treasury = next;
        Ok(())
    }
}

impl State {
    pub(super) fn fulfill_order(&mut self, index: usize, count: u8) -> Result<(), Error> {
        self.trails
            .lands
            .fulfill(index, count, &mut self.treasury)?;
        self.stop_funded();
        Ok(())
    }

    pub fn guild_orders(&self, now: u64) -> [GuildOrder; 4] {
        let mut lands = self.trails.lands;
        lands.advance(now);
        let stock = lands.stock().unwrap_or_default();
        // На границе счётчика сохраняем место на завершение активных походов.
        let can_write = self.revision.checked_add(1).is_some_and(|revision| {
            self.run_ids().into_iter().all(|id| {
                self.context(id)
                    .and_then(|c| c.point.remaining_writes())
                    .and_then(|n| revision.checked_add(n))
                    .is_some()
            })
        });
        std::array::from_fn(|index| {
            let recipe = &RECIPES[index];
            let deficit = recipe.deficit(stock);
            let (max_count, reason) = match recipe.capacity(&lands, self.treasury, stock) {
                Ok(n) if can_write => (n, ""),
                Ok(_) => (0, "Нельзя сохранить следующую запись."),
                Err(Error::Invalid(reason)) => (0, reason),
                Err(_) => (0, "В казне нет места для награды."),
            };
            GuildOrder {
                index,
                name: recipe.name,
                cost: recipe.cost,
                deficit,
                gold: recipe.gold,
                metal: recipe.metal,
                completed: lands.completed[index],
                max_count,
                can_fulfill: max_count > 0,
                reason,
            }
        })
    }
}
