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
    use ItemDef::*;
    use Property::{Group, Shield};
    // В I–III каждая десятка даёт следующую часть. У двух колец разные
    // экземпляры, место остаётся выбором игрока. Старая победа не повторяется.
    let rows = match stage.chapter() {
        1 => [Helm, Belt, Cloak, Amulet],
        2 => [Offhand, Bracers, Shoulders, Brooch],
        3 => [Ring, Ring, Seal, Relic],
        _ => [Blade, Chest, Gloves, Boots],
    };
    let i = usize::from(stage.local() / 10 - 1);
    let main = rows[i];
    let other = rows[(i + 2) % rows.len()];
    let (base, property) = match (stage.chapter(), main) {
        (4, Blade) => (9, Some(Group(3))),
        (5, Blade) => (9, Some(Shield(4))),
        (4 | 5, _) => (4 + u32::from(stage.chapter()), None),
        (3, Ring) if i == 1 => (4, None),
        (3, _) => (3, None),
        _ => (2, None),
    };
    let side = |def| ItemSpec {
        def,
        base: match def {
            Blade => 7,
            Chest | Gloves | Boots => 4,
            _ => 1,
        },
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
