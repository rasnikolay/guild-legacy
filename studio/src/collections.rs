//! Части снаряжения. Каталог описывает проектные источники, а выдача и
//! перенос допускают только введённые части. Код фиксируется при выдаче.
//! Выбор набора или изученной связки сам по себе ничего не активирует.
use crate::{
    campaign::State,
    chapters::Stage,
    inventory::{Equipment, Item, ItemDef, ItemSpec, Quality, Slot},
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

    /// Вторая часть исходной пары II. Для III используйте active_family()
    /// и проверку видимости этапа на стороне карты.
    pub fn mate(self) -> Option<Self> {
        self.active_family()
            .find(|p| self.index() <= 2 && p.index() <= 2 && *p != self)
    }

    /// Только введённые в игру части этого семейства, включая текущую.
    pub fn active_family(self) -> impl Iterator<Item = Self> {
        active().filter(move |p| self.family() == p.family())
    }

    pub fn pair_bonus(self) -> Option<Bonus> {
        self.threshold_bonus(2)
    }

    /// Введённые пороги семьи и прибавка каждого из них, по возрастанию.
    pub fn thresholds(self) -> impl Iterator<Item = (u8, Bonus)> {
        [2, 4, 6, 8]
            .into_iter()
            .filter_map(move |n| self.threshold_bonus(n).map(|extra| (n, extra)))
    }

    /// Только прибавка порога, без эффектов меньших порогов.
    pub fn threshold_bonus(self, threshold: u8) -> Option<Bonus> {
        self.spec()?;
        bonus(self.family(), threshold)
    }

    /// Разрешённое при переносе описание, независимо от будущей таблицы.
    /// Сравниваем и сам вид, чтобы начальный клинок не стал частью.
    pub(crate) fn spec(self) -> Option<ItemSpec> {
        let (_, def, base) = ACTIVE.into_iter().find(|&(part, _, _)| part == self)?;
        Some(ItemSpec {
            def,
            base,
            quality: Quality::Green,
            property: None,
        })
    }

    pub(crate) fn accepts(self, spec: ItemSpec) -> bool {
        self.spec() == Some(spec)
    }
}

const ACTIVE: [(Part, ItemDef, u32); 8] = {
    use ItemDef::*;
    [
        (Part(1), Offhand, 1),
        (Part(2), Bracers, 1),
        (Part(3), Blade, 7),
        (Part(4), Gloves, 4),
        (Part(9), Shoulders, 1),
        (Part(10), Brooch, 1),
        (Part(11), Chest, 4),
        (Part(12), Helm, 1),
    ]
};

fn active() -> impl Iterator<Item = Part> {
    ACTIVE.into_iter().map(|(part, _, _)| part)
}

pub(crate) fn active_mask() -> u64 {
    active().fold(0, |mask, part| mask | part.bit())
}

pub(crate) fn part_at(stage: u8) -> Option<Part> {
    active().find(|p| p.stage() == stage)
}

// Разобранная часть остаётся открытой. Могло сохраниться меньше экземпляров,
// чем позволяли повторы, но больше быть не должно.
pub(crate) fn validate(state: &State) -> Result<(), &'static str> {
    let bag = &state.inventory;
    let Some(first) = bag.first_part() else {
        return Ok(());
    };
    let mut first_accounted = bag.item(first).is_some();
    let mut copies = [0usize; 48];
    for part in bag.items().filter_map(Item::part) {
        copies[usize::from(part.code() - 1)] += 1;
    }
    for part in active() {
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
        let live = copies[usize::from(part.code() - 1)];
        // Удалённый первый ID требует хотя бы одного броска сверх живых
        // экземпляров. Его точный код после разбора не сохраняется.
        let draws = stage.part_draws(state.campaign, wins, live + 1);
        first_accounted |= draws > live;
        if draws < live.max(1) {
            return Err("Для части комплекта не хватает повторных побед.");
        }
    }
    if !first_accounted {
        return Err("Не подтверждена первая находка комплекта.");
    }
    Ok(())
}

#[derive(Clone, Copy, Debug, Default, Eq, PartialEq)]
pub struct Bonus {
    pub single: u32,
    pub group: u32,
    pub health: u32,
}

// Каждая строка задаёт только прибавку нового порога. Сохраняем
// действующие пары II, для четырёх частей берём design/balance/set-effects.js.
fn bonus(family: u8, threshold: u8) -> Option<Bonus> {
    let (single, health) = match (family, threshold) {
        (1, 2) => (5, 0),
        (1, 4) => (0, 4),
        (2, 2) => (0, 3),
        (2, 4) => (4, 0),
        _ => return None,
    };
    Some(Bonus {
        single,
        group: 0,
        health,
    })
}

#[derive(Clone, Copy, Debug, Default, Eq, PartialEq)]
pub struct Summary {
    pub counts: [u8; 6],
    pub bonus: Bonus,
}

impl Bonus {
    fn add(&mut self, extra: Self) {
        self.single += extra.single;
        self.group += extra.group;
        self.health += extra.health;
    }
}

impl Summary {
    /// Сумма достигнутых порогов одной семьи. Номера начинаются с единицы.
    pub fn family_bonus(self, family: u8) -> Bonus {
        let mut total = Bonus::default();
        if let Some(index) = family.checked_sub(1)
            && let Some(&count) = self.counts.get(usize::from(index))
        {
            for threshold in (2..=count).step_by(2) {
                if let Some(extra) = bonus(family, threshold) {
                    total.add(extra);
                }
            }
        }
        total
    }

    pub(crate) fn equipped(gear: &Equipment) -> Self {
        Self::from_parts(gear.items().filter_map(Item::part))
    }

    fn from_parts(parts: impl Iterator<Item = Part>) -> Self {
        let mut masks = [0u8; 6];
        for part in parts {
            masks[usize::from(part.family() - 1)] |= 1 << (part.index() - 1);
        }
        let counts = masks.map(|mask| mask.count_ones() as u8);
        let mut result = Self {
            counts,
            bonus: Bonus::default(),
        };
        for family in 1..=counts.len() as u8 {
            result.bonus.add(result.family_bonus(family));
        }
        result
    }
}
