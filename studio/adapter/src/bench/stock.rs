//! Изолированная опись. Каждый показ выдаёт ключи только для текущей страницы.
use crate::review::{self, Command, Review};
use guild_systems::{
    campaign::{Command as Step, State},
    forge,
    ids::ItemId,
    inventory::Inventory,
    sorting::{Action, Batch, Facts, History, Part, Permission, Plan, Rule, Rules, Scope, Stock},
    treasury::Cost,
};
use serde_json::Value;
use std::{
    collections::BTreeMap,
    num::{NonZeroU64, NonZeroU128},
};

#[cfg(test)]
mod tests;

pub struct Demo {
    state: State,
    history: History,
    review: Review,
    page: usize,
    status: String,
}

impl Demo {
    pub fn new() -> Result<Self, String> {
        let state = sample()?;
        let history = History::new(stock(&state).last_attempt);
        Self::open(state, history, "Проверка склада".into())
    }

    fn open(state: State, history: History, result: String) -> Result<Self, String> {
        let entries = history.snapshot().entries;
        let mut pending = entries.iter().filter(|entry| !entry.returned).peekable();
        let restore = pending.peek().map(|entry| entry.receipt.item.id());
        let review = Review::new(&state, &history, batch(&facts(&state)?), restore)
            .map_err(|_| "Не удалось пересчитать склад.")?;
        let status = format!(
            "{result} · Вещей {} · Металл {} · К возврату {}",
            state.inventory.items().count(),
            state.treasury.balance().metal,
            pending.count(),
        );
        Ok(Self {
            state,
            history,
            review,
            page: 0,
            status,
        })
    }

    pub fn view(&mut self, prefix: &str) -> Result<Value, String> {
        let mut screen = review::view(&mut self.review, self.page, prefix)
            .map_err(|_| "Не удалось показать страницу склада.")?;
        screen["_status"] = Value::String(self.status.clone());
        Ok(screen)
    }

    pub fn apply(&mut self, prefix: &str, action: &Value) -> Result<(), String> {
        let key = action
            .get("key")
            .and_then(Value::as_str)
            .ok_or("Не выбрано действие.")?;
        let command = self
            .review
            .command(
                prefix,
                key,
                &self.state,
                &self.history,
                batch(&facts(&self.state)?),
            )
            .map_err(|_| "Действие недоступно. Обновите просмотр склада.")?;
        match command {
            Command::Page(index) => self.page = index,
            Command::Apply(plan) => *self = self.execute(plan)?,
        }
        Ok(())
    }

    fn execute(&self, plan: Plan) -> Result<Self, String> {
        let mut draft = self.state.clone();
        let mut history = self.history.clone();
        let result = match plan.action() {
            Action::Salvage(receipts) => {
                for receipt in receipts {
                    let preview = quote(&draft, receipt.item.id())?;
                    if preview.item() != receipt.item || price(&preview)? != receipt.metal {
                        return Err("Условия разбора изменились.".into());
                    }
                    forge::confirm(
                        &mut draft.inventory,
                        &mut draft.treasury,
                        draft.revision,
                        &preview,
                    )
                    .map_err(|_| "Не удалось подтвердить разбор.")?;
                }
                format!("Разобрано {}", receipts.len())
            }
            Action::Return(receipt) => {
                draft.treasury = draft
                    .treasury
                    .pay(Cost {
                        gold: 0,
                        metal: receipt.metal.get(),
                    })
                    .map_err(|_| "Не удалось оплатить возврат.")?;
                let inventory = &draft.inventory;
                let mut storage = inventory.storage().to_vec();
                let index = storage.partition_point(|item| item.id() < receipt.item.id());
                storage.insert(index, receipt.item);
                draft.inventory = Inventory::restore(
                    inventory.last_item_id(),
                    inventory.heroes().map(|(hero, gear)| (hero, gear.clone())),
                    storage,
                )
                .map_err(|_| "Не удалось вернуть вещь на склад.")?;
                format!("Возвращена вещь №{}", receipt.item.id().get())
            }
        };
        plan.finish(&mut history, stock(&draft))
            .map_err(|_| "Итог не совпал с расчётом.")?;
        if let Some(last) = &mut draft.last
            && let Some(item) = last.reward
        {
            last.salvaged = draft.inventory.item(item.id).is_none();
        }
        draft.revision = draft
            .revision
            .checked_add(1)
            .ok_or("Исчерпан номер операции.")?;
        draft.validate()?;
        Self::open(draft, history, result)
    }
}

fn stock(state: &State) -> Stock<'_> {
    Stock {
        inventory: &state.inventory,
        revision: state.revision,
        last_attempt: state.last.map_or(0, |last| last.attempt),
        metal: state.treasury.balance().metal,
    }
}

fn batch(facts: &BTreeMap<ItemId, Facts>) -> Batch<'_> {
    Batch {
        scope: Scope::All,
        rules: Rules {
            gray: Rule::Salvage,
            green: Rule::SalvageUnlessSet,
            ..Rules::default()
        },
        facts,
    }
}

fn quote(state: &State, id: ItemId) -> Result<forge::Preview, String> {
    forge::preview(
        &state.inventory,
        &state.treasury,
        state.revision,
        id,
        forge::Action::Salvage,
    )
    .map_err(|_| "Не удалось проверить условия разбора.".into())
}

fn price(preview: &forge::Preview) -> Result<NonZeroU64, String> {
    let forge::Change::Salvage { metal_yield } = preview.change() else {
        return Err("Ожидался расчёт разбора.".into());
    };
    NonZeroU64::new(metal_yield).ok_or_else(|| "Нет цены разбора.".into())
}

fn facts(state: &State) -> Result<BTreeMap<ItemId, Facts>, String> {
    let mut facts = BTreeMap::new();
    for item in state
        .inventory
        .storage()
        .iter()
        .filter(|item| !item.pinned())
    {
        let id = item.id();
        // Пометки привязаны к экземпляру и не сдвигаются при удалении соседей.
        facts.insert(
            id,
            Facts {
                permission: Permission::Allowed(price(&quote(state, id)?)?),
                part: Part::Ordinary,
                unique: false,
                target: id.get() % 13 == 6,
                returning: false,
                excluded: id.get() % 13 == 10,
            },
        );
    }
    Ok(facts)
}

fn sample() -> Result<State, String> {
    // Только переходы в памяти. Сами выдачи и начальный остаток определяет ядро.
    let mut state =
        State::new(NonZeroU128::MIN, "stock", "Г", "А").map_err(|_| "Не удалось создать склад.")?;
    let advance = |state: &State, step| {
        state
            .apply(state.revision, step)
            .ok()
            .flatten()
            .ok_or("Не удалось пополнить склад.")
    };
    for _ in 0..90 {
        state = advance(&state, Step::Begin)?;
        while let Some(point) = state.active {
            state = advance(
                &state,
                Step::Finish {
                    point,
                    won: true,
                    steps: 1,
                },
            )?;
        }
        let id = state.inventory.last_item_id();
        if id.get() % 13 == 4 {
            state = advance(&state, Step::Pin(id, true))?;
        }
    }
    Ok(state)
}
