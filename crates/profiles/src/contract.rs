//! Shared acceptance scenarios, compiled only when explicitly selected by adapter tests.
use crate::{Slot, Snapshot, StoreError, advance, insert, load};
use guild_core::{Campaign, CampaignCommand};
use std::num::NonZeroU128;

pub fn sample(id: u128, story: &str) -> Snapshot {
    Snapshot::first(Campaign::new(NonZeroU128::new(id).unwrap(), story, "Ива").unwrap())
}

pub fn rename(name: &str) -> CampaignCommand {
    CampaignCommand::RenameGuild(name.to_owned())
}

pub async fn round_trip(slot: &mut impl Slot) {
    insert(slot, sample(1, "story_a")).await.unwrap();
    let first = load(slot).await.unwrap().unwrap();
    advance(slot, &first, rename("Апрель")).await.unwrap();
    let next = load(slot).await.unwrap().unwrap();
    assert_eq!(next.snapshot().revision(), 2);
    assert_eq!(next.snapshot().campaign().guild_name(), "Апрель");
    assert_eq!(next.snapshot().campaign().story(), "story_a");
    assert_eq!(next.snapshot().campaign().id(), NonZeroU128::MIN);
}

pub async fn reject_divergence(slot: &mut impl Slot) {
    let source = sample(2, "story_b");
    let left = source.advance(rename("Левая")).unwrap();
    let right = source.advance(rename("Правая")).unwrap();
    insert(slot, left.clone()).await.unwrap();
    // Simulate another writer restoring a different branch with the same revision.
    let other = crate::store::Loaded::from_bytes(slot.id(), right.encode()).unwrap();
    let result = advance(slot, &other, rename("Дальше")).await;
    assert!(matches!(result, Err(StoreError::Conflict)));
    assert_eq!(load(slot).await.unwrap().unwrap().snapshot(), &left);
}

pub async fn reject_reimport(slot: &mut impl Slot) {
    let source = sample(3, "story_a");
    insert(slot, source.clone()).await.unwrap();
    assert!(matches!(
        insert(slot, source).await,
        Err(StoreError::Conflict)
    ));
}
