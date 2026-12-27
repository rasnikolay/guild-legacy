use guild_core::{
    battle::BattleOutcome::{Defeat, Victory},
    expedition::{Checkpoint, Expedition, ExpeditionError, Progress, RouteResult},
    progression::{Founder, Weapon, WeaponId},
};

fn weapon(id: u64) -> Weapon {
    Weapon {
        id: WeaponId(id.try_into().unwrap()),
        damage: 3.try_into().unwrap(),
    }
}

fn founder() -> Founder {
    Founder::new(weapon(1))
}

fn final_point(route: &mut Expedition, hero: &mut Founder) -> Checkpoint {
    let mut point = route.start_or_resume().unwrap();
    for steps in [10, 20] {
        let Progress::Next(next) = route.finish(hero, point, Victory, steps).unwrap() else {
            panic!("route closed before the final encounter");
        };
        point = next;
    }
    point
}

fn win(route: &mut Expedition, hero: &mut Founder) -> RouteResult {
    let point = final_point(route, hero);
    let Progress::Finished(result) = route.finish(hero, point, Victory, 40).unwrap() else {
        panic!("route still open after three victories");
    };
    result
}

fn assert_rejected(
    route: &mut Expedition,
    hero: &mut Founder,
    point: Checkpoint,
    steps: u64,
    error: ExpeditionError,
) {
    let before = (route.clone(), hero.clone());
    assert_eq!(route.finish(hero, point, Victory, steps), Err(error));
    assert_eq!((&*route, &*hero), (&before.0, &before.1));
}

#[test]
fn повторный_вход_должен_продолжить_ту_же_попытку_без_ранней_награды() {
    let mut hero = founder();
    let mut route = Expedition::default();
    let mut point = route.start_or_resume().unwrap();
    for encounter in 1..=3 {
        assert_eq!(point.attempt, 1);
        assert_eq!(point.encounter, encounter);
        assert_eq!(point.completed_steps, u64::from(encounter - 1) * 10);
        route = Expedition::restore(route.gold(), route.active(), route.last(), &hero).unwrap();
        assert_eq!(route.start_or_resume(), Ok(point));
        assert_eq!(route.last(), None);
        assert_eq!(route.gold(), 0);
        assert_eq!(hero, founder());
        if encounter < 3 {
            let Progress::Next(next) = route.finish(&mut hero, point, Victory, 10).unwrap() else {
                panic!("unexpected route result");
            };
            point = next;
        }
    }
}

#[test]
fn последняя_победа_должна_вместе_с_итогом_начислить_награду() {
    let mut hero = Founder::restore(weapon(7), vec![weapon(12), weapon(2)], 18).unwrap();
    let mut route = Expedition::default();
    let result = win(&mut route, &mut hero);
    let reward = result.reward.unwrap();
    assert_eq!(route.active(), None);
    assert_eq!(route.last(), Some(result));
    assert_eq!((result.attempt, result.encounter, result.steps), (1, 3, 70));
    assert_eq!(result.outcome, Victory);
    assert_eq!(route.gold(), reward.gold);
    assert_eq!(hero.total_experience(), 18 + reward.experience);
    assert!(reward.gold > 0 && reward.experience > 0);
    assert_eq!(hero.equipped(), weapon(7));
    assert_eq!(hero.storage(), &[weapon(12), weapon(2), reward.weapon]);
    assert_eq!(reward.weapon.id, weapon(13).id);
    assert_eq!(reward.weapon.damage.get(), 5);
}

#[test]
fn повторная_победа_должна_дать_новый_экземпляр_после_смены_оружия() {
    let mut hero = founder();
    let mut route = Expedition::default();
    let first = win(&mut route, &mut hero).reward.unwrap();
    hero.equip(first.weapon.id).unwrap();
    let second = win(&mut route, &mut hero).reward.unwrap();
    assert_eq!(hero.equipped(), first.weapon);
    assert_eq!(hero.storage(), &[weapon(1), second.weapon]);
    assert_ne!(second.weapon.id, first.weapon.id);
    assert_ne!(second.weapon.damage, first.weapon.damage);
    assert_eq!(route.gold(), first.gold + second.gold);
    assert_eq!(
        hero.total_experience(),
        first.experience + second.experience
    );
}

#[test]
fn поражение_должно_сохранить_прежнюю_добычу_и_открыть_повтор_с_начала() {
    let mut hero = founder();
    let mut route = Expedition::default();
    win(&mut route, &mut hero);
    let before = (route.gold(), hero.clone());
    let point = final_point(&mut route, &mut hero);
    let result = RouteResult {
        attempt: 2,
        encounter: 3,
        steps: 50,
        outcome: Defeat,
        reward: None,
    };
    assert_eq!(
        route.finish(&mut hero, point, Defeat, 20),
        Ok(Progress::Finished(result))
    );
    assert_eq!(route.active(), None);
    route = Expedition::restore(route.gold(), route.active(), route.last(), &hero).unwrap();
    assert_eq!(
        route.start_or_resume(),
        Ok(Checkpoint {
            attempt: 3,
            encounter: 1,
            completed_steps: 0
        })
    );
    assert_eq!(route.last(), Some(result));
    assert_eq!((route.gold(), hero), before);
}

#[test]
fn запоздалый_результат_предыдущей_встречи_не_должен_завершать_следующую() {
    let mut hero = founder();
    let mut route = Expedition::default();
    let first = route.start_or_resume().unwrap();
    route.finish(&mut hero, first, Victory, 10).unwrap();
    assert_rejected(
        &mut route,
        &mut hero,
        first,
        10,
        ExpeditionError::StaleResult,
    );
}

#[test]
fn повтор_после_восстановления_закрытой_попытки_не_должен_дать_вторую_награду() {
    let mut hero = founder();
    let mut route = Expedition::default();
    let point = final_point(&mut route, &mut hero);
    route.finish(&mut hero, point, Victory, 40).unwrap();
    hero.equip(route.last().unwrap().reward.unwrap().weapon.id)
        .unwrap();
    let mut restored =
        Expedition::restore(route.gold(), route.active(), route.last(), &hero).unwrap();
    assert_eq!(restored, route);
    assert_rejected(
        &mut restored,
        &mut hero,
        point,
        40,
        ExpeditionError::StaleResult,
    );
}

#[test]
fn результат_прошлой_попытки_не_должен_засчитываться_на_той_же_встрече_новой() {
    let mut hero = founder();
    let mut route = Expedition::default();
    let first = route.start_or_resume().unwrap();
    route.finish(&mut hero, first, Defeat, 10).unwrap();
    route.start_or_resume().unwrap();
    assert_rejected(
        &mut route,
        &mut hero,
        first,
        10,
        ExpeditionError::StaleResult,
    );
}

#[test]
fn нулевая_длительность_не_должна_закрывать_встречу() {
    let mut hero = founder();
    let mut route = Expedition::default();
    let point = final_point(&mut route, &mut hero);
    assert_rejected(
        &mut route,
        &mut hero,
        point,
        0,
        ExpeditionError::EmptyEncounter,
    );
}

#[test]
fn переполнение_шагов_не_должно_закрывать_маршрут() {
    let mut hero = founder();
    let mut route = Expedition::default();
    let point = final_point(&mut route, &mut hero);
    assert_rejected(
        &mut route,
        &mut hero,
        point,
        u64::MAX,
        ExpeditionError::Overflow,
    );
}

#[test]
fn победа_не_должна_оставить_следующую_встречу_без_доступных_шагов() {
    let mut hero = founder();
    let mut route = Expedition::default();
    let point = route.start_or_resume().unwrap();
    assert_rejected(
        &mut route,
        &mut hero,
        point,
        u64::MAX,
        ExpeditionError::Overflow,
    );
}

#[test]
fn переполнение_опыта_не_должно_выдавать_часть_награды() {
    let mut hero = Founder::restore(weapon(1), vec![], u32::MAX - 1).unwrap();
    let mut route = Expedition::default();
    let point = final_point(&mut route, &mut hero);
    assert_rejected(&mut route, &mut hero, point, 40, ExpeditionError::Overflow);
}

#[test]
fn награда_должна_получить_первый_свободный_id_при_максимальном_id_на_герое() {
    let storage = (1..=8).map(weapon).collect();
    let mut hero = Founder::restore(weapon(u64::MAX), storage, 135).unwrap();
    let mut route = Expedition::default();
    let reward = win(&mut route, &mut hero).reward.unwrap();
    assert_eq!(reward.weapon.id, weapon(9).id);
    assert_eq!(hero.equipped(), weapon(u64::MAX));
    assert_eq!(hero.storage().last(), Some(&reward.weapon));
    assert_eq!(hero.total_experience(), 135 + reward.experience);
    assert_eq!(route.gold(), reward.gold);
}

#[test]
fn награда_должна_заполнить_первый_пробел_при_максимальном_id_на_складе() {
    let storage = vec![weapon(4), weapon(u64::MAX), weapon(1)];
    let mut hero = Founder::restore(weapon(2), storage, 0).unwrap();
    let mut route = Expedition::default();
    let reward = win(&mut route, &mut hero).reward.unwrap();
    assert_eq!(reward.weapon.id, weapon(3).id);
    assert_eq!(hero.equipped(), weapon(2));
    assert_eq!(
        hero.storage(),
        &[weapon(4), weapon(u64::MAX), weapon(1), reward.weapon]
    );
}

#[test]
fn восстановление_должно_принимать_последнюю_награду_с_id_меньше_прежних() {
    let mut hero = Founder::new(weapon(u64::MAX));
    let mut route = Expedition::default();
    let last = win(&mut route, &mut hero);
    assert_eq!(last.reward.unwrap().weapon.id, weapon(1).id);
    assert_eq!(
        Expedition::restore(route.gold(), None, Some(last), &hero),
        Ok(route)
    );
}

#[test]
fn переполнение_номера_попытки_не_должно_повторно_открывать_первую() {
    let last = RouteResult {
        attempt: u64::MAX,
        encounter: 1,
        steps: 10,
        outcome: Defeat,
        reward: None,
    };
    let mut route = Expedition::restore(0, None, Some(last), &founder()).unwrap();
    let before = route.clone();
    assert_eq!(route.start_or_resume(), Err(ExpeditionError::Overflow));
    assert_eq!(route, before);
}

#[test]
fn восстановление_должно_сохранить_итог_прошлого_маршрута_во_время_нового() {
    let mut hero = founder();
    let mut route = Expedition::default();
    let last = win(&mut route, &mut hero);
    let current = final_point(&mut route, &mut hero);
    let mut restored =
        Expedition::restore(route.gold(), route.active(), route.last(), &hero).unwrap();
    assert_eq!(restored.start_or_resume(), Ok(current));
    assert_eq!(restored.last(), Some(last));
}

#[test]
fn восстановление_должно_отклонять_изменённую_сумму_награды() {
    let mut hero = founder();
    let mut route = Expedition::default();
    let mut last = win(&mut route, &mut hero);
    last.reward.as_mut().unwrap().gold += 1;
    assert_eq!(
        Expedition::restore(route.gold(), None, Some(last), &hero),
        Err(ExpeditionError::InvalidState)
    );
}

#[test]
fn восстановление_не_должно_открывать_уже_закрытую_попытку() {
    let mut hero = founder();
    let mut route = Expedition::default();
    let point = route.start_or_resume().unwrap();
    let last = win(&mut route, &mut hero);
    assert_eq!(
        Expedition::restore(route.gold(), Some(point), Some(last), &hero),
        Err(ExpeditionError::InvalidState)
    );
}

#[test]
fn восстановление_должно_отклонять_встречу_вне_маршрута() {
    for encounter in [0, 4] {
        let point = Checkpoint {
            attempt: 1,
            encounter,
            completed_steps: 10,
        };
        assert_eq!(
            Expedition::restore(0, Some(point), None, &founder()),
            Err(ExpeditionError::InvalidState)
        );
    }
}

#[test]
fn восстановление_должно_отклонять_невозможную_длительность() {
    let point = Checkpoint {
        attempt: 1,
        encounter: 3,
        completed_steps: 1,
    };
    assert_eq!(
        Expedition::restore(0, Some(point), None, &founder()),
        Err(ExpeditionError::InvalidState)
    );
}

#[test]
fn восстановление_не_должно_принимать_награду_за_неполный_маршрут() {
    let mut hero = founder();
    let mut route = Expedition::default();
    let mut last = win(&mut route, &mut hero);
    last.encounter = 2;
    assert_eq!(
        Expedition::restore(route.gold(), None, Some(last), &hero),
        Err(ExpeditionError::InvalidState)
    );
}

#[test]
fn восстановление_должно_отклонять_несовпадение_оружия_с_имуществом() {
    let mut hero = founder();
    let mut route = Expedition::default();
    let mut last = win(&mut route, &mut hero);
    last.reward.as_mut().unwrap().weapon.id = weapon(9).id;
    assert_eq!(
        Expedition::restore(route.gold(), None, Some(last), &hero),
        Err(ExpeditionError::InvalidState)
    );
}

#[test]
fn восстановление_не_должно_принимать_золото_сверх_побед() {
    let mut hero = founder();
    let mut route = Expedition::default();
    let last = win(&mut route, &mut hero);
    assert_eq!(
        Expedition::restore(u64::MAX, None, Some(last), &hero),
        Err(ExpeditionError::InvalidState)
    );
}
