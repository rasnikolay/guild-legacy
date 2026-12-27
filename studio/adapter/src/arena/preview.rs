//! Действующее свойство уже входит в Stats. Не читаем исходное описание
//! выдачи, оно может отличаться от свойства после работы в кузнице.
use super::{Build, Stats};

#[derive(Clone, Copy, Debug, Eq, PartialEq, serde::Serialize)]
pub struct StrikePreview {
    pub group: u32,
    pub shielded: u32,
}

pub fn strike_preview(stats: &Stats, build: Build) -> StrikePreview {
    StrikePreview {
        group: build.damage(stats, 2, false),
        shielded: build.damage(stats, 1, true),
    }
}
