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
    /// Версия удара зафиксирована на всё назначение, включая следующие залы.
    pub focused_power: bool,
    pub mission: Option<super::mission::Mission>,
    pub formation: Formation,
    pub item_ids: Vec<ItemId>,
    pub tick: u64,
    pub room: u8,
    pub route: u8,
    pub paid_cycle: u64,
}

/// Обычная попытка уже закрыта. Дополнительная встреча занимает только
/// участников и вещи, без второй строки в счётчике побед и попыток.
#[derive(Clone, Debug, Eq, PartialEq)]
pub struct Bonus {
    pub formation: Formation,
    pub item_ids: Vec<ItemId>,
    pub playback: crate::tempo::Playback,
    pub tick: u64,
    pub stamp: Vec<u8>,
}
/// Адаптер восстанавливает требование к резерву из прежней записи.
/// Для кампании внутренние поля заказа остаются непрозрачными.
#[derive(Clone, Debug, Eq, PartialEq)]
pub struct Contract {
    pub bytes: Vec<u8>,
    pub may_continue: bool,
}

#[derive(Default, Clone, Debug, Eq, PartialEq)]
pub struct Company {
    pub storage_hold: bool,
    pub samples: BTreeMap<u64, super::measure::Sample>,
    pub bonuses: BTreeMap<u64, Bonus>,
    // Версионные этапы принадлежат адаптеру. Кампания управляет сроком
    // хранения по номеру попытки и не зависит от устройства боевой арены.
    pub contracts: BTreeMap<u64, Contract>,
    pub focus: Option<crate::skills::focus::Research>,
    pub tracking: Option<Vec<u8>>,
    pub workshop: crate::forge::workshop::Workshop,
    pub preset: Option<company::preset::Plan>,
    pub retries: BTreeMap<u64, u64>,
    pub moments: BTreeMap<u64, Vec<u8>>,
    pub volleys: BTreeMap<u64, Vec<u8>>,
    pub decisions: BTreeMap<u64, Vec<u8>>,
    pub healing: BTreeMap<u64, Vec<[u64; 4]>>,
    pub shield_bonus: BTreeMap<u64, Vec<u32>>,
    pub reactions: BTreeMap<(u64, HeroId), crate::skills::Branch>,
    pub reserves: BTreeMap<(u64, HeroId), crate::skills::Secondary>,
    /// Явные места на старте вылазки. Хранятся до удаления её отчёта.
    pub belts: BTreeMap<(u64, HeroId), [u8; 5]>,
    pub pairs: BTreeMap<u64, Vec<super::pairs::Choice>>,
    pub pair_results: BTreeMap<(u64, HeroId), super::pairs::Effect>,
    pub specializations: BTreeMap<u64, Vec<(HeroId, crate::skills::Mode)>>,
    pub targets: BTreeMap<u64, crate::loadouts::target::Target>,
    pub series: super::series::Series,
    pub previous: Vec<super::runs::Archive>,
    pub serial: u64,
    pub others: BTreeMap<u64, super::runs::Context>,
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
        let locks = self
            .expedition_locks()?
            .with_guards(self.trails.lands.guards())?;
        self.add_farm_locks(locks)
    }

    fn add_farm_locks(&self, locks: Locks) -> Result<Locks, &'static str> {
        let farms = &self.trails.chapters.farms;
        if farms.is_empty() {
            return Ok(locks);
        }
        locks.with_farms(&self.roster()?, &self.inventory, farms)
    }

    fn expedition_locks(&self) -> Result<Locks, &'static str> {
        let roster = self.roster()?;
        let runs = &self.trails.company.runs;
        if self.active.is_some() && runs.is_empty() {
            if !self.trails.company.bonuses.is_empty() {
                return Err(BAD);
            }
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
            runs.values()
                .map(|r| (&r.formation, r.item_ids.as_slice()))
                .chain(
                    self.trails
                        .company
                        .bonuses
                        .values()
                        .map(|b| (&b.formation, b.item_ids.as_slice())),
                ),
        )
    }

    pub(super) fn validate_company(&self) -> Result<(), &'static str> {
        let roster = self.roster()?;
        if self
            .trails
            .company
            .focus
            .is_some_and(|r| r.selected(&self.skills))
        {
            return Err(BAD);
        }
        if !self.trails.company.workshop.unlocked() && self.inventory.items().any(|i| i.reforged())
        {
            return Err(BAD);
        }
        company::validate(&roster, &self.inventory, &self.loadouts)?;
        if self.loadouts.first().map(|s| s.owner()) != Some(FOUNDER)
            || self
                .trails
                .company
                .companions
                .iter()
                .any(|h| !company::accepts_saved(h.id, &h.name))
        {
            return Err(BAD);
        }
        if let Some(p) = &self.trails.company.preset {
            p.validate(self)?;
        }
        self.skills.validate_roster(&self.loadouts, &roster)?;
        self.trails.lands.validate(self)?;
        self.validate_runs(&roster)?;
        self.validate_mission()?;
        self.validate_pairs()?;
        self.validate_options()?;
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
        let solo = self.trails.company.runs.is_empty() && self.trails.company.bonuses.is_empty();
        let locks = if solo {
            if self.trails.chapters.farms.is_empty() {
                return Ok(());
            }
            self.add_farm_locks(Locks::default())?
        } else {
            self.locks()?
        };
        let guard = |hero, ids: &[ItemId]| locks.guard(&self.inventory, hero, ids);
        match command {
            Command::Finish { .. } | Command::Report { .. } if !solo => Err(BAD),
            Command::Equip(id) | Command::EquipAt(id, _) | Command::Unequip(id) => {
                guard(Some(FOUNDER), &[*id])
            }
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
    room::{MAX_TICK, Rules, Summary},
};

impl State {
    /// Срок возврата добычи зависит от отправки, а не от порядка финиша.
    pub fn latest_attempt(&self) -> u64 {
        let n = self.trails.company.series.manual;
        if n == 0 { self.sequence() } else { n }
    }
    pub fn sequence(&self) -> u64 {
        if self.trails.company.serial != 0 {
            return self.trails.company.serial;
        }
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
        let attempt = self.sequence().checked_add(1).ok_or(Error::Overflow)?;
        let roster = self.roster().map_err(Error::Invalid)?;
        let (formation, item_ids) = self
            .locks()
            .map_err(Error::Invalid)?
            .prepare(&roster, &self.inventory, slots)
            .map_err(Error::Invalid)?;
        self.trails.company.runs.insert(
            attempt,
            Run {
                focused_power: false,
                mission: None,
                formation,
                item_ids,
                tick: 0,
                route: self.trails.current,
                room: 1,
                paid_cycle: 0,
            },
        );
        self.freeze_options(attempt).map_err(Error::Invalid)
    }

    pub(super) fn modes(
        &self,
        formation: &Formation,
    ) -> Result<Vec<(HeroId, crate::skills::Mode)>, &'static str> {
        let mut result = Vec::new();
        for hero in formation.participants() {
            let sets = self
                .loadouts
                .iter()
                .find(|pair| pair.owner() == hero)
                .ok_or(BAD)?;
            if let Some(mode) = sets.effective(self)? {
                result.push((hero, mode));
            }
        }
        Ok(result)
    }

    pub fn support_run(&self, n: u64) -> bool {
        use crate::skills::{Branch, Secondary};
        self.trails.company.runs.get(&n).is_some_and(|r| {
            r.formation.participants().any(|id| {
                self.loadouts.iter().any(|pair| {
                    let s = pair.selection();
                    pair.owner() == id
                        && (s.has_secondary(Secondary::Mend) || s.branch == Some(Branch::Medic))
                })
            })
        })
    }

    fn validate_runs(&self, roster: &Roster) -> Result<(), &'static str> {
        let company = &self.trails.company;
        self.validate_parallel()?;
        self.validate_archive()?;
        self.validate_series()?;
        for (&n, b) in &company.bonuses {
            if !company.contracts.contains_key(&n)
                || b.tick > MAX_TICK
                || company.runs.contains_key(&n)
                || self.revision == u64::MAX
            {
                return Err(BAD);
            }
        }
        for &n in company.runs.keys() {
            if self.support_run(n) && self.context(n).ok_or(BAD)?.rules != Rules::Tactics {
                return Err(BAD);
            }
        }
        for (&n, values) in &company.healing {
            let team = if let Some(run) = company.runs.get(&n) {
                if !self.support_run(n) {
                    return Err(BAD);
                }
                &run.formation
            } else if self.last.is_some_and(|e| e.attempt == n) {
                &company.last_team.as_ref().ok_or(BAD)?.0
            } else {
                &company
                    .previous
                    .iter()
                    .find(|r| r.end.attempt == n)
                    .ok_or(BAD)?
                    .team
                    .0
            };
            let sum = |i: usize| values.iter().map(|h| u128::from(h[i])).sum::<u128>();
            if values.len() != team.participants().count() || sum(0) == 0 || sum(0) != sum(1) {
                return Err(BAD);
            }
            for (hero, &h) in team.participants().zip(values) {
                if !crate::skills::Healing::from_counts(h).valid()
                    || h[2] > 3 * MAX_TICK
                    || h[3] > 9
                    || h.into_iter()
                        .zip(self.skills.support.healing(hero).counts())
                        .any(|(x, total)| x > total)
                {
                    return Err(BAD);
                }
            }
        }
        for (&n, values) in &company.shield_bonus {
            let size = if let Some(run) = company.runs.get(&n) {
                run.formation.participants().count()
            } else if self.last.is_some_and(|e| e.attempt == n) {
                company.last_team.as_ref().ok_or(BAD)?.1.len()
            } else {
                company
                    .previous
                    .iter()
                    .find(|r| r.end.attempt == n)
                    .ok_or(BAD)?
                    .team
                    .1
                    .len()
            };
            if values.len() != size || values.iter().all(|v| *v == 0) {
                return Err(BAD);
            }
        }
        for (&id, choices) in &company.specializations {
            let run = company.runs.get(&id).ok_or(BAD)?;
            if self.context(id).ok_or(BAD)?.rules != Rules::Tactics
                || choices.is_empty()
                || self.modes(&run.formation)? != *choices
            {
                return Err(BAD);
            }
        }
        for (&n, t) in &company.targets {
            let d = self.target_departure(n).ok_or(BAD)?;
            let end = self.last.filter(|end| end.attempt == n).or_else(|| {
                company
                    .previous
                    .iter()
                    .find(|r| r.end.attempt == n)
                    .map(|r| r.end)
            });
            if let Some(order) = company.series.orders.get(&n) {
                if (order.income.snapshot().targets > 0) != t.found.is_some()
                    || t.stop && t.found.is_some() && company.runs.contains_key(&n)
                {
                    return Err(BAD);
                }
            } else if end
                .and_then(|e| e.reward)
                .filter(|i| i.spec == t.spec)
                .map(|i| i.id)
                != t.found
            {
                return Err(BAD);
            }
            if d.key != t.key
                || d.goal != Some(t.spec)
                || !self.loadouts.iter().any(|sets| sets.owner() == t.hero)
                || [t.previous, t.found]
                    .into_iter()
                    .flatten()
                    .any(|id| id > self.inventory.last_item_id())
                || t.found.is_some_and(|id| {
                    Some(id) == t.previous
                        || self.inventory.item(id).is_some_and(|item| {
                            item.issued().spec != t.spec
                                || item.issued().source != crate::inventory::Source::Route
                        })
                })
            {
                return Err(BAD);
            }
        }
        if matches!(
            self.trails.rules,
            Rules::Party | Rules::Scenario | Rules::Tactics
        ) {
            let point = self.active.ok_or(BAD)?;
            let run = self.run().ok_or(BAD)?;
            if run.room != point.encounter
                || run.route != self.trails.current
                || run.paid_cycle
                    != company
                        .series
                        .orders
                        .get(&point.attempt)
                        .map_or(0, |o| o.income.cycles())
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
            for (hero, &counts) in formation.participants().zip(&company.school_uses) {
                self.validate_school_uses(hero, counts, last.steps)?;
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

    pub(super) fn validate_school_uses(
        &self,
        hero: HeroId,
        counts: [u32; 2],
        steps: u64,
    ) -> Result<(), &'static str> {
        for (n, total) in counts.into_iter().zip(self.skills.schools.uses(hero)) {
            if u64::from(n) > steps || u64::from(n.min(3)) > total {
                return Err(BAD);
            }
        }
        Ok(())
    }

    #[allow(clippy::too_many_arguments)]
    pub(super) fn credit_team(
        &mut self,
        point: super::Checkpoint,
        won: bool,
        steps: u64,
        reports: &[(HeroId, Summary)],
        school_uses: &[[u32; 2]],
        healing: &[[u32; 4]],
    ) -> Result<Formation, Error> {
        let run = self.run().ok_or(Error::StaleResult)?;
        if self.active != Some(point)
            || healing.len() != reports.len()
            || healing.iter().map(|h| u64::from(h[0])).sum::<u64>()
                != healing.iter().map(|h| u64::from(h[1])).sum::<u64>()
            || healing.iter().any(|h| {
                u64::from(h[2]) > steps || (*h != [0; 4] && self.trails.rules != Rules::Tactics)
            })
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
        for ((&(id, summary), &schools), &heal) in reports.iter().zip(school_uses).zip(healing) {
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
                .credit_with_reserve(
                    id,
                    point.attempt,
                    point.encounter,
                    summary.useful,
                    schools,
                    heal,
                    selection,
                    self.trails
                        .company
                        .reserves
                        .get(&(point.attempt, id))
                        .copied(),
                )
                .map_err(Error::Invalid)?
            {
                return Err(Error::StaleResult);
            }
        }
        if healing.iter().any(|h| *h != [0; 4]) {
            let totals = self
                .trails
                .company
                .healing
                .entry(point.attempt)
                .or_insert_with(|| vec![[0; 4]; reports.len()]);
            for (total, &row) in totals.iter_mut().zip(healing) {
                for (value, delta) in total.iter_mut().zip(row) {
                    *value = value
                        .checked_add(u64::from(delta))
                        .ok_or(Error::Invalid(BAD))?;
                }
            }
        }
        Ok(formation)
    }
}
