use std::{
    fs::{self, File, TryLockError},
    io::{ErrorKind, Read, Write},
    path::{Path, PathBuf},
};

use guild_profiles::{Change, MAX_BYTES, Slot, SlotId, Snapshot, StoreError};
use tempfile::NamedTempFile;

#[derive(Clone)]
pub struct LocalSlot {
    id: SlotId,
    directory: PathBuf,
}

impl LocalSlot {
    pub fn new(root: impl AsRef<Path>, slot: SlotId) -> Self {
        Self {
            id: slot,
            directory: root.as_ref().join(slot.to_string()),
        }
    }

    pub async fn backup(&self) -> Result<Option<Snapshot>, StoreError> {
        let path = self.directory.join("previous.glsave");
        let bytes = blocking(move || read(&path)).await?;
        Ok(bytes.as_deref().map(Snapshot::decode).transpose()?)
    }

    fn write_locked(&self, change: Change) -> Result<(), StoreError> {
        fs::create_dir_all(&self.directory).map_err(StoreError::storage)?;
        // A separate inode survives the atomic replacement of current.glsave.
        let guard = File::options()
            .create(true)
            .truncate(false)
            .read(true)
            .write(true)
            .open(self.directory.join("write.lock"))
            .map_err(StoreError::storage)?;
        guard.try_lock().map_err(|error| match error {
            TryLockError::WouldBlock => StoreError::Busy,
            TryLockError::Error(e) => StoreError::storage(e),
        })?;
        let path = self.directory.join("current.glsave");
        let current = read(&path)?;
        if current.as_deref() != change.expected() {
            return Err(StoreError::Conflict);
        }
        if let Some(old) = current {
            self.replace("previous.glsave", &old)?;
        } else {
            // A backup may be the only remaining copy of another campaign.
            match fs::symlink_metadata(self.directory.join("previous.glsave")) {
                Ok(_) => return Err(StoreError::Conflict),
                Err(e) if e.kind() == ErrorKind::NotFound => {}
                Err(e) => return Err(StoreError::storage(e)),
            }
        }
        self.replace("current.glsave", change.payload())
    }

    fn replace(&self, leaf: &str, data: &[u8]) -> Result<(), StoreError> {
        let mut temp = NamedTempFile::new_in(&self.directory).map_err(StoreError::storage)?;
        temp.write_all(data).map_err(StoreError::storage)?;
        temp.as_file().sync_all().map_err(StoreError::storage)?;
        if read(temp.path())?.as_deref() != Some(data) {
            return Err(StoreError::storage(std::io::Error::other(
                "staged snapshot mismatch",
            )));
        }
        temp.persist(self.directory.join(leaf))
            .map_err(|e| StoreError::storage(e.error))?;
        #[cfg(unix)]
        File::open(&self.directory)
            .and_then(|d| d.sync_all())
            .map_err(|e| StoreError::Unconfirmed(Box::new(e)))?;
        Ok(())
    }
}

fn read(path: &Path) -> Result<Option<Vec<u8>>, StoreError> {
    let file = match File::open(path) {
        Ok(file) => file,
        Err(e) if e.kind() == ErrorKind::NotFound => return Ok(None),
        Err(e) => return Err(StoreError::storage(e)),
    };
    let mut bytes = Vec::new();
    file.take(MAX_BYTES as u64 + 1)
        .read_to_end(&mut bytes)
        .map_err(StoreError::storage)?;
    if bytes.len() > MAX_BYTES {
        return Err(guild_profiles::FormatError::TooLarge.into());
    }
    Ok(Some(bytes))
}

async fn blocking<T: Send + 'static>(
    task: impl FnOnce() -> Result<T, StoreError> + Send + 'static,
) -> Result<T, StoreError> {
    tokio::task::spawn_blocking(task)
        .await
        .map_err(StoreError::storage)?
}

impl Slot for LocalSlot {
    fn id(&self) -> SlotId {
        self.id
    }

    async fn read_payload(&mut self) -> Result<Option<Vec<u8>>, StoreError> {
        let path = self.directory.join("current.glsave");
        blocking(move || read(&path)).await
    }

    async fn apply(&mut self, change: Change) -> Result<(), StoreError> {
        let slot = self.clone();
        blocking(move || slot.write_locked(change)).await
    }
}
