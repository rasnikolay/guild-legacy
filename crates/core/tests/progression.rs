use guild_core::progression::{EXPERIENCE_PER_LEVEL, Founder, Weapon, WeaponError, WeaponId};

fn weapon(id: u64, damage: u32) -> Weapon {
    Weapon {
        id: WeaponId(id.try_into().unwrap()),
        damage: damage.try_into().unwrap(),
    }
}

#[test]
fn сравнение_должно_показать_снижение_урона_без_смены_оружия() {
    let mut founder = Founder::new(weapon(1, 12));
    let candidate = weapon(2, 8);
    founder.receive_weapon(candidate).unwrap();
    let before = founder.clone();

    assert_eq!(founder.damage_delta(candidate.id), Ok(-4));
    assert_eq!(founder, before);
}

#[test]
fn смена_должна_дать_ожидаемый_урон_и_вернуть_прежний_клинок_на_склад() {
    let original = weapon(1, 8);
    let spare = weapon(2, 6);
    let candidate = weapon(3, 12);
    let mut founder = Founder::new(original);
    founder.receive_weapon(spare).unwrap();
    founder.receive_weapon(candidate).unwrap();

    assert_eq!(founder.damage_delta(candidate.id), Ok(4));
    founder.equip(candidate.id).unwrap();

    assert_eq!(founder.attack_damage(), 12);
    assert_eq!(founder.equipped(), candidate);
    assert_eq!(founder.storage(), &[spare, original]);
}

#[test]
fn повторный_id_надетого_оружия_не_должен_менять_состояние() {
    let mut founder = Founder::new(weapon(1, 8));
    let before = founder.clone();
    assert_eq!(
        founder.receive_weapon(weapon(1, 12)),
        Err(WeaponError::DuplicateId)
    );
    assert_eq!(founder, before);
}

#[test]
fn повторный_id_на_складе_не_должен_менять_состояние() {
    let mut founder = Founder::new(weapon(1, 8));
    founder.receive_weapon(weapon(2, 10)).unwrap();
    let before = founder.clone();
    assert_eq!(
        founder.receive_weapon(weapon(2, 12)),
        Err(WeaponError::DuplicateId)
    );
    assert_eq!(founder, before);
}

#[test]
fn выбор_отсутствующего_клинка_не_должен_менять_состояние() {
    let mut founder = Founder::new(weapon(1, 8));
    founder.receive_weapon(weapon(2, 10)).unwrap();
    let before = founder.clone();
    let missing = WeaponId(3.try_into().unwrap());
    assert_eq!(founder.equip(missing), Err(WeaponError::NotInStorage));
    assert_eq!(founder, before);
}

#[test]
fn уровень_должен_вырасти_ровно_на_пороге_опыта() {
    let mut founder = Founder::new(weapon(1, 8));
    founder.gain_experience(EXPERIENCE_PER_LEVEL - 1);
    assert_eq!(founder.level(), 1);
    founder.gain_experience(1);
    assert_eq!(founder.level(), 2);
    assert_eq!(founder.total_experience(), EXPERIENCE_PER_LEVEL);
}
