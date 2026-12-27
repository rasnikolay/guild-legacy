//! У основателя один источник опыта и имени, в том числе в старых профилях.
use super::{Command, Error, FOUNDER, State};
use crate::{
    formation::Formation,
    ids::ItemId,
    roster::{
        Hero, Roster,
        company::{self, Change, Locks},
    },
};
use std::collections::BTreeMap;

pub const BAD: &str = "Некорректный состав похода.";

#[derive(Clone, Debug, Eq, PartialEq)]
pub struct Run {
    pub formation: Formation,
    pub item_ids: Vec<ItemId>,
}

#[derive(Default, Clone, Debug, Eq, PartialEq)]
pub struct Company {
    pub companions: Vec<Hero>,
    pub runs: BTreeMap<u64, Run>,
}

impl State {
    pub fn roster(&self) -> Result<Roster, &'static str> {
        let mut heroes = vec![Hero {
            id: FOUNDER,
            name: self.founder.clone(),
            progress: self.progress,
        }];
        heroes.extend_from_slice(&self.trails.company.companions);
        Roster::restore(FOUNDER, heroes, &self.inventory).map_err(|_| BAD)
    }

    pub fn locks(&self) -> Result<Locks, &'static str> {
        let roster = self.roster()?;
        let runs = &self.trails.company.runs;
        if self.active.is_some() && runs.is_empty() {
            let (formation, items) = Locks::default().prepare(
                &roster,
                &self.inventory,
                [Some(FOUNDER), None, None, None, None],
            )?;
            return Locks::collect(&roster, &self.inventory, [(&formation, items.as_slice())]);
        }
        Locks::collect(
            &roster,
            &self.inventory,
            runs.values().map(|r| (&r.formation, r.item_ids.as_slice())),
        )
    }

    pub(super) fn validate_company(&self) -> Result<(), &'static str> {
        let roster = self.roster()?;
        company::validate(&roster, &self.inventory, &self.loadouts)?;
        if self.loadouts.first().map(|s| s.owner()) != Some(FOUNDER)
            || self
                .trails
                .company
                .companions
                .iter()
                .any(|h| !company::RECRUITS.contains(&(h.id.get(), h.name.as_str())))
        {
            return Err(BAD);
        }
        self.skills.validate_roster(&self.loadouts, &roster)?;
        self.locks()?;
        Ok(())
    }

    pub(super) fn change_company(&mut self, change: Change) -> Result<(), Error> {
        if matches!(&change,Change::Exchange(exchange) if exchange.revision()!=self.revision) {
            return Err(Error::StaleRevision);
        }
        let locks = self.locks().map_err(Error::Invalid)?;
        let mut roster = self.roster().map_err(Error::Invalid)?;
        change
            .apply(&mut roster, &mut self.inventory, &mut self.loadouts, &locks)
            .map_err(Error::Invalid)?;
        self.trails.company.companions = roster.heroes()[1..].to_vec();
        Ok(())
    }

    pub(super) fn guard_company(&self, command: &Command) -> Result<(), &'static str> {
        // В прежнем одиночном походе подготовка между залами была доступна.
        if self.trails.company.runs.is_empty() {
            return Ok(());
        }
        let locks = self.locks()?;
        let guard = |hero, ids: &[ItemId]| locks.guard(&self.inventory, hero, ids);
        match command {
            Command::Equip(id) | Command::Unequip(id) => guard(Some(FOUNDER), &[*id]),
            Command::Choose(_) | Command::Loadout(_) | Command::Skill(_) => {
                guard(Some(FOUNDER), &[])
            }
            Command::Pin(id, _) => guard(None, &[*id]),
            Command::Forge(preview) => guard(None, &[preview.item().id()]),
            Command::Salvage(review) => guard(None, &review.ids()),
            _ => Ok(()),
        }
    }
}
