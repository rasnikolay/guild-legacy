use guild_systems::{
    campaign::{Command, FOUNDER, State},
    chapters::{FARM_INTERVAL_MS, Farm, Stage},
    formation::Slots,
    ids::HeroId,
    lands::Action,
    roster::company::Change,
};
use std::num::NonZeroU128;

fn stage(n: u8) -> Stage {
    Stage::new(n).unwrap()
}

fn id(n: u64) -> HeroId {
    HeroId::new(n).unwrap()
}

fn alone(n: u64) -> Slots {
    [None, None, None, None, Some(id(n))]
}

fn cleared(last: u8) -> State {
    let mut s = State::new(NonZeroU128::MIN, "test", "А", "Б").unwrap();
    for hero in [id(2), id(3)] {
        s = s
            .apply(s.revision, Command::Company(Change::Join(hero)))
            .unwrap()
            .unwrap();
    }
    for n in 1..=last {
        s.earn_road(stage(n)).unwrap();
        if s.trails.chapters.goal().is_none() {
            s.trails.chapters.advance().unwrap();
        }
    }
    s.finish_road_change().unwrap();
    s
}

fn credit(s: &mut State, hero: HeroId) {
    let set = s.loadouts.iter().find(|p| p.owner() == hero).unwrap();
    s.skills
        .credit_chapter(set, [1, 0, 0, 0], [0; 2], [0; 4])
        .unwrap();
}

fn tick(s: &mut State, index: usize) {
    // Как в сеансе, освобождаем только действующий отряд на время одного боя.
    let mut farm = s.trails.chapters.farms.remove(index);
    let reward = s.earn_road_for(farm.stage, farm.slots).unwrap();
    for hero in farm.slots.into_iter().flatten() {
        credit(s, hero);
    }
    farm.attempts += 1;
    farm.wins += 1;
    farm.gold += reward.gold;
    farm.items += reward.items.len() as u64;
    farm.xp += reward.xp;
    farm.next_at_ms += FARM_INTERVAL_MS;
    s.trails.chapters.farms.insert(index, farm);
    s.finish_road_change().unwrap();
}

#[test]
fn первый_бой_должен_сохранить_выбранное_место_основателя() {
    let s = cleared(0);
    for i in 0..5 {
        let mut slots = [None; 5];
        slots[i] = Some(FOUNDER);
        assert_eq!(s.road_party(stage(1), slots).unwrap().slots(), slots);
    }
}

#[test]
fn первая_победа_должна_требовать_основателя_и_доступную_цель() {
    let mut s = cleared(1);
    let before = s.clone();
    assert!(s.earn_road_for(stage(2), alone(2)).is_err());
    assert!(s.earn_road_for(stage(3), alone(1)).is_err());
    assert_eq!(s, before);
}

#[test]
fn расстановка_должна_учитывать_вместимость_именно_выбранного_этапа() {
    let mut s = cleared(160);
    let slots = [None, Some(id(3)), Some(FOUNDER), None, Some(id(2))];
    assert_eq!(s.road_party(stage(161), slots).unwrap().slots(), slots);
    assert!(s.road_party(stage(160), slots).is_err());
    for invalid in [
        [None; 5],
        [Some(id(2)), None, Some(id(2)), None, None],
        [Some(id(4)), None, None, None, None],
        [Some(id(2)), None, None, None, Some(FOUNDER)],
    ] {
        assert!(s.road_party(stage(1), invalid).is_err());
    }
    assert!(
        s.road_party(stage(160), [Some(id(2)), None, None, None, Some(id(2))])
            .is_err()
    );
    let line = s.trails.chapters.line.clone();
    let result = s.earn_road_for(stage(161), slots).unwrap();
    s.finish_road_change().unwrap();
    assert_eq!(s.trails.chapters.line, line);
    assert!(
        s.trails
            .company
            .companions
            .iter()
            .all(|h| h.progress.total_experience() == result.xp)
    );
}

#[test]
fn одиночный_повтор_спутника_должен_дать_обычную_добычу_и_только_его_опыт() {
    let mut s = cleared(30);
    let mut normal = s.clone();
    let founder = s.progress;
    let reward = s.earn_road_for(stage(30), alone(2)).unwrap();
    let prior = normal.earn_road_with_loot(stage(30)).unwrap();
    assert!(!prior.items.is_empty());
    assert_eq!(reward.items, prior.items);
    assert_eq!((reward.gold, reward.xp), stage(30).prize(false));
    assert_eq!(s.inventory, normal.inventory);
    assert_eq!(s.treasury, normal.treasury);
    assert_eq!(s.progress, founder);
    assert_eq!(
        s.trails.company.companions[0].progress.total_experience(),
        reward.xp
    );
    assert_eq!(
        s.trails.company.companions[1].progress.total_experience(),
        0
    );
    credit(&mut s, id(2));
    s.finish_road_change().unwrap();
    assert_eq!(s.skills.chapter_battles.get(&id(2)), Some(&1));
    assert!(!s.skills.chapter_battles.contains_key(&FOUNDER));
}

#[test]
fn повторы_без_основателя_должны_считаться_по_участникам_независимо_от_мест() {
    let mut s = cleared(121);
    let before = s.progress;
    for (a, b) in [(2, 3), (3, 2)] {
        let slots = [None, Some(id(a)), None, None, Some(id(b))];
        s.earn_road_for(stage(121), slots).unwrap();
        credit(&mut s, id(a));
        credit(&mut s, id(b));
    }
    s.finish_road_change().unwrap();
    assert_eq!(s.progress, before);
    assert_eq!(s.trails.chapters.away.len(), 1);
    for hero in &s.trails.company.companions {
        assert_eq!(
            hero.progress.total_experience(),
            2 * stage(121).prize(false).1
        );
    }
}

#[test]
fn независимые_отряды_на_одном_этапе_должны_занимать_только_своих_героев() {
    let mut s = cleared(1);
    let before = s.clone();
    for hero in [2, 3] {
        s.trails
            .chapters
            .farms
            .push(Farm::new(stage(1), alone(hero), 100_000).unwrap());
    }
    s.finish_road_change().unwrap();
    assert_eq!(s.treasury, before.treasury);
    assert_eq!(s.trails.chapters.wins, before.trails.chapters.wins);
    assert_eq!(s.trails.chapters.farms[0].next_at_ms, 160_000);
    assert!(s.road_party(stage(1), alone(2)).is_err());
    assert!(s.road_formation(stage(2)).is_ok());
    tick(&mut s, 0);
    tick(&mut s, 1);
    assert_eq!(s.trails.chapters.wins, [3]);
    assert_eq!(s.progress, before.progress);
    assert_eq!(s.trails.chapters.farms[0].next_at_ms, 220_000);
    s.trails.chapters.farms.remove(0);
    s.finish_road_change().unwrap();
    assert!(s.road_party(stage(1), alone(2)).is_ok());
    assert!(s.road_party(stage(1), alone(3)).is_err());
}

#[test]
fn фарм_должен_закрыть_перенос_вещей_и_назначение_в_другую_группу() {
    let mut s = cleared(1);
    let farm = Farm::new(stage(1), alone(2), 100_000).unwrap();
    s.trails.chapters.farms.push(farm.clone());
    s.finish_road_change().unwrap();
    let item = s.inventory.equipped(id(2)).unwrap().items().next().unwrap();
    assert!(s.locks().unwrap().busy().items.contains(&item.id()));
    assert!(s.apply(s.revision, Command::Pin(item.id(), true)).is_err());
    assert!(
        s.apply(s.revision, Command::SendParty(0, alone(2)))
            .is_err()
    );
    assert!(
        s.apply_land(s.revision, 120, Action::Assign(0, id(2)))
            .is_err()
    );
    s.trails.chapters.farms.push(farm);
    assert!(s.validate().is_err());
}

#[test]
fn действующий_караул_и_вылазка_должны_мешать_запуску_фарма() {
    let s = cleared(1);
    let away = s
        .apply(s.revision, Command::SendParty(0, alone(2)))
        .unwrap()
        .unwrap();
    let guard = s
        .apply_land(s.revision, 100, Action::Assign(0, id(2)))
        .unwrap()
        .unwrap();
    for mut busy in [away, guard] {
        assert!(busy.road_party(stage(1), alone(2)).is_err());
        busy.trails
            .chapters
            .farms
            .push(Farm::new(stage(1), alone(2), 100_000).unwrap());
        assert!(busy.validate().is_err());
    }
}

#[test]
fn фарм_не_должен_допускать_новый_этап_и_недопустимый_строй() {
    let mut s = cleared(1);
    for (n, slots) in [
        (2, alone(1)),
        (1, [None; 5]),
        (1, alone(4)),
        (1, [Some(FOUNDER), None, None, Some(id(2)), None]),
    ] {
        s.trails.chapters.farms = vec![Farm::new(stage(n), slots, 100_000).unwrap()];
        assert!(s.validate().is_err());
    }
}

#[test]
fn журнал_не_должен_зачесть_спутнику_первую_победу_или_чужой_опыт() {
    let mut s = cleared(1);
    s.earn_road_for(stage(1), alone(2)).unwrap();
    s.finish_road_change().unwrap();
    for (n, ids, count) in [
        (1, vec![id(2)], 2),
        (1, vec![id(3)], 1),
        (1, vec![FOUNDER], 1),
        (2, vec![id(2)], 1),
        (1, vec![id(2), id(3)], 1),
    ] {
        let mut bad = s.clone();
        bad.trails.chapters.away = [((stage(n), ids), count)].into();
        assert!(bad.validate().is_err());
    }
    s.trails.chapters.away.clear();
    assert!(s.validate().is_err());
}

#[test]
fn отсутствие_основателя_не_должно_увеличить_его_предел_владения() {
    let mut s = cleared(1);
    credit(&mut s, FOUNDER);
    s.earn_road_for(stage(1), alone(2)).unwrap();
    s.finish_road_change().unwrap();
    credit(&mut s, FOUNDER);
    assert!(s.validate().is_err());
}

#[test]
fn отряд_с_основателем_должен_занять_место_и_начислить_опыт_каждому_участнику() {
    let mut s = cleared(121);
    let slots = [None, Some(id(2)), None, Some(FOUNDER), None];
    s.trails
        .chapters
        .farms
        .push(Farm::new(stage(121), slots, 100_000).unwrap());
    s.finish_road_change().unwrap();
    assert!(s.apply(s.revision, Command::Begin).is_err());
    assert!(s.road_party(stage(122), alone(1)).is_err());
    assert!(s.road_party(stage(1), alone(3)).is_ok());
    let xp = s.progress.total_experience();
    tick(&mut s, 0);
    let reward = stage(121).prize(false).1;
    assert_eq!(s.progress.total_experience(), xp + reward);
    assert_eq!(
        s.trails.company.companions[0].progress.total_experience(),
        reward
    );
    assert!(s.trails.chapters.away.is_empty());
    s.trails.chapters.farms[0].slots[1] = Some(id(3));
    assert!(s.validate().is_err());
}

#[test]
fn поражение_на_повторе_должно_оставить_следующую_попытку_без_начислений() {
    let mut s = cleared(1);
    let farm = Farm::new(stage(1), alone(2), 100_000).unwrap();
    s.trails.chapters.farms.push(Farm {
        attempts: 1,
        next_at_ms: 220_000,
        ..farm
    });
    let before = s.treasury;
    s.finish_road_change().unwrap();
    assert_eq!(s.treasury, before);
    assert_eq!(s.trails.chapters.wins, [1]);
    tick(&mut s, 0);
    let f = &s.trails.chapters.farms[0];
    assert_eq!((f.next_at_ms, f.attempts, f.wins), (280_000, 2, 1));
}

#[test]
fn сроки_повторов_не_должны_допускать_досрочную_победу_или_переполнение() {
    assert!(Farm::new(stage(1), alone(2), u64::MAX).is_err());
    let mut s = cleared(1);
    let farm = Farm::new(stage(1), alone(2), 100_000).unwrap();
    for (attempts, next_at_ms) in [
        (0, 100_000),
        (1, 160_000),
        (u64::MAX, 160_000),
        (u64::MAX / FARM_INTERVAL_MS, 160_000),
    ] {
        s.trails.chapters.farms = vec![Farm {
            attempts,
            next_at_ms,
            ..farm
        }];
        assert!(s.validate().is_err());
    }
}

#[test]
fn итог_отряда_должен_соответствовать_победам_и_наградам_его_этапа() {
    let mut s = cleared(1);
    s.trails
        .chapters
        .farms
        .push(Farm::new(stage(1), alone(2), 100_000).unwrap());
    tick(&mut s, 0);
    let farm = s.trails.chapters.farms.pop().unwrap();
    for bad in [
        Farm { wins: 2, ..farm },
        Farm {
            gold: farm.gold + 1,
            ..farm
        },
        Farm {
            xp: farm.xp + 1,
            ..farm
        },
        Farm { items: 1, ..farm },
        Farm {
            slots: alone(3),
            ..farm
        },
        Farm {
            slots: alone(1),
            ..farm
        },
    ] {
        s.trails.chapters.farms = vec![bad];
        assert!(s.validate().is_err());
    }
}
