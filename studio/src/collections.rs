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
const CATALOGUE: [[(Slot, u16); 8]; 6] = {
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
    fn entry(self) -> (Slot, u16) {
        CATALOGUE[usize::from(self.family() - 1)][usize::from(self.index() - 1)]
    }
    pub fn stage(self) -> u16 {
        self.entry().1
    }
    pub fn slot(self) -> Slot {
        self.entry().0
    }

    /// Вторая часть исходной пары II. Для III используйте active_family()
    /// и проверку видимости этапа на стороне карты.
    pub fn mate(self) -> Option<Self> {
        self.active_family()
            .find(|p| p.stage() <= 80 && self.stage() <= 80 && *p != self)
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
        bonus(self.family(), threshold)
    }

    /// Разрешённое при переносе описание, независимо от будущей таблицы.
    /// Сравниваем и сам вид, чтобы начальный клинок не стал частью.
    pub(crate) fn spec(self) -> ItemSpec {
        let def = match self.slot() {
            Slot::Blade => ItemDef::Blade,
            Slot::Chest => ItemDef::Chest,
            Slot::Gloves => ItemDef::Gloves,
            Slot::Boots => ItemDef::Boots,
            Slot::Helm => ItemDef::Helm,
            Slot::Belt => ItemDef::Belt,
            Slot::Cloak => ItemDef::Cloak,
            Slot::Amulet => ItemDef::Amulet,
            Slot::Offhand => ItemDef::Offhand,
            Slot::Bracers => ItemDef::Bracers,
            Slot::Shoulders => ItemDef::Shoulders,
            Slot::Brooch => ItemDef::Brooch,
            Slot::Ring1 | Slot::Ring2 => ItemDef::Ring,
            Slot::Seal => ItemDef::Seal,
            Slot::Relic => ItemDef::Relic,
        };
        use ItemDef::*;
        let base = match self.code() {
            // Описания уже выданных частей II и III неизменны.
            1 | 2 | 9 | 10 | 12 => 1,
            3 => 7,
            4 | 11 => 4,
            _ => match def {
                Blade => 8,
                Chest | Gloves | Boots => 6,
                Ring | Seal | Relic => 3,
                _ => 2,
            },
        };
        ItemSpec {
            def,
            base,
            quality: if self.stage() <= 160 {
                Quality::Green
            } else {
                Quality::Blue
            },
            property: None,
        }
    }

    pub(crate) fn accepts(self, spec: ItemSpec) -> bool {
        self.spec() == spec
    }
}

fn active() -> impl Iterator<Item = Part> {
    (1..=48).map(Part)
}

pub(crate) fn active_mask() -> u64 {
    (1_u64 << 48) - 1
}

pub(crate) fn parts_at(stage: u16) -> impl Iterator<Item = Part> {
    active().filter(move |p| p.stage() == stage)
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
        let draws = stage.part_draws(part, state.campaign, wins, live + 1);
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

// Прибавки по группе, по единственной цели и к здоровью за 2, 4, 6, 8
// разных частей. Пороги из design/balance/set-effects.js, первая пара
// сохраняет принятые в Studio +5 к обычному урону.
const EFFECTS: [[(u32, u32, u32); 4]; 6] = [
    [(0, 5, 0), (0, 0, 4), (0, 5, 2), (3, 8, 0)],
    [(0, 0, 3), (0, 4, 0), (2, 0, 5), (0, 3, 8)],
    [(3, 0, 0), (0, 0, 4), (5, 2, 0), (8, 0, 3)],
    [(0, 0, 3), (4, 0, 0), (0, 3, 4), (2, 0, 9)],
    [(3, 0, 0), (0, 4, 0), (4, 0, 3), (9, 2, 0)],
    [(0, 3, 0), (4, 0, 0), (0, 4, 3), (0, 9, 2)],
];

fn bonus(family: u8, threshold: u8) -> Option<Bonus> {
    if !matches!(threshold, 2 | 4 | 6 | 8) {
        return None;
    }
    let (group, single, health) = EFFECTS[usize::from(family - 1)][usize::from(threshold / 2 - 1)];
    Some(Bonus {
        single,
        group,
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
