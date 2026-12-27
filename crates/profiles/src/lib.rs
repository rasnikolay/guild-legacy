//! Transfer format and write policy, independent of the database and engine.
mod error;
mod snapshot;
mod store;

pub use error::{FormatError, StoreError};
pub use snapshot::{FORMAT_VERSION, MAX_BYTES, Snapshot};
pub use store::{Change, Loaded, Slot, SlotId, advance, insert, load};

#[cfg(feature = "contract-tests")]
pub mod contract;
