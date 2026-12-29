//! Подписи для уже проверенных ядром экземпляров.
use guild_systems::inventory::{Item, ItemDef, Property, Slot, Source};

pub fn title(item: &Item) -> &'static str {
    labels(item).0
}

pub fn short(item: &Item) -> &'static str {
    labels(item).1
}

pub fn shape(item: &Item) -> &'static str {
    labels(item).2
}

pub(crate) fn slot_name(slot: Slot) -> &'static str {
    match slot {
        Slot::Blade => "Клинок",
        Slot::Chest => "Нагрудник",
        Slot::Gloves => "Перчатки",
        Slot::Boots => "Сапоги",
        Slot::Helm => "Шлем",
        Slot::Belt => "Пояс",
        Slot::Cloak => "Плащ",
        Slot::Amulet => "Амулет",
        Slot::Offhand => "Вторая рука",
        Slot::Bracers => "Наручи",
        Slot::Shoulders => "Наплечники",
        Slot::Brooch => "Брошь",
        Slot::Ring1 => "Кольцо 1",
        Slot::Ring2 => "Кольцо 2",
        Slot::Seal => "Печать",
        Slot::Relic => "Реликвия",
    }
}

type Labels = (&'static str, &'static str, &'static str);

// Свойство уже определяет имя и форму. У остальных вариантов отделка
// появится лишь после выдачи конкретного экземпляра.
pub(crate) fn property_blade(property: Property) -> Labels {
    match property {
        Property::Group(_) => ("Волнорез", "Волнорез", "d"),
        Property::Shield(_) => ("Клык бороны", "Клык", "e"),
    }
}

fn labels(item: &Item) -> Labels {
    use ItemDef::{Blade, Boots, Chest, Gloves, LegacyBlade, StarterBlade};
    use Source::{Legacy, Route, Starter};

    let issued = item.issued();
    // В первой описи после стартовой вещи идут ID 2…7. У повторов шаг 6,
    // поэтому чётность ID не даст смены отделки. Границы закреплены за R02.
    let alternate = (issued.id.get().saturating_sub(2) / 6) % 2 == 1;
    match (issued.spec.def, issued.source, item.effective_property()) {
        (StarterBlade, Starter, None) => ("Лучинник", "Лучинник", "a"),
        (LegacyBlade, Legacy | Route, None) if crate::gear::wide(item) => {
            ("Широкий палаш", "Палаш", "c")
        }
        (LegacyBlade, Legacy | Route, None) => ("Узкий меч", "Меч", "b"),
        (Blade, Route, Some(property)) => property_blade(property),
        (Blade, Route, None) if alternate => ("Отвес", "Отвес", "g"),
        (Blade, Route, None) => ("Аршин", "Аршин", "f"),
        (Chest, Route, None) if alternate => ("Кольчатый жилет", "Жилет", "i"),
        (Chest, Route, None) => ("Кожух на петлях", "Кожух", "h"),
        (Gloves, Route, None) if alternate => ("Перчатки в меди", "Перчатки", "k"),
        (Gloves, Route, None) => ("Краги с гребнем", "Краги", "j"),
        (Boots, Route, None) if alternate => ("Меховые сапоги", "Сапоги", "m"),
        (Boots, Route, None) => ("Бродни рыбака", "Бродни", "l"),
        (ItemDef::Ring, _, _) => ("Кольцо", "Кольцо", ""),
        _ => {
            let category = slot_name(item.slot());
            (category, category, "")
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use guild_systems::{
        ids::ItemId,
        inventory::{IssuedItem, ItemSpec, MAX_LEVEL, Quality},
    };
    use std::collections::BTreeSet;

    fn item(id: u128, source: Source, spec: ItemSpec) -> Item {
        let issued = IssuedItem {
            id: ItemId::new(id).unwrap(),
            source,
            spec,
        };
        Item::restore(issued, 0, false).unwrap()
    }

    fn plain(def: ItemDef, base: u32) -> ItemSpec {
        ItemSpec {
            def,
            base,
            quality: Quality::Gray,
            property: None,
        }
    }

    // В порядке выдачи из drops::CYCLE.
    fn cycle() -> [ItemSpec; 6] {
        [
            ItemSpec {
                quality: Quality::Green,
                property: Some(Property::Group(3)),
                ..plain(ItemDef::Blade, 8)
            },
            ItemSpec {
                quality: Quality::Blue,
                property: Some(Property::Shield(4)),
                ..plain(ItemDef::Blade, 8)
            },
            plain(ItemDef::Chest, 1),
            plain(ItemDef::Gloves, 1),
            plain(ItemDef::Boots, 1),
            plain(ItemDef::Blade, 9),
        ]
    }

    fn pair(item: &Item) -> (&'static str, &'static str) {
        (title(item), short(item))
    }

    #[test]
    fn форма_должна_соответствовать_варианту_при_выдаче() {
        let expected = [
            ["d", "d"],
            ["e", "e"],
            ["h", "i"],
            ["j", "k"],
            ["l", "m"],
            ["f", "g"],
        ];
        for (index, spec) in cycle().into_iter().enumerate() {
            for (round, code) in expected[index].into_iter().enumerate() {
                let it = item((2 + index + 6 * round) as u128, Source::Route, spec);
                assert_eq!(shape(&it), code);
            }
        }
    }

    #[test]
    fn форма_должна_сохраниться_при_обоих_источниках_переноса() {
        let last = u128::from(u64::MAX);
        for (id, code) in [(1, "b"), (2, "c"), (last - 1, "c"), (last, "b")] {
            for source in [Source::Legacy, Source::Route] {
                let it = item(id, source, plain(ItemDef::LegacyBlade, 9));
                assert_eq!(shape(&it), code);
            }
        }
    }

    #[test]
    fn выдача_должна_получить_подписи_своего_места_и_свойства() {
        let expected = [
            ["Волнорез", "Волнорез"],
            ["Клык", "Клык"],
            ["Кожух", "Жилет"],
            ["Краги", "Перчатки"],
            ["Бродни", "Сапоги"],
            ["Аршин", "Отвес"],
        ];
        for (index, spec) in cycle().into_iter().enumerate() {
            for (round, name) in expected[index].into_iter().enumerate() {
                let it = item((2 + index + 6 * round) as u128, Source::Route, spec);
                assert!(short(&it) == name);
            }
        }
    }

    #[test]
    fn подписи_должны_различать_виды_и_отделку_при_повторной_выдаче() {
        let mut titles = BTreeSet::new();
        let mut shorts = BTreeSet::new();
        let mut check = |it: Item| {
            assert!(titles.insert(title(&it)));
            assert!(shorts.insert(short(&it)));
        };
        check(item(1, Source::Starter, plain(ItemDef::StarterBlade, 3)));
        check(item(1, Source::Legacy, plain(ItemDef::LegacyBlade, 3)));
        check(item(2, Source::Legacy, plain(ItemDef::LegacyBlade, 3)));
        for (index, spec) in cycle().into_iter().enumerate() {
            let id = index as u128 + 2;
            check(item(id, Source::Route, spec));
            if spec.property.is_none() {
                check(item(id + 6, Source::Route, spec));
            }
        }
    }

    #[test]
    fn подписи_должны_сохраняться_при_заточке_и_закреплении() {
        for (index, spec) in cycle().into_iter().cycle().take(12).enumerate() {
            let original = item(index as u128 + 2, Source::Route, spec);
            for level in 0..=MAX_LEVEL {
                for pinned in [false, true] {
                    let restored = Item::restore(original.issued(), level, pinned).unwrap();
                    assert!(pair(&original) == pair(&restored));
                }
            }
        }
    }

    #[test]
    fn подписи_должны_соответствовать_форме_после_переноса() {
        let spec = plain(ItemDef::LegacyBlade, 9);
        let last = u128::from(u64::MAX);
        for id in [1, 2, last - 1, last] {
            let expected = if id.is_multiple_of(2) {
                ("Широкий палаш", "Палаш")
            } else {
                ("Узкий меч", "Меч")
            };
            for source in [Source::Legacy, Source::Route] {
                let restored = item(id, source, spec);
                assert!(pair(&restored) == expected);
            }
        }
    }

    #[test]
    fn перенос_не_должен_подменять_название_при_совпадении_урона_и_источника() {
        for id in [1, 2] {
            let legacy = item(id, Source::Route, plain(ItemDef::LegacyBlade, 9));
            let current = item(id, Source::Route, plain(ItemDef::Blade, 9));
            assert!(pair(&legacy) != pair(&current));
        }
    }

    #[test]
    fn подписи_после_переноса_не_должны_зависеть_от_состояния() {
        for id in [1, 2] {
            let original = item(id, Source::Legacy, plain(ItemDef::LegacyBlade, 3));
            let updated = Item::restore(original.issued(), MAX_LEVEL, true).unwrap();
            assert!(pair(&updated) == pair(&original));
        }
    }

    #[test]
    fn запасной_клинок_должен_получить_стартовую_подпись_при_любом_id() {
        let spec = plain(ItemDef::StarterBlade, 3);
        assert!(pair(&item(1, Source::Starter, spec)) == pair(&item(8, Source::Starter, spec)));
    }

    #[test]
    fn свойство_должно_определять_клинок_независимо_от_качества_и_номера() {
        let specs = cycle();
        for spec in [specs[0], specs[1]] {
            let blue = ItemSpec {
                quality: Quality::Blue,
                ..spec
            };
            assert!(pair(&item(2, Source::Route, spec)) == pair(&item(8, Source::Route, blue)));
        }
    }

    #[test]
    fn восстановление_должно_покрывать_все_допустимые_основы_и_качества() {
        for (index, spec) in cycle().into_iter().enumerate() {
            for id in [index as u128 + 2, index as u128 + 8, u128::MAX] {
                let reference = item(id, Source::Route, spec);
                for quality in [Quality::Gray, Quality::Green, Quality::Blue] {
                    for base in 1..=9 {
                        let mut issued = reference.issued();
                        issued.spec = ItemSpec {
                            quality,
                            base,
                            ..spec
                        };
                        if let Ok(other) = Item::restore(issued, 0, false) {
                            assert!(pair(&other) == pair(&reference));
                        }
                    }
                }
            }
        }
    }

    #[test]
    fn подписи_должны_сохранять_полную_точность_длинного_id() {
        let spec = plain(ItemDef::Blade, 9);
        let boundary = u128::MAX - 1; // Остаток 2 по модулю 12, начало новой группы.
        assert!(
            pair(&item(boundary - 1, Source::Route, spec))
                != pair(&item(boundary, Source::Route, spec))
        );
    }
}
