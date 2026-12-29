//! Сводка принадлежит одному назначению. Читаем уже сделанные начисления,
//! не выдаём имущество и не используем последний итог всей кампании.
use super::{Cycle, Formation, HeroId, ItemId, State, next_cycle};
use crate::skills::Healing;
use crate::{campaign::ENCOUNTERS, formation::MAX_PARTICIPANTS, formation::Slots};
use std::num::NonZeroU128;

pub const RECENT: usize = 12;
const BAD: &str = "Сводка не соответствует назначению.";
const OVERFLOW: &str = "Достигнут предел счётчика дохода.";

#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct Income(Snapshot);

#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct Snapshot {
    pub campaign: Option<NonZeroU128>,
    pub slots: Slots,
    pub wins: u64,
    pub losses: u64,
    /// Опыт каждого участника. Все члены постоянного строя получают его поровну.
    pub xp: u64,
    pub gold: u64,
    /// Включает металл от автоматического разбора.
    pub metal: u64,
    pub auto_metal: u64,
    pub salvaged: u64,
    pub targets: u64,
    pub recent_ids: Vec<ItemId>,
    /// В порядке непустых мест. Без начального снимка рост не восстанавливаем.
    pub mastery: Option<Vec<Mastery>>,
    /// Начальные значения и прирост. У старых серий нет точки отсчёта.
    pub healing: Option<Vec<[Healing; 2]>>,
}

#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct Mastery {
    pub before: [u64; 6],
    pub gained: [u64; 6],
    /// Избыток зачётов нескольких приёмов до отправки и за эту серию.
    pub extra: [u64; 2],
}

fn counts(state: &State, hero: HeroId) -> [u64; 6] {
    let [basic, power, sweep, brace] = state.skills.record(hero).mastery;
    let [cover, sunder] = state.skills.schools.uses(hero);
    [basic, power, sweep, brace, cover, sunder]
}

fn add(value: u64, delta: u64) -> Result<u64, &'static str> {
    value.checked_add(delta).ok_or(OVERFLOW)
}

impl Income {
    /// До зачёта первого зала. Последующий просмотр читает только зафиксированный прирост.
    pub fn start(formation: &Formation, state: &State) -> Result<Self, &'static str> {
        let result = Self(Snapshot {
            campaign: Some(state.campaign),
            slots: formation.slots(),
            healing: state.skills.support.infirmary.then(|| {
                formation
                    .participants()
                    .map(|hero| [state.skills.support.healing(hero), Healing::default()])
                    .collect()
            }),
            mastery: Some(
                formation
                    .participants()
                    .map(|hero| Mastery {
                        before: counts(state, hero),
                        gained: [0; 6],
                        extra: [
                            state
                                .skills
                                .extra_mastery
                                .get(&hero)
                                .copied()
                                .unwrap_or_default(),
                            0,
                        ],
                    })
                    .collect(),
            ),
            ..Default::default()
        });
        result.validate(formation, state)?;
        Ok(result)
    }

    pub fn snapshot(&self) -> &Snapshot {
        &self.0
    }

    pub fn cycles(&self) -> u64 {
        self.0.wins + self.0.losses
    }

    pub fn restore(s: Snapshot) -> Result<Self, &'static str> {
        if s.campaign.is_none() {
            return if s == Snapshot::default() {
                Ok(Self::default())
            } else {
                Err(BAD)
            };
        }
        let cycles = add(s.wins, s.losses)?;
        let heroes: Vec<_> = s.slots.iter().flatten().copied().collect();
        if !(1..=MAX_PARTICIPANTS).contains(&heroes.len())
            || heroes
                .iter()
                .enumerate()
                .any(|(i, id)| heroes[..i].contains(id))
            || s.salvaged > s.wins
            || s.targets > s.wins - s.salvaged
            || !matches!(
                s.metal.checked_sub(s.auto_metal),
                Some(0 | crate::treasury::FIRST_WIN_METAL)
            )
            || (s.wins > 0 && (s.gold == 0 || s.xp == 0))
            || s.auto_metal < s.salvaged
            || (s.salvaged == 0 && s.auto_metal != 0)
            || s.recent_ids.len() as u64 != s.wins.min(RECENT as u64)
            || s.recent_ids.windows(2).any(|ids| ids[0] >= ids[1])
            || (s.wins == 0 && (s.gold != 0 || s.xp != 0 || s.metal != 0))
        {
            return Err(BAD);
        }
        if let Some(heals) = &s.healing {
            let mut given = 0u128;
            let mut received = 0u128;
            if heals.len() != heroes.len() || s.mastery.is_none() {
                return Err(BAD);
            }
            for [before, gain] in heals {
                if !before.valid()
                    || !gain.valid()
                    || u128::from(gain.uses)
                        > u128::from(cycles)
                            * u128::from(ENCOUNTERS)
                            * u128::from(crate::room::MAX_TICK)
                {
                    return Err(BAD);
                }
                for (a, b) in before.counts().into_iter().zip(gain.counts()) {
                    add(a, b)?;
                }
                given += u128::from(gain.given);
                received += u128::from(gain.received);
            }
            if given != received {
                return Err(BAD);
            }
        }
        if let Some(rows) = &s.mastery {
            let max = u128::from(cycles) * u128::from(ENCOUNTERS) * 3;
            if rows.len() != heroes.len()
                || rows.iter().enumerate().any(|(i, row)| {
                    // Резерв даёт до одного зачёта, сверх этого учитывается сам боевой набор.
                    let reserves = (max / 3).min(u128::from(row.gained[2].min(row.gained[3])));
                    let [_, _, sweep, brace, cover, sunder] = row.gained;
                    let healing = s.healing.as_ref().map_or(0, |h| h[i][1].mastery);
                    row.extra[0].checked_add(row.extra[1]).is_none()
                        || !crate::skills::valid_combined(
                            [sweep, brace, cover, sunder, healing],
                            row.extra[1],
                            max,
                            reserves,
                        )
                        || row
                            .before
                            .iter()
                            .zip(row.gained)
                            .any(|(old, n)| old.checked_add(n).is_none() || u128::from(n) > max)
                })
            {
                return Err(BAD);
            }
        }
        Ok(Self(s))
    }

    pub fn validate(&self, formation: &Formation, state: &State) -> Result<(), &'static str> {
        let s = &self.0;
        if s.campaign.is_some()
            && (s.campaign != Some(state.campaign) || s.slots != formation.slots())
            || s.wins > state.treasury.wins()
            || s.recent_ids
                .last()
                .is_some_and(|id| *id > state.inventory.last_item_id())
            || formation.participants().count() > MAX_PARTICIPANTS
        {
            return Err(BAD);
        }
        let roster = state.roster()?;
        for (i, id) in formation.participants().enumerate() {
            if let Some(rows) = &s.healing {
                if !state.skills.support.infirmary {
                    return Err(BAD);
                }
                let [before, gain] = rows[i];
                for ((old, n), current) in before
                    .counts()
                    .into_iter()
                    .zip(gain.counts())
                    .zip(state.skills.support.healing(id).counts())
                {
                    if add(old, n)? > current {
                        return Err(BAD);
                    }
                }
            }
            if roster
                .hero(id)
                .map_err(|_| BAD)?
                .progress
                .total_experience()
                < s.xp
            {
                return Err(BAD);
            }
            if let Some(rows) = &s.mastery {
                let row = &rows[i];
                let available = state
                    .skills
                    .extra_mastery
                    .get(&id)
                    .copied()
                    .unwrap_or_default();
                if add(row.extra[0], row.extra[1])? > available {
                    return Err(BAD);
                }
                for (j, current) in counts(state, id).into_iter().enumerate() {
                    if add(row.before[j], row.gained[j])? > current {
                        return Err(BAD);
                    }
                }
            }
        }
        Ok(())
    }

    /// Вызывать после сортировки до общей записи. При ошибке любой строки
    /// прежняя сводка остаётся целой, черновик кампании отбрасывает владелец.
    pub fn record(
        &mut self,
        cycle: u64,
        outcome: &Cycle,
        formation: &Formation,
        state: &State,
    ) -> Result<bool, &'static str> {
        if !next_cycle(self.cycles(), cycle)? {
            return Ok(false);
        }
        self.validate(formation, state)?;
        let mut next = self.0.clone();
        next.campaign = Some(state.campaign);
        next.slots = formation.slots();
        if let Some(rows) = &mut next.healing {
            for ([before, gain], hero) in rows.iter_mut().zip(formation.participants()) {
                let mut delta = state.skills.support.healing(hero).counts();
                for (n, old) in delta.iter_mut().zip(before.counts()) {
                    *n = n.checked_sub(old).ok_or(BAD)?;
                }
                *gain = Healing::from_counts(delta);
            }
        }
        if let Some(rows) = &mut next.mastery {
            for (row, hero) in rows.iter_mut().zip(formation.participants()) {
                row.extra[1] = state
                    .skills
                    .extra_mastery
                    .get(&hero)
                    .copied()
                    .unwrap_or_default()
                    .checked_sub(row.extra[0])
                    .ok_or(BAD)?;
                for (i, current) in counts(state, hero).into_iter().enumerate() {
                    row.gained[i] = current.checked_sub(row.before[i]).ok_or(BAD)?;
                }
            }
        }
        match outcome {
            Cycle::Lost => next.losses = add(next.losses, 1)?,
            Cycle::Won(p) => {
                let id = p.issued.id;
                let reward = super::CURRENT.reward(p.grant.key).ok_or(BAD)?;
                if !p.matches_draft(state)
                    || p.grant.gold != reward.gold
                    || p.grant.xp != reward.experience
                    || p.cycle != cycle
                    || p.slots != next.slots
                    || next.recent_ids.last().is_some_and(|last| *last >= id)
                {
                    return Err(BAD);
                }
                let target = p.departure.goal == Some(p.issued.spec);
                let auto = match state.sort_history.entry(id) {
                    Some(entry)
                        if !target
                            && !entry.returned
                            && entry.receipt.item.issued() == p.issued
                            && state.inventory.item(id).is_none() =>
                    {
                        entry.receipt.metal.get()
                    }
                    None if state
                        .inventory
                        .item(id)
                        .is_some_and(|item| item.issued() == p.issued) =>
                    {
                        0
                    }
                    _ => return Err(BAD),
                };
                next.wins = add(next.wins, 1)?;
                next.gold = add(next.gold, p.grant.gold)?;
                next.xp = add(next.xp, p.grant.xp)?;
                next.auto_metal = add(next.auto_metal, auto)?;
                next.metal = add(add(next.metal, p.grant.metal)?, auto)?;
                next.salvaged = add(next.salvaged, u64::from(auto > 0))?;
                next.targets = add(next.targets, u64::from(target))?;
                if next.recent_ids.len() == RECENT {
                    next.recent_ids.remove(0);
                }
                next.recent_ids.push(id);
            }
        }
        let result = Self::restore(next)?;
        result.validate(formation, state)?;
        *self = result;
        Ok(true)
    }
}
