//! Personal progress and weapon ownership within one campaign.

use std::{
    collections::BTreeSet,
    num::{NonZeroU32, NonZeroU64},
};

/// Identity of one weapon instance, independent of its position in the inventory.
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub struct WeaponId(pub NonZeroU64);

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Weapon {
    pub id: WeaponId,
    pub damage: NonZeroU32,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, thiserror::Error)]
pub enum WeaponError {
    #[error("duplicate weapon identity")]
    DuplicateId,
    #[error("weapon is not in storage")]
    NotInStorage,
}

/// Provisional R01 threshold.
pub const EXPERIENCE_PER_LEVEL: u32 = 100;

/// One founder and the guild's weapon storage for R01.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Founder {
    equipped: Weapon,
    storage: Vec<Weapon>,
    total_experience: u32,
}

impl Founder {
    /// Validate the whole inventory without a linear scan for each imported item.
    pub fn restore(
        equipped: Weapon,
        storage: Vec<Weapon>,
        total_experience: u32,
    ) -> Result<Self, WeaponError> {
        let mut ids = BTreeSet::from([equipped.id]);
        if storage.iter().any(|weapon| !ids.insert(weapon.id)) {
            return Err(WeaponError::DuplicateId);
        }
        Ok(Self {
            equipped,
            storage,
            total_experience,
        })
    }

    pub fn new(equipped: Weapon) -> Self {
        Self {
            equipped,
            storage: Vec::new(),
            total_experience: 0,
        }
    }

    pub fn equipped(&self) -> Weapon {
        self.equipped
    }

    pub fn storage(&self) -> &[Weapon] {
        &self.storage
    }

    pub fn receive_weapon(&mut self, weapon: Weapon) -> Result<(), WeaponError> {
        if self.equipped.id == weapon.id || self.storage.iter().any(|item| item.id == weapon.id) {
            return Err(WeaponError::DuplicateId);
        }
        self.storage.push(weapon);
        Ok(())
    }

    pub fn attack_damage(&self) -> u32 {
        self.equipped.damage.get()
    }

    /// Signed change in attack damage if the stored weapon is equipped.
    pub fn damage_delta(&self, id: WeaponId) -> Result<i64, WeaponError> {
        let candidate = self
            .storage
            .iter()
            .find(|item| item.id == id)
            .ok_or(WeaponError::NotInStorage)?;
        Ok(self.delta_for(*candidate))
    }

    fn delta_for(&self, candidate: Weapon) -> i64 {
        i64::from(candidate.damage.get()) - i64::from(self.attack_damage())
    }

    /// Retain the storage order without a second ID lookup per item.
    pub fn storage_deltas(&self) -> impl ExactSizeIterator<Item = (Weapon, i64)> + '_ {
        self.storage
            .iter()
            .map(|&item| (item, self.delta_for(item)))
    }

    pub fn equip(&mut self, id: WeaponId) -> Result<(), WeaponError> {
        let candidate = self
            .storage
            .iter_mut()
            .find(|item| item.id == id)
            .ok_or(WeaponError::NotInStorage)?;
        std::mem::swap(&mut self.equipped, candidate);
        Ok(())
    }

    pub fn gain_experience(&mut self, amount: u32) {
        self.total_experience = self.total_experience.saturating_add(amount);
    }

    pub fn total_experience(&self) -> u32 {
        self.total_experience
    }

    pub fn level(&self) -> u32 {
        1 + self.total_experience / EXPERIENCE_PER_LEVEL
    }
}
