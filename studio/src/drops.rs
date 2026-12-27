//! Короткий цикл R02 даёт весь набор за шесть полных побед даже после переноса.
//! Порядок легко запомнить, и повторы могут наскучить. Новую таблицу можно
//! подключить для следующих побед. В уже записанном итоге нужно читать снимок
//! `IssuedItem`, а не пересчитывать его по текущей таблице.
//! Каждая победа даёт вещь, которую можно оставить для разбора. Стартовый металл,
//! начисления за разбор и присвоение ID остаются за пределами выбора вещи.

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

#[cfg(test)]
mod tests {
    use super::*;
    use crate::ids::HeroId;
    use crate::inventory::Inventory;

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
