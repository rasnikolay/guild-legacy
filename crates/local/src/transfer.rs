use crate::LocalSlot;
use guild_profiles::{Loaded, MAX_BYTES, Snapshot, StoreError, insert};
use std::{
    fs::File,
    io::{self, Read, Write},
    path::Path,
};
use tempfile::NamedTempFile;

/// Export the selected confirmed revision, even if its slot has since advanced.
pub async fn export_save(selected: &Loaded, path: impl AsRef<Path>) -> Result<(), StoreError> {
    let path = path.as_ref().to_owned();
    if !path
        .extension()
        .is_some_and(|ext| ext.eq_ignore_ascii_case("glsave"))
    {
        return Err(StoreError::storage(io::Error::new(
            io::ErrorKind::InvalidInput,
            "expected a .glsave destination",
        )));
    }
    let snapshot = selected.snapshot().clone();
    tokio::task::spawn_blocking(move || {
        let directory = path
            .parent()
            .filter(|p| !p.as_os_str().is_empty())
            .unwrap_or(Path::new("."))
            .canonicalize()
            .map_err(StoreError::storage)?;
        // A slot reserves its entire subtree. Check the resolved components
        // before staging and publish through the same resolved directory.
        if directory
            .iter()
            .filter_map(|name| name.to_str())
            .any(|name| name.len() == 32 && name.bytes().all(|b| b.is_ascii_hexdigit()))
        {
            return Err(StoreError::storage(io::Error::new(
                io::ErrorKind::PermissionDenied,
                "reserved save slot directory",
            )));
        }
        let destination = directory.join(path.file_name().expect("checked .glsave extension"));
        let mut staged = NamedTempFile::new_in(&directory).map_err(StoreError::storage)?;
        staged
            .write_all(&snapshot.encode())
            .map_err(StoreError::storage)?;
        staged.as_file().sync_all().map_err(StoreError::storage)?;
        staged
            .persist_noclobber(&destination)
            .map_err(|e| StoreError::storage(e.error))?;
        #[cfg(unix)]
        File::open(directory)
            .and_then(|d| d.sync_all())
            .map_err(|e| StoreError::Unconfirmed(Box::new(e)))?;
        Ok(())
    })
    .await
    .map_err(StoreError::storage)?
}

/// Keep this value while the confirmation dialog is open. Drop it to cancel.
#[derive(Debug)]
pub struct ImportPreview(Snapshot);

impl ImportPreview {
    pub fn snapshot(&self) -> &Snapshot {
        &self.0
    }

    /// The source file is never reopened. On conflict another slot may be chosen.
    pub async fn import_into(&self, destination: &mut LocalSlot) -> Result<Loaded, StoreError> {
        insert(destination, self.0.clone()).await
    }
}

pub async fn preview_import(path: impl AsRef<Path>) -> Result<ImportPreview, StoreError> {
    let path = path.as_ref().to_owned();
    tokio::task::spawn_blocking(move || {
        let mut bytes = Vec::new();
        File::open(path)
            .map_err(StoreError::storage)?
            .take(MAX_BYTES as u64 + 1)
            .read_to_end(&mut bytes)
            .map_err(StoreError::storage)?;
        Ok(ImportPreview(Snapshot::decode(&bytes)?))
    })
    .await
    .map_err(StoreError::storage)?
}
