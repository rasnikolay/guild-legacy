//! Один расчёт на партию. Сеанс передаёт новый префикс при каждом показе,
//! включая переход между страницами, и удаляет Review при закрытии.
//! Для команды нужны актуальные история и факты. Полученный план владелец
//! выполняет в черновике и проверяет через Plan::finish до общей записи.

use crate::names::title;
use guild_systems::{
    campaign::State,
    ids::ItemId,
    sorting::{Batch, Decision, Error, History, Keep, Offer, Plan, Preview, Row, Stock},
};
use serde_json::{Value, json};
use std::num::NonZeroU128;

const LIMIT: usize = 40;

pub struct Review {
    campaign: NonZeroU128,
    revision: u64,
    preview: Preview,
    offer: Option<Offer>,
    consequence: String,
    can_confirm: bool,
    shown: Option<Page>,
}

struct Page {
    prefix: String,
    index: usize,
    previous: String,
    next: String,
    confirm: String,
    undo: String,
}

#[derive(Debug, Eq, PartialEq)]
#[must_use]
pub enum Command {
    Page(usize),
    Apply(Plan),
}

fn stock(state: &State) -> Stock<'_> {
    Stock {
        inventory: &state.inventory,
        revision: state.revision,
        last_attempt: state
            .active
            .map(|point| point.attempt)
            .or_else(|| state.last.map(|outcome| outcome.attempt))
            .unwrap_or_default(),
        metal: state.treasury.balance().metal,
    }
}

impl Review {
    /// Возврат относится к одной выбранной записи отчёта.
    pub fn new(
        state: &State,
        history: &History,
        batch: Batch<'_>,
        restore: Option<ItemId>,
    ) -> Result<Self, Error> {
        let stock = stock(state);
        let preview = history.preview(stock, batch)?;
        let summary = preview.summary();
        let overflow = stock.metal.checked_add(summary.metal).is_none();
        let mut consequence = if overflow {
            "Разбор недоступен. В казне не хватит места для металла.".to_owned()
        } else if summary.salvaged == 0 {
            "Нет вещей для разбора.".to_owned()
        } else {
            format!(
                "Будут разобраны вещи с пометкой «Разбор» со всех страниц. Всего {}, металл +{}.",
                summary.salvaged, summary.metal
            )
        };
        let offer = match restore.map(|id| history.offer(stock, id)) {
            Some(Ok(offer)) => {
                let receipt = offer.receipt();
                consequence.push_str(&format!(
                    "\nДо следующей отправки можно восстановить «{}» №{} за {} ед. металла.",
                    title(&receipt.item),
                    receipt.item.id().get(),
                    receipt.metal
                ));
                Some(offer)
            }
            Some(Err(Error::InsufficientMetal { price, available })) => {
                consequence.push_str(&format!(
                    "\nДля возврата нужно {price} ед. металла, есть {available}."
                ));
                None
            }
            Some(Err(Error::AlreadyReturned)) => {
                consequence.push_str("\nВещь уже восстановлена.");
                None
            }
            Some(Err(Error::Unavailable)) => {
                consequence.push_str("\nВ текущем отчёте нет записи для возврата.");
                None
            }
            Some(Err(error)) => return Err(error),
            None => None,
        };
        Ok(Self {
            campaign: state.campaign,
            revision: state.revision,
            preview,
            offer,
            consequence,
            can_confirm: summary.salvaged > 0 && !overflow,
            shown: None,
        })
    }

    /// Принимаем только выданный ключ. Успешный выбор гасит все ключи страницы
    /// даже при последующем отказе домена. Для повтора нужен свежий показ.
    pub fn command(
        &mut self,
        prefix: &str,
        key: &str,
        state: &State,
        history: &History,
        batch: Batch<'_>,
    ) -> Result<Command, Error> {
        let page = self.shown.as_ref().ok_or(Error::Stale)?;
        if state.campaign != self.campaign
            || state.revision != self.revision
            || prefix != page.prefix
            || key.is_empty()
        {
            return Err(Error::Stale);
        }
        let result = if key == page.previous {
            Ok(Command::Page(page.index - 1))
        } else if key == page.next {
            Ok(Command::Page(page.index + 1))
        } else if key == page.confirm {
            history
                .prepare(stock(state), batch, &self.preview)
                .map(Command::Apply)
        } else if key == page.undo {
            let offer = self.offer.as_ref().ok_or(Error::Unavailable)?;
            history
                .prepare_return(stock(state), offer)
                .map(Command::Apply)
        } else {
            return Err(Error::Stale);
        };
        self.shown = None;
        result
    }
}

/// Индекс с нуля. Даже при пустом отборе остаётся одна страница для отчёта.
pub fn view(review: &mut Review, index: usize, prefix: &str) -> Result<Value, Error> {
    let rows = review.preview.rows();
    let pages = rows.len().div_ceil(LIMIT).max(1);
    if index >= pages || prefix.trim().is_empty() || prefix.contains(char::is_control) {
        return Err(Error::Stale);
    }
    let key = |enabled: bool, action: &str| {
        if enabled {
            format!("{prefix}:review:{index}:{action}")
        } else {
            String::new()
        }
    };
    let page = Page {
        prefix: prefix.to_owned(),
        index,
        previous: key(index > 0, "previous"),
        next: key(index + 1 < pages, "next"),
        confirm: key(review.can_confirm, "confirm"),
        undo: key(review.offer.is_some(), "undo"),
    };
    let totals = review.preview.summary();
    let mut result = json!({
        "summary": format!("Сохранить {} · Разобрать {} · Металл +{}",
            totals.kept, totals.salvaged, totals.metal),
        "page": format!("Страница {} из {pages}", index + 1),
        "previous_key": page.previous,
        "next_key": page.next,
        "confirm_key": page.confirm,
        "undo_key": page.undo,
        "consequence": review.consequence,
    });
    result["rows"] = Value::Array(rows[index * LIMIT..].iter().take(LIMIT).map(row).collect());
    review.shown = Some(page);
    Ok(result)
}

pub(crate) fn row(row: &Row) -> Value {
    let (keep, reason, value) = match row.decision {
        Decision::Keep(reason) => (true, explanation(reason), String::new()),
        Decision::ByQuality(metal) => (false, "По правилу качества", format!("+{metal}")),
    };
    json!({
        "id": row.item.id().get().to_string(),
        "title": title(&row.item),
        "keep": keep,
        "reason": reason,
        "value": value,
    })
}

fn explanation(keep: Keep) -> &'static str {
    match keep {
        Keep::Equipped => "Надето",
        Keep::Pinned => "Закреплено",
        Keep::Returning => "Защита при возврате",
        Keep::LastUsableBlade => "Последний пригодный клинок",
        Keep::Unknown => "Недостаточно сведений",
        Keep::Forbidden => "Разбор запрещён",
        Keep::Unique => "Уникальная вещь",
        Keep::Target => "Отмечено как цель",
        Keep::FirstPart => "Первая такая часть комплекта",
        Keep::Disabled => "Авторазбор выключен",
        Keep::Excluded => "Исключено из разбора",
        Keep::SetException => "Исключение для комплекта",
        Keep::Quality => "Сохранить по правилу качества",
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use guild_systems::{
        campaign::FOUNDER,
        inventory::{Inventory, ItemDef, ItemSpec, Quality},
        sorting::{Action, Facts, Part, Permission, Rule, Rules, Scope},
        treasury::{Amount, Treasury},
    };
    use std::{collections::BTreeMap, num::NonZeroU64};

    fn sample(count: usize) -> (State, BTreeMap<ItemId, Facts>) {
        let mut state = State::new(NonZeroU128::MIN, "test", "Г", "А").unwrap();
        let mut facts = BTreeMap::new();
        for index in 0..count {
            let item = state
                .inventory
                .issue(ItemSpec {
                    def: [ItemDef::Chest, ItemDef::Boots, ItemDef::Gloves][index % 3],
                    base: 2,
                    quality: Quality::Gray,
                    property: None,
                })
                .unwrap();
            facts.insert(
                item.id,
                Facts {
                    permission: Permission::Allowed(NonZeroU64::new(7).unwrap()),
                    part: Part::Ordinary,
                    unique: false,
                    target: false,
                    returning: false,
                    excluded: false,
                },
            );
        }
        (state, facts)
    }

    fn batch(facts: &BTreeMap<ItemId, Facts>) -> Batch<'_> {
        Batch {
            scope: Scope::All,
            rules: Rules {
                gray: Rule::Salvage,
                ..Rules::default()
            },
            facts,
        }
    }

    #[test]
    fn страницы_должны_сохранить_порядок_и_итог_всей_партии() {
        let (state, facts) = sample(82);
        let history = History::default();
        let input = batch(&facts);
        let mut review = Review::new(&state, &history, input, None).unwrap();
        let mut ids = Vec::new();
        for (index, size) in [40, 40, 3].into_iter().enumerate() {
            let prefix = format!("{index}:1");
            let data = view(&mut review, index, &prefix).unwrap();
            let rows = data["rows"].as_array().unwrap();
            assert_eq!(rows.len(), size);
            ids.extend(
                rows.iter()
                    .map(|row| row["id"].as_str().unwrap().to_owned()),
            );
            assert_eq!(data["summary"], "Сохранить 1 · Разобрать 82 · Металл +574");
            assert_eq!(data["previous_key"] == "", index == 0);
            assert_eq!(data["next_key"] == "", index == 2);
            let field = if index < 2 {
                "next_key"
            } else {
                "previous_key"
            };
            let key = data[field].as_str().unwrap();
            assert_eq!(
                review.command(&prefix, key, &state, &history, input),
                Ok(Command::Page(if index < 2 { index + 1 } else { 1 }))
            );
        }
        let expected: Vec<_> = (1..=83).map(|id| id.to_string()).collect();
        assert_eq!(ids, expected);
    }

    #[test]
    fn защищённые_строки_должны_объяснить_сохранение_без_выручки() {
        let (mut state, facts) = sample(2);
        let id = state.inventory.storage()[0].id();
        state.inventory.set_pinned(id, true).unwrap();
        let mut review = Review::new(&state, &History::default(), batch(&facts), None).unwrap();
        let data = view(&mut review, 0, "1").unwrap();
        let rows = data["rows"].as_array().unwrap();
        for (row, reason) in rows.iter().zip(["Надето", "Закреплено"]) {
            assert_eq!(row["keep"], true);
            assert_eq!(row["reason"], reason);
            assert_eq!(row["value"], "");
        }
        assert_eq!(rows[2]["keep"], false);
        assert_eq!(rows[2]["value"], "+7");
    }

    #[test]
    fn пустой_отбор_не_должен_выдавать_команды() {
        let (state, facts) = sample(1);
        let history = History::default();
        let input = Batch {
            scope: Scope::Arrivals {
                after: state.inventory.last_item_id(),
            },
            ..batch(&facts)
        };
        let mut review = Review::new(&state, &history, input, None).unwrap();
        let data = view(&mut review, 0, "1").unwrap();
        assert_eq!(data["rows"], json!([]));
        for key in ["previous_key", "next_key", "confirm_key", "undo_key"] {
            assert_eq!(data[key], "");
        }
        assert_eq!(
            review.command("1", "", &state, &history, input),
            Err(Error::Stale)
        );
    }

    #[test]
    fn полная_страница_не_должна_открывать_лишнюю_страницу() {
        let (state, facts) = sample(39);
        let mut review = Review::new(&state, &History::default(), batch(&facts), None).unwrap();
        assert_eq!(view(&mut review, 0, "1").unwrap()["next_key"], "");
        assert_eq!(view(&mut review, 1, "2"), Err(Error::Stale));
        assert_eq!(view(&mut review, usize::MAX, "3"), Err(Error::Stale));
    }

    #[test]
    fn показ_должен_передать_предельный_номер_строкой_без_округления() {
        let (mut state, _) = sample(0);
        let gear = state.inventory.equipped(FOUNDER).unwrap().clone();
        state.inventory = Inventory::restore(
            ItemId::new(u128::MAX - 1).unwrap(),
            [(FOUNDER, gear)],
            Vec::new(),
        )
        .unwrap();
        state
            .inventory
            .issue(ItemSpec {
                def: ItemDef::Boots,
                base: 2,
                quality: Quality::Gray,
                property: None,
            })
            .unwrap();
        let mut review =
            Review::new(&state, &History::default(), batch(&BTreeMap::new()), None).unwrap();
        let data = view(&mut review, 0, "1").unwrap();
        assert_eq!(data["rows"][1]["id"], json!(u128::MAX.to_string()));
        assert_eq!(data["confirm_key"], "");
    }

    #[test]
    fn повторный_показ_не_должен_принимать_старый_или_изменённый_ключ() {
        let (state, facts) = sample(1);
        let history = History::default();
        let input = batch(&facts);
        let mut review = Review::new(&state, &history, input, None).unwrap();
        let first = view(&mut review, 0, "1:1").unwrap();
        let second = view(&mut review, 0, "11:1").unwrap();
        let old = first["confirm_key"].as_str().unwrap();
        let key = second["confirm_key"].as_str().unwrap();
        let altered = format!("{key}:1");
        for (prefix, token) in [
            ("1:1", old),
            ("11:1", old),
            ("1:1", key),
            ("11:1", altered.as_str()),
        ] {
            assert_eq!(
                review.command(prefix, token, &state, &history, input),
                Err(Error::Stale)
            );
        }
    }

    #[test]
    fn переход_не_должен_принимать_ключ_прошлой_ревизии() {
        let (mut state, facts) = sample(40);
        let history = History::default();
        let input = batch(&facts);
        let mut review = Review::new(&state, &history, input, None).unwrap();
        let data = view(&mut review, 0, "1").unwrap();
        let key = data["next_key"].as_str().unwrap();
        state.revision += 1;
        assert_eq!(
            review.command("1", key, &state, &history, input),
            Err(Error::Stale)
        );
    }

    #[test]
    fn переполнение_казны_не_должно_разрешать_подтверждение() {
        let (mut state, facts) = sample(1);
        state.treasury = Treasury::from_validated(
            Amount {
                gold: 0,
                metal: u64::MAX,
            },
            1,
        );
        let mut review = Review::new(&state, &History::default(), batch(&facts), None).unwrap();
        let data = view(&mut review, 0, "1").unwrap();
        assert_eq!(data["confirm_key"], "");
        assert!(data["consequence"].as_str().unwrap().contains("недоступен"));
    }

    #[test]
    fn подтверждение_не_должно_пропускать_смену_правил_при_той_же_ревизии() {
        let (state, facts) = sample(1);
        let history = History::default();
        let mut review = Review::new(&state, &history, batch(&facts), None).unwrap();
        let data = view(&mut review, 0, "1").unwrap();
        let key = data["confirm_key"].as_str().unwrap();
        let changed = Batch {
            rules: Rules::default(),
            ..batch(&facts)
        };
        assert_eq!(
            review.command("1", key, &state, &history, changed),
            Err(Error::Stale)
        );
    }

    #[test]
    fn подтверждение_должно_готовить_план_всей_партии_один_раз() {
        let (state, facts) = sample(45);
        let history = History::default();
        let input = batch(&facts);
        let mut review = Review::new(&state, &history, input, None).unwrap();
        let data = view(&mut review, 1, "2").unwrap();
        let key = data["confirm_key"].as_str().unwrap();
        let Command::Apply(plan) = review.command("2", key, &state, &history, input).unwrap()
        else {
            panic!()
        };
        assert!(matches!(plan.action(), Action::Salvage(receipts) if receipts.len() == 45));
        assert_eq!(plan.metal_after(), 315);
        assert_eq!(
            review.command("2", key, &state, &history, input),
            Err(Error::Stale)
        );
    }

    #[test]
    fn возврат_должен_использовать_цену_и_экземпляр_из_отчёта() {
        let (mut state, facts) = sample(1);
        let mut history = History::default();
        let input = batch(&facts);
        let before = stock(&state);
        let preview = history.preview(before, input).unwrap();
        let plan = history.prepare(before, input, &preview).unwrap();
        let item = state.inventory.storage()[0];
        state.inventory.remove_from_storage(item.id()).unwrap();
        state.treasury = Treasury::from_validated(
            Amount {
                gold: 0,
                metal: plan.metal_after(),
            },
            1,
        );
        plan.finish(&mut history, stock(&state)).unwrap();
        state.revision += 1;

        let mut review = Review::new(&state, &history, input, Some(item.id())).unwrap();
        let data = view(&mut review, 0, "2").unwrap();
        assert!(data["consequence"].as_str().unwrap().contains("за 7 ед."));
        let key = data["undo_key"].as_str().unwrap();
        let Command::Apply(plan) = review.command("2", key, &state, &history, input).unwrap()
        else {
            panic!()
        };
        assert!(matches!(plan.action(), Action::Return(receipt) if receipt.item == item));
        assert_eq!(plan.metal_after(), 0);
    }
}
