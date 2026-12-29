//! Battle inputs for the short R01 prototype.
use crate::battle::Enemy;

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Setup {
    pub hero_hp: u32,
    pub enemies: Vec<Enemy>,
}

/// One-based encounter index. Enemy order determines the initial target.
pub fn encounter(index: u8) -> Option<Setup> {
    let enemy = |id, hp, damage| Enemy { id, hp, damage };
    let enemies = match index {
        1 => vec![enemy(1, 18, 2), enemy(2, 18, 1)],
        2 => vec![enemy(1, 24, 1), enemy(2, 18, 2)],
        3 => vec![enemy(1, 45, 2)],
        _ => return None,
    };
    Some(Setup {
        hero_hp: 30,
        enemies,
    })
}
