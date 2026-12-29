use guild_core::InvalidCampaign;
use thiserror::Error;

#[derive(Debug, Error)]
pub enum FormatError {
    #[error("profile exceeds the input limit")]
    TooLarge,
    #[error("invalid profile")]
    Invalid,
    #[error("unsupported profile format {0}")]
    Version(u32),
    #[error("profile checksum mismatch")]
    Integrity,
    #[error(transparent)]
    Campaign(#[from] InvalidCampaign),
}

#[derive(Debug, Error)]
pub enum StoreError {
    #[error("open a copy in a new slot to preserve the original save format")]
    CopyRequired,
    #[error("campaign command rejected: {0}")]
    Rejected(#[from] InvalidCampaign),
    #[error("revision exhausted")]
    Exhausted,
    #[error("slot has changed since preview")]
    Conflict,
    #[error("slot is busy")]
    Busy,
    #[error("write outcome unknown, reload before continuing")]
    Unconfirmed(#[source] Box<dyn std::error::Error + Send + Sync>),
    #[error(transparent)]
    Format(#[from] FormatError),
    #[error("storage operation failed")]
    Storage(#[source] Box<dyn std::error::Error + Send + Sync>),
}

impl StoreError {
    pub fn storage(cause: impl std::error::Error + Send + Sync + 'static) -> Self {
        Self::Storage(Box::new(cause))
    }
}
