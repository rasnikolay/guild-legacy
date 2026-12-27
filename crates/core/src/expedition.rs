//! MECH-003. One route at a time within a single campaign continuation.
//! Persist the expedition and its founder together before showing the result.

use crate::{
    battle::BattleOutcome,
    progression::{Founder, Weapon, WeaponError, WeaponId},
};
use std::num::{NonZeroU32, NonZeroU64};

pub const ENCOUNTERS: u8 = 3;

// Provisional R01 rewards. The starting weapon in Campaign deals 3 damage.
const GOLD: u64 = 5;
const EXPERIENCE: u32 = 25;

/// Keep the checkpoint returned at battle start with that battle's result.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Checkpoint {
    /// One-based route number, unchanged across all three encounters.
    pub attempt: u64,
    /// One-based encounter to start or replay.
    pub encounter: u8,
    /// Steps in completed encounters only.
    pub completed_steps: u64,
}

impl Checkpoint {
    fn valid(self) -> bool {
        match self.encounter {
            1 => self.completed_steps == 0,
            2..=ENCOUNTERS => {
                let completed = u64::from(self.encounter - 1);
                self.completed_steps >= completed
                    && self.completed_steps <= u64::MAX - (u64::from(ENCOUNTERS) - completed)
            }
            _ => false,
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Reward {
    pub gold: u64,
    pub experience: u32,
    pub weapon: Weapon,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct RouteResult {
    pub attempt: u64,
    pub encounter: u8,
    /// Includes the final encounter, even on defeat.
    pub steps: u64,
    pub outcome: BattleOutcome,
    pub reward: Option<Reward>,
}

impl RouteResult {
    fn valid(self, wins: u64, founder: &Founder) -> bool {
        if self.attempt == 0
            || !(1..=ENCOUNTERS).contains(&self.encounter)
            || self.steps < u64::from(self.encounter)
        {
            return false;
        }
        match (self.outcome, self.reward) {
            (BattleOutcome::Defeat, None) => wins < self.attempt,
            (BattleOutcome::Victory, Some(reward)) => {
                wins > 0
                    && self.encounter == ENCOUNTERS
                    && reward == Reward::for_win(reward.weapon.id, wins)
                    && (founder.equipped() == reward.weapon
                        || founder.storage().contains(&reward.weapon))
            }
            _ => false,
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Progress {
    Next(Checkpoint),
    Finished(RouteResult),
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, thiserror::Error)]
pub enum ExpeditionError {
    #[error("result does not match the active encounter")]
    StaleResult,
    #[error("an encounter must take at least one step")]
    EmptyEncounter,
    #[error("expedition counter overflow")]
    Overflow,
    #[error("inconsistent expedition state")]
    InvalidState,
    #[error(transparent)]
    Weapon(#[from] WeaponError),
}

#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct Expedition {
    gold: u64,
    active: Option<Checkpoint>,
    last: Option<RouteResult>,
}

impl Expedition {
    pub fn gold(&self) -> u64 {
        self.gold
    }

    pub fn active(&self) -> Option<Checkpoint> {
        self.active
    }

    pub fn last(&self) -> Option<RouteResult> {
        self.last
    }

    /// Rebuild from the three getters and the founder from the same snapshot.
    /// R01 has no spending or weapon removal. A founder can predate the route.
    pub fn restore(
        gold: u64,
        active: Option<Checkpoint>,
        last: Option<RouteResult>,
        founder: &Founder,
    ) -> Result<Self, ExpeditionError> {
        let closed = last.map_or(0, |result| result.attempt);
        if let Some(point) = active
            && (closed.checked_add(1) != Some(point.attempt) || !point.valid())
        {
            return Err(ExpeditionError::InvalidState);
        }

        let wins = gold / GOLD;
        if !gold.is_multiple_of(GOLD)
            || wins > closed
            || wins > founder.storage().len() as u64
            || wins > u64::from(founder.total_experience() / EXPERIENCE)
            || last.is_some_and(|result| !result.valid(wins, founder))
        {
            return Err(ExpeditionError::InvalidState);
        }
        Ok(Self { gold, active, last })
    }

    pub fn start_or_resume(&mut self) -> Result<Checkpoint, ExpeditionError> {
        if let Some(point) = self.active {
            return Ok(point);
        }
        let attempt = self
            .last
            .map_or(0, |result| result.attempt)
            .checked_add(1)
            .ok_or(ExpeditionError::Overflow)?;
        let point = Checkpoint {
            attempt,
            encounter: 1,
            completed_steps: 0,
        };
        self.active = Some(point);
        Ok(point)
    }

    /// Supply the original checkpoint and the step count through BattleEvent::Finished.
    /// A rejected result leaves both the route and the founder unchanged.
    pub fn finish(
        &mut self,
        founder: &mut Founder,
        point: Checkpoint,
        outcome: BattleOutcome,
        steps: u64,
    ) -> Result<Progress, ExpeditionError> {
        if self.active != Some(point) {
            return Err(ExpeditionError::StaleResult);
        }
        if steps == 0 {
            return Err(ExpeditionError::EmptyEncounter);
        }
        let total = point
            .completed_steps
            .checked_add(steps)
            .ok_or(ExpeditionError::Overflow)?;
        if outcome == BattleOutcome::Victory && point.encounter < ENCOUNTERS {
            let next = Checkpoint {
                attempt: point.attempt,
                encounter: point.encounter + 1,
                completed_steps: total,
            };
            // Leave room for at least one step in each remaining encounter.
            if !next.valid() {
                return Err(ExpeditionError::Overflow);
            }
            self.active = Some(next);
            return Ok(Progress::Next(next));
        }

        let reward = match outcome {
            BattleOutcome::Defeat => None,
            BattleOutcome::Victory => Some(self.grant(founder)?),
        };
        let result = RouteResult {
            attempt: point.attempt,
            encounter: point.encounter,
            steps: total,
            outcome,
            reward,
        };
        self.last = Some(result);
        self.active = None;
        Ok(Progress::Finished(result))
    }

    fn grant(&mut self, founder: &mut Founder) -> Result<Reward, ExpeditionError> {
        let gold = self
            .gold
            .checked_add(GOLD)
            .ok_or(ExpeditionError::Overflow)?;
        // Founder normally saturates experience. Here only the full award is valid.
        founder
            .total_experience()
            .checked_add(EXPERIENCE)
            .ok_or(ExpeditionError::Overflow)?;
        let id = next_weapon_id(founder)?;
        let reward = Reward::for_win(id, gold / GOLD);

        // receive_weapon checks for duplicates before inserting. Nothing after it can fail.
        founder.receive_weapon(reward.weapon)?;
        founder.gain_experience(reward.experience);
        self.gold = gold;
        Ok(reward)
    }
}

fn next_weapon_id(founder: &Founder) -> Result<WeaponId, ExpeditionError> {
    let equipped = founder.equipped().id;
    let stored = founder.storage().iter().map(|weapon| weapon.id);
    let highest = stored.clone().fold(equipped, WeaponId::max);
    if let Some(id) = highest.0.checked_add(1) {
        return Ok(WeaponId(id));
    }

    // One of the N weapons has ID u64::MAX, so at least one ID in 1..=N is free.
    let mut occupied = vec![false; founder.storage().len() + 1];
    for id in stored.chain([equipped]) {
        let index = id.0.get() - 1;
        if index < occupied.len() as u64 {
            occupied[index as usize] = true;
        }
    }
    occupied
        .iter()
        .position(|&used| !used)
        .and_then(|index| NonZeroU64::new(index as u64 + 1))
        .map(WeaponId)
        .ok_or(ExpeditionError::Overflow)
}

impl Reward {
    fn for_win(id: WeaponId, wins: u64) -> Self {
        let damage = if wins.is_multiple_of(2) { 6 } else { 5 };
        Self {
            gold: GOLD,
            experience: EXPERIENCE,
            weapon: Weapon {
                id,
                damage: NonZeroU32::new(damage).unwrap(),
            },
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn переполнение_золота_не_должно_выдавать_часть_награды() {
        // A valid snapshot cannot reach this balance under R01's experience limit.
        let point = Checkpoint {
            attempt: 1,
            encounter: ENCOUNTERS,
            completed_steps: u64::from(ENCOUNTERS - 1),
        };
        let mut route = Expedition {
            gold: u64::MAX,
            active: Some(point),
            last: None,
        };
        let mut hero = Founder::new(Weapon {
            id: WeaponId(NonZeroU64::MIN),
            damage: NonZeroU32::MIN,
        });
        let before = (route.clone(), hero.clone());
        assert_eq!(
            route.finish(&mut hero, point, BattleOutcome::Victory, 1),
            Err(ExpeditionError::Overflow)
        );
        assert_eq!((route, hero), before);
    }
}
