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
        next.revision = next.revision.checked_add(1).ok_or(StoreError::Exhausted)?;
        next.campaign.apply(command)?;
        Ok(next)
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
