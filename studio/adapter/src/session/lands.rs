//! Двор и земли читают один прогноз. Для приказа нужен ключ открытой
//! панели и ревизия, по которой игрок видел караул и цену.
use super::{Command, Page, STALE, Session, State, explain, runs::away};
use guild_systems::{
    ids::HeroId,
    lands::{Action, GuildOrder, Plot, YardWork},
    roster::company::{Change, RECRUITS, guest},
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
    Build { index: usize },
    Assist { index: usize },
    Fulfill { index: usize },
    FulfillBatch { index: usize, count: u8 },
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
    // Фоновый итог меняет ревизию, не переоткрывая панель. Сохраняем
    // поколение показа, а ревизию для ключа берём из выдаваемого снимка.
    pub(super) fn land_key(&self) -> Option<&str> {
        if self.page != Page::Home || !self.prefix.starts_with("lands:") {
            return None;
        }
        self.prefix.rsplit_once(':').map(|(page, _)| page)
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
        let page = self.land_key().ok_or(STALE)?;
        if request.key != panel_key(page, &self.state)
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
            Order::Build { index } => Action::Build(index),
            Order::Assist { index } => Action::Assist(index),
            Order::Fulfill { index } => Action::Fulfill(index),
            Order::FulfillBatch { index, count } => Action::FulfillBatch { index, count },
            Order::Settle {} => Action::Settle,
        };
        let current = self.live.snapshot(&self.state)?;
        let next = current
            .apply_land(self.state.revision, now, action)
            .map_err(|error| {
                // Для казны и номера записи ядро возвращает один код переполнения.
                // Игроку оставляем конкретную причину из той же карточки.
                if let (
                    Action::Build(i) | Action::Assist(i),
                    guild_systems::campaign::Error::Overflow,
                ) = (action, error)
                    && let Some(row) = current.yard_works(now).get(i)
                    && !row.can_build
                    && !row.can_assist
                {
                    return row.reason.to_owned();
                }
                if let (
                    Action::Fulfill(i) | Action::FulfillBatch { index: i, .. },
                    guild_systems::campaign::Error::Overflow,
                ) = (action, error)
                    && let Some(row) = current.guild_orders(now).get(i)
                    && !row.can_fulfill
                {
                    return row.reason.to_owned();
                }
                explain(error)
            })?;
        if let Some(next) = next {
            self.persist(next)?;
        }
        Ok(())
    }
}

fn panel_key(page: &str, state: &State) -> String {
    format!("{page}:{}", state.revision)
}

fn order(row: GuildOrder) -> Value {
    // В JSON числами передаём только ограниченные индекс и размер партии.
    json!({
        "index":row.index, "name":row.name,
        "cost":row.cost.map(|n| n.to_string()), "deficit":row.deficit.map(|n| n.to_string()),
        "gold":row.gold.to_string(), "metal":row.metal.to_string(),
        "completed":row.completed.to_string(), "max_count":row.max_count,
        "can_fulfill":row.can_fulfill, "reason":row.reason
    })
}

fn work(row: YardWork) -> Value {
    json!({
        "index":row.index, "key":row.key, "name":row.name, "resource_index":row.resource_index,
        "cost":row.cost.map(|n| n.to_string()), "deficit":row.deficit.map(|n| n.to_string()),
        "duration_secs":row.duration_secs, "remaining_secs":row.remaining_secs,
        "built":row.built, "can_build":row.can_build, "can_assist":row.can_assist,
        "reason":row.reason, "bonus_rate":row.bonus_rate.to_string(),
        "rate":row.rate.to_string(), "future_rate":row.future_rate.to_string()
    })
}

fn plot(s: &State, p: &Plot, stock: [u64; 6]) -> Value {
    let resource = match p.key {
        "wood" => "Древесина",
        "stone" => "Камень",
        "wheat" => "Пшеница",
        "marble" => "Мрамор",
        "silver_ore" => "Серебряная руда",
        "gold_ore" => "Золотая руда",
        _ => p.key,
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
        "index":p.index, "key":p.key, "name":p.name, "resource_name":resource, "owned":p.owned,
        "guard":p.guard.map(|id| id.get().to_string()).unwrap_or_default(),
        "guard_name":guard.map_or("", crate::company::identity::name),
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
    let orders = s.guild_orders(now).map(order);
    let works = s.yard_works(now).map(work);
    let stock = plots.each_ref().map(|p| p.stock);
    let plots = plots.each_ref().map(|p| plot(s, p, stock));
    let companions = &s.trails.company.companions;
    let candidates: Vec<_> = companions.iter().map(|hero| {
        let guard = s.guard_site(hero.id);
        let reason = if let Some(site) = guard {
            site.guard_reason
        } else if busy.contains(&hero.id) {
            "Герой в походе."
        } else {
            ""
        };
        json!({"id":hero.id.get().to_string(), "name":crate::company::identity::name(hero),
            "bio":guest(hero.id.get()).map_or("", |g| g.bio), "free":reason.is_empty(),
            "on_guard":guard.is_some(), "in_line":s.trails.chapters.line.contains(&hero.id), "reason":reason})
    }).collect();
    let recruits: Vec<_> = RECRUITS
        .iter()
        .filter(|(id, _)| !companions.iter().any(|h| h.id.get() == *id))
        .filter_map(|(id, _)| {
            let person = guest(*id)?;
            let reason = if companions.len() + 1 >= guild_systems::roster::MAX_MEMBERS {
                "Все герои уже приняты."
            } else if s.inventory.last_item_id().get() == u128::MAX {
                "Не удалось выделить номер снаряжения."
            } else {
                ""
            };
            Some(json!({"id":id.to_string(),"name":person.name,"bio":person.bio,"reason":reason}))
        })
        .collect();
    let mut result = json!({"revision":s.revision.to_string(),
        "plots":plots,"orders":orders,"works":works,"candidates":candidates,"recruits":recruits});
    // Одноразовые поля не входят в сравнение снимков двора и копий кампании.
    if let Some(key) = key {
        result["key"] = panel_key(key, s).into();
        result["now"] = now.to_string().into();
    }
    result
}
