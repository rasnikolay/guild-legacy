//! Части снаряжения. Каталог описывает проектные источники, а выдача и
//! перенос допускают только введённые части. Код фиксируется при выдаче.
//! Выбор набора или изученной связки сам по себе ничего не активирует.
use crate::{
    campaign::State,
    chapters::Stage,
    inventory::{Equipment, Item, ItemSpec, Quality, Slot, Source},
};

#[cfg(test)]
mod tests;

// Порядок семейств и частей соответствует design/balance/sets.js.
// После выпуска не перенумеровывать. У кольца указано рекомендуемое место,
// надеть экземпляр можно на любую руку.
const CATALOGUE: [[(Slot, u8); 8]; 6] = {
    use Slot::*;
    [
        [
            (Offhand, 50),
            (Bracers, 60),
            (Blade, 85),
            (Gloves, 95),
            (Cloak, 128),
            (Ring1, 128),
            (Belt, 163),
            (Seal, 163),
        ],
        [
            (Shoulders, 70),
            (Brooch, 80),
            (Chest, 105),
            (Helm, 115),
            (Amulet, 136),
            (Ring2, 136),
            (Boots, 166),
            (Relic, 166),
        ],
        [
            (Belt, 144),
            (Seal, 144),
            (Boots, 152),
            (Relic, 152),
            (Bracers, 158),
            (Brooch, 158),
            (Blade, 169),
            (Ring1, 169),
        ],
        [
            (Chest, 172),
            (Gloves, 172),
            (Helm, 175),
            (Cloak, 175),
            (Amulet, 178),
            (Offhand, 178),
            (Shoulders, 181),
            (Ring2, 181),
        ],
        [
            (Blade, 184),
            (Chest, 184),
            (Helm, 187),
            (Belt, 187),
            (Amulet, 191),
            (Offhand, 191),
            (Shoulders, 193),
            (Ring1, 193),
        ],
        [
            (Gloves, 195),
            (Boots, 195),
            (Cloak, 196),
            (Bracers, 196),
            (Brooch, 198),
            (Ring2, 198),
            (Seal, 199),
            (Relic, 199),
        ],
    ]
};

/// Код 1…48. Номер семьи и номер части в ней начинаются с единицы.
#[derive(Clone, Copy, Debug, Eq, Hash, Ord, PartialEq, PartialOrd)]
pub struct Part(u8);

impl Part {
    pub fn new(code: u8) -> Option<Self> {
        (1..=48).contains(&code).then_some(Self(code))
    }
    pub fn code(self) -> u8 {
        self.0
    }
    pub fn bit(self) -> u64 {
        1 << (self.0 - 1)
    }
    pub fn family(self) -> u8 {
        (self.0 - 1) / 8 + 1
    }
    pub fn index(self) -> u8 {
        (self.0 - 1) % 8 + 1
    }
    fn entry(self) -> (Slot, u8) {
        CATALOGUE[usize::from(self.family() - 1)][usize::from(self.index() - 1)]
    }
    pub fn stage(self) -> u8 {
        self.entry().1
    }
    pub fn slot(self) -> Slot {
        self.entry().0
    }

    /// Вторая часть действующей пары. Видимость источника проверяет клиент.
    pub fn mate(self) -> Option<Self> {
        ACTIVE.iter().copied().find(|p| {
            self.index() <= 2 && p.index() <= 2 && p.family() == self.family() && *p != self
        })
    }

    /// Прогноз полной пары. За один экземпляр бонус не начисляется.
    pub fn pair_bonus(self) -> Option<Bonus> {
        Some(Summary::from_parts([self, self.mate()?].into_iter()).bonus)
    }

    /// Разрешённые при переносе описания. Независимы от будущих шансов строки.
    pub(crate) fn accepts(self, spec: ItemSpec) -> bool {
        ACTIVE.contains(&self)
            && spec.def.slot() == self.slot()
            && spec.base == 1
            && spec.quality == Quality::Green
            && spec.property.is_none()
    }
}

const ACTIVE: [Part; 4] = [Part(1), Part(2), Part(9), Part(10)];

pub(crate) fn active_mask() -> u64 {
    ACTIVE.iter().fold(0, |mask, part| mask | part.bit())
}

pub(crate) fn spare_source(stage: u8) -> Source {
    ACTIVE
        .into_iter()
        .find(|p| p.stage() == stage)
        .map_or(Source::Route, |p| Source::Collection(p.code()))
}

// Разобранная часть остаётся открытой. Могло сохраниться меньше экземпляров,
// чем позволяли повторы, но больше быть не должно.
pub(crate) fn validate(state: &State) -> Result<(), &'static str> {
    let bag = &state.inventory;
    if bag.first_part().is_none() {
        return Ok(());
    }
    let mut copies = [0usize; 48];
    for part in bag.items().filter_map(Item::part) {
        copies[usize::from(part.code() - 1)] += 1;
    }
    for part in ACTIVE {
        if bag.found_parts() & part.bit() == 0 {
            continue;
        }
        let stage = Stage::new(part.stage())?;
        let wins = state
            .trails
            .chapters
            .wins
            .get(usize::from(part.stage() - 1))
            .copied()
            .unwrap_or(0);
        let need = copies[usize::from(part.code() - 1)].max(1);
        if !stage.enough_spares(state.campaign, wins, need) {
            return Err("Для части комплекта не хватает повторных побед.");
        }
    }
    Ok(())
}

#[derive(Clone, Copy, Debug, Default, Eq, PartialEq)]
pub struct Bonus {
    pub single: u32,
    pub group: u32,
    pub health: u32,
}

#[derive(Clone, Copy, Debug, Default, Eq, PartialEq)]
pub struct Summary {
    pub counts: [u8; 6],
    pub bonus: Bonus,
}

impl Summary {
    pub(crate) fn equipped(gear: &Equipment) -> Self {
        Self::from_parts(gear.items().filter_map(Item::part))
    }

    fn from_parts(parts: impl Iterator<Item = Part>) -> Self {
        let mut masks = [0u8; 6];
        for part in parts {
            masks[usize::from(part.family() - 1)] |= 1 << (part.index() - 1);
        }
        let counts = masks.map(|mask| mask.count_ones() as u8);
        // Только действующие пороги Studio. Оценки из примерки следующих
        // глав не входят в урон или запас здоровья.
        let bonus = Bonus {
            single: 5 * u32::from(counts[0] >= 2),
            group: 0,
            health: 3 * u32::from(counts[1] >= 2),
        };
        Self { counts, bonus }
    }
}
