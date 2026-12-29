//! Device-local selection. Never include it in a portable snapshot.
use guild_profiles::SlotId;
use std::{
    fs::{self, File},
    io::{ErrorKind, Read, Write},
    num::NonZeroU128,
    path::Path,
    sync::atomic::{AtomicU64, Ordering},
};

const ACTIVE: &str = "current-slot";
const DIRECTORY_ERROR: &str = "Не удалось открыть папку сохранений.";
const SELECTION_ERROR: &str = "Не удалось запомнить выбор кампании.";

pub fn parse(key: &str) -> Option<SlotId> {
    let id = SlotId(NonZeroU128::from_str_radix(key, 16).ok()?);
    (id.to_string() == key).then_some(id)
}

pub fn read(root: &Path) -> Option<SlotId> {
    // An unreadable preference must not hide independent campaigns.
    let file = File::open(root.join(ACTIVE)).ok()?;
    let mut bytes = vec![];
    file.take(33).read_to_end(&mut bytes).ok()?;
    parse(std::str::from_utf8(&bytes).ok()?)
}

pub fn first_run(root: &Path) -> Result<bool, &'static str> {
    let entries = match fs::read_dir(root) {
        Ok(entries) => entries,
        Err(error) if error.kind() == ErrorKind::NotFound => return Ok(true),
        Err(_) => return Err(DIRECTORY_ERROR),
    };
    for entry in entries {
        let name = entry.map_err(|_| DIRECTORY_ERROR)?.file_name();
        if name == ACTIVE || name.to_str().and_then(parse).is_some() {
            return Ok(false);
        }
    }
    Ok(true)
}

pub fn vacant(root: &Path) -> Result<SlotId, &'static str> {
    // Reserve even unreadable slots and those containing only a backup.
    for number in 1..=u128::MAX {
        let id = SlotId(NonZeroU128::new(number).unwrap());
        match fs::symlink_metadata(root.join(id.to_string())) {
            Ok(_) => continue,
            Err(error) if error.kind() == ErrorKind::NotFound => return Ok(id),
            Err(_) => return Err(DIRECTORY_ERROR),
        }
    }
    Err("Нет свободного места для новой кампании.")
}

pub fn write(root: &Path, id: SlotId) -> Result<(), &'static str> {
    static NEXT_TEMP: AtomicU64 = AtomicU64::new(1);
    let temp = root.join(format!(
        ".{ACTIVE}-{}-{}.tmp",
        std::process::id(),
        NEXT_TEMP.fetch_add(1, Ordering::Relaxed)
    ));
    let mut file = File::create_new(&temp).map_err(|_| SELECTION_ERROR)?;
    let staged = file
        .write_all(id.to_string().as_bytes())
        .and_then(|_| file.sync_all());
    drop(file);
    if staged
        .and_then(|_| fs::rename(&temp, root.join(ACTIVE)))
        .is_err()
    {
        let _ = fs::remove_file(temp);
        return Err(SELECTION_ERROR);
    }
    Ok(())
}
