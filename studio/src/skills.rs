//! Герой выбирает до пяти приёмов и пассивных умений. Обычная атака всегда доступна.

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Secondary {
    Sweep,
    BraceHit,
    Cover,
    Sunder,
    Mend,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Passive {
    Momentum,
    Vigor,
    FormationGuard,
    Focus,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Branch {
    Assault,
    Defense,
    Warden,
    Breaker,
    Medic,
}

#[derive(Clone, Copy, Debug, Default, Eq, PartialEq)]
pub struct Selection {
    pub secondary: Option<Secondary>,
    pub passive: Option<Passive>,
    pub branch: Option<Branch>,
    /// Общие места. У прежних наборов порядок восстанавливается из первых двух полей.
    pub belt: Option<[u8; 5]>,
}

use super::{Loadouts, Preset};
use crate::{
    campaign::{ENCOUNTERS, State},
    ids::HeroId,
    treasury::Amount,
};
use std::collections::BTreeMap;

/// Избыточные зачёты возможны, только если в одном зале применялись
/// разные приёмы. Ни один из них сам по себе не может выйти за предел.
pub(crate) fn valid_combined(counts: [u64; 5], extra: u64, max: u128, reserve: u128) -> bool {
    let extra = u128::from(extra);
    let sum = counts.into_iter().map(u128::from).sum::<u128>();
    counts
        .into_iter()
        .map(u128::from)
        .all(|n| n <= max && n + extra <= sum)
        && extra <= 4 * max
        && sum <= max + extra + reserve
}
#[path = "skills/belt.rs"]
mod belt;
#[path = "skills/chapters.rs"]
mod chapters;
#[path = "skills/milestones.rs"]
pub mod milestones;
#[path = "skills/options.rs"]
mod options;
#[path = "skills/pairs.rs"]
mod pairs;
pub use pairs::{Pair, study_open};
#[path = "skills/focus.rs"]
pub mod focus;
#[path = "skills/specialties.rs"]
mod specialties;
pub use specialties::{Mode, Study};
#[path = "skills/support.rs"]
mod support;
pub use support::{Healing, Support};

#[derive(Clone, Copy, Debug, Default, Eq, PartialEq)]
pub struct Record {
    /// basic, power_strike, sweep, brace_hit. Источник уже исключил повторные
    /// контакты одного действия, даже если задеты несколько целей.
    pub mastery: [u64; 4],
    pub last: Option<(u64, u8)>,
}

#[derive(Clone, Debug, Default, Eq, PartialEq)]
pub struct Schools {
    /// Порядок в обеих парах — watch/cover, breach/sunder.
    pub nodes: [bool; 2],
    pub uses_by_hero: BTreeMap<HeroId, [u64; 2]>,
}

impl Schools {
    pub fn is_empty(&self) -> bool {
        self.nodes == [false; 2] && self.uses_by_hero.is_empty()
    }

    pub fn uses(&self, hero: HeroId) -> [u64; 2] {
        self.uses_by_hero.get(&hero).copied().unwrap_or_default()
    }
}

#[derive(Clone, Debug, Default, Eq, PartialEq)]
pub struct Book {
    /// Зачёты сверх трёх в одном зале за несколько разных поставленных приёмов.
    pub extra_mastery: BTreeMap<HeroId, u64>,
    /// Только победы глав с личным вкладом. Старые победы не расширяют лимит.
    pub chapter_battles: BTreeMap<HeroId, u64>,
    pub pair_study: bool,
    pub support: Support,
    pub studies: [bool; 3],
    pub schools: Schools,
    pub training: bool,
    pub guild_drill: bool,
    pub heroes: BTreeMap<HeroId, Record>,
}

const LEVEL: u64 = 5;
const REQUIRED: u64 = 12;
const STALE: &str = "Условия изменились. Откройте развитие снова.";

impl Selection {
    /// Устойчивый порядок полей профиля. Ноль означает свободную ячейку.
    pub fn ids(self) -> [u8; 3] {
        [
            self.secondary.map_or(0, |v| v as u8 + 1),
            self.passive.map_or(0, |v| v as u8 + 1),
            self.branch.map_or(0, |v| v as u8 + 1),
        ]
    }

    pub fn from_ids([active, passive, branch]: [u8; 3]) -> Result<Self, &'static str> {
        fn read<T: Copy>(id: u8, options: &[T]) -> Result<Option<T>, &'static str> {
            if id == 0 {
                return Ok(None);
            }
            options
                .get(usize::from(id - 1))
                .copied()
                .map(Some)
                .ok_or(STALE)
        }
        Ok(Self {
            belt: None,
            secondary: read(
                active,
                &[
                    Secondary::Sweep,
                    Secondary::BraceHit,
                    Secondary::Cover,
                    Secondary::Sunder,
                    Secondary::Mend,
                ],
            )?,
            passive: read(
                passive,
                &[
                    Passive::Momentum,
                    Passive::Vigor,
                    Passive::FormationGuard,
                    Passive::Focus,
                ],
            )?,
            branch: read(
                branch,
                &[
                    Branch::Assault,
                    Branch::Defense,
                    Branch::Warden,
                    Branch::Breaker,
                    Branch::Medic,
                ],
            )?,
        })
    }

    pub fn health_bonus(self) -> u32 {
        if self.has_passive(Passive::Vigor) {
            5
        } else {
            0
        }
    }

    /// Предпросмотр одной цели без ограничения остатком здоровья.
    /// Дополнительный урон по щиту не переходит в здоровье.
    pub fn single_damage(self, ordinary: u32) -> u32 {
        ordinary.saturating_add(if self.has_passive(Passive::Focus) {
            2
        } else {
            0
        })
    }

    pub fn sunder_preview(self, ordinary: u32, shield: u32) -> (u32, u32) {
        self.sunder_with_mode(ordinary, shield, None)
    }

    pub fn sunder_with_mode(self, ordinary: u32, shield: u32, mode: Option<Mode>) -> (u32, u32) {
        let finish = mode == Some(Mode::Finish);
        let cap = if self.branch == Some(Branch::Breaker) {
            10
        } else {
            6
        };
        let damage = self
            .single_damage(ordinary)
            .saturating_add(if finish && shield == 0 { 2 } else { 0 });
        let bonus = shield.min(cap - if finish { 2 } else { 0 });
        let absorbed = damage.min(shield - bonus);
        (bonus + absorbed, damage - absorbed)
    }

    /// Условная пара без щитов. Бонус к основной атаке учтён до деления.
    pub fn sweep_damage(self, stats: &crate::stats::Stats) -> (u32, u32) {
        let damage = stats
            .basic(2, false)
            .saturating_add(u32::from(self.has_passive(Passive::Momentum)));
        let second = if self.branch == Some(Branch::Assault) {
            damage
        } else {
            damage / 2
        };
        (damage, second)
    }
}

impl Book {
    /// Предлагаем только навыки, которые герой уже может поставить.
    /// Занятость отряда проверяется отдельно при подтверждении.
    pub fn available(&self, hero: HeroId, id: u8) -> bool {
        id != 0
            && Selection::default()
                .with_slots([id, 0, 0, 0, 0])
                .and_then(|choice| self.check(hero, 0, choice))
                .is_ok()
    }

    pub fn record(&self, hero: HeroId) -> Record {
        self.heroes.get(&hero).copied().unwrap_or_default()
    }

    /// Вызывать только в черновике подтверждённого зала, до общей записи.
    pub fn credit(
        &mut self,
        hero: HeroId,
        attempt: u64,
        encounter: u8,
        uses: [u32; 4],
        selection: Selection,
    ) -> Result<bool, &'static str> {
        self.credit_with_schools(hero, attempt, encounter, uses, [0; 2], selection)
    }

    pub fn credit_with_schools(
        &mut self,
        hero: HeroId,
        attempt: u64,
        encounter: u8,
        uses: [u32; 4],
        school_uses: [u32; 2],
        selection: Selection,
    ) -> Result<bool, &'static str> {
        self.credit_with_healing(
            hero,
            attempt,
            encounter,
            uses,
            school_uses,
            [0; 4],
            selection,
        )
    }

    #[allow(clippy::too_many_arguments)]
    pub fn credit_with_healing(
        &mut self,
        hero: HeroId,
        attempt: u64,
        encounter: u8,
        uses: [u32; 4],
        school_uses: [u32; 2],
        healing: [u32; 4],
        selection: Selection,
    ) -> Result<bool, &'static str> {
        self.credit_with_reserve(
            hero,
            attempt,
            encounter,
            uses,
            school_uses,
            healing,
            selection,
            None,
        )
    }

    #[allow(clippy::too_many_arguments)]
    pub fn credit_with_reserve(
        &mut self,
        hero: HeroId,
        attempt: u64,
        encounter: u8,
        uses: [u32; 4],
        school_uses: [u32; 2],
        healing: [u32; 4],
        selection: Selection,
        reserve: Option<Secondary>,
    ) -> Result<bool, &'static str> {
        if attempt == 0 || !(1..=ENCOUNTERS).contains(&encounter) {
            return Err(STALE);
        }
        if self
            .record(hero)
            .last
            .is_some_and(|last| last >= (attempt, encounter))
        {
            return Ok(false);
        }
        let record = self.credit_actions(hero, uses, school_uses, healing, selection, reserve)?;
        record.last = Some((attempt, encounter));
        Ok(true)
    }

    fn credit_actions(
        &mut self,
        hero: HeroId,
        uses: [u32; 4],
        school_uses: [u32; 2],
        healing: [u32; 4],
        selection: Selection,
        reserve: Option<Secondary>,
    ) -> Result<&mut Record, &'static str> {
        let mut record = self.record(hero);
        if !options::compatible(selection.secondary, reserve)
            || reserve.is_some_and(|skill| !selection.fits_reserve(skill))
            || uses[1] > 0 && !selection.slots().contains(&1)
        {
            return Err(STALE);
        }
        for (skill, n) in [(Secondary::Sweep, uses[2]), (Secondary::BraceHit, uses[3])] {
            if n > 0 && !selection.has_secondary(skill) && (reserve != Some(skill) || n > 1) {
                return Err(STALE);
            }
        }
        self.check(hero, u64::MAX, selection)?;
        if healing != [0; 4] && !self.support.infirmary
            || healing[0] > 0 && !selection.has_secondary(Secondary::Mend)
        {
            return Err(STALE);
        }
        let next_healing = self.support.healing(hero).credit(healing)?;
        for (total, count) in record.mastery.iter_mut().zip(uses) {
            *total = total
                .checked_add(u64::from(count.min(3)))
                .ok_or("Достигнут предел владения.")?;
        }
        let mut totals = self.schools.uses(hero);
        let actions = [Secondary::Cover, Secondary::Sunder];
        for (index, count) in school_uses.into_iter().enumerate() {
            if count != 0
                && (!self.schools.nodes[index] || !selection.has_secondary(actions[index]))
            {
                return Err(STALE);
            }
            totals[index] = totals[index]
                .checked_add(u64::from(count.min(3)))
                .ok_or("Достигнут предел владения.")?;
        }
        // Резерв по-прежнему даёт не более одного отдельного зачёта.
        // Сверх прежнего лимита учитываются только приёмы из пяти мест.
        let combined = [uses[2], uses[3], school_uses[0], school_uses[1], healing[3]]
            .into_iter()
            .enumerate()
            .filter(|(index, _)| selection.slots().contains(&(*index as u8 + 2)))
            .map(|(_, n)| u64::from(n.min(3)))
            .sum::<u64>();
        if combined > 3 {
            let previous = self.extra_mastery.get(&hero).copied().unwrap_or_default();
            self.extra_mastery
                .insert(hero, previous.checked_add(combined - 3).ok_or(STALE)?);
        }
        if totals != [0; 2] {
            self.schools.uses_by_hero.insert(hero, totals);
        }
        if next_healing != Healing::default() {
            self.support.by_hero.insert(hero, next_healing);
        }
        let target = self.heroes.entry(hero).or_default();
        *target = record;
        Ok(target)
    }

    pub fn branch_mastery(&self, hero: HeroId, branch: Branch) -> u64 {
        match branch {
            Branch::Assault => self.record(hero).mastery[2],
            Branch::Defense => self.record(hero).mastery[3],
            Branch::Warden => self.schools.uses(hero)[0],
            Branch::Breaker => self.schools.uses(hero)[1],
            Branch::Medic => self.support.healing(hero).mastery,
        }
    }

    fn check(&self, hero: HeroId, level: u64, selection: Selection) -> Result<(), &'static str> {
        if selection.with_slots(selection.slots())? != selection {
            return Err(STALE);
        }
        if !self.training && selection.ids() != [0; 3] {
            return Err("Сначала откройте тренировку.");
        }
        let [watch, breach] = self.schools.nodes;
        if !self.support.infirmary
            && (selection.has_secondary(Secondary::Mend) || selection.branch == Some(Branch::Medic))
        {
            return Err("Сначала откройте лазарет.");
        }
        if !watch
            && (selection.has_secondary(Secondary::Cover)
                || selection.has_passive(Passive::FormationGuard)
                || selection.branch == Some(Branch::Warden))
        {
            return Err("Сначала откройте школу Стража.");
        }
        if !breach
            && (selection.has_secondary(Secondary::Sunder)
                || selection.has_passive(Passive::Focus)
                || selection.branch == Some(Branch::Breaker))
        {
            return Err("Сначала откройте школу Пробойника.");
        }
        if let Some(branch) = selection.branch {
            if !self.guild_drill {
                return Err("Сначала откройте учения гильдии.");
            }
            if level < LEVEL {
                return Err("Нужен 5-й уровень героя.");
            }
            let mastery = self.branch_mastery(hero, branch);
            if mastery < REQUIRED {
                return Err("Нужно 12 очков владения соответствующим приёмом.");
            }
        }
        Ok(())
    }

    pub fn validate(&self, sets: &[Loadouts], level: u64) -> Result<(), &'static str> {
        self.validate_levels(sets, |_| Ok(level))
    }

    pub fn validate_roster(
        &self,
        sets: &[Loadouts],
        roster: &crate::roster::Roster,
    ) -> Result<(), &'static str> {
        self.validate_levels(sets, |id| {
            roster
                .hero(id)
                .map(|hero| hero.progress.level())
                .map_err(|_| STALE)
        })
    }

    fn validate_levels(
        &self,
        sets: &[Loadouts],
        level_for: impl Fn(HeroId) -> Result<u64, &'static str>,
    ) -> Result<(), &'static str> {
        if (self.guild_drill || !self.schools.is_empty()) && !self.training {
            return Err(STALE);
        }
        self.check_chapter_counts()?;
        if self
            .extra_mastery
            .iter()
            .any(|(hero, &n)| n == 0 || !self.heroes.contains_key(hero))
        {
            return Err(STALE);
        }
        self.support.validate(self)?;
        for node in [Study::Rescue, Study::Finish, Study::Joint] {
            if self.studies[node as usize] {
                node.requires(self)?;
            }
        }
        if self.schools.uses_by_hero.iter().any(|(hero, counts)| {
            !self.heroes.contains_key(hero)
                || *counts == [0; 2]
                || counts
                    .iter()
                    .zip(self.schools.nodes)
                    .any(|(&n, enabled)| n > 0 && !enabled)
        }) {
            return Err(STALE);
        }
        for (&hero, record) in &self.heroes {
            if !sets.iter().any(|entry| entry.owner() == hero)
                || !self.training && (record.mastery[2] > 0 || record.mastery[3] > 0)
            {
                return Err(STALE);
            }
            let battles = self.battle_limit(hero)?;
            let max = battles * 3;
            let reserve = if level_for(hero)? >= 2 {
                battles.min(u128::from(record.mastery[2].min(record.mastery[3])))
            } else {
                0
            };
            let [watch, breach] = self.schools.uses(hero);
            let counts = [
                record.mastery[2],
                record.mastery[3],
                watch,
                breach,
                self.support.healing(hero).mastery,
            ];
            let extra = self.extra_mastery.get(&hero).copied().unwrap_or_default();
            if record.mastery.iter().any(|&count| u128::from(count) > max)
                || !valid_combined(counts, extra, max, reserve)
            {
                return Err(STALE);
            }
        }
        for pair in sets {
            let level = level_for(pair.owner())?;
            if !self.pair_study && pair.pair_ids() != [0; 3] {
                return Err(STALE);
            }
            pair.validate_modes(self, level)?;
            self.check(pair.owner(), level, pair.selection())?;
            options::check_reaction(pair.selection(), pair.reaction())?;
            options::check_reserve(self.training, level, pair.selection(), pair.reserve())?;
            for preset in [Preset::First, Preset::Second] {
                let set = pair.get(preset);
                if set.slots.iter().all(Option::is_none) && set.selection != Selection::default() {
                    return Err(STALE);
                }
                self.check(pair.owner(), level, set.selection)?;
                options::check_reaction(set.selection, set.reaction)?;
                options::check_reserve(self.training, level, set.selection, set.reserve)?;
            }
        }
        Ok(())
    }
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Action {
    Belt([u8; 5]),
    Reserve(Option<Secondary>),
    Reaction(Option<Branch>),
    PairStudy,
    ChoosePair(Preset, Option<Pair>),
    Infirmary,
    Study(Study),
    Specialize(Preset, Option<Mode>),
    Training,
    GuildDrill,
    Watch,
    Breach,
    Secondary(Secondary),
    Passive(Passive),
    Branch(Branch),
}

#[derive(Clone, Debug, Eq, PartialEq)]
pub struct Plan {
    campaign: std::num::NonZeroU128,
    revision: u64,
    hero: HeroId,
    action: Action,
    before: Selection,
    reaction: Option<Branch>,
    reserve: Option<Secondary>,
    after: Selection,
    balance: Amount,
    level: u64,
    record: Record,
    nodes: [bool; 2],
    studies: [bool; 3],
    modes: [u8; 3],
    pair_study: bool,
    pair_ids: [u8; 3],
    parts: [Option<crate::inventory::Item>; 2],
    school_uses: [u64; 2],
    infirmary: bool,
    healing: Healing,
    training: bool,
    guild_drill: bool,
    cost: Amount,
    missing: Amount,
    selected: bool,
    busy_reason: Option<&'static str>,
    ready: bool,
    reason: Option<&'static str>,
}

impl Plan {
    pub fn new(
        state: &State,
        book: &Book,
        hero: HeroId,
        action: Action,
    ) -> Result<Self, &'static str> {
        let pair = state
            .loadouts
            .iter()
            .find(|pair| pair.owner() == hero)
            .ok_or("Герой недоступен.")?;
        let before = pair.selection();
        let mut after = before;
        let node = action.research();
        let status = node.map(|r| r.assess(state, book));
        let cost = status.map(|st| st.cost).unwrap_or_default();
        let mut full = None;
        let selected = match action {
            Action::Reserve(r) => pair.reserve() == r,
            Action::Reaction(r) => pair.reaction() == r,
            Action::ChoosePair(p, c) => pair.pair(p) == c,
            Action::Specialize(preset, mode) => pair.mode(preset) == mode,
            Action::Belt(slots) => {
                after = before.with_slots(slots)?;
                after == before
            }
            Action::Secondary(_) | Action::Passive(_) => {
                let id = match action {
                    Action::Secondary(value) => value as u8 + 2,
                    Action::Passive(value) => value as u8 + 7,
                    _ => unreachable!(),
                };
                match before.replace_first(id) {
                    Ok(next) => after = next,
                    Err(message) => full = Some(message),
                }
                full.is_none() && after == before
            }
            Action::Branch(value) => {
                after.branch = Some(value);
                after == before
            }
            _ => status.ok_or(STALE)?.selected,
        };
        let level = state
            .roster()?
            .hero(hero)
            .map_err(|_| STALE)?
            .progress
            .level();
        let balance = state.treasury.balance();
        let missing = status.map(|st| st.missing).unwrap_or_default();
        let busy_reason = state
            .locks()?
            .guard(&state.inventory, Some(hero), &[])
            .err();
        let prerequisite = if let Some(r) = node {
            r.blocked(book, state)
        } else if let Action::Reaction(r) = action {
            // До выбора ветви показываем также уровень, учения и личное владение.
            let expected = Selection {
                branch: r,
                ..before
            };
            book.check(hero, level, expected)
                .and_then(|_| options::check_reaction(before, r))
                .err()
        } else if let Action::Reserve(r) = action {
            options::check_reserve(book.training, level, before, r).err()
        } else if let Action::ChoosePair(p, Some(choice)) = action {
            if !study_open(state) {
                Some("Победите у воды или у мастерских.")
            } else {
                choice
                    .check(pair, p, &state.inventory, book)
                    .and_then(|ids| state.locks()?.guard(&state.inventory, Some(hero), &ids))
                    .err()
            }
        } else if let Action::Specialize(preset, Some(mode)) = action {
            let ids: Vec<_> = pair.get(preset).slots.into_iter().flatten().collect();
            state
                .locks()?
                .guard(&state.inventory, Some(hero), &ids)
                .and_then(|_| pair.allowed(book, level, &state.inventory, preset, mode))
                .err()
        } else {
            book.check(hero, level, after).err().or(full)
        };
        let reason = if selected {
            Some("Уже выбрано.")
        } else {
            busy_reason
                .or(prerequisite)
                .or((missing != Amount::default()).then_some("Недостаточно ресурсов."))
                .or_else(|| book.check(hero, level, after).err())
        };
        Ok(Self {
            campaign: state.campaign,
            revision: state.revision,
            hero,
            action,
            before,
            after,
            balance,
            level,
            record: book.record(hero),
            nodes: book.schools.nodes,
            studies: book.studies,
            modes: pair.specialization_ids(),
            pair_study: book.pair_study,
            pair_ids: pair.pair_ids(),
            reserve: pair.reserve(),
            reaction: pair.reaction(),
            parts: match action {
                Action::ChoosePair(p, choice) => choice
                    .or(pair.pair(p))
                    .map(|c| c.parts(pair, p, &state.inventory))
                    .unwrap_or_default(),
                _ => [None; 2],
            },
            school_uses: book.schools.uses(hero),
            infirmary: book.support.infirmary,
            healing: book.support.healing(hero),
            training: book.training,
            guild_drill: book.guild_drill,
            cost,
            missing,
            selected,
            ready: prerequisite.is_none(),
            busy_reason,
            reason,
        })
    }

    /// Смена героя на экране не должна переносить подтверждение на другой выбор.
    pub fn action_for(&self, hero: HeroId) -> Result<Action, &'static str> {
        if self.hero != hero {
            return Err(STALE);
        }
        Ok(self.action)
    }

    pub fn requires(&self) -> focus::Requires {
        self.action.requires()
    }
    pub fn busy_reason(&self) -> Option<&'static str> {
        self.busy_reason
    }
    pub fn ready(&self) -> bool {
        self.ready
    }
    pub fn funded(&self) -> bool {
        self.action.research().is_some()
            && self.ready
            && !self.selected
            && self.missing == Amount::default()
    }
    pub fn reason(&self) -> Option<&'static str> {
        self.reason
    }
    pub fn cost(&self) -> Amount {
        self.cost
    }
    pub fn missing(&self) -> Amount {
        self.missing
    }
    pub fn selected(&self) -> bool {
        self.selected
    }
    pub fn after(&self) -> Selection {
        self.after
    }

    pub fn confirm(&self, state: &mut State, book: &mut Book) -> Result<(), &'static str> {
        if &Self::new(state, book, self.hero, self.action)? != self {
            return Err(STALE);
        }
        if let Some(reason) = self.reason {
            return Err(reason);
        }
        let treasury = if self.cost == Amount::default() {
            state.treasury
        } else {
            state.treasury.pay(self.cost).map_err(|_| STALE)?
        };
        let sets = state
            .loadouts
            .iter_mut()
            .find(|pair| pair.owner() == self.hero)
            .ok_or(STALE)?;
        match self.action {
            Action::Reserve(r) => sets.reserve = r,
            Action::Reaction(r) => sets.reaction = r,
            Action::PairStudy => book.pair_study = true,
            Action::ChoosePair(p, c) => sets.set_pair(p, c),
            Action::Infirmary => book.support.infirmary = true,
            Action::Study(node) => book.studies[node as usize] = true,
            Action::Specialize(preset, mode) => sets.set_mode(preset, mode),
            Action::Training => book.training = true,
            Action::GuildDrill => book.guild_drill = true,
            Action::Watch => book.schools.nodes[0] = true,
            Action::Breach => book.schools.nodes[1] = true,
            _ => sets.set_selection(self.after),
        }
        state.treasury = treasury;
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{
        campaign::{EXPERIENCE, FOUNDER, Outcome},
        growth::PersonalProgress,
        treasury::Treasury,
    };
    use std::num::NonZeroU128;

    fn hero() -> State {
        let mut state = State::new(NonZeroU128::MIN, "test", "Г", "А").unwrap();
        state.last = Some(Outcome {
            attempt: 2,
            encounter: 1,
            steps: 90,
            reward: None,
            salvaged: false,
        });
        state.treasury = Treasury::from_validated(Amount { gold: 5, metal: 2 }, 1);
        state.progress = PersonalProgress::restore(EXPERIENCE, None).unwrap();
        state.trails.history = state.legacy_history().unwrap();
        state.trails.loss = crate::grants::CURRENT.latest(0, 0);
        state.sort_history = crate::sorting::History::new(2);
        state
    }

    fn trained() -> Book {
        Book {
            training: true,
            ..Default::default()
        }
    }

    fn sweep() -> Selection {
        Selection {
            secondary: Some(Secondary::Sweep),
            ..Default::default()
        }
    }

    #[test]
    fn первая_покупка_должна_взять_цену_один_раз() {
        let mut state = hero();
        let mut book = Book::default();
        let plan = Plan::new(&state, &book, FOUNDER, Action::Training).unwrap();
        assert_eq!(plan.cost(), Amount { gold: 5, metal: 2 });
        plan.confirm(&mut state, &mut book).unwrap();
        assert!(book.training);
        assert!(plan.confirm(&mut state, &mut book).is_err());
        assert_eq!(state.treasury.balance(), Amount::default());
    }

    #[test]
    fn после_заточки_должна_быть_видна_точная_нехватка() {
        let mut state = hero();
        state.treasury = state.treasury.pay(Amount { gold: 3, metal: 2 }).unwrap();
        let mut book = Book::default();
        let plan = Plan::new(&state, &book, FOUNDER, Action::Training).unwrap();
        assert_eq!(plan.missing(), Amount { gold: 3, metal: 2 });
        assert!(plan.confirm(&mut state, &mut book).is_err());
        assert!(!book.training);
    }

    #[test]
    fn повтор_зала_не_должен_увеличить_владение() {
        let mut book = trained();
        for _ in 0..2 {
            book.credit(FOUNDER, 1, 1, [5, 1, 7, 0], sweep()).unwrap();
        }
        assert_eq!(book.record(FOUNDER).mastery, [3, 1, 3, 0]);
    }

    #[test]
    fn зачёт_другого_героя_должен_храниться_отдельно() {
        let mut book = trained();
        let other = HeroId::new(2).unwrap();
        book.credit(FOUNDER, 1, 1, [2, 0, 1, 0], sweep()).unwrap();
        book.credit(other, 1, 1, [0, 1, 0, 0], Selection::default())
            .unwrap();
        assert_eq!(book.record(FOUNDER).mastery, [2, 0, 1, 0]);
        assert_eq!(book.record(other).mastery, [0, 1, 0, 0]);
    }

    #[test]
    fn зачёт_невыбранного_приёма_должен_быть_отклонён_целиком() {
        let mut book = trained();
        assert!(book.credit(FOUNDER, 1, 1, [1, 0, 1, 1], sweep()).is_err());
        assert!(book.heroes.is_empty());
    }

    #[test]
    fn учения_не_должны_заменять_владение_нужным_приёмом() {
        let mut state = hero();
        state.progress = PersonalProgress::restore(400, None).unwrap();
        let mut book = Book {
            guild_drill: true,
            ..trained()
        };
        for room in 1..=4 {
            book.credit(FOUNDER, room, 1, [0, 0, 3, 0], sweep())
                .unwrap();
        }
        let attack = Plan::new(&state, &book, FOUNDER, Action::Branch(Branch::Assault)).unwrap();
        assert_eq!(attack.reason(), None);
        let defense = Plan::new(&state, &book, FOUNDER, Action::Branch(Branch::Defense)).unwrap();
        assert!(defense.reason().is_some());
    }

    #[test]
    fn пассивное_умение_не_должно_сбрасывать_активный_приём() {
        let mut state = hero();
        let mut book = trained();
        state.loadouts[0].set_selection(sweep());
        let plan = Plan::new(&state, &book, FOUNDER, Action::Passive(Passive::Vigor)).unwrap();
        plan.confirm(&mut state, &mut book).unwrap();
        assert_eq!(
            state.loadouts[0].selection(),
            Selection {
                passive: Some(Passive::Vigor),
                ..sweep()
            }
        );
    }

    #[test]
    fn сохранение_и_смена_только_умений_должны_оставить_те_же_вещи() {
        use crate::loadouts::Plan as Outfit;
        let mut state = hero();
        let before = state.inventory.clone();
        state.loadouts[0].set_selection(sweep());
        Outfit::new(&state, FOUNDER, Preset::Second, Some("Группа"))
            .unwrap()
            .apply(&mut state)
            .unwrap();
        assert_eq!(state.loadouts[0].selection(), sweep());
        for preset in [Preset::First, Preset::Second] {
            assert!(
                Outfit::new(&state, FOUNDER, preset, None)
                    .unwrap()
                    .apply(&mut state)
                    .unwrap()
            );
        }
        assert_eq!(state.loadouts[0].selection(), sweep());
        assert_eq!(state.inventory, before);
    }

    #[test]
    fn расчёт_размаха_должен_учитывать_напор_до_деления() {
        use crate::{drops, stats::stats};
        let mut state = hero();
        let blade = state
            .inventory
            .issue(drops::for_win(std::num::NonZeroU64::MIN))
            .unwrap();
        state.inventory.equip(FOUNDER, blade.id).unwrap();
        let stats = stats(state.inventory.equipped(FOUNDER).unwrap(), &state.progress);
        let selection = Selection {
            passive: Some(Passive::Momentum),
            ..sweep()
        };
        assert_eq!(selection.sweep_damage(&stats), (12, 6));
    }

    #[test]
    fn пятый_уровень_должен_оставаться_условием_даже_при_достаточном_владении() {
        let state = hero();
        let mut book = Book {
            guild_drill: true,
            ..trained()
        };
        for attempt in 1..=4 {
            book.credit(FOUNDER, attempt, 1, [0, 0, 3, 0], sweep())
                .unwrap();
        }
        let plan = Plan::new(&state, &book, FOUNDER, Action::Branch(Branch::Assault)).unwrap();
        assert_eq!(plan.reason(), Some("Нужен 5-й уровень героя."));
    }

    #[test]
    fn покупка_учений_должна_требовать_открытую_тренировку() {
        let mut state = hero();
        state.treasury = Treasury::from_validated(Amount { gold: 60, metal: 6 }, 12);
        state.last.as_mut().unwrap().attempt = 13;
        state.trails.history = state.legacy_history().unwrap();
        state.sort_history = crate::sorting::History::new(13);
        state.progress = PersonalProgress::restore(EXPERIENCE * 12, None).unwrap();
        let plan = Plan::new(&state, &Book::default(), FOUNDER, Action::GuildDrill).unwrap();
        assert_eq!(plan.reason(), Some("Сначала откройте тренировку."));
    }

    #[test]
    fn поход_спутника_не_должен_закрывать_наборы_и_умения_свободного_основателя() {
        use crate::{campaign::Command, roster::company::Change};
        let state = hero();
        let other = HeroId::new(2).unwrap();
        let state = state
            .apply(state.revision, Command::Company(Change::Join(other)))
            .unwrap()
            .unwrap();
        let mut state = state
            .apply(
                state.revision,
                Command::SendParty(0, [Some(other), None, None, None, None]),
            )
            .unwrap()
            .unwrap();
        let mut book = trained();
        let plan = Plan::new(&state, &book, FOUNDER, Action::Secondary(Secondary::Sweep)).unwrap();
        plan.confirm(&mut state, &mut book).unwrap();
        let outfit =
            crate::loadouts::Plan::new(&state, FOUNDER, Preset::Second, Some("Группа")).unwrap();
        outfit.apply(&mut state).unwrap();
        assert_eq!(state.loadouts[0].get(Preset::Second).selection, sweep());
    }

    #[test]
    fn прежний_одиночный_поход_должен_сохранить_блокировку_основателя() {
        let mut state = hero();
        state.active = Some(crate::campaign::Checkpoint {
            attempt: 3,
            encounter: 1,
            completed_steps: 0,
        });
        state.trails.history = state.legacy_history().unwrap();
        let plan = Plan::new(
            &state,
            &trained(),
            FOUNDER,
            Action::Secondary(Secondary::Sweep),
        )
        .unwrap();
        assert!(plan.reason().is_some());
        assert!(
            crate::loadouts::Plan::new(&state, FOUNDER, Preset::Second, Some("Группа")).is_err()
        );
    }
}

#[cfg(test)]
mod personal_tests {
    use super::*;
    use crate::{
        campaign::{Command, FOUNDER},
        roster::company::Change,
        treasury::Treasury,
    };
    #[test]
    fn общая_тренировка_не_должна_повторно_списываться_для_другого_героя() {
        let other = HeroId::new(2).unwrap();
        let initial = State::new(std::num::NonZeroU128::MIN, "test", "Г", "А").unwrap();
        let mut state = initial
            .apply(initial.revision, Command::Company(Change::Join(other)))
            .unwrap()
            .unwrap();
        state.treasury = Treasury::from_validated(Amount { gold: 10, metal: 4 }, 1);
        let mut book = Book::default();
        Plan::new(&state, &book, other, Action::Training)
            .unwrap()
            .confirm(&mut state, &mut book)
            .unwrap();
        let repeat = Plan::new(&state, &book, FOUNDER, Action::Training).unwrap();
        assert!(repeat.selected());
        assert!(repeat.confirm(&mut state, &mut book).is_err());
        assert_eq!(state.treasury.balance(), Amount { gold: 5, metal: 2 });
    }
}

#[cfg(test)]
#[path = "skills/school_tests.rs"]
mod school_tests;
