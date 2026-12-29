use crate::{FormatError, Snapshot, StoreError};
use guild_core::CampaignCommand;
use std::sync::Arc;

/// Local branch address, never taken from an imported file name.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct SlotId(pub std::num::NonZeroU128);

impl std::fmt::Display for SlotId {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        write!(f, "{:032x}", self.0)
    }
}

/// Adapter boundary. Use load, insert and advance for application code.
pub trait Slot {
    fn id(&self) -> SlotId;
    fn read_payload(&mut self) -> impl Future<Output = Result<Option<Vec<u8>>, StoreError>> + Send;
    /// Compare the exact bytes under the same lock/transaction as the replacement.
    fn apply(&mut self, change: Change) -> impl Future<Output = Result<(), StoreError>> + Send;
}

/// The original bytes remain the comparison token even after decoding an older format.
#[derive(Clone, Debug)]
pub struct Loaded {
    slot: SlotId,
    source_format: u32,
    original: Arc<[u8]>,
    snapshot: Snapshot,
}

impl Loaded {
    pub(crate) fn from_bytes(slot: SlotId, bytes: Vec<u8>) -> Result<Self, FormatError> {
        let (source_format, snapshot) = Snapshot::decode_with_version(&bytes)?;
        Ok(Self {
            slot,
            source_format,
            snapshot,
            original: bytes.into(),
        })
    }

    /// Import into an empty slot before continuing a previous format.
    pub fn requires_copy(&self) -> bool {
        self.source_format != crate::FORMAT_VERSION
    }

    /// A catalog can remember its selection without retaining every inventory.
    pub fn source_digest(&self) -> [u8; 32] {
        use sha2::{Digest, Sha256};
        Sha256::digest(&self.original).into()
    }

    /// The same comparison as the storage precondition, including whitespace.
    pub fn same_source(&self, other: &Self) -> bool {
        self.slot == other.slot && self.original == other.original
    }

    /// A matching replacement is visible, but a failed directory sync still
    /// leaves its durability unknown. Never infer success from a revision alone.
    pub fn shows_transition(&self, command: CampaignCommand, actual: &Self) -> bool {
        self.slot == actual.slot
            && !self.requires_copy()
            && self
                .snapshot
                .advance(command)
                .is_ok_and(|next| next.encode().as_slice() == actual.original.as_ref())
    }

    pub fn snapshot(&self) -> &Snapshot {
        &self.snapshot
    }
}

/// Only the application functions below can construct a valid transition.
pub struct Change {
    expected: Option<Arc<[u8]>>,
    payload: Arc<[u8]>,
}

impl Change {
    pub fn expected(&self) -> Option<&[u8]> {
        self.expected.as_deref()
    }
    pub fn payload(&self) -> &[u8] {
        &self.payload
    }
}

pub async fn load(slot: &mut impl Slot) -> Result<Option<Loaded>, StoreError> {
    let Some(bytes) = slot.read_payload().await? else {
        return Ok(None);
    };
    Ok(Some(Loaded::from_bytes(slot.id(), bytes)?))
}

/// Create or import a copy in an empty slot. Never replace an existing branch.
pub async fn insert(slot: &mut impl Slot, snapshot: Snapshot) -> Result<Loaded, StoreError> {
    persist(slot, None, snapshot).await
}

/// A new revision is derived from the exact state read by this caller.
pub async fn advance(
    slot: &mut impl Slot,
    base: &Loaded,
    command: CampaignCommand,
) -> Result<Loaded, StoreError> {
    if base.slot != slot.id() {
        return Err(StoreError::Conflict);
    }
    if base.requires_copy() {
        return Err(StoreError::CopyRequired);
    }
    let next = base.snapshot.advance(command)?;
    persist(slot, Some(base.original.clone()), next).await
}

async fn persist(
    slot: &mut impl Slot,
    expected: Option<Arc<[u8]>>,
    snapshot: Snapshot,
) -> Result<Loaded, StoreError> {
    let payload: Arc<[u8]> = snapshot.encode().into();
    if payload.len() > crate::MAX_BYTES {
        return Err(FormatError::TooLarge.into());
    }
    slot.apply(Change {
        expected,
        payload: payload.clone(),
    })
    .await?;
    Ok(Loaded {
        slot: slot.id(),
        source_format: crate::FORMAT_VERSION,
        original: payload,
        snapshot,
    })
}
