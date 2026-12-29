//! Один переход кампании R02 под одну запись. Активная точка остаётся после
//! выхода домой. Право на команды из дома и подлинность результата встречи
//! проверяет сеанс. Интерфейс не может задавать награду или стоимость.
pub mod company;
pub mod measure;
pub mod mission;
mod options;
pub mod pairs;
pub mod recall;
pub mod runs;
pub mod series;
use crate::{
    drops,
    forge::{self, Change, ForgeError, Preview},
    grants::{BASIC, CURRENT, Catalogue, Grant, History, Key},
    growth::{ChoiceChange, ChoiceContext, GrowthError, PersonalChoice, PersonalProgress},
    ids::{HeroId, ItemId},
    inventory::{
        Inventory, InventoryError, IssuedItem, Item, ItemSpec, Location, Outfit, Slot, Source,
    },
    loadouts::{self, Loadouts},
    tempo::{Defaults, Playback},
    trails::{Reward, Trails},
    treasury::{Treasury, TreasuryError},
};
use std::num::NonZeroU128;
pub const ENCOUNTERS: u8 = 3;
pub const GOLD: u64 = 5;
pub const EXPERIENCE: u64 = 25;

pub const FOUNDER: HeroId = HeroId::FIRST;

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct Checkpoint {
    pub attempt: u64,
    pub encounter: u8,
    pub completed_steps: u64,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct Outcome {
    pub attempt: u64,
    pub encounter: u8,
    pub steps: u64,
    pub reward: Option<IssuedItem>,
    pub salvaged: bool,
}

#[derive(Clone, Debug, Eq, PartialEq)]
pub struct State {
    pub campaign: NonZeroU128,
    pub story: String,
    pub guild: String,
    pub founder: String,
    pub revision: u64,
    pub treasury: Treasury,
    pub progress: PersonalProgress,
    pub inventory: Inventory,
    pub skills: crate::skills::Book,
    pub circle: crate::circle::Circle,
    pub sort_rules: crate::sorting::Rules,
    pub sort_history: crate::sorting::History,
    pub loadouts: Vec<Loadouts>,
    pub active: Option<Checkpoint>,
    pub last: Option<Outcome>,
    pub journal: Option<crate::bestiary::Snapshot>,
    pub trails: Trails,
}

#[derive(Clone, Debug, Eq, PartialEq)]
pub enum Command {
    RenameFounder(String),
    Company(crate::roster::company::Change),
    Equip(ItemId),
    EquipAt(ItemId, Slot),
    Outfit(Vec<(HeroId, Box<Outfit>)>),
    Unequip(ItemId),
    Pin(ItemId, bool),
    Choose(PersonalChoice),
    Forge(Box<Preview>),
    Salvage(Box<crate::salvage::Review>),
    Loadout(Box<loadouts::Plan>),
    Sorting(Box<crate::sorting::automatic::Change>),
    Skill(Box<crate::skills::Plan>),
    Circle(crate::circle::Change),
    Report {
        point: Checkpoint,
        won: bool,
        steps: u64,
        summary: crate::room::Summary,
    },
    SetDefaults(Defaults),
    SetPlayback(Playback),
    SaveRoom {
        point: Checkpoint,
        tick: u64,
        playback: Playback,
    },
    Begin,
    Depart(u8),
    SendParty(u8, crate::formation::Slots),
    Dispatch(mission::Mission, crate::formation::Slots),
    TeamReport {
        school_uses: Vec<[u32; 2]>,
        healing: Vec<[u32; 4]>,
        threats: Vec<crate::room::ThreatReport>,
        point: Checkpoint,
        won: bool,
        steps: u64,
        reports: Vec<(HeroId, crate::room::Summary)>,
    },
    Finish {
        point: Checkpoint,
        won: bool,
        steps: u64,
    },
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Error {
    Invalid(&'static str),
    StaleRevision,
    StaleResult,
    EmptyBattle,
    Overflow,
    Inventory(InventoryError),
    Forge(ForgeError),
    Funds(TreasuryError),
    Growth(GrowthError),
}

impl Checkpoint {
    fn valid(self, closed: u64) -> bool {
        closed.checked_add(1) == Some(self.attempt) && self.remaining_writes().is_some()
    }

    /// На каждую встречу до конца маршрута нужны хотя бы шаг и одна запись.
    /// Перенос в отряд не объединяет эти записи в единственный итог.
    pub(crate) fn remaining_writes(self) -> Option<u64> {
        if !(1..=ENCOUNTERS).contains(&self.encounter) {
            return None;
        }
        let completed = u64::from(self.encounter - 1);
        let remaining = u64::from(ENCOUNTERS) - completed;
        if self.completed_steps < completed || (completed == 0 && self.completed_steps != 0) {
            return None;
        }
        self.completed_steps.checked_add(remaining)?;
        Some(remaining)
    }
}

impl State {
    pub fn new(
        campaign: NonZeroU128,
        story: &str,
        guild: &str,
        founder: &str,
    ) -> Result<Self, Error> {
        let inventory = Inventory::new(FOUNDER);
        let state = Self {
            campaign,
            story: story.into(),
            guild: guild.trim().into(),
            founder: founder.trim().into(),
            revision: 1,
            treasury: Treasury::default(),
            progress: PersonalProgress::default(),
            skills: Default::default(),
            circle: Default::default(),
            sort_rules: Default::default(),
            sort_history: Default::default(),
            loadouts: vec![
                Loadouts::migrate(FOUNDER, &inventory)
                    .map_err(|_| Error::Invalid("Нет снаряжения основателя."))?,
            ],
            inventory,
            active: None,
            last: None,
            journal: None,
            trails: Trails::default(),
        };
        state.validate().map_err(Error::Invalid)?;
        Ok(state)
    }

    /// Проверка при декодировании и перед записью. Прежняя награда хранит вид
    /// выданной вещи до заточки. Не сверяем её с обновляемой таблицей добычи.
    pub fn validate(&self) -> Result<(), &'static str> {
        self.validate_in(CURRENT)
    }

    pub fn legacy_history(&self) -> Result<History, &'static str> {
        let total = self.treasury.wins();
        History::legacy(
            [total, 0, 0],
            self.trails.current,
            self.trails.last,
            self.last,
            self.active.is_some(),
            total,
        )
        .ok_or("Неизвестный маршрут")
    }

    pub fn validate_in(&self, catalogue: Catalogue<'_>) -> Result<(), &'static str> {
        if self.journal.as_ref().is_some_and(|journal| {
            journal.campaign != self.campaign
                || journal
                    .rows
                    .iter()
                    .any(|entry| entry.campaign != self.campaign)
        }) {
            return Err("Наблюдения относятся к другой кампании");
        }
        if self.revision == 0
            || self.story.is_empty()
            || self.story.len() > 128
            || !self
                .story
                .bytes()
                .all(|c| c.is_ascii_lowercase() || c.is_ascii_digit() || matches!(c, b'-' | b'_'))
        {
            return Err("Некорректная версия или ключ кампании");
        }
        for name in [&self.guild, &self.founder] {
            if name.trim() != name
                || name.is_empty()
                || name.len() > 1024
                || name.chars().any(char::is_control)
            {
                return Err("Некорректное имя");
            }
        }
        self.circle.validate(self.treasury.wins())?;
        self.check_circle_receipts()?;
        self.validate_company()?;
        crate::collections::validate(self)?;
        if let Some(resume) = &self.trails.resume {
            resume.validate(self)?;
            if resume
                .gear
                .items()
                .any(|i| i.part().is_some() && self.inventory.item(i.id()).is_none())
            {
                return Err("В снаряжении для продолжения боя отсутствует часть комплекта.");
            }
        }
        if self.active.is_none() && self.trails.rules != crate::room::Rules::Classic {
            return Err("Нет активной попытки для выбранных правил.");
        }

        let serial = self.sequence();
        for (&hero, record) in &self.skills.heroes {
            if let Some((id, room)) = record.last {
                if id > serial
                    || self
                        .last
                        .is_some_and(|e| id == e.attempt && room > e.encounter)
                    || self.context(id).is_some_and(|ctx| {
                        room >= ctx.point.encounter
                            || self
                                .trails
                                .company
                                .runs
                                .get(&id)
                                .is_some_and(|r| !r.formation.participants().any(|h| h == hero))
                    })
                {
                    return Err("Владение относится к незавершённой встрече.");
                }
            }
        }
        let closed = if self.trails.company.serial == 0 {
            self.last.map_or(0, |e| e.attempt)
        } else {
            serial
                .checked_sub(self.run_ids().len() as u64)
                .ok_or(company::BAD)?
        };
        let wins = self.treasury.wins();
        let (earned, required) = self
            .trails
            .validate(catalogue, wins, self.last, self.active.is_some())
            .ok_or("Неверная история маршрутов")?;
        let (road_gold, road_xp) = self.trails.chapters.income(self, required)?;
        let earned = (earned + road_gold + self.trails.lands.order_gold())
            .checked_sub(self.trails.chapters.cost())
            .ok_or(crate::chapters::INVALID)?;
        let away = self.trails.company.away_xp;
        if wins > closed
            || away > required
            || u128::from(self.progress.total_experience()) < required - away + road_xp
            || u128::from(self.treasury.balance().gold) > earned
            || (wins == 0 && self.treasury.balance().metal != 0)
        {
            return Err("История побед не соответствует развитию или казне");
        }
        if self.trails.company.serial == 0 && self.active.is_some_and(|point| !point.valid(closed))
        {
            return Err("Невозможно продолжить с этой точки");
        }
        if let Some(summary) = self.trails.last_battle {
            let end = self.last.ok_or("Нет итога для отчёта.")?;
            summary.validate(end.reward.is_some(), end.steps)?;
        }
        if let Some(last) = self.last {
            if closed == 0
                || !(1..=ENCOUNTERS).contains(&last.encounter)
                || last.steps < u64::from(last.encounter)
            {
                return Err("Некорректный итог похода");
            }
            if let Some(reward) = last.reward {
                if last.encounter != ENCOUNTERS
                    || wins == 0
                    || reward.source != Source::Route
                    || Item::restore(reward, 0, false).is_err()
                    || reward.id > self.inventory.last_item_id()
                {
                    return Err("Некорректная награда");
                }
                let actual = self.inventory.item(reward.id).map(Item::issued);
                if actual != (!last.salvaged).then_some(reward) {
                    return Err("Награда не соответствует имуществу");
                }
            } else if last.salvaged || wins >= closed {
                return Err("Поражение не может быть победой");
            }
        }
        Ok(())
    }

    pub fn playback(&self) -> Option<Playback> {
        self.active?;
        Some(self.trails.playback.unwrap_or(Playback {
            speed: crate::tempo::Speed::Normal,
            paused: false,
        }))
    }

    /// None означает отсутствие изменений. Продолжение и повтор уже сделанного
    /// выбора не создают новую ревизию. Исходная версия остаётся у вызывающего
    /// до подтверждения записи, включая случаи отказа при последнем начислении.
    pub fn apply(&self, revision: u64, command: Command) -> Result<Option<Self>, Error> {
        self.apply_in(revision, command, CURRENT)
    }

    pub fn apply_in(
        &self,
        revision: u64,
        command: Command,
        catalogue: Catalogue<'_>,
    ) -> Result<Option<Self>, Error> {
        self.apply_with_cycle(revision, command, catalogue, |s, _| {
            if s.active
                .is_some_and(|p| s.trails.company.contracts.contains_key(&p.attempt))
            {
                return Err("Нет подтверждения заказа.");
            }
            Ok(())
        })
    }

    /// Обработчик видит оплаченную попытку до удаления состава и разбора.
    /// При отказе весь черновик, включая обычную награду, отбрасывается.
    pub fn apply_with_cycle(
        &self,
        revision: u64,
        command: Command,
        catalogue: Catalogue<'_>,
        settle: impl FnOnce(
            &mut Self,
            &crate::roster::company::payout::Cycle,
        ) -> Result<(), &'static str>,
    ) -> Result<Option<Self>, Error> {
        let Some(mut next) = self.transition(revision, command, catalogue, settle)? else {
            return Ok(None);
        };
        next.finalize_in(catalogue)?;
        Ok(Some(next))
    }

    /// Применяет только часть общей границы, не назначая номер записи.
    /// На диске допустим лишь результат finish_batch.
    pub fn stage_room(
        &self,
        command: Command,
        settle: impl FnOnce(
            &mut Self,
            &crate::roster::company::payout::Cycle,
        ) -> Result<(), &'static str>,
    ) -> Result<Option<Self>, Error> {
        if !matches!(
            command,
            Command::Report { .. }
                | Command::TeamReport { .. }
                | Command::SaveRoom { .. }
                | Command::Dispatch(..)
        ) {
            return Err(Error::StaleResult);
        }
        let draft = self.transition(self.revision, command, CURRENT, settle)?;
        if let Some(ref state) = draft {
            state.validate().map_err(Error::Invalid)?;
        }
        Ok(draft)
    }

    fn transition(
        &self,
        revision: u64,
        command: Command,
        catalogue: Catalogue<'_>,
        settle: impl FnOnce(
            &mut Self,
            &crate::roster::company::payout::Cycle,
        ) -> Result<(), &'static str>,
    ) -> Result<Option<Self>, Error> {
        if revision != self.revision {
            return Err(Error::StaleRevision);
        }
        self.validate_in(catalogue).map_err(Error::Invalid)?;
        self.guard_company(&command).map_err(Error::Invalid)?;
        let mut next = self.clone();
        if let Command::Dispatch(mission, slots) = &command {
            next.prepare_mission(mission, *slots)?;
            let id = self.sequence().checked_add(1).ok_or(Error::Overflow)?;
            next.trails
                .company
                .runs
                .get_mut(&id)
                .ok_or(Error::StaleResult)?
                .focused_power = true;
            next.preview_victory(catalogue)?;
        } else if matches!(
            command,
            Command::Begin | Command::Depart(_) | Command::SendParty(..)
        ) {
            if let Command::Depart(route) | Command::SendParty(route, _) = &command {
                if *route > 2 || !self.trails.unlocked(*route, BASIC) {
                    return Err(Error::Invalid("Этот маршрут пока недоступен."));
                }
                if self.active.is_some() && self.trails.current != *route {
                    return Err(Error::Invalid("Сначала завершите начатую вылазку."));
                }
                next.trails.current = *route;
            }
            // До записи первой точки проверяем возможность закончить вылазку.
            if self.active.is_none() {
                next.trails.history.started = Some(
                    catalogue
                        .latest(next.trails.current, BASIC)
                        .ok_or(Error::Invalid("Нет таблицы наград"))?,
                );
            }
            if let Command::SendParty(_, slots) = &command {
                next.prepare_party(*slots)?;
            }
            next.preview_victory(catalogue)?;
            if self.active.is_some() {
                self.check_remaining_writes()?;
                return Ok(None);
            }
        }
        match command {
            Command::RenameFounder(name) => {
                let name = name.trim();
                if name == self.founder {
                    return Ok(None);
                }
                // Имя проверяется как при создании. Назначения и цели не пересчитываем.
                next.founder = name.to_owned();
                next.refresh_circle();
                return Ok(Some(next));
            }
            Command::Company(change) => {
                next.change_company(change)?;
                // Стартовое оружие новичка не должно занять последний номер награды.
                if next.active.is_some() {
                    next.preview_victory(catalogue)?;
                }
            }
            Command::SetDefaults(defaults) => {
                if self.trails.defaults == defaults {
                    return Ok(None);
                }
                // Зафиксировать темп старого похода до изменения списков.
                next.trails.playback = self.playback();
                next.trails.defaults = defaults;
            }
            Command::SaveRoom {
                point,
                tick,
                playback,
            } => {
                if !next.save_room(point, tick, playback)? {
                    return Ok(None);
                }
            }
            Command::SetPlayback(playback) => {
                if self.playback().ok_or(Error::StaleResult)? == playback {
                    return Ok(None);
                }
                next.trails.playback = Some(playback);
            }
            Command::Equip(id) => next
                .inventory
                .equip(FOUNDER, id)
                .map_err(Error::Inventory)?,
            Command::EquipAt(id, slot) => next
                .inventory
                .equip_at(FOUNDER, id, slot)
                .map_err(Error::Inventory)?,
            Command::Outfit(rows) => {
                let locks = self.locks().map_err(Error::Invalid)?;
                let mut changed = false;
                let mut heroes = std::collections::BTreeSet::new();
                for (hero, slots) in rows {
                    if !heroes.insert(hero) {
                        return Err(Error::Inventory(InventoryError::DuplicateHero));
                    }
                    let ids: Vec<_> = slots.iter().flatten().copied().collect();
                    locks
                        .guard(&self.inventory, Some(hero), &ids)
                        .map_err(Error::Invalid)?;
                    // Другая строка не может снять вещь с владельца и тут же передать.
                    if ids.iter().any(|&id| {
                        matches!(self.inventory.location(id),
                        Some(Location::Equipped(owner, _)) if owner != hero)
                    }) {
                        return Err(Error::Inventory(InventoryError::NotInStorage));
                    }
                    changed |= next
                        .inventory
                        .outfit(hero, *slots)
                        .map_err(Error::Inventory)?;
                }
                if !changed {
                    return Ok(None);
                }
            }
            Command::Unequip(id) => next
                .inventory
                .unequip(FOUNDER, id)
                .map_err(Error::Inventory)?,
            Command::Pin(id, pinned) => next
                .inventory
                .set_pinned(id, pinned)
                .map_err(Error::Inventory)?,
            Command::Choose(choice) => {
                let context = if self.active.is_some() {
                    ChoiceContext::HomeAfterEsc
                } else {
                    ChoiceContext::Home
                };
                if next
                    .progress
                    .choose(context, choice)
                    .map_err(Error::Growth)?
                    == ChoiceChange::Unchanged
                {
                    return Ok(None);
                }
            }
            Command::Salvage(review) => review.apply(&mut next).map_err(Error::Forge)?,
            Command::Skill(plan) => plan.apply(&mut next).map_err(Error::Invalid)?,
            Command::Circle(change) => {
                crate::circle::apply(&mut next, change).map_err(Error::Invalid)?
            }
            Command::TeamReport {
                school_uses,
                healing,
                threats,
                point,
                won,
                steps,
                reports,
            } => {
                let formation =
                    next.credit_team(point, won, steps, &reports, &school_uses, &healing)?;
                let expected = if self.trails.rules == crate::room::Rules::Tactics {
                    reports.len()
                } else {
                    0
                };
                if threats.len() != expected {
                    return Err(Error::StaleResult);
                }
                for (evidence, (_, summary)) in threats.iter().zip(&reports) {
                    evidence.validate(summary, steps).map_err(Error::Invalid)?;
                }
                next.finish(point, won, steps, catalogue, Some(&reports), settle)?;
                if next.active.is_none() {
                    next.trails.company.threats = threats;
                    if school_uses.iter().any(|row| *row != [0; 2]) {
                        next.trails.company.school_uses = school_uses;
                    }
                    next.trails.company.last_team =
                        Some((formation, reports.into_iter().map(|(_, r)| r).collect()));
                    if let Some(&id) = next.trails.company.others.keys().next() {
                        next.focus_run(id)?;
                    }
                }
            }
            Command::Report {
                point,
                won,
                steps,
                summary,
            } => {
                if next.active != Some(point) {
                    return Err(Error::StaleResult);
                }
                summary.validate(won, steps).map_err(Error::Invalid)?;
                let selection = next.loadouts[0].selection();
                if !next
                    .skills
                    .credit(
                        FOUNDER,
                        point.attempt,
                        point.encounter,
                        summary.useful,
                        selection,
                    )
                    .map_err(Error::Invalid)?
                {
                    return Err(Error::StaleResult);
                }
                next.finish(point, won, steps, catalogue, None, settle)?;
                if next.active.is_none() {
                    next.trails.last_battle = Some(summary);
                }
            }
            Command::Sorting(change) => {
                if !change.apply(&mut next).map_err(Error::Invalid)? {
                    return Ok(None);
                }
            }
            Command::Loadout(plan) => {
                if !plan.apply(&mut next).map_err(Error::Invalid)? {
                    return Ok(None);
                }
            }
            Command::Forge(preview) => {
                if matches!(preview.change(), Change::Salvage { .. }) {
                    loadouts::check_salvage(&next.loadouts, preview.item().id())
                        .map_err(Error::Invalid)?;
                }
                forge::confirm(&mut next.inventory, &mut next.treasury, revision, &preview)
                    .map_err(Error::Forge)?;
                if matches!(preview.change(), Change::Salvage { .. })
                    && let Some(last) = &mut next.last
                    && last.reward == Some(preview.item().issued())
                {
                    last.salvaged = true;
                }
            }
            Command::Begin
            | Command::Depart(_)
            | Command::SendParty(..)
            | Command::Dispatch(..) => {
                let attempt = self.sequence().checked_add(1).ok_or(Error::Overflow)?;
                next.trails.rules = if matches!(command, Command::Dispatch(..)) {
                    crate::room::Rules::Tactics
                } else if next.trails.company.runs.contains_key(&attempt) {
                    crate::room::Rules::Party
                } else {
                    crate::room::Rules::Build
                };
                if next.trails.company.serial != 0 || matches!(command, Command::Dispatch(..)) {
                    next.trails.company.serial = attempt;
                }
                if next.trails.company.series.manual != 0 {
                    next.trails.company.series.manual = attempt;
                }
                next.sort_history = crate::sorting::History::new(attempt);
                next.active = Some(Checkpoint {
                    attempt,
                    encounter: 1,
                    completed_steps: 0,
                });
                let key = next.trails.history.started.ok_or(Error::StaleResult)?;
                let wins = next
                    .trails
                    .completed(key.route, key.difficulty)
                    .ok_or(Error::Overflow)?;
                next.trails.playback = Some(next.trails.defaults.watched(wins > 0));
            }
            Command::Finish { point, won, steps } => {
                next.finish(point, won, steps, catalogue, None, settle)?
            }
        }
        if next
            .trails
            .company
            .focus
            .is_some_and(|r| r.selected(&next.skills))
        {
            next.trails.company.focus = None;
            next.trails.company.tracking = None;
        }
        next.stop_funded();
        next.refresh_circle();
        Ok(Some(next))
    }

    fn finalize_in(&mut self, catalogue: Catalogue<'_>) -> Result<(), Error> {
        let number = self.revision.checked_add(1).ok_or(Error::Overflow)?;
        self.check_remaining_at(number)?;
        // Проверка истории и числа действий использует номер новой записи.
        self.revision = number;
        self.validate_in(catalogue).map_err(Error::Invalid)
    }

    pub fn finish_batch(&mut self) -> Result<(), Error> {
        self.finalize_in(CURRENT)
    }

    pub fn finish_road_change(&mut self) -> Result<(), Error> {
        self.refresh_circle();
        self.stop_funded();
        self.finish_batch()
    }

    pub fn check_remaining_writes(&self) -> Result<(), Error> {
        self.check_remaining_at(self.revision)
    }
    pub(crate) fn can_write_beside_runs(&self) -> bool {
        self.revision
            .checked_add(1)
            .is_some_and(|revision| self.check_remaining_at(revision).is_ok())
    }
    fn check_remaining_at(&self, mut revision: u64) -> Result<(), Error> {
        let c = &self.trails.company;
        revision = revision
            .checked_add(c.bonuses.len() as u64)
            .ok_or(Error::Overflow)?;
        // Каждая группа может закончить зал в отдельный момент.
        // Совместная запись экономит ревизии, но её нельзя обещать при старте.
        for id in self.run_ids() {
            let point = self.context(id).ok_or(Error::StaleResult)?.point;
            let remaining = point.remaining_writes().ok_or(Error::StaleResult)?;
            let extra = c.contracts.get(&id).is_some_and(|order| order.may_continue);
            revision = revision
                .checked_add(remaining + u64::from(extra))
                .ok_or(Error::Overflow)?;
        }
        Ok(())
    }

    pub fn reward_for(&self, route: u8, catalogue: Catalogue<'_>) -> Option<(Key, Reward)> {
        let key = self
            .trails
            .history
            .started
            .filter(|key| key.route == route)
            .or_else(|| catalogue.latest(route, BASIC))?;
        Some((key, catalogue.reward(key)?))
    }

    fn preview_victory(
        &self,
        catalogue: Catalogue<'_>,
    ) -> Result<(Treasury, PersonalProgress, ItemSpec), Error> {
        let route = self.trails.current;
        let (_, prize) = self
            .reward_for(route, catalogue)
            .ok_or(Error::Invalid("Неизвестный маршрут"))?;
        let treasury = self
            .treasury
            .after_victory(prize.gold)
            .map_err(Error::Funds)?;
        let mut progress = self.progress;
        let attempt = match self.active {
            Some(p) => p.attempt,
            None => self.sequence().checked_add(1).ok_or(Error::Overflow)?,
        };
        if let Some(run) = self.trails.company.runs.get(&attempt) {
            self.roster()
                .map_err(Error::Invalid)?
                .gain_experience(&run.formation, prize.experience)
                .map_err(|error| match error {
                    crate::roster::Error::Growth(cause) => Error::Growth(cause),
                    _ => Error::Overflow,
                })?;
        } else {
            progress
                .gain_experience(prize.experience)
                .map_err(Error::Growth)?;
        }
        // Все ещё не завершённые группы могут победить по отдельности.
        // В старом одиночном режиме до старта нет записи в runs.
        self.inventory
            .id_after(self.run_ids().len().max(1))
            .map_err(Error::Inventory)?;

        let spec = if let Some(mission) = self
            .trails
            .company
            .runs
            .get(&attempt)
            .and_then(|r| r.mission.as_ref())
        {
            mission
                .departure
                .draw(self.campaign, attempt)
                .map_err(Error::Invalid)?
        } else {
            self.loot(route)?.draw(self.campaign, attempt, route)
        };
        Ok((treasury, progress, spec))
    }

    pub fn loot(&self, route: u8) -> Result<drops::Table, Error> {
        if !self.trails.unlocked(route, BASIC) {
            return Err(Error::Invalid("Неизвестный маршрут"));
        }
        let count = self.trails.completed(route, BASIC).ok_or(Error::Overflow)?;
        drops::table(route, count).ok_or(Error::Invalid("Нет таблицы добычи"))
    }

    pub fn reward_preview(&self, spec: ItemSpec) -> Result<Item, Error> {
        let id = self.inventory.next_id().map_err(Error::Inventory)?;
        Item::restore(
            IssuedItem {
                id,
                spec,
                source: Source::Route,
            },
            0,
            false,
        )
        .map_err(Error::Inventory)
    }

    fn finish(
        &mut self,
        point: Checkpoint,
        won: bool,
        steps: u64,
        catalogue: Catalogue<'_>,
        reports: Option<&[(HeroId, crate::room::Summary)]>,
        settle: impl FnOnce(
            &mut Self,
            &crate::roster::company::payout::Cycle,
        ) -> Result<(), &'static str>,
    ) -> Result<(), Error> {
        if self.active != Some(point) {
            return Err(Error::StaleResult);
        }
        if self.trails.resume.as_ref().is_some_and(|r| r.tick > steps) {
            return Err(Error::StaleResult);
        }
        self.trails.resume = None;
        if steps == 0 {
            return Err(Error::EmptyBattle);
        }
        let total = point
            .completed_steps
            .checked_add(steps)
            .ok_or(Error::Overflow)?;
        if won && point.encounter < ENCOUNTERS {
            if total
                .checked_add(u64::from(ENCOUNTERS - point.encounter))
                .is_none()
            {
                return Err(Error::Overflow);
            }
            if let Some(run) = self.trails.company.runs.get_mut(&point.attempt) {
                run.tick = 0;
                run.room = point.encounter + 1;
            }
            self.active = Some(Checkpoint {
                encounter: point.encounter + 1,
                completed_steps: total,
                ..point
            });
            return Ok(());
        }
        let key = self.trails.history.started.ok_or(Error::StaleResult)?;
        self.archive_last()?;
        let after = self.inventory.last_item_id();
        use crate::roster::company::payout::{Cycle, Reports, apply_cycle};
        let cycle = if let (Some(reports), Some(run)) = (reports, self.run()) {
            let formation = run.formation.clone();
            let departure = run.mission.as_ref().map(|m| m.departure).unwrap_or(
                crate::drops::atlas_data::Departure {
                    key,
                    completed: self
                        .trails
                        .completed(key.route, key.difficulty)
                        .ok_or(Error::Overflow)?,
                    goal: None,
                },
            );
            Some(
                apply_cycle(
                    self,
                    point.attempt,
                    self.cycle(point.attempt),
                    point.attempt,
                    departure,
                    &formation,
                    Reports {
                        won,
                        steps,
                        members: reports,
                    },
                )
                .map_err(Error::Invalid)?
                .ok_or(Error::StaleResult)?,
            )
        } else {
            None
        };
        if let Some(ref result) = cycle {
            settle(self, result).map_err(Error::Invalid)?;
        }
        let reward = if let Some(Cycle::Won(p)) = cycle {
            let count = self.trails.history.wins.entry(key).or_default();
            *count = count.checked_add(1).ok_or(Error::Overflow)?;
            self.trails.history.last_grant = Some(p.grant);
            Some(p.issued)
        } else if won {
            let (treasury, progress, spec) = self.preview_victory(catalogue)?;
            if self.run().is_some() {
                return Err(Error::StaleResult);
            }
            self.progress = progress;
            self.treasury = treasury;
            let issued = self.inventory.issue(spec).map_err(Error::Inventory)?;
            let count = self.trails.history.wins.entry(key).or_default();
            *count = count.checked_add(1).ok_or(Error::Overflow)?;
            self.trails.history.last_grant = Some(Grant::new(
                key,
                catalogue.reward(key).ok_or(Error::StaleResult)?,
                self.treasury.wins(),
                issued.id,
            ));

            Some(issued)
        } else {
            self.trails.history.last_grant = None;
            None
        };
        if won {
            let (heroes, founder) = self.run().map_or((1, true), |run| {
                (
                    run.formation.participants().count(),
                    run.formation.participants().any(|id| id == FOUNDER),
                )
            });
            let metal = self
                .circle
                .award(heroes, founder)
                .min(u64::MAX - self.treasury.balance().metal);
            if metal != 0 {
                self.treasury = self.treasury.after_salvage(metal).map_err(Error::Funds)?;
                self.note_circle_reward(point.attempt, metal)?;
            }
        }
        self.trails.history.started = None;
        self.trails
            .complete(key, won, total)
            .ok_or(Error::Overflow)?;
        let formation = self.run().map(|r| r.formation.clone());
        self.trails.company.specializations.remove(&point.attempt);
        self.trails.company.pairs.remove(&point.attempt);
        self.trails.last_selection = self
            .trails
            .company
            .runs
            .remove(&point.attempt)
            .and_then(|r| r.mission.map(|m| m.departure));
        self.trails.company.last_team = None;
        self.trails.company.threats.clear();
        self.trails.company.school_uses.clear();
        self.trails.last_battle = None;
        self.last = Some(Outcome {
            attempt: point.attempt,
            encounter: point.encounter,
            steps: total,
            reward,
            salvaged: false,
        });
        self.active = None;
        if let Some(ref result) = cycle
            && let Some(mut target) = self.trails.company.targets.remove(&point.attempt)
        {
            if target.record(self, result).map_err(Error::Invalid)?
                && let Some(order) = self.trails.company.series.orders.get_mut(&point.attempt)
            {
                order.stop(series::Halt::Target);
            }
            self.trails.company.targets.insert(point.attempt, target);
        }
        if let Some(issued) = reward
            && self.sort_rules.automatic
        {
            if let Some(Cycle::Won(p)) = cycle {
                self.sort_payouts(&[p]).map_err(Error::Invalid)?;
            } else if let Some(d) = self.trails.last_selection {
                self.sort_with_evidence(after, |item| {
                    d.evidence(issued, item, crate::sorting::automatic::ordinary_r02(item))
                })
                .map_err(Error::Invalid)?;
            } else {
                self.sort_arrivals(after).map_err(Error::Invalid)?;
            }
        }
        if let (Some(cycle), Some(formation)) = (cycle, formation) {
            self.record_cycle(point.attempt, &cycle, &formation)?;
        }
        Ok(())
    }
}
