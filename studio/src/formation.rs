//! Один строй хранит только пять мест. Из них получаем и состав, и порядок целей.
//! Владелец кампании проверяет поколение и ревизию, передаёт фазу и список доступных
//! героев. Строй не дублирует точку продолжения или здоровье. Для пяти мест достаточно
//! прямого перебора без отдельного индекса и выделений памяти.

use crate::ids::HeroId;

/// Слева направо со стороны игрока, сначала передний ряд.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Position {
    F1,
    F2,
    B1,
    B2,
    B3,
}

impl Position {
    pub const ALL: [Self; 5] = [Self::F1, Self::F2, Self::B1, Self::B2, Self::B3];
}

/// В порядке `Position::ALL`. Пропуски сохраняются и при переносе.
pub type Slots = [Option<HeroId>; Position::ALL.len()];

#[derive(Clone, Copy, Debug)]
pub struct Roster<'a> {
    /// Допустимые для этого строя герои, включая его нынешних участников.
    pub available: &'a [HeroId],
    pub limit: usize,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Phase {
    BetweenAttempts,
    /// Включая возврат домой с незакрытой точкой продолжения.
    ActiveAttempt,
    /// Например, ожидание подтверждения записи.
    Busy,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Actor {
    Player,
    Automatic,
}

#[derive(Clone, Copy, Debug)]
pub struct Selection {
    pub actor: Actor,
    /// Места на момент открытия редактора.
    pub expected: Slots,
    /// Весь результат, включая обе стороны обмена.
    pub proposed: Slots,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Change {
    Changed,
    Unchanged,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum FormationError {
    InvalidLimit,
    InvalidSize,
    Duplicate(HeroId),
    Unavailable(HeroId),
    PlayerOnly,
    ActiveAttempt,
    Busy,
    StaleSelection,
}

#[derive(Clone, Debug, Eq, PartialEq)]
pub struct Formation {
    slots: Slots,
}

impl Formation {
    /// Для старого профиля без позиций вызывающая сторона передаёт одного героя в F1.
    /// При чтении готового строя не переставляем и не добавляем героев.
    pub fn restore(slots: Slots, roster: Roster<'_>) -> Result<Self, FormationError> {
        if !(1..=slots.len()).contains(&roster.limit) {
            return Err(FormationError::InvalidLimit);
        }
        if !(1..=roster.limit).contains(&slots.iter().flatten().count()) {
            return Err(FormationError::InvalidSize);
        }
        for (index, &slot) in slots.iter().enumerate() {
            let Some(hero) = slot else { continue };
            if slots[..index].contains(&slot) {
                return Err(FormationError::Duplicate(hero));
            }
            if !roster.available.contains(&hero) {
                return Err(FormationError::Unavailable(hero));
            }
        }
        Ok(Self { slots })
    }

    /// Проверяет весь запрос до замены. Только `Changed` требует записи кампании.
    pub fn apply(
        &mut self,
        selection: Selection,
        roster: Roster<'_>,
        phase: Phase,
    ) -> Result<Change, FormationError> {
        match phase {
            Phase::ActiveAttempt => return Err(FormationError::ActiveAttempt),
            Phase::Busy => return Err(FormationError::Busy),
            Phase::BetweenAttempts => {}
        }
        if selection.actor != Actor::Player {
            return Err(FormationError::PlayerOnly);
        }
        if selection.expected != self.slots {
            return Err(FormationError::StaleSelection);
        }
        let next = Self::restore(selection.proposed, roster)?;
        if *self == next {
            return Ok(Change::Unchanged);
        }
        *self = next;
        Ok(Change::Changed)
    }

    pub fn slots(&self) -> Slots {
        self.slots
    }

    pub fn hero_at(&self, position: Position) -> Option<HeroId> {
        self.slots[position as usize]
    }

    /// Все участники в порядке портретов, включая выбывших в текущей встрече.
    pub fn participants(&self) -> impl Iterator<Item = HeroId> + '_ {
        self.slots.iter().flatten().copied()
    }

    /// Выбор на замахе. До контакта вызывающая сторона сохраняет эту пару.
    /// Если герой выбыл, удар пропадает. Новый выбор делается на следующем замахе.
    pub fn first_target(
        &self,
        mut is_alive: impl FnMut(HeroId) -> bool,
    ) -> Option<(Position, HeroId)> {
        Position::ALL.into_iter().find_map(|position| {
            let hero = self.hero_at(position)?;
            is_alive(hero).then_some((position, hero))
        })
    }
}

#[cfg(test)]
#[path = "formation/tests.rs"]
mod tests;
