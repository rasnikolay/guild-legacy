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
    pub mission: Option<super::mission::Mission>,
    pub formation: Formation,
    pub item_ids: Vec<ItemId>,
    pub tick: u64,
    pub room: u8,
    pub route: u8,
    pub paid_cycle: u64,
}

#[derive(Default, Clone, Debug, Eq, PartialEq)]
pub struct Company {
    pub companions: Vec<Hero>,
    pub runs: BTreeMap<u64, Run>,
    pub last_team: Option<(Formation, Vec<Summary>)>,
    pub school_uses: Vec<[u32; 2]>,
    pub threats: Vec<crate::room::ThreatReport>,
    pub away_xp: u128,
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
        self.validate_runs(&roster)?;
        self.validate_mission()?;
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
            Command::Finish { .. } | Command::Report { .. } => Err(BAD),
            Command::Equip(id) | Command::Unequip(id) => guard(Some(FOUNDER), &[*id]),
            // Для навыков и наборов Plan::confirm повторяет guard с фактическим владельцем.
            Command::Choose(_) => guard(Some(FOUNDER), &[]),
            Command::Pin(id, _) => guard(None, &[*id]),
            Command::Forge(preview) => guard(None, &[preview.item().id()]),
            Command::Salvage(review) => guard(None, &review.ids()),
            _ => Ok(()),
        }
    }
}

use crate::{
    formation::Slots,
    ids::HeroId,
    inventory::{IssuedItem, ItemSpec},
    room::{MAX_TICK, Rules, Summary},
    trails::Reward,
};

impl State {
    /// Срок возврата добычи зависит от отправки, а не от порядка финиша.
    pub fn latest_attempt(&self) -> u64 {
        self.active
            .map(|point| point.attempt)
            .or_else(|| self.last.map(|end| end.attempt))
            .unwrap_or_default()
    }

    pub fn run(&self) -> Option<&Run> {
        self.trails.company.runs.get(&self.active?.attempt)
    }

    pub(super) fn prepare_party(&mut self, slots: Slots) -> Result<(), Error> {
        if self.active.is_some() {
            return if self.run().is_some_and(|run| run.formation.slots() == slots) {
                Ok(())
            } else {
                Err(Error::StaleResult)
            };
        }
        let attempt = self
            .last
            .map_or(0, |end| end.attempt)
            .checked_add(1)
            .ok_or(Error::Overflow)?;
        let roster = self.roster().map_err(Error::Invalid)?;
        let (formation, item_ids) = self
            .locks()
            .map_err(Error::Invalid)?
            .prepare(&roster, &self.inventory, slots)
            .map_err(Error::Invalid)?;
        self.trails.company.runs.insert(
            attempt,
            Run {
                mission: None,
                formation,
                item_ids,
                tick: 0,
                route: self.trails.current,
                room: 1,
                paid_cycle: 0,
            },
        );
        Ok(())
    }

    fn validate_runs(&self, roster: &Roster) -> Result<(), &'static str> {
        let company = &self.trails.company;
        if matches!(
            self.trails.rules,
            Rules::Party | Rules::Scenario | Rules::Tactics
        ) {
            let point = self.active.ok_or(BAD)?;
            let run = self.run().ok_or(BAD)?;
            if company.runs.len() != 1
                || run.room != point.encounter
                || run.route != self.trails.current
                || run.paid_cycle != 0
                || run.tick > MAX_TICK
                || self.trails.resume.is_some()
            {
                return Err(BAD);
            }
        } else if !company.runs.is_empty() {
            return Err(BAD);
        }
        if !company.school_uses.is_empty() {
            let (formation, reports) = company.last_team.as_ref().ok_or(BAD)?;
            let last = self.last.ok_or(BAD)?;
            if company.school_uses.len() != reports.len() || company.threats.is_empty() {
                return Err(BAD);
            }
            for ((hero, counts), report) in formation
                .participants()
                .zip(&company.school_uses)
                .zip(reports)
            {
                if counts
                    .iter()
                    .chain(&report.useful[2..])
                    .filter(|&&n| n > 0)
                    .count()
                    > 1
                {
                    return Err(BAD);
                }
                for (&n, total) in counts.iter().zip(self.skills.schools.uses(hero)) {
                    if u64::from(n) > last.steps || u64::from(n.min(3)) > total {
                        return Err(BAD);
                    }
                }
            }
        }
        if !company.threats.is_empty() {
            let (_, reports) = company.last_team.as_ref().ok_or(BAD)?;
            if self.trails.last_selection.is_none() || company.threats.len() != reports.len() {
                return Err(BAD);
            }
            let last = self.last.ok_or(BAD)?;
            for (threat, report) in company.threats.iter().zip(reports) {
                threat.validate(report, last.steps)?;
            }
        }
        if let Some((formation, reports)) = &company.last_team {
            let last = self.last.ok_or(BAD)?;
            if self.trails.last_battle.is_some()
                || formation.participants().count() != reports.len()
                || reports.iter().any(|r| r.hero_hp > 0) != last.reward.is_some()
            {
                return Err(BAD);
            }
            for (id, report) in formation.participants().zip(reports) {
                roster.hero(id).map_err(|_| BAD)?;
                report.validate(report.hero_hp > 0, last.steps)?;
            }
        }
        Ok(())
    }

    pub(super) fn credit_team(
        &mut self,
        point: super::Checkpoint,
        won: bool,
        steps: u64,
        reports: &[(HeroId, Summary)],
        school_uses: &[[u32; 2]],
    ) -> Result<Formation, Error> {
        let run = self.run().ok_or(Error::StaleResult)?;
        if self.active != Some(point)
            || school_uses.len() != reports.len()
            || school_uses.iter().flatten().any(|&count| {
                u64::from(count) > steps
                    || (count > 0 && self.trails.rules != crate::room::Rules::Tactics)
            })
            || run.tick > steps
            || steps > MAX_TICK
            || !run
                .formation
                .participants()
                .eq(reports.iter().map(|(id, _)| *id))
            || reports.iter().any(|(_, r)| r.hero_hp > 0) != won
        {
            return Err(Error::StaleResult);
        }
        let formation = run.formation.clone();
        for (&(id, summary), &schools) in reports.iter().zip(school_uses) {
            summary
                .validate(summary.hero_hp > 0, steps)
                .map_err(Error::Invalid)?;
            let selection = self
                .loadouts
                .iter()
                .find(|set| set.owner() == id)
                .ok_or(Error::Invalid(BAD))?
                .selection();
            if !self
                .skills
                .credit_with_schools(
                    id,
                    point.attempt,
                    point.encounter,
                    summary.useful,
                    schools,
                    selection,
                )
                .map_err(Error::Invalid)?
            {
                return Err(Error::StaleResult);
            }
        }
        Ok(formation)
    }

    pub(super) fn award_team(
        &mut self,
        attempt: u64,
        reward: Reward,
        spec: ItemSpec,
    ) -> Result<IssuedItem, Error> {
        let mut roster = self.roster().map_err(Error::Invalid)?;
        let run = self
            .trails
            .company
            .runs
            .get_mut(&attempt)
            .ok_or(Error::StaleResult)?;
        let issued = company::award_once(
            &mut run.paid_cycle,
            1,
            &mut roster,
            &mut self.inventory,
            &mut self.treasury,
            &run.formation,
            reward,
            spec,
        )
        .map_err(Error::Invalid)?
        .ok_or(Error::StaleResult)?;
        if !run.formation.participants().any(|id| id == FOUNDER) {
            self.trails.company.away_xp = self
                .trails
                .company
                .away_xp
                .checked_add(u128::from(reward.experience))
                .ok_or(Error::Overflow)?;
        }
        self.progress = roster
            .hero(FOUNDER)
            .map_err(|_| Error::Invalid(BAD))?
            .progress;
        self.trails.company.companions = roster.heroes()[1..].to_vec();
        Ok(issued)
    }
}
