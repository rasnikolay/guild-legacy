//! Часть точки продолжения одной попытки. Владелец кампании выдаёт уникальный номер,
//! сохраняет снимок вместе с позицией до показа вариантов и после каждого ответа,
//! сверяет ревизию и сеанс. Старую вылазку переносит с [Route::Direct].
//!
//! Две развилки и одна отдельная остановка для усиления. Их момент определяет маршрут.
//! Предложение приходит уже отобранным из каталога, при загрузке не разыгрывается заново.
//! Короткая история позволяет проверить ответы без графа комнат, боя и учёта наград.

use std::num::{NonZeroU32, NonZeroU64};

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Route {
    Direct,
    Branching,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Fork {
    First,
    Second,
}

/// Единицы величины задаёт вид эффекта. Срок всегда до конца попытки.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct Effect {
    pub id: NonZeroU32,
    pub magnitude: i32,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Offer {
    Paths(Fork, [NonZeroU32; 2]),
    Effects([Effect; 3]),
}

/// Ответ содержит только идентификатор. Параметры берутся из сохранённого предложения.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Choice {
    Path(Fork, NonZeroU32),
    Effect(NonZeroU32),
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct Stop {
    pub offer: Offer,
    pub choice: Option<Choice>,
}

/// Данные для переноса. Состояние игры из них создаёт только [Journey::restore].
#[derive(Clone, Debug, Eq, PartialEq)]
pub struct Snapshot {
    pub attempt: NonZeroU64,
    pub route: Route,
    pub stops: Vec<Stop>,
    pub finished: bool,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Error {
    WrongAttempt,
    Finished,
    DirectRoute,
    PendingChoice,
    UnexpectedStop,
    DuplicateOption,
    NoPendingChoice,
    NotOffered,
    InvalidSnapshot,
}

#[derive(Clone, Debug, Eq, PartialEq)]
pub struct Journey {
    state: Snapshot,
}

impl Journey {
    pub fn start(attempt: NonZeroU64, route: Route) -> Self {
        Self {
            state: Snapshot {
                attempt,
                route,
                stops: Vec::new(),
                finished: false,
            },
        }
    }

    pub fn snapshot(&self) -> &Snapshot {
        &self.state
    }

    /// Проверяет последовательность теми же правилами, что и при игре.
    pub fn restore(attempt: NonZeroU64, saved: Snapshot) -> Result<Self, Error> {
        if saved.attempt != attempt {
            return Err(Error::WrongAttempt);
        }
        if saved.stops.len() > 3 {
            return Err(Error::InvalidSnapshot);
        }
        let mut journey = Self::start(attempt, saved.route);
        for stop in saved.stops {
            if saved.finished && !matches!(stop.choice, Some(Choice::Path(..))) {
                return Err(Error::InvalidSnapshot);
            }
            journey.open(attempt, stop.offer)?;
            if let Some(choice) = stop.choice {
                journey.choose(attempt, choice)?;
            }
        }
        journey.state.finished = saved.finished;
        Ok(journey)
    }

    pub fn pending(&self) -> Option<Offer> {
        let last = self.state.stops.last()?;
        last.choice.is_none().then_some(last.offer)
    }

    pub fn path(&self, fork: Fork) -> Option<NonZeroU32> {
        self.state.stops.iter().find_map(|stop| match stop.choice {
            Some(Choice::Path(at, id)) if at == fork => Some(id),
            _ => None,
        })
    }

    pub fn effect(&self) -> Option<Effect> {
        self.state
            .stops
            .iter()
            .find_map(|stop| match (stop.offer, stop.choice) {
                (Offer::Effects(options), Some(Choice::Effect(id))) => {
                    options.into_iter().find(|effect| effect.id == id)
                }
                _ => None,
            })
    }

    pub fn open(&mut self, attempt: NonZeroU64, offer: Offer) -> Result<(), Error> {
        self.check_active(attempt)?;
        if self.state.route == Route::Direct {
            return Err(Error::DirectRoute);
        }
        if self.pending().is_some() {
            return Err(Error::PendingChoice);
        }
        match offer {
            Offer::Paths(fork, [a, b]) => {
                if self.path(fork).is_some()
                    || (fork == Fork::Second && self.path(Fork::First).is_none())
                {
                    return Err(Error::UnexpectedStop);
                }
                if a == b {
                    return Err(Error::DuplicateOption);
                }
            }
            Offer::Effects([a, b, c]) => {
                if self.effect().is_some() {
                    return Err(Error::UnexpectedStop);
                }
                if a.id == b.id || a.id == c.id || b.id == c.id {
                    return Err(Error::DuplicateOption);
                }
            }
        }
        self.state.stops.push(Stop {
            offer,
            choice: None,
        });
        Ok(())
    }

    pub fn choose(&mut self, attempt: NonZeroU64, choice: Choice) -> Result<(), Error> {
        self.check_active(attempt)?;
        let stop = self
            .state
            .stops
            .last_mut()
            .filter(|stop| stop.choice.is_none())
            .ok_or(Error::NoPendingChoice)?;
        let offered = match (stop.offer, choice) {
            (Offer::Paths(at, paths), Choice::Path(fork, id)) => at == fork && paths.contains(&id),
            (Offer::Effects(options), Choice::Effect(id)) => options.iter().any(|e| e.id == id),
            _ => false,
        };
        if !offered {
            return Err(Error::NotOffered);
        }
        stop.choice = Some(choice);
        Ok(())
    }

    /// Победа, поражение или окончательный выход. При паузе достаточно сохранить снимок.
    pub fn finish(&mut self, attempt: NonZeroU64) -> Result<(), Error> {
        self.check_active(attempt)?;
        self.state
            .stops
            .retain(|stop| matches!(stop.choice, Some(Choice::Path(..))));
        self.state.finished = true;
        Ok(())
    }

    fn check_active(&self, attempt: NonZeroU64) -> Result<(), Error> {
        if attempt != self.state.attempt {
            Err(Error::WrongAttempt)
        } else if self.state.finished {
            Err(Error::Finished)
        } else {
            Ok(())
        }
    }
}

#[cfg(test)]
#[path = "journey/tests.rs"]
mod tests;
