//! У пробы есть только ключ изменения правил. Она не выдаёт команды
//! массового разбора уже накопленного имущества.
use super::{Page, STALE, Session};
use crate::{names::title, review};
use guild_systems::{
    campaign::Command,
    ids::ItemId,
    loadouts::protected_by,
    sorting::{
        Rule, Rules,
        automatic::{Change, stock},
    },
};
use serde_json::{Value, json};

fn rule(value: u8) -> Result<Rule, String> {
    match value {
        0 => Ok(Rule::Keep),
        1 => Ok(Rule::Salvage),
        2 => Ok(Rule::SalvageUnlessSet),
        _ => Err("Неизвестное правило разбора.".into()),
    }
}

fn code(rule: Rule) -> u8 {
    match rule {
        Rule::Keep => 0,
        Rule::Salvage => 1,
        Rule::SalvageUnlessSet => 2,
    }
}

impl Session {
    pub(super) fn add_sorting(&self, view: &mut Value) {
        let state = &self.state;
        let rules = state.sort_rules;
        view["rules"] = json!({"automatic":rules.automatic,"gray":code(rules.gray),
            "green":code(rules.green),"blue":code(rules.blue)});
        let current = stock(state);
        let history = state.sort_history.snapshot();
        view["history"] = Value::Array(
            history
                .entries
                .iter()
                .map(|entry| {
                    let item = &entry.receipt.item;
                    let metal = entry.receipt.metal.get();
                    let reason = if entry.returned {
                        "Вещь уже возвращена."
                    } else if history.attempt != current.last_attempt {
                        "Срок возврата истёк."
                    } else if current.metal < metal {
                        "Для возврата не хватает металла."
                    } else {
                        ""
                    };
                    json!({"id":item.id().get().to_string(),"title":title(item),"metal":metal,
                "returned":entry.returned,"reason":reason})
                })
                .collect(),
        );
    }

    pub(super) fn sort_preview(
        &mut self,
        automatic: bool,
        gray: u8,
        green: u8,
        blue: u8,
    ) -> Result<Value, String> {
        if self.page != Page::Bag {
            return Err(STALE.into());
        }
        self.sort_offer = None;
        let rules = Rules {
            automatic,
            gray: rule(gray)?,
            green: rule(green)?,
            blue: rule(blue)?,
        };
        let change =
            Change::preview(&self.state, &self.state.sort_history, rules).map_err(|_| STALE)?;
        let trial = change.trial().ok_or(STALE)?;
        let summary = trial.summary();
        let rows: Vec<_> = trial
            .rows()
            .iter()
            .map(|item| {
                let mut row = review::row(item);
                if let Some(name) = protected_by(&self.state.loadouts, item.item.id()) {
                    row["reason"] = format!("Нужна набору «{name}».").into();
                }
                row
            })
            .collect();
        let message = if automatic {
            "Проба на содержимом сумки. Правила затронут только будущую добычу. Сейчас вещи и металл не изменятся."
        } else {
            "Авторазбор будет выключен. Содержимое сумки не изменится."
        };
        self.sort_proposal(
            change,
            json!({"metal":summary.metal,"count":summary.salvaged,"message":message}),
            rows,
        )
    }

    pub(super) fn sort_return(&mut self, id: String) -> Result<Value, String> {
        if !matches!(self.page, Page::Bag | Page::Receipt) {
            return Err(STALE.into());
        }
        self.sort_offer = None;
        let item = id
            .parse()
            .ok()
            .and_then(ItemId::new)
            .filter(|v| v.get().to_string() == id)
            .ok_or(STALE)?;
        let change = Change::restore(&self.state, &self.state.sort_history, item)
            .map_err(|_| "Проверьте срок возврата и запас металла.")?;
        let receipt = change.receipt().ok_or(STALE)?;
        let name = title(&receipt.item);
        let price = receipt.metal.get();
        let message =
            format!("Вернуть «{name}» №{id} за {price} ед. металла? Повторный возврат невозможен.");
        self.sort_proposal(change, json!({"metal":price,"count":1,"message":message}),
            vec![json!({"id":id,"title":name,"keep":true,"reason":"Возврат","value":format!("−{price}")})])
    }

    fn sort_proposal(
        &mut self,
        change: Change,
        mut offer: Value,
        rows: Vec<Value>,
    ) -> Result<Value, String> {
        let mut reply = self.bag()?;
        let token = format!("{}:sorting", self.prefix);
        offer["key"] = token.clone().into();
        offer["rows"] = Value::Array(rows);
        reply["view"]["sort_offer"] = offer;
        self.sort_offer = Some((token, change));
        Ok(reply)
    }

    pub(super) fn sort_confirm(&mut self, key: String) -> Result<Value, String> {
        if self.page != Page::Bag
            || self
                .sort_offer
                .as_ref()
                .is_none_or(|(issued, _)| *issued != key)
        {
            return Err(STALE.into());
        }
        let (_, change) = self.sort_offer.take().ok_or(STALE)?;
        let restored = change.receipt().map(|r| r.item.id());
        let changed = self.commit(Command::Sorting(Box::new(change)))?;
        let mut reply = self.bag()?;
        if let Some(id) = restored {
            reply["view"]["focus_id"] = id.get().to_string().into();
        }
        reply["view"]["message"] = match (restored.is_some(), changed) {
            (true, _) => "Вещь возвращена в сумку.",
            (false, true) => "Правила для новой добычи сохранены.",
            (false, false) => "Правила не изменились.",
        }
        .into();
        Ok(reply)
    }
}
