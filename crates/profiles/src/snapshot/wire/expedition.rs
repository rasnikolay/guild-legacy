use super::SavedWeapon;
use guild_core::{
    InvalidCampaign,
    battle::BattleOutcome,
    expedition::{Checkpoint, Expedition, Reward, RouteResult},
    progression::Founder,
};
use serde::{Deserialize, Serialize};

#[derive(Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
pub(super) struct SavedExpedition {
    gold: u64,
    active: Option<SavedCheckpoint>,
    last: Option<SavedResult>,
}

#[derive(Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
struct SavedCheckpoint {
    attempt: u64,
    encounter: u8,
    completed_steps: u64,
}

#[derive(Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
struct SavedResult {
    attempt: u64,
    encounter: u8,
    steps: u64,
    #[serde(with = "SavedOutcome")]
    outcome: BattleOutcome,
    reward: Option<SavedReward>,
}

#[derive(Deserialize, Serialize)]
#[serde(remote = "BattleOutcome", rename_all = "snake_case")]
enum SavedOutcome {
    Victory,
    Defeat,
}

#[derive(Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
struct SavedReward {
    gold: u64,
    experience: u32,
    weapon: SavedWeapon,
}

impl From<&Expedition> for SavedExpedition {
    fn from(route: &Expedition) -> Self {
        Self {
            gold: route.gold(),
            active: route.active().map(|point| SavedCheckpoint {
                attempt: point.attempt,
                encounter: point.encounter,
                completed_steps: point.completed_steps,
            }),
            last: route.last().map(|result| SavedResult {
                attempt: result.attempt,
                encounter: result.encounter,
                steps: result.steps,
                outcome: result.outcome,
                reward: result.reward.map(|reward| SavedReward {
                    gold: reward.gold,
                    experience: reward.experience,
                    weapon: reward.weapon.into(),
                }),
            }),
        }
    }
}

impl SavedExpedition {
    pub(super) fn restore(self, founder: &Founder) -> Result<Expedition, InvalidCampaign> {
        let active = self.active.map(|point| Checkpoint {
            attempt: point.attempt,
            encounter: point.encounter,
            completed_steps: point.completed_steps,
        });
        let last = self.last.map(|result| RouteResult {
            attempt: result.attempt,
            encounter: result.encounter,
            steps: result.steps,
            outcome: result.outcome,
            reward: result.reward.map(|reward| Reward {
                gold: reward.gold,
                experience: reward.experience,
                weapon: reward.weapon.into(),
            }),
        });
        Ok(Expedition::restore(self.gold, active, last, founder)?)
    }
}
