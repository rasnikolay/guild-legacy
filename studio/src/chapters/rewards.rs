//! Таблица рубежа одна для карты и выдачи. Повтор проверяет каждую строку отдельно.
use super::{INVALID, Stage};
use crate::collections::{Part, parts_at};
use crate::inventory::{Inventory, IssuedItem, ItemDef, ItemSpec, Property, Quality, Source};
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
    Collection = 4,
    OddPart = 5,
    EvenPart = 6,
}

#[derive(Clone, Copy)]
pub struct Drop {
    pub spec: ItemSpec,
    pub source: Source,
    pub first_pct: u8,
    pub repeat_pct: u8,
    line: Line,
}

impl Stage {
    pub fn drops(self) -> impl Iterator<Item = Drop> {
        let milestone = self.boss().then(|| table(self)).into_iter().flatten();
        milestone.chain(collection_rows(self))
    }
}

// Шансы для карты, выдачи и проверки старых побед. После выпуска
// менять только вместе с версией правил для ранее выданных экземпляров.
const SPARE_PCT: u8 = 30;

fn collection_pct(stage: Stage) -> Option<u8> {
    match stage.number() {
        85 | 95 | 105 | 115 => Some(20),
        136 | 144 | 163 | 166 | 169 | 181 | 184 | 187 | 191 | 193 | 196 | 199 => Some(8),
        128 | 152 | 158 | 172 | 175 | 178 | 195 | 198 => Some(10),
        _ => None,
    }
}

// III сохраняет ключ 4. В IV–V у каждой пары с одного этапа первая
// часть имеет нечётный код, вторая чётный. Порядок обхода не меняет ключ.
fn collection_rows(stage: Stage) -> impl Iterator<Item = Drop> {
    collection_pct(stage)
        .into_iter()
        .flat_map(move |repeat_pct| {
            parts_at(stage.number()).map(move |part| Drop {
                line: if stage.chapter() == 3 {
                    Line::Collection
                } else if part.code().is_multiple_of(2) {
                    Line::EvenPart
                } else {
                    Line::OddPart
                },
                source: Source::Collection(part.code()),
                spec: part.spec(),
                first_pct: 0,
                repeat_pct,
            })
        })
}

// Только третья строка. Условия и база принадлежат описанию вещи с момента
// выдачи. Номер экземпляра, счётчик побед и порядок просмотра их не меняют.
fn repeat_find(stage: Stage, fallback: ItemSpec) -> ItemSpec {
    use ItemDef::*;
    use Property::{Group, Shield};
    use Quality::{Blue, Green};

    let (def, base, quality, property) = match stage.number() {
        10 => (Gloves, 2, Green, None),
        20 => (Blade, 7, Green, Some(Group(3))),
        30 => (Blade, 8, Blue, Some(Shield(4))),
        40 => (Amulet, 3, Blue, None),
        50 => (Blade, 8, Blue, Some(Group(3))),
        60 => (Bracers, 3, Blue, None),
        70 => (Shoulders, 3, Blue, None),
        80 => (Brooch, 3, Blue, None),
        // К концу III все места можно заполнить одними повторами глав.
        90 => (Chest, 4, Green, None),
        100 => (Boots, 4, Green, None),
        _ => return fallback,
    };
    ItemSpec {
        def,
        base,
        quality,
        property,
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
            source: Source::Route,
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
            source: parts_at(stage.number())
                .next()
                .map_or(Source::Route, |part| Source::Collection(part.code())),
            spec: side(main),
            first_pct: 0,
            repeat_pct: SPARE_PCT,
        },
        Drop {
            line: Line::Other,
            source: Source::Route,
            spec: repeat_find(stage, side(other)),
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
        repeat_awarded(campaign, stage, win, self.line, self.repeat_pct)
    }
}

fn repeat_awarded(campaign: NonZeroU128, stage: Stage, win: u32, line: Line, pct: u8) -> bool {
    let id = campaign.get();
    let key = (u64::from(stage.number()) << 40) | (u64::from(win) << 8) | line as u64;
    let mut seed = mix(id as u64 ^ mix((id >> 64) as u64)) ^ key ^ 0x726f_6164_5f76_3031;
    loop {
        let ticket = mix(seed);
        if ticket < u64::MAX - u64::MAX % 100 {
            return ticket % 100 < u64::from(pct);
        }
        seed = seed.wrapping_add(0x9e37_79b9_7f4a_7c15);
    }
}

impl Stage {
    // Граница для уже выданных экземпляров. Фиксируем ключ и шанс версии
    // выдачи, независимо от будущей таблицы. Старый профиль мог получить
    // обычные вещи за любой префикс побед, поэтому проверяем только минимум.
    pub(crate) fn part_draws(
        self,
        part: Part,
        campaign: NonZeroU128,
        wins: u32,
        limit: usize,
    ) -> usize {
        let Some(mut row) = self.drops().find(|row| row.source.part() == Some(part)) else {
            return 0;
        };
        // v8 до расширения каталога допускала на 115 билеты 20…29.
        // В записи нет версии отдельного броска. Верхняя граница истории
        // сохраняет прежний шанс, новые победы всегда используют drops().
        if self.number() == 115 && part.code() == 12 {
            row.repeat_pct = 30;
        }
        (2..=wins)
            .rev()
            .filter(|&win| row.awarded(campaign, self, win))
            .take(limit)
            .count()
    }
}

pub(super) fn issue(
    inventory: &mut Inventory,
    campaign: NonZeroU128,
    stage: Stage,
    win: u32,
    reserved: usize,
) -> Result<Vec<IssuedItem>, &'static str> {
    let grants: Vec<_> = stage
        .drops()
        .filter(|row| row.awarded(campaign, stage, win))
        .collect();
    // Номера активных походов уже обещаны даже при одновременной выдаче.
    if !grants.is_empty() {
        inventory
            .id_after(grants.len() + reserved)
            .map_err(|_| super::NO_ITEM_IDS)?;
    }
    grants
        .into_iter()
        .map(|row| {
            inventory
                .issue_from(row.spec, row.source)
                .map_err(|_| INVALID)
        })
        .collect()
}
