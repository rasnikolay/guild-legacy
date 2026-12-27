//! Исходные параметры встреч. HP в Setup включает щит, в снимке они разделены.
use super::*;

pub(super) fn base_room(route: u8, room: u8, varied: bool) -> Result<(Setup, u32), String> {
    let mut setup = encounter(room).ok_or("Неизвестная встреча.")?;
    let enemy = |id, hp, damage| Enemy { id, hp, damage };
    // У каждого маршрута свой порядок угроз. Последний зал всегда с одной целью.
    setup.enemies = match (route, room) {
        (0..=2, 2) if varied => groups::crowd(route),
        (0, _) => setup.enemies,
        (1, 1) => vec![enemy(1, 28, 5), enemy(2, 31, 2)],
        (1, 2) => vec![enemy(1, 37, 3), enemy(2, 29, 4)],
        (1, 3) => vec![enemy(1, 76, 4)],
        (2, 1) => vec![enemy(1, 41, 4), enemy(2, 40, 3)],
        (2, 2) => vec![enemy(1, 34, 6), enemy(2, 57, 3)],
        (2, 3) => vec![enemy(1, 104, 4)],
        _ => return Err("Неизвестный маршрут.".into()),
    };
    let shield = if room == ENCOUNTERS {
        [SHIELD, 32, 48][usize::from(route)]
    } else {
        0
    };
    Ok((setup, shield))
}

impl Plan {
    pub(super) fn varied(&self) -> bool {
        matches!(self.rules_version, GROUP_RULES | BUILD_RULES | PARTY_RULES)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn прежние_версии_должны_сохранить_состав_второго_зала() {
        let (original, _) = base_room(1, 2, false).unwrap();
        let (group, _) = base_room(1, 2, true).unwrap();
        assert_eq!(original.enemies.len(), 2);
        assert_eq!(group.enemies.len(), 5);
    }

    #[test]
    fn исходные_финальные_значения_должны_различать_здоровье_и_щит() {
        for (route, hp, shield) in [(0, 21, 24), (1, 44, 32), (2, 56, 48)] {
            let (room, guard) = base_room(route, 3, true).unwrap();
            assert_eq!((room.enemies[0].hp - guard, guard), (hp, shield));
        }
    }
}
