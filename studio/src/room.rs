//! Условия уже начатого зала не зависят от дальнейших изменений во дворе.
use crate::{
    campaign::{Checkpoint, Error, FOUNDER, State},
    growth::{PersonalChoice, PersonalProgress},
    inventory::Equipment,
    tempo::Playback,
};
use std::collections::BTreeSet;

#[derive(Default, Debug, Clone, Copy, Eq, PartialEq)]
pub enum Rules {
    #[default]
    Classic,
    Build,
    Party,
    Scenario,
}

#[derive(Clone, Debug, Eq, PartialEq)]
pub struct Resume {
    pub attempt: u64,
    pub route: u8,
    pub room: u8,
    pub tick: u64,
    pub gear: Equipment,
    pub choice: Option<PersonalChoice>,
}

// В текущем каталоге суммарное здоровье не превышает 104, на единицу
// отводится до 68 шагов. Адаптер дополнительно сверяет границу конкретного зала.
pub const MAX_TICK: u64 = 8192;
const BAD: &str = "Некорректная точка продолжения боя.";

impl Resume {
    pub fn validate(&self, state: &State) -> Result<(), &'static str> {
        let point = state.active.ok_or(BAD)?;
        if self.attempt != point.attempt
            || self.room != point.encounter
            || self.route != state.trails.current
            || !(1..=MAX_TICK).contains(&self.tick)
        {
            return Err(BAD);
        }
        PersonalProgress::restore(state.progress.total_experience(), self.choice)
            .map_err(|_| BAD)?;
        let mut ids = BTreeSet::new();
        for item in self.gear.items() {
            if item.id() > state.inventory.last_item_id()
                || !ids.insert(item.id())
                || state.inventory.item(item.id()).is_some_and(|owned| {
                    owned.issued() != item.issued() || owned.level() < item.level()
                })
            {
                return Err(BAD);
            }
        }
        Ok(())
    }
}

impl State {
    pub(crate) fn save_room(
        &mut self,
        point: Checkpoint,
        tick: u64,
        playback: Playback,
    ) -> Result<bool, Error> {
        if self.active != Some(point) || tick > MAX_TICK {
            return Err(Error::StaleResult);
        }
        if let Some(run) = self.trails.company.runs.get_mut(&point.attempt) {
            if tick < run.tick {
                return Err(Error::StaleResult);
            }
            if tick == run.tick && self.trails.playback == Some(playback) {
                return Ok(false);
            }
            run.tick = tick;
            self.trails.playback = Some(playback);
            return Ok(true);
        }
        let previous = self.trails.resume.as_ref().map_or(0, |room| room.tick);
        if tick < previous {
            return Err(Error::StaleResult);
        }
        if tick == previous && self.playback() == Some(playback) {
            return Ok(false);
        }
        if tick != 0 {
            if let Some(room) = &mut self.trails.resume {
                room.tick = tick;
            } else {
                self.trails.resume = Some(Resume {
                    attempt: point.attempt,
                    route: self.trails.current,
                    room: point.encounter,
                    tick,
                    gear: self
                        .inventory
                        .equipped(FOUNDER)
                        .ok_or(Error::Invalid(BAD))?
                        .clone(),
                    choice: self.progress.choice(),
                });
            }
        }
        self.trails.playback = Some(playback);
        Ok(true)
    }
}

/// Факты последнего зала. Текст итога составляется при показе.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct Summary {
    pub hero_hp: u32,
    pub damage_taken: u32,
    pub blocked: u32,
    pub brace_blocked: u32,
    pub interrupted: u32,
    pub useful: [u32; 4],
}

impl Summary {
    pub(crate) fn validate(&self, won: bool, steps: u64) -> Result<(), &'static str> {
        if (self.hero_hp > 0) != won
            || self
                .hero_hp
                .checked_add(self.damage_taken)
                .is_none_or(|hp| hp == 0)
            || self.brace_blocked > self.blocked
            || self
                .useful
                .iter()
                .any(|&count| u64::from(count) > steps.min(MAX_TICK))
            || u64::from(self.interrupted) > steps.min(MAX_TICK) * 5
        {
            return Err("Некорректный отчёт о встрече.");
        }
        Ok(())
    }
}
