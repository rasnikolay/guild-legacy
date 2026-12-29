//! Даты принадлежат локальному слоту, а не переносимому снимку. У копий
//! совпадает номер кампании, а после замены снимка может совпасть только слот.
use super::{Library, access, lock_file, publish, read_options, regular_file, sync_dir};
use serde::{Deserialize, Serialize};
use std::{
    io::Read,
    num::NonZeroU128,
    path::Path,
    time::{SystemTime, UNIX_EPOCH},
};

const FILE: &str = "studio-dates.json";
const LOCK: &str = "studio-dates.lock";
const MAX_BYTES: u64 = 256;
const INVALID: &str = "Даты кампании недоступны.";

#[derive(Default, Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct Dates {
    slot: String,
    campaign: String,
    pub(crate) created_at: Option<u64>,
    pub(crate) last_played_at: Option<u64>,
}

pub(crate) enum Event {
    Created,
    Played,
}

impl Dates {
    fn read(path: &Path, id: &str, campaign: NonZeroU128) -> Result<Self, String> {
        if !regular_file(path)? {
            return Ok(Self {
                slot: id.into(),
                campaign: campaign.to_string(),
                ..Self::default()
            });
        }
        let mut bytes = Vec::new();
        read_options()
            .open(path)
            .map_err(access)?
            .take(MAX_BYTES + 1)
            .read_to_end(&mut bytes)
            .map_err(access)?;
        if bytes.len() as u64 > MAX_BYTES {
            return Err(INVALID.into());
        }
        let saved: Self = serde_json::from_slice(&bytes).map_err(|_| INVALID)?;
        if saved.slot != id || saved.campaign != campaign.to_string() {
            return Err(INVALID.into());
        }
        Ok(saved)
    }
}

impl Library {
    pub(crate) fn dates(&self, id: &str, campaign: NonZeroU128) -> Dates {
        self.slot_dir(id)
            .and_then(|dir| Dates::read(&dir.join(FILE), id, campaign))
            .unwrap_or_default()
    }

    // Собственный замок не занимает ни выбор, ни запись прогресса.
    // Ошибка этих необязательных данных не отменяет состоявшийся вход.
    pub(crate) fn record_date(&self, id: &str, campaign: NonZeroU128, event: Event) {
        let _ = self.write_date(id, campaign, event);
    }

    fn write_date(&self, id: &str, campaign: NonZeroU128, event: Event) -> Result<(), String> {
        let dir = self.slot_dir(id)?;
        let _lock = lock_file(&dir.join(LOCK))?;
        let path = dir.join(FILE);
        let mut dates = Dates::read(&path, id, campaign)?;
        let now = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .map_err(|_| INVALID)?
            .as_secs();
        match event {
            Event::Created => dates.created_at = Some(now),
            Event::Played => dates.last_played_at = Some(now),
        }
        let bytes = serde_json::to_vec(&dates).map_err(|_| INVALID)?;
        publish(&dir, &path, &bytes)?;
        sync_dir(&dir)
    }
}
