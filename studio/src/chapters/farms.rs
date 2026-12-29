use super::{FOUNDER, HeroId, INVALID, Road, Slots, Stage, State, capacity};
use std::collections::BTreeMap;

/// Один повтор за минуту. Обе отметки времени хранятся в миллисекундах Unix.
pub const FARM_INTERVAL_MS: u64 = 60_000;

#[derive(Clone, Debug, Eq, PartialEq)]
pub struct Farm {
    pub stage: Stage,
    pub slots: Slots,
    pub next_at_ms: u64,
    pub started_at_ms: u64,
    pub attempts: u64,
    pub wins: u64,
    pub gold: u64,
    pub items: u64,
    /// Опыт каждого участника, как в RoadReward.
    pub xp: u64,
}

impl Farm {
    pub fn new(stage: Stage, slots: Slots, started_at_ms: u64) -> Result<Self, &'static str> {
        Ok(Self {
            stage,
            slots,
            next_at_ms: started_at_ms.checked_add(FARM_INTERVAL_MS).ok_or(INVALID)?,
            started_at_ms,
            attempts: 0,
            wins: 0,
            gold: 0,
            items: 0,
            xp: 0,
        })
    }

    fn check(&self, awarded: u32) -> Result<(), &'static str> {
        let next = self
            .attempts
            .checked_add(1)
            .and_then(|n| n.checked_mul(FARM_INTERVAL_MS))
            .and_then(|elapsed| self.started_at_ms.checked_add(elapsed));
        let (gold, xp) = self.stage.prize(false);
        let possible = self.stage.drops().filter(|row| row.repeat_pct > 0).count() as u64;
        if self.slots.iter().flatten().count() > capacity(self.stage.chapter())
            || next != Some(self.next_at_ms)
            || self.wins > self.attempts
            || self.wins > u64::from(awarded)
            || self.gold != gold * self.wins
            || self.xp != xp * self.wins
            || self.items > possible * self.wins
        {
            return Err(INVALID);
        }
        Ok(())
    }
}

/// Повторы со спутниками без основателя занимают место в общем счётчике.
/// Их опыт и зачёты не должны разрешать лишнее начисление другим героям.
#[derive(Default)]
pub(super) struct Away {
    pub stages: BTreeMap<Stage, u32>,
    pub heroes: BTreeMap<HeroId, u64>,
}

impl Road {
    fn repeats(&self, stage: Stage) -> Result<u32, &'static str> {
        self.wins
            .get(usize::from(stage.number() - 1))
            .and_then(|n| n.checked_sub(1))
            .ok_or(INVALID)
    }

    pub(super) fn check_parties(&self, s: &State) -> Result<Away, &'static str> {
        let mut away = Away::default();
        for ((stage, ids), &count) in &self.away {
            if count == 0
                || ids.is_empty()
                || ids.len() > capacity(stage.chapter())
                || ids.windows(2).any(|p| p[0] >= p[1])
                || ids
                    .iter()
                    .any(|id| *id == FOUNDER || s.inventory.equipped(*id).is_none())
            {
                return Err(INVALID);
            }
            let total = away.stages.entry(*stage).or_default();
            *total = total.checked_add(count).ok_or(INVALID)?;
            if *total > self.repeats(*stage)? {
                return Err(INVALID);
            }
            for id in ids {
                *away.heroes.entry(*id).or_default() += u64::from(count);
            }
        }
        // Участников и их вещи уже сверили с вылазками и караулом в State::locks.
        // Два действующих отряда не могут претендовать на одни и те же победы.
        for farm in &self.farms {
            let stage = farm.stage;
            let repeats = self.repeats(stage)?;
            let earned = if farm.slots.contains(&Some(FOUNDER)) {
                repeats - away.stages.get(&stage).copied().unwrap_or_default()
            } else {
                let mut ids: Vec<_> = farm.slots.iter().flatten().copied().collect();
                ids.sort_unstable();
                self.away.get(&(stage, ids)).copied().unwrap_or_default()
            };
            farm.check(earned)?;
        }
        Ok(away)
    }
}
