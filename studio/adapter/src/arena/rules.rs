//! Исходные параметры версии расчёта Studio. Прежняя запись содержит
//! номер правил, но не сохраняет таблицу начальных характеристик.
use super::*;

pub(super) const WINDUP_TICKS: u64 = 16;

pub(super) fn check(version: u8) -> Result<(), String> {
    match version {
        CLASSIC_RULES | GROUP_RULES | BUILD_RULES | PARTY_RULES | SCENARIO_RULES
        | TACTICS_RULES | SPECIALIZATION_RULES | SUPPORT_RULES => Ok(()),
        _ => Err("Неизвестная версия правил встречи.".into()),
    }
}

pub(super) fn encounter(room: u8) -> Option<Setup> {
    let rows: &[(u32, u32)] = match room {
        1 => &[(18, 2), (18, 1)],
        2 => &[(24, 1), (18, 2)],
        3 => &[(45, 2)],
        _ => return None,
    };
    Some(Setup {
        hero_hp: 30,
        enemies: rows
            .iter()
            .enumerate()
            .map(|(i, &(hp, damage))| Enemy {
                id: i as u32 + 1,
                hp,
                damage,
            })
            .collect(),
    })
}

#[test]
fn неизвестные_правила_не_должны_заменяться_последними() {
    assert!(check(0).is_err());
    assert!(check(9).is_err());
}
