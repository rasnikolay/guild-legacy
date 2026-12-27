//! Engine-independent campaign rules.
mod campaign;
pub mod diagnostics;
mod encounter;

pub use campaign::{Campaign, CampaignCommand, InvalidCampaign};
pub use encounter::{Encounter, Playback};
