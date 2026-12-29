//! Для одиночной вылазки единственная квитанция ссылается на последнюю выдачу.
//! Не дублируем саму вещь и не разрешаем подменить её свойства в квитанции.
use super::{Inventory, Item, Outcome, item_id};
use guild_systems::sorting::{Entry, History, Receipt, Rule, Rules, Snapshot};
use serde::{Deserialize, Serialize};
use std::num::NonZeroU64;

// Цена в первой версии квитанции не меняется при пересмотре будущих цен.
const RECEIPT_METAL_V1: u64 = 1;
const BAD: &str = "Некорректная запись авторазбора.";

#[derive(Serialize, Deserialize)]
pub(super) struct SavedSort(bool, [u8; 3], Option<(u64, String, NonZeroU64, bool)>);

pub(super) fn present<'de, D: serde::Deserializer<'de>>(
    d: D,
) -> Result<Option<SavedSort>, D::Error> {
    SavedSort::deserialize(d).map(Some)
}

fn rule(value: u8) -> Result<Rule, &'static str> {
    match value {
        0 => Ok(Rule::Keep),
        1 => Ok(Rule::Salvage),
        2 => Ok(Rule::SalvageUnlessSet),
        _ => Err(BAD),
    }
}

pub(super) fn capture(rules: Rules, history: &History) -> Result<Option<SavedSort>, &'static str> {
    let saved = history.snapshot();
    let receipt = match saved.entries.as_slice() {
        [] if rules == Rules::default() => return Ok(None),
        [] => None,
        [entry] => Some((
            saved.attempt,
            entry.receipt.item.id().get().to_string(),
            entry.receipt.metal,
            entry.returned,
        )),
        _ => return Err(BAD),
    };
    let codes = [rules.gray, rules.green, rules.blue].map(|r| match r {
        Rule::Keep => 0,
        Rule::Salvage => 1,
        Rule::SalvageUnlessSet => 2,
    });
    Ok(Some(SavedSort(rules.automatic, codes, receipt)))
}

use guild_systems::campaign::State;
#[derive(Serialize, Deserialize)]
pub(super) struct SavedReturn(
    String,
    NonZeroU64,
    bool,
    #[serde(default, skip_serializing_if = "Option::is_none")] Option<super::Issue>,
);
pub(super) fn returns(s: &State) -> Vec<SavedReturn> {
    if s.trails.company.serial == 0 {
        return Vec::new();
    }
    s.sort_history
        .snapshot()
        .entries
        .into_iter()
        .map(|e| {
            SavedReturn(
                e.receipt.item.id().get().to_string(),
                e.receipt.metal,
                e.returned,
                (s.trails.company.series.manual != 0).then(|| e.receipt.item.issued().into()),
            )
        })
        .collect()
}
pub(super) fn capture_campaign(s: &State) -> Result<Option<SavedSort>, &'static str> {
    if s.trails.company.serial == 0 {
        return capture(s.sort_rules, &s.sort_history);
    }
    capture(s.sort_rules, &History::default())
}
pub(super) fn restore_campaign(
    saved: Option<SavedSort>,
    rows: Vec<SavedReturn>,
    s: &State,
) -> Result<(Rules, History), &'static str> {
    if s.trails.company.serial == 0 {
        if !rows.is_empty() {
            return Err(BAD);
        }
        return restore(saved, &s.inventory, s.last, s.active.map(|p| p.attempt));
    }
    let attempt = s.latest_attempt();
    let (rules, _) = restore(saved, &s.inventory, None, Some(attempt))?;
    if rows.len() as u64 > s.treasury.wins()
        || s.trails.company.series.manual == 0 && rows.len() > guild_systems::roster::company::LIMIT
    {
        return Err(BAD);
    }
    let mut entries = Vec::new();
    for SavedReturn(id, metal, returned, saved) in rows {
        let id = item_id(&id)?;
        let known = s
            .last
            .into_iter()
            .chain(s.trails.company.previous.iter().map(|r| r.end))
            .filter_map(|e| e.reward)
            .find(|i| i.id == id);
        let issue = match saved {
            None => known.ok_or(BAD)?,
            Some(raw) => {
                let issue = raw.reward()?;
                if s.trails.company.series.manual == 0
                    || issue.id != id
                    || known.is_some_and(|k| k != issue)
                    || issue.source != guild_systems::inventory::Source::Route
                {
                    return Err(BAD);
                }
                issue
            }
        };
        if metal.get() != RECEIPT_METAL_V1 {
            return Err(BAD);
        }
        let item = Item::restore(issue, 0, false).map_err(|_| BAD)?;
        entries.push(Entry {
            receipt: Receipt { item, metal },
            returned,
        });
    }
    Ok((
        rules,
        History::restore(attempt, &s.inventory, Snapshot { attempt, entries }).map_err(|_| BAD)?,
    ))
}

pub(super) fn restore(
    saved: Option<SavedSort>,
    inventory: &Inventory,
    last: Option<Outcome>,
    active: Option<u64>,
) -> Result<(Rules, History), &'static str> {
    let attempt = active
        .or_else(|| last.map(|end| end.attempt))
        .unwrap_or_default();
    let Some(SavedSort(automatic, [gray, green, blue], receipt)) = saved else {
        return Ok((Rules::default(), History::new(attempt)));
    };
    let rules = Rules {
        automatic,
        gray: rule(gray)?,
        green: rule(green)?,
        blue: rule(blue)?,
    };
    let Some((number, id, metal, returned)) = receipt else {
        return Ok((rules, History::new(attempt)));
    };
    let end = last.ok_or(BAD)?;
    let issued = end.reward.ok_or(BAD)?;
    if active.is_some()
        || number != end.attempt
        || issued.id != item_id(&id)?
        || (!returned && !end.salvaged)
        || metal.get() != RECEIPT_METAL_V1
    {
        return Err(BAD);
    }
    let item = Item::restore(issued, 0, false).map_err(|_| BAD)?;
    let entries = vec![Entry {
        receipt: Receipt { item, metal },
        returned,
    }];
    let history =
        History::restore(attempt, inventory, Snapshot { attempt, entries }).map_err(|_| BAD)?;
    Ok((rules, history))
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::wire::{Body, decode, encode};
    use guild_systems::{
        campaign::{Command, State},
        sorting::automatic::Change,
    };
    use std::num::NonZeroU128;

    fn start() -> State {
        State::new(NonZeroU128::MIN, "test", "А", "Б").unwrap()
    }

    fn step(state: &State, cmd: Command) -> State {
        state.apply(state.revision, cmd).unwrap().unwrap()
    }

    fn reopen(state: &State) -> State {
        decode(&encode(state).unwrap()).unwrap()
    }

    fn enable(state: &State) -> State {
        let rules = Rules {
            automatic: true,
            gray: Rule::Keep,
            green: Rule::Salvage,
            blue: Rule::SalvageUnlessSet,
        };
        let change = Change::preview(state, &state.sort_history, rules).unwrap();
        step(state, Command::Sorting(Box::new(change)))
    }

    fn win(state: &State) -> State {
        let mut s = step(state, Command::Begin);
        for _ in 0..3 {
            s = step(
                &s,
                Command::Finish {
                    point: s.active.unwrap(),
                    won: true,
                    steps: 10,
                },
            );
        }
        s
    }

    #[test]
    fn правила_должны_переноситься_без_разбора_прежних_вещей() {
        let s = win(&start());
        let next = enable(&s);
        assert_eq!(next.inventory, s.inventory);
        assert_eq!(reopen(&next), next);
        assert_eq!(reopen(&start()).sort_rules, Rules::default());
    }

    #[test]
    fn новая_награда_должна_разобраться_в_записи_итога() {
        let s = reopen(&enable(&start()));
        let saved = reopen(&win(&s));
        let end = saved.last.unwrap();
        assert_eq!(saved.revision, s.revision + 4);
        assert!(end.salvaged);
        assert!(saved.inventory.item(end.reward.unwrap().id).is_none());
        assert_eq!(saved.treasury.balance().metal, 3);
        assert_eq!(saved.sort_history.snapshot().entries.len(), 1);
    }

    #[test]
    fn возврат_после_переноса_должен_погасить_квитанцию_один_раз() {
        let saved = reopen(&win(&enable(&start())));
        let reward = saved.last.unwrap().reward.unwrap();
        let change = Change::restore(&saved, &saved.sort_history, reward.id).unwrap();
        let returned = reopen(&step(&saved, Command::Sorting(Box::new(change))));
        assert_eq!(returned.inventory.item(reward.id).unwrap().issued(), reward);
        assert_eq!(returned.treasury.balance().metal, 2);
        assert!(Change::restore(&returned, &returned.sort_history, reward.id).is_err());
    }

    #[test]
    fn новое_отправление_должно_закрыть_возврат() {
        let saved = win(&enable(&start()));
        let next = reopen(&step(&saved, Command::Begin));
        assert!(next.sort_history.snapshot().entries.is_empty());
        assert_eq!(next.sort_rules, saved.sort_rules);
    }

    #[test]
    fn квитанция_не_должна_подменять_номер_выдачи() {
        let saved = win(&enable(&start()));
        let mut body = Body::capture(&saved).unwrap();
        body.sorting.as_mut().unwrap().2.as_mut().unwrap().1 = "1".into();
        assert!(body.restore().is_err());
    }
}
