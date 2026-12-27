use std::num::NonZeroU128;

use crate::{FormatError, StoreError};
use guild_core::{Campaign, CampaignCommand};
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};

pub const FORMAT_VERSION: u32 = 1;
pub const MAX_BYTES: usize = 1024 * 1024;
const MAGIC: &str = "guild-legacy";

// Only these private wire types are serialized. Engine and database types never enter the file.
#[derive(Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
struct Envelope {
    kind: String,
    format: u32,
    body: BodyV1,
    checksum: String,
}

#[derive(Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
struct BodyV1 {
    campaign_id: String,
    story: String,
    guild: String,
    revision: u64,
}

impl BodyV1 {
    fn checksum(&self) -> String {
        let bytes = serde_json::to_vec(self).expect("fixed fields serialize to JSON");
        format!("{:x}", Sha256::digest(bytes))
    }
}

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
        let body = BodyV1 {
            campaign_id: format!("{:032x}", self.campaign.id()),
            story: self.campaign.story().into(),
            guild: self.campaign.guild_name().into(),
            revision: self.revision,
        };
        let envelope = Envelope {
            kind: MAGIC.into(),
            format: FORMAT_VERSION,
            checksum: body.checksum(),
            body,
        };
        serde_json::to_vec(&envelope).expect("fixed fields serialize to JSON")
    }

    /// Preview only. Decoding cannot change a local slot.
    pub fn decode(bytes: &[u8]) -> Result<Self, FormatError> {
        if bytes.len() > MAX_BYTES {
            return Err(FormatError::TooLarge);
        }
        #[derive(Deserialize)]
        struct Header {
            kind: String,
            format: u32,
        }
        let header: Header = serde_json::from_slice(bytes).map_err(|_| FormatError::Invalid)?;
        if header.kind != MAGIC {
            return Err(FormatError::Invalid);
        }
        if header.format != FORMAT_VERSION {
            return Err(FormatError::Version(header.format));
        }
        let parsed: Envelope = serde_json::from_slice(bytes).map_err(|_| FormatError::Invalid)?;
        let b = parsed.body;
        if b.checksum() != parsed.checksum {
            return Err(FormatError::Integrity);
        }
        let id = u128::from_str_radix(&b.campaign_id, 16)
            .ok()
            .and_then(NonZeroU128::new)
            .ok_or(FormatError::Invalid)?;
        if format!("{id:032x}") != b.campaign_id || b.revision == 0 || b.guild.trim() != b.guild {
            return Err(FormatError::Invalid);
        }
        Ok(Self {
            campaign: Campaign::new(id, &b.story, &b.guild)?,
            revision: b.revision,
        })
    }
}

#[cfg(test)]
mod tests {
    use super::*;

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
