use crate::{
    battle::{Battle, BattleOutcome, Enemy, InvalidBattle},
    expedition::{Checkpoint, Expedition, ExpeditionError},
    progression::{Founder, Weapon, WeaponError, WeaponId},
};
use std::num::{NonZeroU32, NonZeroU64, NonZeroU128};
use thiserror::Error;

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Campaign {
    id: NonZeroU128,
    story: String,
    guild_name: String,
    founder_name: String,
    founder: Founder,
    expedition: Expedition,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum CampaignCommand {
    RenameGuild(String),
    EquipWeapon(WeaponId),
    /// Only for a new attempt. Resume by reading `campaign.expedition().active()`.
    BeginExpedition,
    FinishEncounter {
        point: Checkpoint,
        outcome: BattleOutcome,
        steps: u64,
    },
}

fn validated_name(name: &str) -> Result<String, InvalidCampaign> {
    if name.trim().is_empty() || name.len() > 1024 || name.chars().any(char::is_control) {
        return Err(InvalidCampaign::Name);
    }
    Ok(name.trim().to_owned())
}

#[derive(Debug, Error, PartialEq, Eq)]
pub enum InvalidCampaign {
    #[error("invalid guild or founder name")]
    Name,
    #[error("invalid story key")]
    Story,
    #[error(transparent)]
    Weapon(#[from] WeaponError),
    #[error("an expedition is already active")]
    ExpeditionActive,
    #[error(transparent)]
    Expedition(#[from] ExpeditionError),
}

impl Campaign {
    /// The caller supplies the identity. Restoring a campaign never generates a new one.
    pub fn new(id: NonZeroU128, story: &str, name: &str) -> Result<Self, InvalidCampaign> {
        Self::with_founder(
            id,
            story,
            name,
            Founder::new(Weapon {
                id: WeaponId(NonZeroU64::MIN),
                damage: NonZeroU32::new(3).unwrap(),
            }),
        )
    }

    pub fn with_founder(
        id: NonZeroU128,
        story: &str,
        name: &str,
        founder: Founder,
    ) -> Result<Self, InvalidCampaign> {
        Self::restore(id, story, name, "Рен", founder, Expedition::default())
    }

    pub fn restore(
        id: NonZeroU128,
        story: &str,
        name: &str,
        founder_name: &str,
        founder: Founder,
        expedition: Expedition,
    ) -> Result<Self, InvalidCampaign> {
        if story.is_empty()
            || story.len() > 128
            || !story
                .bytes()
                .all(|c| c.is_ascii_lowercase() || c.is_ascii_digit() || matches!(c, b'_' | b'-'))
        {
            return Err(InvalidCampaign::Story);
        }
        Ok(Self {
            id,
            story: story.to_owned(),
            guild_name: validated_name(name)?,
            founder_name: validated_name(founder_name)?,
            // The expedition may have been validated against a different founder.
            expedition: Expedition::restore(
                expedition.gold(),
                expedition.active(),
                expedition.last(),
                &founder,
            )?,
            founder,
        })
    }

    pub fn apply(&mut self, command: CampaignCommand) -> Result<(), InvalidCampaign> {
        match command {
            CampaignCommand::RenameGuild(name) => self.guild_name = validated_name(&name)?,
            CampaignCommand::EquipWeapon(id) => self.founder.equip(id)?,
            CampaignCommand::BeginExpedition => {
                if self.expedition.active().is_some() {
                    return Err(InvalidCampaign::ExpeditionActive);
                }
                self.expedition.start_or_resume()?;
            }
            CampaignCommand::FinishEncounter {
                point,
                outcome,
                steps,
            } => {
                self.expedition
                    .finish(&mut self.founder, point, outcome, steps)?;
            }
        }
        Ok(())
    }

    pub fn founder(&self) -> &Founder {
        &self.founder
    }

    pub fn founder_name(&self) -> &str {
        &self.founder_name
    }

    pub fn expedition(&self) -> &Expedition {
        &self.expedition
    }

    /// An encounter uses the weapon equipped at its start, even if a later loadout changes.
    pub fn start_battle(&self, hero_hp: u32, enemies: Vec<Enemy>) -> Result<Battle, InvalidBattle> {
        Battle::new(hero_hp, self.founder.attack_damage(), enemies)
    }

    pub fn story(&self) -> &str {
        &self.story
    }

    pub fn id(&self) -> NonZeroU128 {
        self.id
    }

    pub fn guild_name(&self) -> &str {
        &self.guild_name
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn профиль_должен_отклонять_пустое_имя() {
        assert_eq!(
            Campaign::new(NonZeroU128::MIN, "first", "   "),
            Err(InvalidCampaign::Name)
        );
    }
}
