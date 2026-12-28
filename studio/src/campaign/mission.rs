//! Условия отправления принадлежат конкретному походу, а не текущему экрану карты.
use super::{Error, State};
use crate::{
    drops::atlas_data::{self, Departure},
    formation::Slots,
    room::Rules,
};

const BAD: &str = "Условия отправления не совпадают с маршрутом.";

#[derive(Clone, Debug, Eq, PartialEq)]
pub struct Mission {
    pub departure: Departure,
    pub location: u8,
    pub scene: u8,
    pub battle: u8,
    pub title: String,
}

impl Mission {
    pub fn new(departure: Departure) -> Result<Self, &'static str> {
        let key = departure.key;
        let v = atlas_data::get(key.route, key.difficulty).ok_or(BAD)?;
        departure.pool()?;
        Ok(Self {
            departure,
            location: v.location_id,
            scene: v.scene_id,
            battle: v.battle_id,
            title: v.title.into(),
        })
    }
}

impl State {
    pub(super) fn prepare_mission(&mut self, mission: &Mission, slots: Slots) -> Result<(), Error> {
        let d = mission.departure;
        let key = d.key;
        if !self.can_dispatch()
            || key.route == 6 && !self.skills.training
            || ((key.route, key.difficulty) == (0, 0)
                && d.completed < atlas_data::INTRO_WINS
                && self.training_busy())
            || !self.trails.unlocked(key.route, key.difficulty)
            || atlas_data::latest(key.route, key.difficulty) != Some(key)
            || self.trails.completed(key.route, key.difficulty) != Some(d.completed)
            || Mission::new(d).map_err(Error::Invalid)? != *mission
        {
            return Err(Error::Invalid(BAD));
        }
        if self.active.is_some() {
            self.trails.company.serial = self.sequence();
            self.park()?;
        }
        self.trails.current = key.route;
        self.trails.history.started = Some(key);
        self.prepare_party(slots)?;
        let attempt = self.sequence().checked_add(1).ok_or(Error::Overflow)?;
        let formation = &self
            .trails
            .company
            .runs
            .get(&attempt)
            .ok_or(Error::StaleResult)?
            .formation;
        let pairs = self.pair_choices(formation).map_err(Error::Invalid)?;
        let choices = self.modes(formation).map_err(Error::Invalid)?;
        self.freeze_options(attempt).map_err(Error::Invalid)?;
        if !pairs.is_empty() {
            self.trails.company.pairs.insert(attempt, pairs);
        }
        if !choices.is_empty() {
            self.trails.company.specializations.insert(attempt, choices);
        }
        self.trails
            .company
            .runs
            .get_mut(&attempt)
            .ok_or(Error::StaleResult)?
            .mission = Some(mission.clone());
        Ok(())
    }

    pub(super) fn validate_mission(&self) -> Result<(), &'static str> {
        if !self.skills.training
            && (self.trails.history.wins.keys().any(|k| k.route == 6)
                || self.trails.loss.is_some_and(|k| k.route == 6)
                || self
                    .trails
                    .company
                    .previous
                    .iter()
                    .any(|r| r.key.route == 6))
        {
            return Err(BAD);
        }
        let selection = self.run().and_then(|r| r.mission.as_ref());
        if (matches!(self.trails.rules, Rules::Scenario | Rules::Tactics)) != selection.is_some() {
            return Err(BAD);
        }
        if let Some(mission) = selection {
            let d = mission.departure;
            let key = d.key;
            if self.trails.history.started != Some(key)
                || matches!((key.route, key.difficulty), (2, 1) | (7..=9, _))
                    && self.trails.rules != Rules::Tactics
                || key.route == 6 && (!self.skills.training || self.trails.rules != Rules::Tactics)
                || !super::runs::valid_position(
                    key,
                    d.completed,
                    self.trails
                        .completed(key.route, key.difficulty)
                        .ok_or(BAD)?,
                )
                || Mission::new(d)? != *mission
            {
                return Err(BAD);
            }
        } else if self
            .trails
            .history
            .started
            .is_some_and(|k| k.route > 2 || k.difficulty != 0)
        {
            return Err(BAD);
        }
        if let Some(d) = self.trails.last_selection {
            let key = d.key;
            let last = self.last.ok_or(BAD)?;
            if self.trails.last_key() != Some(key)
                || self.trails.company.last_team.is_none()
                || !super::runs::valid_position(
                    key,
                    d.completed,
                    self.trails
                        .completed(key.route, key.difficulty)
                        .ok_or(BAD)?
                        .checked_sub(u64::from(last.reward.is_some()))
                        .ok_or(BAD)?,
                )
            {
                return Err(BAD);
            }
            d.pool()?;
        }
        Ok(())
    }
}
