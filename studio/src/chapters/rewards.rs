//! Таблица рубежа одна для карты и выдачи. Повтор проверяет каждую строку отдельно.
use super::{INVALID, Stage};
use crate::inventory::{Inventory, IssuedItem, ItemDef, ItemSpec, Property, Quality};
use std::num::NonZeroU128;

#[cfg(test)]
mod tests;

pub struct RoadReward {
    pub gold: u64,
    pub xp: u64,
    pub win: u32,
    pub items: Vec<IssuedItem>,
}

// Постоянные ключи строк внутри рубежа. Не зависят от позиции, подписи и шанса.
#[derive(Clone, Copy)]
#[repr(u8)]
enum Line {
    Main = 1,
    Spare = 2,
    Other = 3,
}

#[derive(Clone, Copy)]
pub struct Drop {
    pub spec: ItemSpec,
    pub first_pct: u8,
    pub repeat_pct: u8,
    line: Line,
}

impl Stage {
    pub fn drops(self) -> impl Iterator<Item = Drop> {
        self.boss().then(|| table(self)).into_iter().flatten()
    }
}

fn table(stage: Stage) -> [Drop; 3] {
    use ItemDef::{Blade, Boots, Chest, Gloves};
    use Property::{Group, Shield};
    let chapter = u32::from(stage.chapter());
    let (main, other) = match stage.local() {
        10 => (Blade, Chest),
        20 => (Chest, Gloves),
        30 => (Gloves, Boots),
        40 => (Boots, Blade),
        _ => unreachable!("Таблица есть только у рубежа"),
    };
    let (base, property) = if main == Blade {
        match chapter {
            1 => (8, None),
            2 => (8, Some(Group(3))),
            3 => (8, Some(Shield(4))),
            4 => (9, Some(Group(3))),
            _ => (9, Some(Shield(4))),
        }
    } else {
        (4 + chapter, None)
    };
    let side = |def| ItemSpec {
        def,
        base: if def == Blade { 7 } else { chapter.min(4) },
        quality: Quality::Green,
        property: None,
    };
    // Пробные ставки повторов. Сумма не ограничивает число находок.
    [
        Drop {
            line: Line::Main,
            spec: ItemSpec {
                def: main,
                base,
                quality: Quality::Blue,
                property,
            },
            first_pct: 100,
            repeat_pct: 15,
        },
        Drop {
            line: Line::Spare,
            spec: side(main),
            first_pct: 0,
            repeat_pct: 30,
        },
        Drop {
            line: Line::Other,
            spec: side(other),
            first_pct: 0,
            repeat_pct: 20,
        },
    ]
}

// Финальная перестановка SplitMix64, как в обычной вылазке. У главы отдельный поток.
fn mix(mut x: u64) -> u64 {
    x = (x ^ (x >> 30)).wrapping_mul(0xbf58_476d_1ce4_e5b9);
    x = (x ^ (x >> 27)).wrapping_mul(0x94d0_49bb_1331_11eb);
    x ^ (x >> 31)
}

impl Drop {
    fn awarded(self, campaign: NonZeroU128, stage: Stage, win: u32) -> bool {
        if win == 1 {
            return self.first_pct == 100;
        }
        let id = campaign.get();
        let key = (u64::from(stage.number()) << 40) | (u64::from(win) << 8) | self.line as u64;
        let mut seed = mix(id as u64 ^ mix((id >> 64) as u64)) ^ key ^ 0x726f_6164_5f76_3031;
        loop {
            let ticket = mix(seed);
            if ticket < u64::MAX - u64::MAX % 100 {
                return ticket % 100 < u64::from(self.repeat_pct);
            }
            seed = seed.wrapping_add(0x9e37_79b9_7f4a_7c15);
        }
    }
}

pub(super) fn issue(
    inventory: &mut Inventory,
    campaign: NonZeroU128,
    stage: Stage,
    win: u32,
) -> Result<Vec<IssuedItem>, &'static str> {
    let grants: Vec<_> = stage
        .drops()
        .filter(|row| row.awarded(campaign, stage, win))
        .collect();
    // Не выдаём часть набора, если не хватает номеров на все строки.
    inventory
        .last_item_id()
        .get()
        .checked_add(grants.len() as u128)
        .ok_or("Исчерпаны номера предметов.")?;
    grants
        .into_iter()
        .map(|row| inventory.issue(row.spec).map_err(|_| INVALID))
        .collect()
}
