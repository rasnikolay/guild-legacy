//! Version-specific data only. Game rules stay in guild-core.
mod expedition;

use super::{FORMAT_VERSION, MAX_BYTES, Snapshot};
use crate::FormatError;
use expedition::SavedExpedition;
use guild_core::{
    Campaign, InvalidCampaign,
    progression::{Founder, Weapon, WeaponId},
};
use serde::{Deserialize, Serialize, de::DeserializeOwned};
use sha2::{Digest, Sha256};
use std::num::{NonZeroU32, NonZeroU64, NonZeroU128};

const MAGIC: &str = "guild-legacy";

#[derive(Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
struct Envelope<T> {
    kind: String,
    format: u32,
    body: T,
    checksum: String,
}

// Field order and integer types are part of the v1 and v2 checksums.
#[derive(Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
struct Identity {
    campaign_id: String,
    story: String,
    guild: String,
    revision: u64,
}

impl Identity {
    fn checked_id(&self) -> Result<NonZeroU128, FormatError> {
        let id = u128::from_str_radix(&self.campaign_id, 16)
            .ok()
            .and_then(NonZeroU128::new)
            .ok_or(FormatError::Invalid)?;
        if format!("{id:032x}") != self.campaign_id
            || self.revision == 0
            || self.guild.trim() != self.guild
        {
            return Err(FormatError::Invalid);
        }
        Ok(id)
    }
}

#[derive(Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
struct BodyV2 {
    identity: Identity,
    equipped: SavedWeapon,
    storage: Vec<SavedWeapon>,
    experience: u32,
}

// Only Rust reads the JSON. Keep full-width unsigned integers here, even
// when a value needs a string representation in Godot's signed Variant API.
#[derive(Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
struct BodyV3 {
    identity: Identity,
    equipped: SavedWeapon,
    // [id, damage] saves 14 bytes per stored weapon. Even a v2 inventory
    // near MAX_BYTES leaves room for the new fields on its first export.
    storage: Vec<(NonZeroU64, NonZeroU32)>,
    experience: u32,
    founder_name: String,
    expedition: SavedExpedition,
}

#[derive(Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
struct SavedWeapon {
    id: NonZeroU64,
    damage: NonZeroU32,
}

impl From<Weapon> for SavedWeapon {
    fn from(item: Weapon) -> Self {
        Self {
            id: item.id.0,
            damage: item.damage,
        }
    }
}

impl From<SavedWeapon> for Weapon {
    fn from(item: SavedWeapon) -> Self {
        Self {
            id: WeaponId(item.id),
            damage: item.damage,
        }
    }
}

fn restore_founder(
    equipped: SavedWeapon,
    storage: impl IntoIterator<Item = SavedWeapon>,
    experience: u32,
) -> Result<Founder, InvalidCampaign> {
    Ok(Founder::restore(
        equipped.into(),
        storage.into_iter().map(Into::into).collect(),
        experience,
    )?)
}

fn checksum(body: &impl Serialize) -> String {
    let bytes = serde_json::to_vec(body).expect("fixed fields serialize to JSON");
    format!("{:x}", Sha256::digest(bytes))
}

fn checked<T: DeserializeOwned + Serialize>(bytes: &[u8]) -> Result<T, FormatError> {
    let parsed: Envelope<T> = serde_json::from_slice(bytes).map_err(|_| FormatError::Invalid)?;
    if checksum(&parsed.body) != parsed.checksum {
        return Err(FormatError::Integrity);
    }
    Ok(parsed.body)
}

pub(super) fn encode(snapshot: &Snapshot) -> Vec<u8> {
    let campaign = snapshot.campaign();
    let founder = campaign.founder();
    let body = BodyV3 {
        identity: Identity {
            campaign_id: format!("{:032x}", campaign.id()),
            story: campaign.story().into(),
            guild: campaign.guild_name().into(),
            revision: snapshot.revision(),
        },
        equipped: founder.equipped().into(),
        storage: founder
            .storage()
            .iter()
            .map(|item| (item.id.0, item.damage))
            .collect(),
        experience: founder.total_experience(),
        founder_name: campaign.founder_name().into(),
        expedition: campaign.expedition().into(),
    };
    let envelope = Envelope {
        kind: MAGIC.into(),
        format: FORMAT_VERSION,
        checksum: checksum(&body),
        body,
    };
    serde_json::to_vec(&envelope).expect("fixed fields serialize to JSON")
}

pub(super) fn decode(bytes: &[u8]) -> Result<(u32, Snapshot), FormatError> {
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
    let (campaign, revision) = match header.format {
        1 => {
            let meta: Identity = checked(bytes)?;
            let campaign = Campaign::new(meta.checked_id()?, &meta.story, &meta.guild)?;
            (campaign, meta.revision)
        }
        2 => {
            let body: BodyV2 = checked(bytes)?;
            let meta = body.identity;
            let founder = restore_founder(body.equipped, body.storage, body.experience)?;
            let campaign =
                Campaign::with_founder(meta.checked_id()?, &meta.story, &meta.guild, founder)?;
            (campaign, meta.revision)
        }
        3 => {
            let body: BodyV3 = checked(bytes)?;
            let meta = body.identity;
            if body.founder_name.trim() != body.founder_name {
                return Err(FormatError::Invalid);
            }
            let storage = body
                .storage
                .into_iter()
                .map(|(id, damage)| SavedWeapon { id, damage });
            let founder = restore_founder(body.equipped, storage, body.experience)?;
            let expedition = body.expedition.restore(&founder)?;
            let campaign = Campaign::restore(
                meta.checked_id()?,
                &meta.story,
                &meta.guild,
                &body.founder_name,
                founder,
                expedition,
            )?;
            (campaign, meta.revision)
        }
        version => return Err(FormatError::Version(version)),
    };
    Ok((header.format, Snapshot { campaign, revision }))
}

#[cfg(test)]
mod tests {
    use super::*;
    use guild_core::{expedition::ExpeditionError, progression::WeaponError};

    // Recompute the checksum so a rejection exercises restoration, not integrity.
    fn changed(edit: impl FnOnce(&mut BodyV3)) -> Result<Snapshot, FormatError> {
        let campaign = Campaign::new(NonZeroU128::MIN, "a", "Маяк").unwrap();
        let bytes = Snapshot::first(campaign).encode();
        let mut envelope: Envelope<BodyV3> = serde_json::from_slice(&bytes).unwrap();
        edit(&mut envelope.body);
        envelope.checksum = checksum(&envelope.body);
        Snapshot::decode(&serde_json::to_vec(&envelope).unwrap())
    }

    #[test]
    fn импорт_не_должен_дублировать_надетое_оружие_на_складе() {
        let result = changed(|body| {
            body.storage.push((body.equipped.id, body.equipped.damage));
        });
        assert!(matches!(
            result,
            Err(FormatError::Campaign(InvalidCampaign::Weapon(
                WeaponError::DuplicateId
            )))
        ));
    }

    #[test]
    fn импорт_не_должен_исправлять_имя_основателя_молча() {
        assert!(matches!(
            changed(|body| body.founder_name.push(' ')),
            Err(FormatError::Invalid)
        ));
    }

    #[test]
    fn импорт_должен_отклонять_пропущенную_попытку() {
        let result = changed(|body| {
            body.expedition = serde_json::from_value(serde_json::json!({
                "gold": 0,
                "active": {"attempt": 2, "encounter": 1, "completed_steps": 0},
                "last": null
            }))
            .unwrap();
        });
        assert!(matches!(
            result,
            Err(FormatError::Campaign(InvalidCampaign::Expedition(
                ExpeditionError::InvalidState
            )))
        ));
    }
}
