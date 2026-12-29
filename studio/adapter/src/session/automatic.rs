//! У пробы есть только ключ изменения правил. Она не выдаёт команды
//! массового разбора уже накопленного имущества.
use super::{Page, STALE, Session};
use crate::{names::title, review};
use guild_systems::{
    campaign::{Command, State},
    ids::ItemId,
    inventory::Quality,
    loadouts::protected_by,
    sorting::{
        Entry, ReturnStatus, Rule, Rules,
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

/// Общие данные сумки и отчёта. Квитанция не хранит прежние настройки.
pub(super) fn receipt_view(state: &State, entry: Entry) -> Value {
    let item = &entry.receipt.item;
    let quality_key = match item.issued().spec.quality {
        Quality::Gray => "gray",
        Quality::Green => "green",
        Quality::Blue => "blue",
    };
    let (status, missing, reason) = match state.sort_history.return_status(stock(state), entry) {
        ReturnStatus::Available => ("available", 0, String::new()),
        ReturnStatus::Missing(n) => (
            "missing",
            n,
            format!("Для возврата не хватает металла — {n}."),
        ),
        ReturnStatus::Returned => ("returned", 0, "Возвращено".into()),
        ReturnStatus::Expired => ("expired", 0, "Срок возврата истёк.".into()),
        ReturnStatus::Unavailable => ("unavailable", 0, "Возврат недоступен.".into()),
    };
    let deadline = if matches!(status, "available" | "missing") {
        "До следующей отправки."
    } else {
        ""
    };
    json!({"id":item.id().get().to_string(),"title":title(item),"metal":entry.receipt.metal.get(),
        "returned":status=="returned","reason":reason,"quality_key":quality_key,
        "status":status,"missing_metal":missing,"deadline":deadline,"by_quality":true})
}

fn sort_key(prefix: &str, state: &State) -> String {
    format!("{prefix}:sorting:{}", state.revision)
}

fn return_offer(state: &State, item: ItemId) -> Result<(Change, Value, Value), String> {
    let change = Change::restore(state, &state.sort_history, item)
        .map_err(|_| "Проверьте срок возврата и запас металла.")?;
    let receipt = change.receipt().ok_or(STALE)?;
    let id = item.get().to_string();
    let name = title(&receipt.item);
    let price = receipt.metal.get();
    // Проверяем ту же квитанцию на копии. Возврат меняет казну, но не доход отряда.
    let mut draft = state.clone();
    change.apply(&mut draft)?;
    let after = draft.treasury.balance().metal;
    let focus = draft
        .trails
        .company
        .focus
        .filter(|node| super::skills::can_focus(&draft, node.id()))
        .map(|node| {
            let missing = node.status(&draft).missing;
            json!({"id":node.id(),"title":super::skills::research_title(node),
                "missing_gold":missing.gold,"missing_metal":missing.metal})
        });
    let message =
        format!("Вернуть «{name}» №{id} за {price} ед. металла? Повторный возврат невозможен.");
    let offer = json!({"item_id":id,"metal":price,"metal_after":after.to_string(),
        "focus_after":focus,"count":1,"message":message});
    let row =
        json!({"id":id,"title":name,"keep":true,"reason":"Возврат","value":format!("−{price}")});
    Ok((change, offer, row))
}

impl Session {
    pub(super) fn add_sorting(&self, view: &mut Value) {
        let state = &self.state;
        let rules = state.sort_rules;
        view["rules"] = json!({"automatic":rules.automatic,"gray":code(rules.gray),
            "green":code(rules.green),"blue":code(rules.blue)});
        view["history"] = Value::Array(
            state
                .sort_history
                .snapshot()
                .entries
                .into_iter()
                .map(|e| receipt_view(state, e))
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
        let (change, offer, row) = return_offer(&self.state, item)?;
        self.sort_proposal(change, offer, vec![row])
    }

    fn sort_proposal(
        &mut self,
        change: Change,
        mut offer: Value,
        rows: Vec<Value>,
    ) -> Result<Value, String> {
        let mut reply = self.bag()?;
        let token = sort_key(&self.prefix, &self.state);
        offer["key"] = token.clone().into();
        offer["rows"] = Value::Array(rows);
        reply["view"]["sort_offer"] = offer;
        for row in reply["view"]["rows"].as_array_mut().ok_or(STALE)? {
            row["can_gear"] = false.into();
        }
        self.sort_offer = Some((token, change));
        Ok(reply)
    }

    pub(super) fn sort_confirm(&mut self, key: String) -> Result<Value, String> {
        if self.page != Page::Bag {
            return Err(STALE.into());
        }
        let (issued, change) = self.sort_offer.take().ok_or(STALE)?;
        if issued != key || issued != sort_key(&self.prefix, &self.state) {
            let mut reply = self.bag()?;
            reply["view"]["code"] = "changed".into();
            reply["view"]["message"] = "Условия изменились. Проверьте сумму и срок заново.".into();
            return Ok(reply);
        }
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

#[cfg(test)]
mod tests {
    use super::*;
    use guild_systems::{
        inventory::{ItemDef, ItemSpec},
        sorting::{Decision, History, Keep, automatic::ordinary_r02},
        treasury::{Amount, Treasury},
    };

    const GRAY: ItemSpec = ItemSpec {
        def: ItemDef::Gloves,
        base: 2,
        quality: Quality::Gray,
        property: None,
    };
    const GREEN: ItemSpec = ItemSpec {
        base: 3,
        quality: Quality::Green,
        ..GRAY
    };

    fn sample() -> (State, Entry) {
        let mut s = State::new(std::num::NonZeroU128::MIN, "test", "Г", "А").unwrap();
        s.treasury = Treasury::from_validated(Amount { gold: 0, metal: 0 }, 1);
        s.sort_rules = Rules {
            automatic: true,
            gray: Rule::Salvage,
            green: Rule::SalvageUnlessSet,
            blue: Rule::Keep,
        };
        for _ in 2..=40 {
            s.inventory.issue(GRAY).unwrap();
        }
        let boundary = s.inventory.last_item_id();
        let first = s.inventory.issue(GRAY).unwrap();
        let target = s.inventory.issue(GRAY).unwrap();
        let result = s
            .sort_with_evidence(boundary, |item| {
                let mut evidence = ordinary_r02(item)?;
                evidence.target = item.id() == target.id;
                Some(evidence)
            })
            .unwrap();
        assert_eq!(result.rows()[1].decision, Decision::Keep(Keep::Target));
        s.treasury = s.treasury.pay(Amount { gold: 0, metal: 1 }).unwrap();
        s.revision += 1;
        let entry = s.sort_history.entry(first.id).unwrap();
        (s, entry)
    }

    // Ещё одна выдача без новой отправки.
    fn replenish(s: &mut State) {
        let after = s.inventory.last_item_id();
        s.inventory.issue(GREEN).unwrap();
        s.sort_arrivals(after).unwrap();
        s.revision += 1;
    }

    #[test]
    fn цена_возврата_должна_показать_нехватку_только_выбранной_цели() {
        use guild_systems::skills::focus::Research;
        let (mut s, e) = sample();
        let id = e.receipt.item.id();
        assert!(return_offer(&s, id).is_err());
        replenish(&mut s);
        assert!(return_offer(&s, id).unwrap().1["focus_after"].is_null());
        s.trails.company.focus = Some(Research::Training);
        let before = s.clone();
        let (cancelled, offer, _) = return_offer(&s, id).unwrap();
        assert_eq!(offer["item_id"], "41");
        assert_eq!(offer["metal"], 1);
        assert_eq!(offer["metal_after"], "0");
        assert_eq!(
            offer["focus_after"],
            json!({"id":"training","title":"Открыть первые умения",
            "missing_gold":Research::Training.cost().gold,"missing_metal":2})
        );
        drop(cancelled);
        assert_eq!(s, before);
        let token = sort_key("bag", &s);
        s.trails.company.focus = Some(Research::GuildDrill);
        s.revision += 1;
        assert_ne!(token, sort_key("bag", &s));
        let (fresh, offer, _) = return_offer(&s, id).unwrap();
        assert_eq!(offer["focus_after"]["id"], "guild_drill");
        assert_eq!(offer["focus_after"]["missing_metal"], 6);
        fresh.apply(&mut s).unwrap();
        assert_eq!(offer["metal_after"], s.treasury.balance().metal.to_string());
        assert_eq!(
            offer["focus_after"]["missing_metal"],
            Research::GuildDrill.status(&s).missing.metal
        );
        assert!(return_offer(&s, id).is_err());
    }

    #[test]
    fn цена_возврата_должна_требовать_новой_пробы_после_смены_квитанции() {
        let (mut s, e) = sample();
        replenish(&mut s);
        replenish(&mut s);
        let id = e.receipt.item.id();
        let (old, offer, _) = return_offer(&s, id).unwrap();
        assert_eq!(offer["metal_after"], "1");
        let mut history = s.sort_history.snapshot();
        history
            .entries
            .iter_mut()
            .find(|row| row.receipt.item.id() == id)
            .unwrap()
            .receipt
            .metal = std::num::NonZeroU64::new(2).unwrap();
        s.sort_history = History::restore(history.attempt, &s.inventory, history).unwrap();
        let before = s.clone();
        assert!(old.apply(&mut s).is_err());
        assert_eq!(s, before);
        let (fresh, offer, _) = return_offer(&s, id).unwrap();
        assert_eq!(offer["metal"], 2);
        assert_eq!(offer["metal_after"], "0");
        fresh.apply(&mut s).unwrap();
        let saved = s.clone();
        assert!(fresh.apply(&mut s).is_err());
        assert_eq!(s, saved);
    }

    #[test]
    fn квитанция_должна_разрешить_один_возврат_после_пополнения() {
        let (mut s, e) = sample();
        let v = receipt_view(&s, e);
        assert_eq!(v["id"], "41");
        assert_eq!(v["quality_key"], "gray");
        assert_eq!(v["metal"], 1);
        assert_eq!(v["status"], "missing");
        assert_eq!(v["missing_metal"], 1);
        assert!(!v["deadline"].as_str().unwrap().is_empty());
        let id = e.receipt.item.id();
        assert!(Change::restore(&s, &s.sort_history, id).is_err());
        replenish(&mut s);
        assert_eq!(receipt_view(&s, e)["status"], "available");
        let change = Change::restore(&s, &s.sort_history, id).unwrap();
        change.apply(&mut s).unwrap();
        s.revision += 1;
        assert_eq!(s.treasury.balance().metal, 0);
        assert_eq!(receipt_view(&s, e)["status"], "returned");
        let saved = s.clone();
        assert!(change.apply(&mut s).is_err());
        assert_eq!(saved, s);
    }

    #[test]
    fn проба_должна_сохранить_возврат_и_менять_только_будущую_сортировку() {
        let (mut s, e) = sample();
        replenish(&mut s);
        Change::restore(&s, &s.sort_history, e.receipt.item.id())
            .unwrap()
            .apply(&mut s)
            .unwrap();
        s.revision += 1;
        let old = s.clone();
        let rules = Rules {
            gray: rule(0).unwrap(),
            ..s.sort_rules
        };
        drop(Change::preview(&s, &s.sort_history, rules).unwrap());
        assert_eq!(s, old);
        Change::preview(&s, &s.sort_history, rules)
            .unwrap()
            .apply(&mut s)
            .unwrap();
        assert_eq!(s.inventory, old.inventory);
        assert_eq!(s.sort_history, old.sort_history);
        assert_eq!(s.treasury, old.treasury);
        let after = s.inventory.last_item_id();
        s.inventory.issue(GRAY).unwrap();
        s.inventory.issue(GREEN).unwrap();
        let pinned = s.inventory.issue(GREEN).unwrap();
        s.inventory.set_pinned(pinned.id, true).unwrap();
        let batch = s.sort_arrivals(after).unwrap();
        assert_eq!(batch.rows()[0].decision, Decision::Keep(Keep::Quality));
        assert!(matches!(batch.rows()[1].decision, Decision::ByQuality(_)));
        assert_eq!(batch.rows()[2].decision, Decision::Keep(Keep::Pinned));
        assert_eq!(s.treasury.balance().metal, 1);
    }

    #[test]
    fn отправка_должна_закрыть_уже_показанное_предложение() {
        let (mut s, e) = sample();
        replenish(&mut s);
        let shown = Change::restore(&s, &s.sort_history, e.receipt.item.id()).unwrap();
        let token = sort_key("old", &s);
        s.sort_history = History::new(1);
        s.revision += 1;
        assert_ne!(token, sort_key("old", &s));
        assert_eq!(receipt_view(&s, e)["status"], "expired");
        let saved = s.clone();
        assert!(shown.apply(&mut s).is_err());
        assert_eq!(s, saved);
    }
}
