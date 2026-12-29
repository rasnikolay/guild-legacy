use super::*;
use crate::{
    campaign::{Command, ENCOUNTERS, FOUNDER},
    chapters::{END, LENGTH},
    ids::{HeroId, ItemId},
    inventory::{InventoryError, IssuedItem, Source},
    salvage::Review,
    sorting::automatic,
    stats::{Stats, stats},
};
use std::num::NonZeroU128;

fn stage(n: impl TryInto<u16>) -> Stage {
    Stage::new(n).unwrap()
}

fn cleared(n: u16) -> State {
    let mut s = State::new(NonZeroU128::MIN, "r02", "Гильдия", "Основатель").unwrap();
    for i in 1..=n {
        if i > 1 && stage(i).local() == 1 {
            s.trails.chapters.advance().unwrap();
        }
        s.earn_road(stage(i)).unwrap();
    }
    s.finish_road_change().unwrap();
    s
}

fn find(s: &mut State, n: u8) -> ItemId {
    let row = stage(n)
        .drops()
        .find(|row| row.source.part().is_some())
        .unwrap();
    for _ in 0..50 {
        let reward = s.earn_road_with_loot(stage(n)).unwrap();
        if let Some(item) = reward.items.iter().find(|i| i.source == row.source) {
            assert_eq!(item.spec, row.spec);
            return item.id;
        }
    }
    panic!("В контрольной кампании не найдена часть этапа {n}");
}

fn unlock_forge(mut s: State) -> State {
    s = s.apply(s.revision, Command::Begin).unwrap().unwrap();
    for _ in 0..ENCOUNTERS {
        s = s
            .apply(
                s.revision,
                Command::Finish {
                    point: s.active.unwrap(),
                    won: true,
                    steps: 50,
                },
            )
            .unwrap()
            .unwrap();
    }
    s
}

fn power(s: &State) -> Stats {
    stats(s.inventory.equipped(FOUNDER).unwrap(), &s.progress).for_chapter(
        s.progress.level(),
        [2, 1],
        false,
    )
}

#[test]
fn каталог_должен_ограничивать_число_частей_каждой_главы() {
    for (chapter, counts) in [
        (1, [0; 6]),
        (2, [2, 2, 0, 0, 0, 0]),
        (3, [4, 4, 0, 0, 0, 0]),
        (4, [6, 6, 6, 0, 0, 0]),
        (5, [8; 6]),
    ] {
        let parts = (1..=48)
            .map(Part)
            .filter(|p| p.stage() <= u16::from(chapter * LENGTH));
        assert_eq!(Summary::from_parts(parts).counts, counts);
    }
}

#[test]
fn соседние_семьи_должны_заполнять_все_места_включая_оба_кольца() {
    for first in [1, 17, 33] {
        let mut slots: Vec<_> = (first..first + 16).map(|i| Part(i).slot()).collect();
        slots.sort_unstable();
        assert_eq!(slots, Slot::ALL);
    }
}

#[test]
fn две_копии_одного_кольца_не_должны_считаться_парой() {
    let ring = Part(6);
    assert!(ring.slot().is_ring());
    let summary = Summary::from_parts([ring, ring].into_iter());
    assert_eq!(summary.counts[0], 1);
    assert_eq!(summary.bonus, Bonus::default());
}

#[test]
fn части_должны_выпадать_только_на_целевых_повторах_второй_и_третьей_глав() {
    let mut parts = Vec::new();
    for n in 1..=3 * LENGTH {
        for (i, row) in stage(n).drops().enumerate() {
            if let Some(part) = row.source.part() {
                assert_eq!(
                    (i, row.first_pct, row.repeat_pct),
                    (
                        usize::from(stage(n).boss()),
                        0,
                        if matches!(n, 85 | 95 | 105 | 115) {
                            20
                        } else {
                            30
                        }
                    )
                );
                assert_eq!(part.stage(), u16::from(n));
                assert!(part.accepts(row.spec));
                assert_eq!(part.slot(), row.spec.def.slot());
                if stage(n).boss() {
                    assert_eq!(part.mate().unwrap().mate(), Some(part));
                }
                parts.push((part.code(), n));
            } else {
                assert_eq!(row.source, Source::Route);
            }
        }
    }
    assert_eq!(
        parts,
        [
            (1, 50),
            (2, 60),
            (9, 70),
            (10, 80),
            (3, 85),
            (4, 95),
            (11, 105),
            (12, 115)
        ]
    );
}

#[test]
fn прежняя_вещь_с_тем_же_описанием_не_должна_получить_метку() {
    let mut s = cleared(60);
    let old = s
        .inventory
        .issue(stage(50).drops().nth(1).unwrap().spec)
        .unwrap();
    s.inventory.equip(FOUNDER, old.id).unwrap();
    let part = find(&mut s, 60);
    s.inventory.equip(FOUNDER, part).unwrap();
    s.finish_road_change().unwrap();
    assert_eq!(s.inventory.item(old.id).unwrap().issued(), old);
    assert_eq!(power(&s).collection().counts, [1, 0, 0, 0, 0, 0]);
    assert_eq!(s.inventory.found_parts(), Part(2).bit());
}

#[test]
fn допуск_не_должен_принимать_неизвестную_или_недоступную_часть() {
    let spec = stage(50).drops().nth(1).unwrap().spec;
    for code in [0, 2, 3, 17, 38, 49, 255] {
        let issued = IssuedItem {
            id: ItemId::new(12).unwrap(),
            spec,
            source: Source::Collection(code),
        };
        assert_eq!(
            Item::restore(issued, 0, false),
            Err(InventoryError::InvalidItem)
        );
    }
}

#[test]
fn восстановление_не_должно_принять_маску_без_найденной_части_или_с_лишними_битами() {
    let mut s = cleared(50);
    let id = find(&mut s, 50);
    let before = s.inventory.clone();
    for mask in [0, 2, 5, 1 | (1 << 48)] {
        assert!(s.inventory.restore_first_part(id, mask).is_err());
        assert_eq!(s.inventory, before);
    }
}

#[test]
fn открытие_без_экземпляра_должно_требовать_успешный_бросок() {
    let mut s = cleared(60);
    // В кампании 1 на этом рубеже первое срабатывание только на победе 4.
    s.earn_road(stage(60)).unwrap();
    s.earn_road(stage(60)).unwrap();
    let id = s
        .inventory
        .issue(stage(60).drops().nth(1).unwrap().spec)
        .unwrap()
        .id;
    s.inventory.remove_from_storage(id).unwrap();
    s.inventory.restore_first_part(id, Part(2).bit()).unwrap();
    assert!(s.validate().is_err());
}

#[test]
fn перенос_не_должен_принять_больше_экземпляров_чем_выпало() {
    let mut s = cleared(50);
    let id = find(&mut s, 50);
    let grant = s.inventory.item(id).unwrap().issued();
    s.inventory.issue_from(grant.spec, grant.source).unwrap();
    assert!(s.validate().is_err());
}

#[test]
fn примерка_должна_снять_только_потерянный_бонус_и_сохранить_обучение() {
    let mut s = cleared(80);
    for n in [50, 60, 70, 80] {
        let id = find(&mut s, n);
        s.inventory.equip(FOUNDER, id).unwrap();
    }
    let old = power(&s);
    assert_eq!(old.collection().counts, [2, 2, 0, 0, 0, 0]);
    assert_eq!(old.collection().bonus.health, 3);
    assert_eq!(old.basic(1, false), old.attack() + 5);
    assert_eq!(old.basic(2, false), old.attack());
    let plain = s
        .inventory
        .issue(stage(50).drops().nth(1).unwrap().spec)
        .unwrap();
    let trial = old
        .compare_item(s.inventory.item(plain.id).unwrap())
        .unwrap();
    assert_eq!(trial.basic(1, true).delta, -5);
    assert_eq!(trial.basic(2, false).delta, 0);
    assert_eq!(trial.start_hp(30).delta, 0);
    s.inventory.equip(FOUNDER, plain.id).unwrap();
    assert_eq!(trial.after, power(&s));
    assert_eq!(trial.before, old);
}

#[test]
fn склад_и_снаряжение_спутника_не_должны_дополнять_пару_героя() {
    let mut s = cleared(60);
    let companion = HeroId::new(2).unwrap();
    s = s
        .apply(
            s.revision,
            Command::Company(crate::roster::company::Change::Join(companion)),
        )
        .unwrap()
        .unwrap();
    let first = find(&mut s, 50);
    let second = find(&mut s, 60);
    s.inventory.equip(FOUNDER, first).unwrap();
    assert_eq!(power(&s).collection().bonus, Bonus::default());
    s.inventory.equip(companion, second).unwrap();
    assert_eq!(power(&s).collection().bonus, Bonus::default());
}

#[test]
fn разбор_дублей_не_должен_смешивать_обычную_вещь_с_частью() {
    let mut s = unlock_forge(cleared(50));
    let spec = stage(50).drops().nth(1).unwrap().spec;
    let ordinary = s.inventory.issue(spec).unwrap().id;
    let first = find(&mut s, 50);
    let copy = find(&mut s, 50);
    let scope = [ordinary, first, copy].into_iter().collect();
    let review = Review::filtered_surplus(&s, 1, &scope).unwrap().unwrap();
    assert_eq!(review.ids(), [copy]);
    assert!(automatic::ordinary_r02(s.inventory.item(first).unwrap()).is_none());
}

#[test]
fn история_должна_сохраниться_после_разбора_последней_части_и_повторной_выдачи() {
    let mut s = cleared(50);
    let first = find(&mut s, 50);
    s.finish_road_change().unwrap();
    s = unlock_forge(s);
    let review = Review::new(&s, &[first]).unwrap();
    s = s
        .apply(s.revision, Command::Salvage(Box::new(review)))
        .unwrap()
        .unwrap();
    assert!(s.inventory.item(first).is_none());
    assert_eq!(s.inventory.found_parts(), 1);
    let next = find(&mut s, 50);
    s.finish_road_change().unwrap();
    assert_ne!(next, first);
    assert_eq!(s.inventory.first_part(), Some(first));
    assert_eq!(s.inventory.found_parts(), 1);
}

#[test]
fn подсказка_должна_совпасть_с_действующим_бонусом_полной_пары() {
    for pair in [[50, 60], [70, 80], [50, 95], [85, 95], [105, 115]] {
        let mut s = cleared(115);
        for n in pair {
            let id = find(&mut s, n);
            s.inventory.equip(FOUNDER, id).unwrap();
        }
        let bonus = power(&s).collection().bonus;
        for i in s
            .inventory
            .equipped(FOUNDER)
            .unwrap()
            .items()
            .filter_map(Item::part)
        {
            assert_eq!(i.pair_bonus(), Some(bonus));
        }
    }
    assert_eq!(Part(5).threshold_bonus(5), None);
}

#[test]
fn возврат_обычной_вещи_после_авторазбора_не_должен_забыть_открытие() {
    use crate::sorting::{History, Rule, Rules};
    let mut s = cleared(50);
    let first = find(&mut s, 50);
    s.inventory.remove_from_storage(first).unwrap();
    let after = s.inventory.last_item_id();
    s = unlock_forge(s);
    let reward = s.last.unwrap().reward.unwrap();
    let mut history = History::new(s.latest_attempt());
    let mut rules = Rules {
        automatic: true,
        green: Rule::Salvage,
        ..Rules::default()
    };
    automatic::arrivals(&mut s, &mut history, rules, after, automatic::ordinary_r02).unwrap();
    assert!(s.inventory.item(reward.id).is_none());
    let change = automatic::Change::restore(&s, &history, reward.id).unwrap();
    change.confirm(&mut s, &mut history, &mut rules).unwrap();
    assert_eq!(s.inventory.item(reward.id).unwrap().issued(), reward);
    assert_eq!(s.inventory.first_part(), Some(first));
    assert_eq!(s.inventory.found_parts(), 1);
    s.validate().unwrap();
}

#[test]
fn проект_четвёртой_главы_должен_допускать_две_шестёрки_и_четвёрку() {
    let mut gear = [None; Slot::COUNT];
    for part in (1..=48)
        .map(Part)
        .filter(|p| p.stage() <= u16::from(4 * LENGTH))
    {
        gear[part.slot() as usize].get_or_insert(part);
    }
    let summary = Summary::from_parts(gear.into_iter().flatten());
    assert_eq!(summary.counts, [6, 6, 4, 0, 0, 0]);
}

#[test]
fn заточка_не_должна_изменить_состав_пары() {
    let mut s = cleared(60);
    let id = find(&mut s, 50);
    let other = find(&mut s, 60);
    s.inventory.equip(FOUNDER, id).unwrap();
    s.inventory.equip(FOUNDER, other).unwrap();
    let before = power(&s);
    s.inventory.sharpen(id).unwrap();
    let after = power(&s);
    assert_eq!(before.collection(), after.collection());
    assert_eq!(before.basic(1, false) + 1, after.basic(1, false));
}

#[test]
fn допуск_должен_совпасть_со_всеми_строками_каталога() {
    assert_eq!(active_mask(), 0xffff_ffff_ffff);
    assert_eq!(Part::new(0), None);
    assert_eq!(Part::new(49), None);
    let mut seen = 0;
    for n in 1..=END {
        for row in stage(n).drops() {
            let Some(part) = row.source.part() else {
                continue;
            };
            assert_eq!(part.stage(), u16::from(n));
            assert_eq!(seen & part.bit(), 0);
            seen |= part.bit();
            assert!(part.accepts(row.spec));
            assert!(
                part.slot() == row.spec.def.slot()
                    || part.slot().is_ring() && row.spec.def == ItemDef::Ring
            );
            assert_eq!(part.active_family().count(), 8);
            assert_eq!(
                part.thresholds().map(|(n, _)| n).collect::<Vec<_>>(),
                [2, 4, 6, 8]
            );
        }
    }
    assert_eq!(seen, active_mask());
}

#[test]
fn полные_семьи_должны_суммировать_все_четыре_порога_один_раз() {
    let full = Summary::from_parts(active().chain(active()));
    for (family, group, single, health) in [
        (1, 3, 18, 6),
        (2, 2, 7, 16),
        (3, 16, 2, 7),
        (4, 6, 3, 16),
        (5, 16, 6, 3),
        (6, 4, 16, 5),
    ] {
        assert_eq!(
            full.family_bonus(family),
            Bonus {
                group,
                single,
                health
            }
        );
    }
}

#[test]
fn код_оружия_не_должен_принимать_другой_вид_базу_или_свойство() {
    let code = Part(3);
    let valid = stage(85).drops().next().unwrap().spec;
    for spec in [
        ItemSpec {
            def: ItemDef::StarterBlade,
            ..valid
        },
        ItemSpec {
            def: ItemDef::LegacyBlade,
            ..valid
        },
        ItemSpec { base: 8, ..valid },
        ItemSpec {
            quality: Quality::Blue,
            ..valid
        },
        ItemSpec {
            property: Some(crate::inventory::Property::Group(3)),
            ..valid
        },
    ] {
        assert_eq!(
            Item::restore(
                IssuedItem {
                    id: ItemId::new(7).unwrap(),
                    spec,
                    source: Source::Collection(code.code())
                },
                0,
                false
            ),
            Err(InventoryError::InvalidItem)
        );
    }
}

#[test]
fn разбор_не_должен_разрешать_открытие_до_первого_успешного_повтора() {
    let mut s = cleared(85);
    for _ in 2..=17 {
        s.earn_road(stage(85)).unwrap();
    }
    // У кампании 1 ключ новой строки срабатывает на победе 18.
    assert_eq!(s.inventory.found_parts(), 0);
    let row = stage(85).drops().next().unwrap();
    let id = s.inventory.issue_from(row.spec, row.source).unwrap().id;
    assert!(s.validate().is_err());
    s.inventory.remove_from_storage(id).unwrap();
    assert!(s.validate().is_err());
    // Нельзя покрыть разобранный первый ID и новый экземпляр одним броском.
    s.earn_road(stage(85)).unwrap();
    assert!(s.validate().is_err());
}

#[test]
fn замена_в_одной_четвёрке_должна_снять_только_её_второй_бонус() {
    let mut s = cleared(115);
    for n in [50, 60, 70, 80, 85, 95, 105, 115] {
        let id = find(&mut s, n);
        s.inventory.equip(FOUNDER, id).unwrap();
    }
    s.finish_road_change().unwrap();
    let current = power(&s);
    assert_eq!(current.collection().counts, [4, 4, 0, 0, 0, 0]);
    assert_eq!(
        current.collection().bonus,
        Bonus {
            single: 9,
            group: 0,
            health: 7
        }
    );
    let duplicate = find(&mut s, 85);
    let same = current
        .compare_item(s.inventory.item(duplicate).unwrap())
        .unwrap();
    assert_eq!(same.after.collection(), current.collection());
    for (n, delta_hit, delta_hp) in [(85, 0, -4), (105, -4, 0)] {
        let plain = s
            .inventory
            .issue(stage(n).drops().next().unwrap().spec)
            .unwrap();
        let trial = current
            .compare_item(s.inventory.item(plain.id).unwrap())
            .unwrap();
        assert_eq!(trial.attack().delta, 0);
        assert_eq!(trial.basic(1, false).delta, delta_hit);
        assert_eq!(trial.basic(2, false).delta, 0);
        assert_eq!(trial.start_hp(30).delta, delta_hp);
        let mut after = s.clone();
        after.inventory.equip(FOUNDER, plain.id).unwrap();
        assert_eq!(trial.after, power(&after));
    }
}

#[test]
fn разбор_четырёх_вещей_должен_дать_металл_один_раз_и_сохранить_историю() {
    let mut s = unlock_forge(cleared(115));
    let before = s.treasury.balance().metal;
    let ids = [85, 95, 105, 115].map(|n| find(&mut s, n));
    s.finish_road_change().unwrap();
    assert_eq!(s.treasury.balance().metal, before);
    let review = Review::new(&s, &ids).unwrap();
    let spent = s
        .apply(s.revision, Command::Salvage(Box::new(review)))
        .unwrap()
        .unwrap();
    assert_eq!(spent.treasury.balance().metal, before + 4);
    assert_eq!(spent.inventory.found_parts(), 0x0c0c);
    assert_eq!(spent.inventory.first_part(), Some(ids[0]));
    assert!(Review::new(&spent, &ids).is_err());
    spent.validate().unwrap();
}

#[test]
fn восстановление_первой_части_в_исходном_месте_должно_сохранять_расширенный_формат() {
    use crate::inventory::Inventory;
    for n in [85, 95, 105] {
        let mut bag = Inventory::new(FOUNDER);
        let row = stage(n).drops().next().unwrap();
        let id = bag.issue_from(row.spec, row.source).unwrap().id;
        assert!(bag.extended());
        let restored = Inventory::restore(
            id,
            bag.heroes().map(|(hero, gear)| (hero, gear.clone())),
            bag.storage().to_vec(),
        )
        .unwrap();
        assert_eq!(restored, bag);
    }
}

#[test]
fn маска_без_живых_экземпляров_не_должна_разрешать_будущие_открытия() {
    let mut s = cleared(END);
    let id = s
        .inventory
        .issue(stage(85).drops().next().unwrap().spec)
        .unwrap()
        .id;
    s.inventory.remove_from_storage(id).unwrap();
    // В каждом случае требуем ровно один ID, чтобы исключить отказ по числу вещей.
    for bit in 0..64 {
        let mut bag = s.inventory.clone();
        let allowed = bit < 48;
        assert_eq!(bag.restore_first_part(id, 1_u64 << bit).is_ok(), allowed);
        if allowed {
            let mut state = s.clone();
            state.inventory = bag;
            assert!(state.validate().is_err(), "На этапе ещё не было повторов");
        }
    }
}

#[test]
fn сумма_одной_семьи_должна_включать_только_её_достигнутые_пороги() {
    let both = Summary::from_parts(active().filter(|p| p.stage() <= u16::from(3 * LENGTH)));
    assert_eq!(
        both.family_bonus(1),
        Bonus {
            single: 5,
            group: 0,
            health: 4
        }
    );
    assert_eq!(
        both.family_bonus(2),
        Bonus {
            single: 4,
            group: 0,
            health: 3
        }
    );
    for family in [0, 3, 7, 255] {
        assert_eq!(both.family_bonus(family), Bonus::default());
    }
    let partial = Summary::from_parts([Part(1), Part(3), Part(4), Part(10)].into_iter());
    assert_eq!(partial.family_bonus(1), Part(4).pair_bonus().unwrap());
    assert_eq!(partial.family_bonus(2), Bonus::default());
}

#[test]
fn прежняя_выдача_115_должна_остаться_допустимой_после_разбора_и_новой_находки() {
    // Кампания 1, билет 20 в победе 2. Старая таблица давала часть.
    let mut s = unlock_forge(cleared(115));
    let source = stage(115);
    let row = source.drops().next().unwrap();
    let now = s.earn_road_with_loot(source).unwrap();
    assert_eq!(now.win, 2);
    assert!(now.items.is_empty());
    let old = s.inventory.issue_from(row.spec, row.source).unwrap();
    s.finish_road_change().unwrap();
    let review = Review::new(&s, &[old.id]).unwrap();
    s = s
        .apply(s.revision, Command::Salvage(Box::new(review)))
        .unwrap()
        .unwrap();
    assert_eq!(s.inventory.found_parts(), Part(12).bit());
    // В победе 5 выпал билет 26. Только прежняя таблица его принимала.
    for win in 3..=6 {
        let grant = s.earn_road_with_loot(source).unwrap();
        assert_eq!(grant.win, win);
        assert!(grant.items.is_empty());
    }
    let next = s.earn_road_with_loot(source).unwrap();
    assert_eq!(next.win, 7);
    assert_eq!(next.items.len(), 1);
    assert_eq!(next.items[0].source, old.source);
    assert_ne!(next.items[0].id, old.id);
    assert_eq!(s.inventory.first_part(), Some(old.id));
    s.finish_road_change().unwrap();
}

#[test]
fn вторая_копия_115_не_должна_опираться_на_один_старый_бросок() {
    let mut s = cleared(115);
    s.earn_road(stage(115)).unwrap();
    let row = stage(115).drops().next().unwrap();
    s.inventory.issue_from(row.spec, row.source).unwrap();
    s.finish_road_change().unwrap();
    s.inventory.issue_from(row.spec, row.source).unwrap();
    assert!(s.validate().is_err());
}
