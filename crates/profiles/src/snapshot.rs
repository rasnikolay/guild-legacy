mod wire;

use crate::{FormatError, StoreError};
use guild_core::{Campaign, CampaignCommand};

pub const FORMAT_VERSION: u32 = 3;
pub const MAX_BYTES: usize = 1024 * 1024;

/// A portable, immutable checkpoint. Physical slot identity deliberately stays local.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Snapshot {
    campaign: Campaign,
    revision: u64,
}

impl Snapshot {
    pub fn first(campaign: Campaign) -> Self {
        Self {
            campaign,
            revision: 1,
        }
    }

    pub fn campaign(&self) -> &Campaign {
        &self.campaign
    }
    pub fn revision(&self) -> u64 {
        self.revision
    }

    pub(crate) fn advance(&self, command: CampaignCommand) -> Result<Self, StoreError> {
        let mut next = self.clone();
        next.apply(command)?;
        Ok(next)
    }

    fn apply(&mut self, command: CampaignCommand) -> Result<(), StoreError> {
        let revision = self.revision.checked_add(1).ok_or(StoreError::Exhausted)?;
        self.campaign.apply(command)?;
        self.revision = revision;
        Ok(())
    }

    /// Check the remaining checkpoints, including the full award, without
    /// writing the slot. Use the same transitions and encoding as advance.
    pub fn check_expedition_capacity(&self) -> Result<(), StoreError> {
        self.check_expedition_limit(MAX_BYTES)
    }

    /// A side write can add a digit to the last mandatory revision.
    pub fn check_expedition_after_equip(
        &self,
        id: guild_core::progression::WeaponId,
    ) -> Result<(), StoreError> {
        self.advance(CampaignCommand::EquipWeapon(id))?
            .check_expedition_capacity()
    }

    fn check_expedition_limit(&self, limit: usize) -> Result<(), StoreError> {
        use guild_core::{battle::BattleOutcome, expedition::ENCOUNTERS};
        let mut next = self.clone();
        let apply = |s: &mut Self, command| -> Result<(), StoreError> {
            s.apply(command)?;
            if s.encode().len() > limit {
                return Err(FormatError::TooLarge.into());
            }
            Ok(())
        };
        if next.campaign.expedition().active().is_none() {
            apply(&mut next, CampaignCommand::BeginExpedition)?;
        }
        while let Some(point) = next.campaign.expedition().active() {
            // The longest representable step count, leaving one per later room.
            let steps = u64::MAX - point.completed_steps - u64::from(ENCOUNTERS - point.encounter);
            apply(
                &mut next,
                CampaignCommand::FinishEncounter {
                    point,
                    outcome: BattleOutcome::Victory,
                    steps,
                },
            )?;
        }
        Ok(())
    }

    pub fn encode(&self) -> Vec<u8> {
        wire::encode(self)
    }

    /// Preview only. Decoding cannot change a local slot.
    pub fn decode(bytes: &[u8]) -> Result<Self, FormatError> {
        Self::decode_with_version(bytes).map(|(_, snapshot)| snapshot)
    }

    pub(crate) fn decode_with_version(bytes: &[u8]) -> Result<(u32, Self), FormatError> {
        wire::decode(bytes)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::num::NonZeroU128;

    fn example() -> Snapshot {
        Snapshot::first(Campaign::new(NonZeroU128::MIN, "test", "Янтарь").unwrap())
    }

    #[test]
    fn проверка_места_должна_учитывать_полный_итог_v3() {
        let start = example();
        let active = start.advance(CampaignCommand::BeginExpedition).unwrap();
        let mut checkpoint = active.clone();
        let mut limit = checkpoint.encode().len();
        while let Some(point) = checkpoint.campaign().expedition().active() {
            checkpoint
                .apply(CampaignCommand::FinishEncounter {
                    point,
                    outcome: guild_core::battle::BattleOutcome::Victory,
                    steps: u64::MAX / 4,
                })
                .unwrap();
            if checkpoint.campaign().expedition().active().is_some() {
                limit = limit.max(checkpoint.encode().len());
            }
        }
        assert!(checkpoint.encode().len() > limit);
        assert!(matches!(
            start.check_expedition_limit(limit),
            Err(StoreError::Format(FormatError::TooLarge))
        ));
        assert!(matches!(
            active.check_expedition_limit(limit),
            Err(StoreError::Format(FormatError::TooLarge))
        ));
        assert!(start.check_expedition_capacity().is_ok());
    }

    #[test]
    fn смена_оружия_должна_учитывать_рост_разряда_последней_ревизии() {
        use guild_core::{
            battle::BattleOutcome,
            progression::{Founder, Weapon, WeaponId},
        };
        let weapon = |id: u64| Weapon {
            id: WeaponId(id.try_into().unwrap()),
            damage: 3.try_into().unwrap(),
        };
        let founder = Founder::restore(weapon(1), vec![weapon(2)], 0).unwrap();
        let data = Campaign::with_founder(NonZeroU128::MIN, "test", "A", founder).unwrap();
        let mut active = Snapshot::first(data)
            .advance(CampaignCommand::BeginExpedition)
            .unwrap();
        active.revision = 6;
        let mut end = active.clone();
        while let Some(point) = end.campaign().expedition().active() {
            end.apply(CampaignCommand::FinishEncounter {
                point,
                outcome: BattleOutcome::Victory,
                steps: u64::MAX / 4,
            })
            .unwrap();
        }
        let limit = end.encode().len();
        assert_eq!(end.revision(), 9);
        active.check_expedition_limit(limit).unwrap();
        let changed = active
            .advance(CampaignCommand::EquipWeapon(weapon(2).id))
            .unwrap();
        assert!(matches!(
            changed.check_expedition_limit(limit),
            Err(StoreError::Format(FormatError::TooLarge))
        ));
    }

    #[test]
    fn экспорт_должен_сохранить_содержимое_и_ревизию() {
        let profile = example()
            .advance(CampaignCommand::RenameGuild("Клён".into()))
            .unwrap();
        assert_eq!(Snapshot::decode(&profile.encode()).unwrap(), profile);
    }

    #[test]
    fn импорт_должен_отклонять_изменённое_содержимое() {
        let text = String::from_utf8(example().encode())
            .unwrap()
            .replace("Янтарь", "Кварц");
        assert!(matches!(
            Snapshot::decode(text.as_bytes()),
            Err(FormatError::Integrity)
        ));
    }

    #[test]
    fn импорт_должен_различать_будущую_версию_и_повреждение() {
        assert!(matches!(
            Snapshot::decode(br#"{"kind":"guild-legacy","format":99,"next":true}"#),
            Err(FormatError::Version(99))
        ));
    }

    #[test]
    fn импорт_должен_ограничивать_размер_до_разбора() {
        assert!(matches!(
            Snapshot::decode(&vec![0; MAX_BYTES + 1]),
            Err(FormatError::TooLarge)
        ));
    }
}
