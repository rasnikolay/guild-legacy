//! Одна подтверждённая сдача меняет счётчик и казну в одной ревизии.
//! Запас выводится из добычи и расходов. При чтении награду не выдаём.
use super::{Error, INVALID, Lands, State};
use crate::treasury::{Amount, Treasury};

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct GuildOrder {
    pub index: usize,
    pub name: &'static str,
    pub cost: [u64; 6],
    pub deficit: [u64; 6],
    pub gold: u64,
    pub metal: u64,
    pub completed: u64,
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

    fn payout(
        &self,
        lands: &Lands,
        treasury: Treasury,
        deficit: [u64; 6],
    ) -> Result<Treasury, Error> {
        self.requirements(lands, treasury).map_err(Error::Invalid)?;
        if deficit != [0; 6] {
            return Err(Error::Invalid("Для заказа не хватает материалов."));
        }
        let balance = treasury.balance();
        let next = Amount {
            gold: balance.gold.checked_add(self.gold).ok_or(Error::Overflow)?,
            metal: balance
                .metal
                .checked_add(self.metal)
                .ok_or(Error::Overflow)?,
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
        if self.completed == [0; 4] {
            return Ok(());
        }
        // Начальная ревизия не содержит сдач. Каждая сдача требует своей записи.
        let mut writes = state.revision.checked_sub(1).ok_or(INVALID)?;
        for (recipe, count) in RECIPES.iter().zip(self.completed) {
            if count > 0 {
                recipe.requirements(self, state.treasury)?;
                writes = writes.checked_sub(count).ok_or(INVALID)?;
            }
        }
        self.stock().ok_or(INVALID)?;
        Ok(())
    }

    pub(super) fn fulfill(&mut self, i: usize, treasury: &mut Treasury) -> Result<(), Error> {
        let recipe = RECIPES
            .get(i)
            .ok_or(Error::Invalid("Неизвестный заказ гильдии."))?;
        let stock = self.stock().ok_or(Error::Invalid(INVALID))?;
        let next = recipe.payout(self, *treasury, recipe.deficit(stock))?;
        self.completed[i] = self.completed[i].checked_add(1).ok_or(Error::Overflow)?;
        *treasury = next;
        Ok(())
    }
}

impl State {
    pub fn guild_orders(&self, now: u64) -> [GuildOrder; 4] {
        let mut lands = self.trails.lands;
        lands.advance(now);
        let stock = lands.stock().unwrap_or_default();
        std::array::from_fn(|index| {
            let recipe = &RECIPES[index];
            let deficit = recipe.deficit(stock);
            let reason = match recipe.payout(&lands, self.treasury, deficit) {
                Ok(_) if self.revision < u64::MAX => "",
                Ok(_) => "Нельзя сохранить следующую запись.",
                Err(Error::Invalid(reason)) => reason,
                Err(_) => "В казне нет места для награды.",
            };
            GuildOrder {
                index,
                name: recipe.name,
                cost: recipe.cost,
                deficit,
                gold: recipe.gold,
                metal: recipe.metal,
                completed: lands.completed[index],
                can_fulfill: reason.is_empty(),
                reason,
            }
        })
    }
}
