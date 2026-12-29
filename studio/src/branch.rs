//! Внутренняя проба R04. Состав фиксируется на попытку. Перед каждой встречей
//! здоровье полное, запас сил общий для всего пути. Время оценочное, без тиков SDK.
//! Владелец сохраняет снимок после действия и выдаёт новый префикс на каждый показ.
//! Для экрана выбора читают [Branch::journey], ответ передают в [Branch::choose].

use crate::{
    formation::{Formation, FormationError, Roster, Slots},
    ids::HeroId,
    journey::{self, Choice, Effect, Fork, Journey, Offer, Route},
};
use std::num::{NonZeroU32, NonZeroU64};

const PATHS: [NonZeroU32; 2] = [NonZeroU32::MIN, NonZeroU32::new(2).unwrap()];
const ENERGY: u32 = 100;

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct Version {
    pub attempt: NonZeroU64,
    pub revision: u64,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Outcome {
    Victory,
    Defeat(u8),
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Error {
    Stale,
    WrongPhase,
    InvalidSnapshot,
    Overflow,
    Formation(FormationError),
    Journey(journey::Error),
}

#[derive(Clone, Debug, Eq, PartialEq)]
pub struct Snapshot {
    pub journey: journey::Snapshot,
    pub slots: Slots,
    pub revision: u64,
    pub outcome: Option<Outcome>,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Kind {
    Entry,
    Passage,
    Exit,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct Room {
    pub number: u8,
    pub kind: Kind,
    pub resistance: u32,
    pub pressure: u32,
    pub travel_seconds: u32,
}

/// Цена в единицах сил за весь отряд. Для успеха нужны и силы, и хотя бы 1 HP.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct Estimate {
    pub slots: Slots,
    pub attack: u32,
    pub defense: u32,
    pub health: u32,
    pub damage: u32,
    pub seconds: u32,
    pub cost: u32,
    pub victory: bool,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct Encounter {
    pub room: Room,
    pub effect: Option<Effect>,
    /// После отдыха, до оплаты встречи.
    pub energy: u32,
    pub party: Estimate,
    /// Самая экономная победа среди семи составов при том же запасе сил.
    /// Только для сравнения, участники текущей попытки не меняются.
    pub optimal: Option<Estimate>,
}

#[derive(Clone, Debug, Eq, PartialEq)]
pub struct Branch {
    journey: Journey,
    formation: Formation,
    revision: u64,
    energy: u32,
    outcome: Option<Outcome>,
}

fn heroes() -> [HeroId; 3] {
    [
        HeroId::FIRST,
        HeroId::new(2).unwrap(),
        HeroId::new(3).unwrap(),
    ]
}

fn team(mask: u8) -> Slots {
    let [a, b, c] = heroes();
    [
        (mask & 1 != 0).then_some(a),
        (mask & 2 != 0).then_some(b),
        (mask & 4 != 0).then_some(c),
        None,
        None,
    ]
}

// Порядок, номера и величины совпадают с adapter/src/bench/route.rs.
fn effects(first: NonZeroU32) -> Offer {
    let values = if first == PATHS[0] {
        [(1, 5), (2, 5), (3, 10)]
    } else {
        [(4, 10), (5, 15), (6, 5)]
    };
    Offer::Effects(values.map(|(id, magnitude)| Effect {
        id: NonZeroU32::new(id).unwrap(),
        magnitude,
    }))
}

impl Branch {
    /// Контрольный состав. Варианты 1, 1, 1 дают четыре победы.
    pub fn control() -> Self {
        Self::start(team(7)).expect("три участника пробы")
    }

    pub fn start(slots: Slots) -> Result<Self, Error> {
        Self::begin(slots, NonZeroU64::MIN, 0)
    }

    fn begin(slots: Slots, attempt: NonZeroU64, revision: u64) -> Result<Self, Error> {
        let available = heroes();
        let roster = Roster {
            available: &available,
            limit: available.len(),
        };
        Ok(Self {
            journey: Journey::start(attempt, Route::Branching),
            formation: Formation::restore(slots, roster).map_err(Error::Formation)?,
            revision,
            energy: ENERGY,
            outcome: None,
        })
    }

    pub fn version(&self) -> Version {
        Version {
            attempt: self.journey.snapshot().attempt,
            revision: self.revision,
        }
    }

    pub fn journey(&self) -> &Journey {
        &self.journey
    }

    pub fn outcome(&self) -> Option<Outcome> {
        self.outcome
    }

    pub fn snapshot(&self) -> Snapshot {
        Snapshot {
            journey: self.journey.snapshot().clone(),
            slots: self.formation.slots(),
            revision: self.revision,
            outcome: self.outcome,
        }
    }

    fn next_revision(&self, expected: Version) -> Result<u64, Error> {
        if self.version() != expected {
            return Err(Error::Stale);
        }
        self.revision.checked_add(1).ok_or(Error::Overflow)
    }

    pub fn restart(&mut self, expected: Version, slots: Slots) -> Result<(), Error> {
        let revision = self.next_revision(expected)?;
        if self.outcome.is_none() {
            return Err(Error::WrongPhase);
        }
        let attempt = expected.attempt.checked_add(1).ok_or(Error::Overflow)?;
        *self = Self::begin(slots, attempt, revision)?;
        Ok(())
    }

    pub fn choose(&mut self, expected: Version, choice: Choice) -> Result<(), Error> {
        let revision = self.next_revision(expected)?;
        self.journey
            .choose(expected.attempt, choice)
            .map_err(Error::Journey)?;
        self.revision = revision;
        Ok(())
    }

    /// Стоимость и последствия варианта до подтверждения. Снимок не меняется.
    pub fn preview(&self, expected: Version, choice: Choice) -> Result<Encounter, Error> {
        let mut next = self.clone();
        next.choose(expected, choice)?;
        next.encounter().ok_or(Error::WrongPhase)
    }

    pub fn encounter(&self) -> Option<Encounter> {
        if self.outcome.is_some() || self.journey.pending().is_some() {
            return None;
        }
        let direct = |fork| self.journey.path(fork) == Some(PATHS[0]);
        let number = self.journey.snapshot().stops.len() as u8 + 1;
        let (kind, resistance, pressure, travel_seconds) = match number {
            1 => (Kind::Entry, 42, 5, 54),
            2 if direct(Fork::First) => (Kind::Passage, 70, 12, 42),
            2 => (Kind::Passage, 60, 8, 78),
            3 => (Kind::Passage, 90, 13, 54),
            4 if direct(Fork::Second) => (Kind::Exit, 108, 17, 48),
            4 => (Kind::Exit, 100, 14, 84),
            _ => unreachable!("у маршрута три остановки"),
        };
        let room = Room {
            number,
            kind,
            resistance,
            pressure,
            travel_seconds,
        };
        let effect = self.journey.effect();
        let energy = (self.energy + bonus(effect, 6)).min(ENERGY);
        let estimate = |slots| room.estimate(slots, effect, energy);
        let optimal = (1..=7)
            .map(team)
            .map(estimate)
            .filter(|result| result.victory)
            .min_by_key(|result| (result.cost, result.seconds));
        Some(Encounter {
            room,
            effect,
            energy,
            party: estimate(self.formation.slots()),
            optimal,
        })
    }

    /// Исход вычисляет сам маршрут. Открытие остановки входит в ту же ревизию.
    pub fn resolve(&mut self, expected: Version) -> Result<Encounter, Error> {
        let revision = self.next_revision(expected)?;
        let encounter = self.encounter().ok_or(Error::WrongPhase)?;
        let number = encounter.room.number;
        if !encounter.party.victory || number == 4 {
            self.journey
                .finish(expected.attempt)
                .map_err(Error::Journey)?;
            self.energy = 0;
            self.outcome = Some(if encounter.party.victory {
                Outcome::Victory
            } else {
                Outcome::Defeat(number)
            });
        } else {
            let offer = match number {
                1 => Offer::Paths(Fork::First, PATHS),
                2 => effects(
                    self.journey
                        .path(Fork::First)
                        .expect("первая развилка пройдена"),
                ),
                3 => Offer::Paths(Fork::Second, PATHS),
                _ => unreachable!("у маршрута три остановки"),
            };
            self.journey
                .open(expected.attempt, offer)
                .map_err(Error::Journey)?;
            self.energy = encounter.energy - encounter.party.cost;
        }
        self.revision = revision;
        Ok(encounter)
    }

    /// Версия берётся у владельца. Силы и доступность остановок восстанавливаем
    /// по решениям, сравнивая весь снимок Journey, включая порядок и величины.
    pub fn restore(expected: Version, saved: Snapshot) -> Result<Self, Error> {
        if expected.revision != saved.revision || expected.attempt != saved.journey.attempt {
            return Err(Error::Stale);
        }
        let target = Journey::restore(expected.attempt, saved.journey).map_err(Error::Journey)?;
        let start = Self::begin(saved.slots, expected.attempt, 0)?;
        // finish удаляет усиление. Для закрытой попытки достаточно проверить,
        // что хотя бы один из трёх законных ответов приводит к такому итогу.
        let variants = if target.snapshot().finished { 3 } else { 1 };
        for index in 0..variants {
            let mut run = start.clone();
            run.replay(&target, index)?;
            if run.journey == target
                && run.outcome == saved.outcome
                && run.valid_revision(saved.revision)
            {
                run.revision = saved.revision;
                return Ok(run);
            }
        }
        Err(Error::InvalidSnapshot)
    }

    fn replay(&mut self, target: &Journey, index: usize) -> Result<(), Error> {
        while self.journey != *target && self.outcome.is_none() {
            let choice = match self.journey.pending() {
                None => {
                    self.resolve(self.version())?;
                    continue;
                }
                Some(Offer::Paths(fork, _)) => target.path(fork).map(|id| Choice::Path(fork, id)),
                Some(Offer::Effects(options)) => {
                    let effect = if target.snapshot().finished {
                        Some(options[index])
                    } else {
                        target.effect()
                    };
                    effect.map(|value| Choice::Effect(value.id))
                }
            };
            let Some(choice) = choice else { break };
            self.choose(self.version(), choice)
                .map_err(|_| Error::InvalidSnapshot)?;
        }
        Ok(())
    }

    // В этой пробе все составы проходят вход. До следующей попытки возможны
    // 4, 6 или 8 действий с учётом перезапуска. В текущей уже сыграно self.revision.
    fn valid_revision(&self, revision: u64) -> bool {
        let previous = u128::from(self.version().attempt.get() - 1);
        let Some(actions) = revision.checked_sub(self.revision) else {
            return false;
        };
        actions.is_multiple_of(2) && (4 * previous..=8 * previous).contains(&u128::from(actions))
    }
}

// Идентификаторы из path_choices. Величины положительные, заданы только в effects.
fn bonus(effect: Option<Effect>, id: u32) -> u32 {
    effect
        .filter(|effect| effect.id.get() == id)
        .map_or(0, |effect| effect.magnitude as u32)
}

impl Room {
    fn estimate(self, slots: Slots, effect: Option<Effect>, energy: u32) -> Estimate {
        let mut attack = bonus(effect, 1);
        let mut defense = bonus(effect, 2);
        let mut health = bonus(effect, 3);
        let mut upkeep = 0;
        for hero in slots.iter().flatten() {
            let (power, armor, hp) = match hero.get() {
                1 => (12, 1, 16),
                2 => (7, 5, 22),
                3 => (10, 2, 14),
                _ => unreachable!("состав проверен при входе"),
            };
            attack += power;
            defense += armor;
            health += hp;
            upkeep += 3;
        }
        // Оценка нагрузки без симуляции боя. Последнее усилие уже без ответа.
        let rounds = self.resistance.div_ceil(attack);
        let damage = self.pressure.saturating_sub(defense) * (rounds - 1);
        let seconds = ((self.travel_seconds + rounds * 12) * 100).div_ceil(100 + bonus(effect, 4));
        let cost = ((seconds.div_ceil(6) + upkeep) * (100 - bonus(effect, 5))).div_ceil(100);
        Estimate {
            slots,
            attack,
            defense,
            health,
            damage,
            seconds,
            cost,
            victory: damage < health && cost <= energy,
        }
    }
}

#[cfg(test)]
#[path = "branch/tests.rs"]
mod tests;
