use guild_profiles::{SlotId, StoreError};
use std::{fs, io::ErrorKind, num::NonZeroU128, path::Path};

/// Discover candidate slots without decoding the entire collection. A damaged campaign
/// must not prevent the player from opening another one or recovering its backup.
pub async fn list_slots(root: impl AsRef<Path>) -> Result<Vec<SlotId>, StoreError> {
    let root = root.as_ref().to_owned();
    tokio::task::spawn_blocking(move || scan(&root))
        .await
        .map_err(StoreError::storage)?
}

fn scan(root: &Path) -> Result<Vec<SlotId>, StoreError> {
    let entries = match fs::read_dir(root) {
        Ok(entries) => entries,
        Err(e) if e.kind() == ErrorKind::NotFound => return Ok(Vec::new()),
        Err(e) => return Err(StoreError::storage(e)),
    };
    let mut ids = Vec::new();
    for entry in entries {
        let entry = entry.map_err(StoreError::storage)?;
        if !entry.file_type().map_err(StoreError::storage)?.is_dir() {
            continue;
        }
        let name = entry.file_name();
        let Some(name) = name.to_str() else { continue };
        let Ok(value) = NonZeroU128::from_str_radix(name, 16) else {
            continue;
        };
        let id = SlotId(value);
        if id.to_string() == name
            && ["current.glsave", "previous.glsave"]
                .iter()
                .any(|file| entry.path().join(file).is_file())
        {
            ids.push(id);
        }
    }
    ids.sort_by_key(|id| id.0);
    Ok(ids)
}
