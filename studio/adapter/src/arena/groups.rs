//! Версию выбирает карта при отправлении. Текущая попытка сохраняет её до конца.
use super::{Clock, Enemy, RECOVERY_TICKS};

pub const GROUP_RULES: u8 = 2;

pub(super) fn crowd(route: u8) -> Vec<Enemy> {
    // Сумма базового урона пяти врагов до защиты и прерываний — 5/7/9.
    let (hp, damage) = match route {
        0 => ([8, 9, 8, 10, 9], [1, 1, 1, 1, 1]),
        1 => ([13, 14, 12, 14, 13], [2, 1, 1, 2, 1]),
        _ => ([18, 19, 16, 17, 18], [2, 2, 1, 2, 2]),
    };
    hp.into_iter()
        .zip(damage)
        .enumerate()
        .map(|(i, (hp, damage))| Enemy {
            id: i as u32 + 1,
            hp,
            damage,
        })
        .collect()
}

pub(super) fn clock(actor: u32, slot: usize, count: usize, varied: bool) -> Clock {
    if !varied {
        return Clock::new(actor, RECOVERY_TICKS + 8 * slot as u64);
    }
    let (start, recovery) = match count {
        1 => (0, 60),
        2 => [(0, 44), (0, 52)][slot],
        5 => [(0, 50), (0, 56), (4, 60), (16, 64), (24, 68)][slot],
        _ => unreachable!("состав определён версией карты"),
    };
    Clock::new(actor, recovery).delayed(start)
}
