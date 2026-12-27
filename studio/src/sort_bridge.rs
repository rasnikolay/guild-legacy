//! Подключение расчёта к единственному черновику кампании. История возвращается
//! владельцу и при отказе. В расчёте нет отдельной записи или повышения ревизии.
use crate::{
    campaign::State,
    ids::ItemId,
    inventory::Item,
    roster::company::payout::Payout,
    sorting::{
        Error, Preview,
        automatic::{self, Change, Evidence},
    },
};

fn explain(error: Error) -> &'static str {
    match error {
        Error::InsufficientMetal { .. } => "Для возврата не хватает металла.",
        Error::AlreadyReturned => "Вещь уже возвращена.",
        Error::Unavailable => "Возврат больше недоступен.",
        _ => "Условия разбора изменились. Проверьте расчёт снова.",
    }
}

impl Change {
    pub fn apply(&self, next: &mut State) -> Result<bool, &'static str> {
        let mut history = std::mem::take(&mut next.sort_history);
        let mut rules = next.sort_rules;
        let result = self.confirm(next, &mut history, &mut rules);
        next.sort_history = history;
        next.sort_rules = rules;
        result.map_err(explain)
    }
}

impl State {
    pub fn sort_arrivals(&mut self, after: ItemId) -> Result<Preview, &'static str> {
        self.sort_with_evidence(after, automatic::ordinary_r02)
    }

    /// Пачка новых выдач одного черновика. Для каждого экземпляра используем
    /// цель его отправки. Пропущенные ID и вещи других источников не разбираем.
    pub fn sort_payouts(&mut self, payouts: &[Payout]) -> Result<Preview, &'static str> {
        let mut by_id = std::collections::BTreeMap::new();
        let mut after = self.inventory.last_item_id();
        for p in payouts {
            if !p.matches_draft(self)
                || p.issued.id > self.inventory.last_item_id()
                || by_id.insert(p.issued.id, p).is_some()
            {
                return Err(explain(Error::Stale));
            }
            after = after.min(p.after);
        }
        self.sort_with_evidence(after, |item| by_id.get(&item.id())?.evidence(item))
    }

    /// Для фоновой выдачи нужны отдельные сведения о назначении и его целях.
    pub fn sort_with_evidence(
        &mut self,
        after: ItemId,
        evidence: impl Fn(&Item) -> Option<Evidence>,
    ) -> Result<Preview, &'static str> {
        let mut history = std::mem::take(&mut self.sort_history);
        let rules = self.sort_rules;
        let result = automatic::arrivals(self, &mut history, rules, after, evidence);
        self.sort_history = history;
        result.map_err(explain)
    }
}
