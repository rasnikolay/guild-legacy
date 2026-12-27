//! A local slot for desktop builds. File work runs on the blocking pool.
mod catalog;
mod file;
mod transfer;

pub use catalog::list_slots;
pub use file::LocalSlot;
pub use transfer::{ImportPreview, export_save, preview_import};
