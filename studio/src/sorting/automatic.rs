//! Для старых вещей доступна только проба. План списания создаётся исключительно
//! для нового прихода с границей выдачи, снятой владельцем до первого начисления.
use super::*;
use crate::{
    campaign::State, drops, forge::salvage_yield, inventory::Source, loadouts::protected_by,
    treasury::Amount,
};
use std::collections::BTreeSet;

pub fn stock(state: &State) -> Stock<'_> {
    Stock {
        inventory: &state.inventory,
        revision: state.revision,
        last_attempt: state.latest_attempt(),
        metal: state.treasury.balance().metal,
    }
}

/// Внешняя история выдачи определяет первую часть, а назначение — цель и занятость.
/// Если хотя бы один признак неизвестен, для этого ID следует передать None.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct Evidence {
    pub part: Part,
    pub unique: bool,
    pub target: bool,
    pub busy: bool,
    pub returning: bool,
    pub excluded: bool,
}

/// Только обычная выдача известных таблиц без целей, комплектов и занятости.
/// Новые виды добычи должны получить явные сведения от своего источника.
pub fn ordinary_r02(item: &Item) -> Option<Evidence> {
    let issued = item.issued();
    static TABLES: std::sync::LazyLock<Vec<drops::Table>> = std::sync::LazyLock::new(|| {
        use drops::atlas_data::{self, VARIANTS};
        VARIANTS
            .into_iter()
            .filter_map(|v| {
                let key = atlas_data::latest(v.route, v.difficulty)?;
                atlas_data::table(key, atlas_data::INTRO_WINS)
            })
            .collect()
    });
    if issued.source != Source::Route
        || !TABLES
            .iter()
            .any(|table| table.entries().iter().any(|(spec, _)| *spec == issued.spec))
    {
        return None;
    }
    Some(Evidence {
        part: Part::Ordinary,
        unique: false,
        target: false,
        busy: false,
        returning: false,
        excluded: false,
    })
}

fn facts(
    state: &State,
    scope: Scope,
    evidence: impl Fn(&Item) -> Option<Evidence>,
) -> BTreeMap<ItemId, Facts> {
    // Если состав походов не согласуется с имуществом, не разрешаем
    // автоматический разбор даже при положительном заключении источника.
    let Ok(locks) = state.locks() else {
        return BTreeMap::new();
    };
    state
        .inventory
        .storage()
        .iter()
        .filter_map(|item| {
            if matches!(scope, Scope::Arrivals { after } if item.id() <= after) {
                return None;
            }
            let info = evidence(item)?;
            // История проверяет остаток пригодных клинков по всей партии.
            let permission = salvage_yield(item, true, || true)
                .ok()
                .filter(|&metal| state.treasury.after_salvage(metal).is_ok())
                .and_then(NonZeroU64::new)
                .map_or(Permission::Forbidden, Permission::Allowed);
            Some((
                item.id(),
                Facts {
                    permission,
                    part: info.part,
                    unique: info.unique,
                    target: info.target,
                    returning: info.returning,
                    excluded: info.excluded
                        || info.busy
                        || locks.busy().items.contains(&item.id())
                        || protected_by(&state.loadouts, item.id()).is_some(),
                },
            ))
        })
        .collect()
}

#[derive(Clone, Debug, Eq, PartialEq)]
enum Intent {
    Settings(Preview),
    Restore(Offer),
}

#[derive(Clone, Debug, Eq, PartialEq)]
pub struct Change {
    campaign: std::num::NonZeroU128,
    intent: Intent,
}

impl Change {
    pub fn preview(state: &State, history: &History, rules: Rules) -> Result<Self, Error> {
        let scope = Scope::All;
        let facts = facts(state, scope, ordinary_r02);
        let mut preview = history.preview(
            stock(state),
            Batch {
                scope,
                rules,
                facts: &facts,
            },
        )?;
        if !rules.automatic {
            for row in &mut preview.rows {
                if matches!(row.decision, Decision::ByQuality(_)) {
                    row.decision = Decision::Keep(Keep::Disabled);
                }
            }
            preview.summary = Summary {
                kept: preview.rows.len(),
                ..Summary::default()
            };
        }
        Ok(Self {
            campaign: state.campaign,
            intent: Intent::Settings(preview),
        })
    }

    pub fn restore(state: &State, history: &History, id: ItemId) -> Result<Self, Error> {
        check_return(state, id)?;
        Ok(Self {
            campaign: state.campaign,
            intent: Intent::Restore(history.offer(stock(state), id)?),
        })
    }

    pub fn trial(&self) -> Option<&Preview> {
        match &self.intent {
            Intent::Settings(preview) => Some(preview),
            Intent::Restore(_) => None,
        }
    }

    pub fn receipt(&self) -> Option<Receipt> {
        match &self.intent {
            Intent::Settings(_) => None,
            Intent::Restore(offer) => Some(offer.receipt()),
        }
    }

    pub fn confirm(
        &self,
        state: &mut State,
        history: &mut History,
        rules: &mut Rules,
    ) -> Result<bool, Error> {
        if self.campaign != state.campaign {
            return Err(Error::Stale);
        }
        match &self.intent {
            Intent::Settings(preview) => {
                if self != &Self::preview(state, history, preview.rules)? {
                    return Err(Error::Stale);
                }
                let changed = *rules != preview.rules;
                *rules = preview.rules;
                Ok(changed)
            }
            Intent::Restore(offer) => {
                check_return(state, offer.receipt().item.id())?;
                let plan = history.prepare_return(stock(state), offer)?;
                execute(state, history, plan)?;
                Ok(true)
            }
        }
    }
}

fn check_return(state: &State, id: ItemId) -> Result<(), Error> {
    state
        .locks()
        .and_then(|locks| locks.guard(&state.inventory, None, &[id]))
        .map_err(|_| Error::WrongOwnership)
}

/// Для АФК вызывающий передаёт сведения именно этой выдачи, включая цели.
/// Отсутствие сведений никогда не заменяется данными основной вылазки.
pub fn arrivals(
    state: &mut State,
    history: &mut History,
    rules: Rules,
    after: ItemId,
    evidence: impl Fn(&Item) -> Option<Evidence>,
) -> Result<Preview, Error> {
    if after > state.inventory.last_item_id() {
        return Err(Error::Stale);
    }
    let scope = Scope::Arrivals { after };
    let facts = facts(state, scope, evidence);
    let batch = Batch {
        scope,
        rules,
        facts: &facts,
    };
    let preview = history.preview(stock(state), batch)?;
    if preview.summary.salvaged > 0 {
        let plan = match history.prepare(stock(state), batch, &preview) {
            Ok(plan) => plan,
            Err(Error::MetalOverflow) => {
                // Недостаток места для всей партии не должен лишить игрока награды.
                let mut blocked = facts;
                for fact in blocked.values_mut() {
                    fact.permission = Permission::Forbidden;
                }
                return history.preview(
                    stock(state),
                    Batch {
                        scope,
                        rules,
                        facts: &blocked,
                    },
                );
            }
            Err(error) => return Err(error),
        };
        execute(state, history, plan)?;
    }
    Ok(preview)
}

fn execute(state: &mut State, history: &mut History, plan: Plan) -> Result<(), Error> {
    let inventory = &state.inventory;
    let mut storage = inventory.storage().to_vec();
    let mut last = state.last;
    let treasury = match plan.action() {
        Action::Salvage(receipts) => {
            let removed: BTreeSet<_> = receipts.iter().map(|r| r.item.id()).collect();
            storage.retain(|item| !removed.contains(&item.id()));
            if let Some(end) = &mut last
                && end
                    .reward
                    .is_some_and(|reward| removed.contains(&reward.id))
            {
                end.salvaged = true;
            }
            let metal = plan
                .metal_after()
                .checked_sub(state.treasury.balance().metal)
                .ok_or(Error::WrongBalance)?;
            state
                .treasury
                .after_salvage(metal)
                .map_err(|_| Error::WrongBalance)?
        }
        Action::Return(receipt) => {
            storage.push(receipt.item);
            if let Some(end) = &mut last
                && let Some(reward) = end.reward
                && reward.id == receipt.item.id()
            {
                if reward != receipt.item.issued() || !end.salvaged {
                    return Err(Error::WrongOwnership);
                }
                end.salvaged = false;
            }
            state
                .treasury
                .pay(Amount {
                    gold: 0,
                    metal: receipt.metal.get(),
                })
                .map_err(|_| Error::WrongBalance)?
        }
    };
    let inventory = Inventory::restore(
        inventory.last_item_id(),
        inventory.heroes().map(|(hero, gear)| (hero, gear.clone())),
        storage,
    )
    .map_err(|_| Error::WrongOwnership)?;
    plan.finish(
        history,
        Stock {
            inventory: &inventory,
            metal: treasury.balance().metal,
            ..stock(state)
        },
    )?;
    state.inventory = inventory;
    state.treasury = treasury;
    state.last = last;
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{
        campaign::{ENCOUNTERS, EXPERIENCE, Outcome},
        growth::PersonalProgress,
        loadouts::{Loadout, Preset},
        treasury::Treasury,
    };
    use std::num::NonZeroU128;

    fn rules() -> Rules {
        Rules {
            automatic: true,
            gray: Rule::Salvage,
            green: Rule::SalvageUnlessSet,
            blue: Rule::Keep,
        }
    }

    fn stock_pair() -> (State, ItemId, ItemId, History) {
        let mut state = State::new(NonZeroU128::MIN, "test", "Г", "А").unwrap();
        let spec = drops::for_win(NonZeroU64::MIN);
        let old = state.inventory.issue(spec).unwrap().id;
        let reward = state.inventory.issue(spec).unwrap();
        state.last = Some(Outcome {
            attempt: 1,
            encounter: ENCOUNTERS,
            steps: 90,
            reward: Some(reward),
            salvaged: false,
        });
        state.treasury = Treasury::from_validated(Amount { gold: 5, metal: 2 }, 1);
        state.progress = PersonalProgress::restore(EXPERIENCE, None).unwrap();
        state.trails.history = state.legacy_history().unwrap();
        (state, old, reward.id, History::new(1))
    }

    #[test]
    fn проба_и_включение_не_должны_разобрать_старые_вещи() {
        let (mut state, _, _, mut history) = stock_pair();
        let before = state.clone();
        let mut saved = Rules::default();
        let change = Change::preview(&state, &history, rules()).unwrap();
        assert_eq!(change.trial().unwrap().summary().metal, 2);
        change
            .confirm(&mut state, &mut history, &mut saved)
            .unwrap();
        assert_eq!(state, before);
        assert_eq!(saved, rules());
    }

    #[test]
    fn выключенный_фильтр_должен_сохранить_новую_вещь() {
        let (mut state, old, _, mut history) = stock_pair();
        let before = state.clone();
        let report = arrivals(
            &mut state,
            &mut history,
            Rules {
                automatic: false,
                ..rules()
            },
            old,
            ordinary_r02,
        )
        .unwrap();
        assert_eq!(report.rows()[0].decision, Decision::Keep(Keep::Disabled));
        assert_eq!(state, before);
    }

    #[test]
    fn приход_должен_разобрать_только_новый_экземпляр_по_цене_кузницы() {
        let (mut state, old, new, mut history) = stock_pair();
        let report = arrivals(&mut state, &mut history, rules(), old, ordinary_r02).unwrap();
        assert_eq!(
            report.summary(),
            Summary {
                kept: 0,
                salvaged: 1,
                metal: 1
            }
        );
        assert!(state.inventory.item(old).is_some());
        assert!(state.inventory.item(new).is_none());
        assert!(state.last.unwrap().salvaged);
        assert_eq!(state.treasury.balance().metal, 3);
    }

    #[test]
    fn возврат_после_восстановления_истории_должен_вернуть_точную_вещь_один_раз() {
        let (mut state, old, new, mut history) = stock_pair();
        state.inventory.sharpen(new).unwrap();
        let before = state.clone();
        let mut saved = rules();
        arrivals(&mut state, &mut history, saved, old, ordinary_r02).unwrap();
        let mut restored = History::restore(1, &state.inventory, history.snapshot()).unwrap();
        let change = Change::restore(&state, &restored, new).unwrap();
        change
            .confirm(&mut state, &mut restored, &mut saved)
            .unwrap();
        assert_eq!(state, before);
        assert_eq!(
            change.confirm(&mut state, &mut restored, &mut saved),
            Err(Error::AlreadyReturned)
        );
        assert_eq!(state, before);
    }

    #[test]
    fn приход_без_сведений_не_должен_подставлять_обычную_добычу() {
        let (mut state, old, _, mut history) = stock_pair();
        let report = arrivals(&mut state, &mut history, rules(), old, |_| None).unwrap();
        assert_eq!(report.rows()[0].decision, Decision::Keep(Keep::Unknown));
    }

    #[test]
    fn неактивный_набор_должен_защитить_новую_вещь() {
        let (mut state, old, new, mut history) = stock_pair();
        let mut set = Loadout::empty("Запас");
        set.slots[0] = Some(new);
        state.loadouts[0]
            .save(Preset::Second, set, &state.inventory)
            .unwrap();
        let report = arrivals(&mut state, &mut history, rules(), old, ordinary_r02).unwrap();
        assert_eq!(report.rows()[0].decision, Decision::Keep(Keep::Excluded));
        assert!(state.inventory.item(new).is_some());
    }

    #[test]
    fn цель_фоновой_выдачи_должна_остаться_в_сумке() {
        let (mut state, old, new, mut history) = stock_pair();
        let report = arrivals(&mut state, &mut history, rules(), old, |item| {
            Some(Evidence {
                target: true,
                ..ordinary_r02(item)?
            })
        })
        .unwrap();
        assert_eq!(report.rows()[0].decision, Decision::Keep(Keep::Target));
        assert!(state.inventory.item(new).is_some());
    }

    #[test]
    fn подтверждение_не_должно_принять_изменившуюся_пробу() {
        let (mut state, _, new, mut history) = stock_pair();
        let mut saved = Rules::default();
        let change = Change::preview(&state, &history, rules()).unwrap();
        state.inventory.set_pinned(new, true).unwrap();
        assert_eq!(
            change.confirm(&mut state, &mut history, &mut saved),
            Err(Error::Stale)
        );
        assert_eq!(saved, Rules::default());
    }
}
