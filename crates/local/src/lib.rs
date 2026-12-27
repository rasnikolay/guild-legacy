//! A local slot for desktop builds. File work runs on the blocking pool.
mod catalog;
mod file;

pub use catalog::list_slots;
pub use file::LocalSlot;
