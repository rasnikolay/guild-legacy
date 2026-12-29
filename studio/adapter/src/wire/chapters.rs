use guild_systems::{
    chapters::{INVALID, Road},
    ids::HeroId,
};
use serde::{Deserialize, Deserializer, Serialize};

#[derive(Serialize, Deserialize)]
pub(super) struct Saved(u8, Vec<u32>, [u8; 2], bool, Vec<u64>);

pub(super) fn present<'de, D: Deserializer<'de>>(d: D) -> Result<Option<Saved>, D::Error> {
    Saved::deserialize(d).map(Some)
}
impl Saved {
    pub fn capture(r: &Road) -> Option<Self> {
        (*r != Road::default()).then(|| {
            Self(
                r.entered,
                r.wins.clone(),
                r.lessons,
                r.guard,
                r.line.iter().map(|id| id.get()).collect(),
            )
        })
    }
    pub fn restore(self) -> Result<Road, &'static str> {
        let road = Road {
            entered: self.0,
            wins: self.1,
            lessons: self.2,
            guard: self.3,
            line: self
                .4
                .into_iter()
                .map(|n| HeroId::new(n).ok_or(INVALID))
                .collect::<Result<_, _>>()?,
        };
        (road != Road::default()).then_some(road).ok_or(INVALID)
    }
}
