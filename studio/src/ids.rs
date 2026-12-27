//! Идентификаторы принадлежат конкретной кампании. Проверку ревизии выполняет её владелец.
use std::num::{NonZeroU64, NonZeroU128};

#[derive(Clone, Copy, Debug, Eq, Hash, Ord, PartialEq, PartialOrd)]
pub struct HeroId(NonZeroU64);

impl HeroId {
    pub const FIRST: Self = Self(NonZeroU64::MIN);

    pub fn new(value: u64) -> Option<Self> {
        NonZeroU64::new(value).map(Self)
    }

    pub fn get(self) -> u64 {
        self.0.get()
    }
}

#[derive(Clone, Copy, Debug, Eq, Hash, Ord, PartialEq, PartialOrd)]
pub struct ItemId(NonZeroU128);

impl ItemId {
    pub fn new(value: u128) -> Option<Self> {
        NonZeroU128::new(value).map(Self)
    }

    pub fn get(self) -> u128 {
        self.0.get()
    }
}
