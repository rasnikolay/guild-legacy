//! Порядок чисел одинаков для сохранения, боевого плана и ввода из книги.
use super::{Passive, STALE, Secondary, Selection};

impl Selection {
    pub fn slots(self) -> [u8; 5] {
        self.belt.unwrap_or_else(|| {
            [
                1,
                self.secondary.map_or(0, |v| v as u8 + 2),
                self.passive.map_or(0, |v| v as u8 + 7),
                0,
                0,
            ]
        })
    }

    /// Прежние поля нужны для ветвей, реакций и чтения старых сохранений.
    /// Каждое поле хранит первый выбранный навык своего типа.
    pub fn with_slots(self, slots: [u8; 5]) -> Result<Self, &'static str> {
        let mut active = 0;
        let mut passive = 0;
        for (index, &id) in slots.iter().enumerate() {
            if id > 10 || id != 0 && slots[..index].contains(&id) {
                return Err("Выберите пять мест без повторов и неизвестных умений.");
            }
            match id {
                2..=6 if active == 0 => active = id - 1,
                7..=10 if passive == 0 => passive = id - 6,
                _ => {}
            }
        }
        let mut next = Self::from_ids([active, passive, self.ids()[2]])?;
        if next.slots() != slots {
            next.belt = Some(slots);
        }
        Ok(next)
    }

    pub fn has_secondary(self, skill: Secondary) -> bool {
        self.slots().contains(&(skill as u8 + 2))
    }

    pub fn has_passive(self, skill: Passive) -> bool {
        self.slots().contains(&(skill as u8 + 7))
    }

    pub fn fits_reserve(self, skill: Secondary) -> bool {
        self.slots().contains(&0) && !self.has_secondary(skill)
    }

    /// В прежней книге быстрый выбор меняет только одно место. При полном
    /// наборе без умения этого вида игрок сам выбирает замену в общем списке.
    pub(super) fn replace_first(self, id: u8) -> Result<Self, &'static str> {
        let mut slots = self.slots();
        if slots.contains(&id) {
            return Ok(self);
        }
        let (range, preferred) = match id {
            2..=6 => (2..=6, 1),
            7..=10 => (7..=10, 2),
            _ => return Err(STALE),
        };
        let idx = slots
            .iter()
            .position(|v| range.contains(v))
            .or_else(|| (slots[preferred] == 0).then_some(preferred))
            .or_else(|| slots.iter().position(|v| *v == 0))
            .ok_or("Освободите место в боевом наборе.")?;
        slots[idx] = id;
        self.with_slots(slots)
    }
}
