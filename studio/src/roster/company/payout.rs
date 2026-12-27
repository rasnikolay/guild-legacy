//! Выплата одного законченного цикла в черновике владельца кампании.
//! Повтор не меняет ни имущество, ни счётчик. Обновление истории, рекордов,
//! мастерства и сортировка входят в ту же запись, их выполняет вызывающий.
use super::{Formation, HeroId, Inventory, Item, ItemId, Locks, Roster};
use crate::{
    campaign::{ENCOUNTERS, State},
    drops::atlas_data::Departure,
    grants::{CURRENT, Grant},
    inventory::{IssuedItem, ItemSpec},
    room::{MAX_TICK, Summary},
    sorting::automatic::{Evidence, ordinary_r02},
    trails::Reward,
    treasury::Treasury,
};

pub mod income;

const STALE: &str = "Итог не соответствует отправлению.";

pub struct Reports<'a> {
    pub won: bool,
    /// Длительность только последнего зала.
    pub steps: u64,
    pub members: &'a [(HeroId, Summary)],
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Cycle {
    Lost,
    Won(Payout),
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct Payout {
    pub grant: Grant,
    pub issued: IssuedItem,
    pub after: ItemId,
    campaign: std::num::NonZeroU128,
    revision: u64,
    run_id: u64,
    cycle: u64,
    slots: crate::formation::Slots,
    departure: Departure,
}

impl Payout {
    /// Проверка бонуса до удаления назначения из черновика.
    pub fn matches_run(&self, state: &State, run_id: u64, cycle: u64) -> bool {
        self.run_id == run_id
            && self.cycle == cycle
            && self.matches_draft(state)
            && state.trails.company.runs.get(&run_id).is_some_and(|run| {
                run.paid_cycle == cycle
                    && run.formation.slots() == self.slots
                    && run
                        .mission
                        .as_ref()
                        .is_some_and(|m| m.departure == self.departure)
            })
    }

    pub(crate) fn departure(&self) -> Departure {
        self.departure
    }

    pub(crate) fn matches_draft(&self, state: &State) -> bool {
        self.campaign == state.campaign
            && self.revision == state.revision
            && self.grant.item_id == self.issued.id
            && self.grant.key == self.departure.key
            && self.after.get().checked_add(1) == Some(self.issued.id.get())
    }

    /// После установки last и до следующей выдачи. Чужой ID не получает
    /// разрешения на разбор, даже если описание вещи полностью совпадает.
    pub fn evidence(&self, item: &Item) -> Option<Evidence> {
        self.departure
            .evidence(self.issued, item, ordinary_r02(item))
    }
}

fn next_cycle(paid: u64, cycle: u64) -> Result<bool, &'static str> {
    if cycle == 0 {
        return Err("Неверный номер цикла.");
    }
    if cycle <= paid {
        return Ok(false);
    }
    if paid.checked_add(1) != Some(cycle) {
        return Err("Пропущен итог похода.");
    }
    Ok(true)
}

/// Вызывающий сверяет глобальный attempt с точкой этого run_id до зачёта зала.
/// В v6 одиночная точка ещё индексируется номером попытки. В пакетной выдаче
/// нельзя выводить attempt из последнего завершения или позиции в очереди.
pub fn apply_cycle(
    draft: &mut State,
    run_id: u64,
    cycle: u64,
    attempt: u64,
    departure: Departure,
    formation: &Formation,
    reports: Reports<'_>,
) -> Result<Option<Cycle>, &'static str> {
    let run = draft.trails.company.runs.get(&run_id).ok_or(STALE)?;
    if run_id == 0 || attempt == 0 {
        return Err(STALE);
    }
    if !next_cycle(run.paid_cycle, cycle)? {
        return Ok(None);
    }
    if &run.formation != formation
        || run.route != departure.key.route
        || !(1..=ENCOUNTERS).contains(&run.room)
        || (reports.won && run.room != ENCOUNTERS)
        || !(1..=MAX_TICK).contains(&reports.steps)
        || reports.steps < run.tick
        || !formation
            .participants()
            .eq(reports.members.iter().map(|(hero, _)| *hero))
        || reports.members.iter().any(|(_, r)| r.hero_hp > 0) != reports.won
    {
        return Err(STALE);
    }
    if let Some(point) = draft.active
        && point.attempt == run_id
        && point.attempt != attempt
    {
        return Err(STALE);
    }
    match &run.mission {
        Some(mission) if mission.departure == departure => {}
        None if draft.trails.history.started == Some(departure.key)
            && departure.goal.is_none()
            && draft.trails.completed(run.route, departure.key.difficulty)
                == Some(departure.completed) => {}
        _ => return Err(STALE),
    }
    for (_, report) in reports.members {
        report.validate(report.hero_hp > 0, reports.steps)?;
    }
    draft.locks()?;
    let mut roster = draft.roster()?;
    let company = &mut draft.trails.company;
    let run = company.runs.get_mut(&run_id).ok_or(STALE)?;
    if !reports.won {
        departure.pool()?;
        run.paid_cycle = cycle;
        return Ok(Some(Cycle::Lost));
    }
    let reward = CURRENT.reward(departure.key).ok_or(STALE)?;
    let spec = departure.draw(draft.campaign, attempt)?;
    let mut away = company.away_xp;
    if !formation.participants().any(|id| id == roster.founder()) {
        away = away
            .checked_add(u128::from(reward.experience))
            .ok_or("Достигнут предел опыта.")?;
    }
    let after = draft.inventory.last_item_id();
    let issued = award_once(
        &mut run.paid_cycle,
        cycle,
        &mut roster,
        &mut draft.inventory,
        &mut draft.treasury,
        formation,
        reward,
        spec,
    )?
    .ok_or(STALE)?;
    // State::roster помещает основателя первым. После issue нет отказов.
    draft.progress = roster.heroes()[0].progress;
    company.companions = roster.heroes()[1..].to_vec();
    company.away_xp = away;
    let grant = Grant::new(departure.key, reward, draft.treasury.wins(), issued.id);
    Ok(Some(Cycle::Won(Payout {
        campaign: draft.campaign,
        revision: draft.revision,
        run_id,
        cycle,
        slots: formation.slots(),
        grant,
        issued,
        after,
        departure,
    })))
}

/// Счётчик принадлежит одному походу. Вызывающий записывает его, результат,
/// историю выдачи и поступившую вещь в одной ревизии. Первый цикл имеет номер 1.
#[allow(clippy::too_many_arguments)]
pub fn award_once(
    paid_cycle: &mut u64,
    cycle: u64,
    roster: &mut Roster,
    inventory: &mut Inventory,
    treasury: &mut Treasury,
    formation: &Formation,
    reward: Reward,
    spec: ItemSpec,
) -> Result<Option<IssuedItem>, &'static str> {
    if !next_cycle(*paid_cycle, cycle)? {
        return Ok(None);
    }
    Locks::default().prepare(roster, inventory, formation.slots())?;
    let mut people = roster.clone();
    people
        .gain_experience(formation, reward.experience)
        .map_err(|_| "Не удалось начислить личный опыт.")?;
    let funds = treasury
        .after_victory(reward.gold)
        .map_err(|_| "Нет места для награды.")?;
    // issue проверяет номер и свойства до вставки. Дальше отказов нет.
    let item = inventory
        .issue(spec)
        .map_err(|_| "Не удалось выдать вещь.")?;
    *roster = people;
    *treasury = funds;
    *paid_cycle = cycle;
    Ok(Some(item))
}

#[cfg(test)]
mod tests;
