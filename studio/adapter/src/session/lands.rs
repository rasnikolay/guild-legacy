//! Двор и земли читают один прогноз. Для приказа нужен ключ открытой
//! панели и ревизия, по которой игрок видел караул и цену.
use super::{Command, Page, STALE, Session, State, explain, runs::away};
use guild_systems::{
    ids::HeroId,
    lands::{Action, Plot},
    roster::company::{Change, LIMIT, RECRUITS},
};
use serde::Deserialize;
use serde_json::{Value, json};

#[cfg(test)]
mod tests;

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub(super) struct Request {
    key: String,
    revision: String,
    order: Order,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields, tag = "action", rename_all = "snake_case")]
enum Order {
    Join { id: String },
    Assign { index: usize, id: String },
    Recall { index: usize },
    Upgrade { index: usize },
    Settle {},
}

fn companion(id: &str) -> Result<HeroId, &'static str> {
    RECRUITS
        .iter()
        .find(|(number, _)| number.to_string() == id)
        .and_then(|(number, _)| HeroId::new(*number))
        .ok_or(STALE)
}

impl Session {
    pub(super) fn land_key(&self) -> Option<&str> {
        (self.page == Page::Home && self.prefix.starts_with("lands:")).then_some(&self.prefix)
    }

    pub(super) fn lands(&mut self, request: Option<Request>) -> Result<Value, String> {
        let result = request.map(|r| self.land(r)).transpose();
        // При конфликте persist мог перечитать другую запись. Выдаём новый
        // ключ и при отказе. Просмотр без приказа не вызывает checkpoint.
        self.open_page(Page::Home)?;
        self.prefix.insert_str(0, "lands:");
        result?;
        let reply = self.reply("home", Value::Null);
        if let Some(error) = reply["home"]["lands"]["error"].as_str() {
            return Err(error.into());
        }
        Ok(reply)
    }

    fn land(&mut self, request: Request) -> Result<(), String> {
        if self.land_key() != Some(&request.key)
            || request.revision != self.state.revision.to_string()
        {
            return Err(STALE.into());
        }
        let now = away::now()?;
        let action = match request.order {
            Order::Join { id } => {
                self.commit(Command::Company(Change::Join(companion(&id)?)))?;
                return Ok(());
            }
            Order::Assign { index, id } => Action::Assign(index, companion(&id)?),
            Order::Recall { index } => Action::Recall(index),
            Order::Upgrade { index } => Action::Upgrade(index),
            Order::Settle {} => Action::Settle,
        };
        if let Some(next) = self
            .live
            .snapshot(&self.state)?
            .apply_land(self.state.revision, now, action)
            .map_err(explain)?
        {
            self.persist(next)?;
        }
        Ok(())
    }
}

fn plot(s: &State, p: &Plot, stock: [u64; 6]) -> Value {
    let (name, resource) = match p.key {
        "wood" => ("Лес", "Древесина"),
        "stone" => ("Каменоломня", "Камень"),
        "wheat" => ("Поля", "Пшеница"),
        "marble" => ("Мраморный карьер", "Мрамор"),
        "silver_ore" => ("Серебряный рудник", "Серебряная руда"),
        "gold_ore" => ("Золотой рудник", "Золотая руда"),
        _ => (p.key, p.key),
    };
    let guard = p
        .guard
        .and_then(|id| s.trails.company.companions.iter().find(|h| h.id == id));
    let deficit: [u64; 6] = std::array::from_fn(|i| p.cost[i].saturating_sub(stock[i]));
    let reason = if p.can_upgrade {
        ""
    } else if !p.owned {
        "Сначала возьмите землю под защиту."
    } else if p.remaining_secs > 0 {
        "Улучшение уже идёт."
    } else if p.level > 0 {
        "Достигнут максимальный уровень."
    } else if deficit.iter().any(|&n| n > 0) {
        "Не хватает ресурсов."
    } else {
        "Улучшение недоступно."
    };
    json!({
        "index":p.index, "key":p.key, "name":name, "resource_name":resource, "owned":p.owned,
        "guard":p.guard.map(|id| id.get().to_string()).unwrap_or_default(),
        "guard_name":guard.map_or("", |h| h.name.as_str()),
        "stock":p.stock.to_string(), "rate":p.rate.to_string(), "base_rate":p.base_rate.to_string(),
        "upgraded_rate":p.upgraded_rate.to_string(), "duration_secs":p.duration_secs,
        "level":p.level, "remaining_secs":p.remaining_secs,
        "cost":p.cost.map(|n| n.to_string()), "deficit":deficit.map(|n| n.to_string()),
        "can_upgrade":p.can_upgrade, "reason":reason
    })
}

pub(super) fn view(s: &State, busy: &[HeroId], key: Option<&str>) -> Value {
    let now = match away::now() {
        Ok(now) => now,
        Err(error) => return json!({"error":error}),
    };
    let plots = s.land_views(now);
    let stock = plots.each_ref().map(|p| p.stock);
    let plots = plots.each_ref().map(|p| plot(s, p, stock));
    let companions = &s.trails.company.companions;
    let candidates: Vec<_> = companions.iter().map(|hero| {
        let on_guard = s.on_guard(hero.id);
        let reason = if on_guard {
            "Уже защищает землю."
        } else if busy.contains(&hero.id) {
            "Герой в походе."
        } else {
            ""
        };
        json!({"id":hero.id.get().to_string(), "name":hero.name, "free":reason.is_empty(),
            "on_guard":on_guard, "in_line":s.trails.chapters.line.contains(&hero.id), "reason":reason})
    }).collect();
    let recruits: Vec<_> = RECRUITS
        .iter()
        .filter(|(id, _)| !companions.iter().any(|h| h.id.get() == *id))
        .map(|(id, name)| {
            let reason = if companions.len() + 1 >= LIMIT {
                "Все герои уже приняты."
            } else if s.inventory.last_item_id().get() == u128::MAX {
                "Не удалось выделить номер снаряжения."
            } else {
                ""
            };
            json!({"id":id.to_string(),"name":name,"reason":reason})
        })
        .collect();
    let mut result = json!({"revision":s.revision.to_string(),
        "plots":plots,"candidates":candidates,"recruits":recruits});
    // Одноразовые поля не входят в сравнение снимков двора и копий кампании.
    if let Some(key) = key {
        result["key"] = key.into();
        result["now"] = now.to_string().into();
    }
    result
}
