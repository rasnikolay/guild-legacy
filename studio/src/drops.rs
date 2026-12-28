//! Первые шесть побед на исходном маршруте сохраняют учебную последовательность.
//! Прогноз и выдача берут одну таблицу. Записанный итог хранит сам IssuedItem.
//! Каждая победа даёт вещь, которую можно оставить для разбора. Стартовый металл,
//! начисления за разбор и присвоение ID остаются за пределами выбора вещи.

#[path = "atlas_data.rs"]
pub mod atlas_data;

use crate::inventory::{ItemDef, ItemSpec, Property, Quality};
use std::num::NonZeroU64;

const CYCLE: [ItemSpec; 6] = [
    ItemSpec {
        def: ItemDef::Blade,
        base: 8,
        quality: Quality::Green,
        property: Some(Property::Group(3)),
    },
    ItemSpec {
        def: ItemDef::Blade,
        base: 8,
        quality: Quality::Blue,
        property: Some(Property::Shield(4)),
    },
    // Для пробы у брони минимальная база без дополнительных свойств.
    plain(ItemDef::Chest, 1),
    plain(ItemDef::Gloves, 1),
    plain(ItemDef::Boots, 1),
    plain(ItemDef::Blade, 9),
];

const fn plain(def: ItemDef, base: u32) -> ItemSpec {
    ItemSpec {
        def,
        base,
        quality: Quality::Gray,
        property: None,
    }
}

/// Номер полной победы уже включает текущую победу и начинается с единицы.
pub fn for_win(win: NonZeroU64) -> ItemSpec {
    let index = (win.get() - 1) % CYCLE.len() as u64;
    CYCLE[index as usize]
}

#[derive(Clone, Debug)]
pub struct Table(Vec<(ItemSpec, u8)>);

impl Table {
    /// Шанс за полную победу в процентах. Выдаётся ровно одна из строк.
    pub fn entries(&self) -> &[(ItemSpec, u8)] {
        &self.0
    }

    fn by_ticket(&self, mut ticket: u8) -> ItemSpec {
        for &(spec, weight) in self.entries() {
            if ticket < weight {
                return spec;
            }
            ticket -= weight;
        }
        unreachable!("таблица покрывает 100 значений");
    }

    /// Отдельный поток SplitMix64. Номер попытки совпадает до записи старта
    /// и при загрузке любого зала. Пауза, выбор цели и частота кадров не влияют.
    pub(crate) fn draw(
        &self,
        campaign: std::num::NonZeroU128,
        attempt: u64,
        route: u8,
    ) -> ItemSpec {
        let id = campaign.get();
        let mut seed = id as u64
            ^ ((id >> 64) as u64).rotate_left(27)
            ^ attempt.wrapping_mul(0xd1b5_4a32_d192_ed03)
            ^ u64::from(route).wrapping_mul(0x94d0_49bb_1331_11eb);
        loop {
            seed = seed.wrapping_add(0x9e37_79b9_7f4a_7c15);
            let mut draw = seed;
            draw = (draw ^ (draw >> 30)).wrapping_mul(0xbf58_476d_1ce4_e5b9);
            draw = (draw ^ (draw >> 27)).wrapping_mul(0x94d0_49bb_1331_11eb);
            draw ^= draw >> 31;
            // Оставляем целое число сотен, чтобы все билеты были равновероятны.
            if draw < u64::MAX - u64::MAX % 100 {
                return self.by_ticket((draw % 100) as u8);
            }
        }
    }
}

pub fn table(route: u8, completed: u64) -> Option<Table> {
    use ItemDef::*;
    use Quality::*;
    let gear = |def, base, quality| ItemSpec {
        quality,
        ..plain(def, base)
    };
    let weapon = |property| ItemSpec {
        def: Blade,
        base: 9,
        quality: Blue,
        property: Some(property),
    };
    let list = match route {
        0 if completed < CYCLE.len() as u64 => {
            vec![(for_win(NonZeroU64::new(completed + 1)?), 100)]
        }
        0 => CYCLE.into_iter().zip([15, 5, 20, 20, 20, 20]).collect(),
        1 => vec![
            (weapon(Property::Group(3)), 10),
            (gear(Chest, 4, Blue), 10),
            (gear(Gloves, 2, Green), 20),
            (gear(Boots, 3, Green), 20),
            (gear(Chest, 2, Green), 20),
            (plain(Blade, 9), 20),
        ],
        2 => vec![
            (weapon(Property::Shield(4)), 10),
            (gear(Gloves, 4, Blue), 10),
            (gear(Boots, 5, Blue), 15),
            (gear(Chest, 5, Blue), 15),
            (gear(Gloves, 3, Green), 25),
            (gear(Boots, 4, Green), 25),
        ],
        _ => return None,
    };
    Some(Table(list))
}

/// Таблицы расширений. Старый table по-прежнему принимает только пути R02.
fn expansion_pool(pool_id: u8) -> Option<Table> {
    use ItemDef::*;
    use Quality::*;
    let gear = |def, base, quality| ItemSpec {
        quality,
        ..plain(def, base)
    };
    let items = match pool_id {
        3 => vec![(gear(Gloves, 2, Gray), 70), (gear(Chest, 2, Green), 30)],
        4 => vec![(gear(Gloves, 3, Green), 65), (gear(Gloves, 4, Blue), 35)],
        5 => vec![(gear(Boots, 5, Blue), 75), (gear(Chest, 6, Blue), 25)],
        6 => vec![(gear(Gloves, 3, Green), 50), (gear(Gloves, 4, Blue), 50)],
        7 => vec![(gear(Chest, 3, Green), 50), (gear(Boots, 3, Green), 50)],
        8 => vec![(gear(Chest, 5, Blue), 50), (gear(Boots, 5, Blue), 50)],
        10 => vec![
            (
                ItemSpec {
                    property: Some(Property::Group(3)),
                    ..gear(Blade, 9, Blue)
                },
                30,
            ),
            (
                ItemSpec {
                    property: Some(Property::Shield(4)),
                    ..gear(Blade, 9, Blue)
                },
                30,
            ),
            (gear(Gloves, 3, Green), 40),
        ],
        9 => vec![
            (
                ItemSpec {
                    property: Some(Property::Shield(4)),
                    ..gear(Blade, 9, Blue)
                },
                50,
            ),
            (gear(Gloves, 4, Blue), 50),
        ],
        _ => return None,
    };
    Some(Table(items))
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::ids::HeroId;
    use crate::inventory::Inventory;

    #[test]
    fn каждый_предмет_должен_занимать_ровно_заявленную_долю_ста_билетов() {
        for route in 0..3 {
            for prev in 0..=7 {
                let pool = table(route, prev).unwrap();
                assert_eq!(
                    pool.entries()
                        .iter()
                        .map(|(_, p)| u16::from(*p))
                        .sum::<u16>(),
                    100
                );
                for &(spec, weight) in pool.entries() {
                    let mut inventory = Inventory::new(HeroId::FIRST);
                    assert_eq!(inventory.issue(spec).unwrap().spec, spec);
                    assert_eq!(
                        (0..100).filter(|n| pool.by_ticket(*n) == spec).count(),
                        weight as usize
                    );
                }
            }
        }
    }

    #[test]
    fn первая_серия_должна_гарантировать_прежние_шесть_вещей() {
        for win in 1..=6 {
            assert_eq!(table(0, win - 1).unwrap().entries(), &[(drop_at(win), 100)]);
        }
        assert_eq!(table(0, 6).unwrap().entries().len(), 6);
        assert!(table(3, 0).is_none());
    }

    fn drop_at(number: u64) -> ItemSpec {
        for_win(NonZeroU64::new(number).unwrap())
    }

    #[test]
    fn должен_начинать_с_пары_для_сравнения() {
        assert_eq!(
            drop_at(1),
            ItemSpec {
                def: ItemDef::Blade,
                base: 8,
                quality: Quality::Green,
                property: Some(Property::Group(3)),
            }
        );
        assert_eq!(
            drop_at(2),
            ItemSpec {
                def: ItemDef::Blade,
                base: 8,
                quality: Quality::Blue,
                property: Some(Property::Shield(4)),
            }
        );
    }

    #[test]
    fn должен_выдать_весь_набор_за_шесть_побед_с_любой_позиции() {
        let hero = HeroId::new(1).unwrap();
        for wins in 0..=6 {
            let mut inventory = if wins == 0 {
                Inventory::new(hero)
            } else {
                let storage = (1..=wins).map(|id| (id + 1, 6));
                Inventory::migrate(hero, (1, 3), storage).unwrap()
            };
            let mut specs = Vec::new();
            for win in wins + 1..=wins + 6 {
                specs.push(inventory.issue(drop_at(win)).unwrap().spec);
            }
            assert!(specs.contains(&drop_at(1)));
            assert!(specs.contains(&drop_at(2)));
            assert!(specs.contains(&ItemSpec {
                def: ItemDef::Blade,
                base: 9,
                quality: Quality::Gray,
                property: None,
            }));
            for def in [ItemDef::Chest, ItemDef::Gloves, ItemDef::Boots] {
                assert!(specs.iter().any(|spec| spec.def == def));
            }
        }
    }

    #[test]
    fn должен_оставлять_каждую_новую_вещь_доступной_для_разбора() {
        let mut inventory = Inventory::new(HeroId::new(1).unwrap());
        for win in 1..=6 {
            let issued = inventory.issue(drop_at(win)).unwrap();
            let removed = inventory.remove_from_storage(issued.id).unwrap();
            assert_eq!(removed.issued(), issued);
        }
    }

    #[test]
    fn должен_сохранить_позицию_цикла_на_предельном_номере() {
        assert_eq!(drop_at(u64::MAX), drop_at(3));
    }
}
