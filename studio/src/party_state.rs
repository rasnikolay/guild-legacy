//! Часть кампании R03, отвечающая за подготовку и личный опыт. Маршрут,
//! проверка окончательного исхода и общая награда остаются у владельца кампании.
//! Сеанс передаёт уникальное ненулевое поколение и хранит ключ до выхода или итога.
//! В R03 есть только активное назначение. Фон ведёт отдельный модуль.

use crate::{
    assignments::{self, Assignments, AttemptId, Group, Member},
    campaign::{Checkpoint, EXPERIENCE, FOUNDER, State},
    formation::{self, Change, Formation, Phase, Selection},
    ids::{HeroId, ItemId},
    inventory::{Inventory, IssuedItem, Item},
    roster::{self, Busy, Hero, JoinFact, PARTY_LIMIT, Preview, Roster, Version},
    stats::{Stats, stats},
    tactics::{Plan, Policy, Slot},
};
use std::num::NonZeroU128;

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Error {
    InvalidSource(&'static str),
    StaleVersion,
    InBattle,
    StaleBattle,
    Overflow,
    Roster(roster::Error),
    Formation(formation::FormationError),
    Assignment(assignments::Error),
}

/// Точка R02 остаётся у маршрута до завершения перенесённой попытки.
/// Только строй хранит пустые места. В назначении участники идут в порядке
/// поля, их вещи — в порядке слотов снаряжения.
#[derive(Clone, Debug, Eq, PartialEq)]
pub struct Snapshot {
    pub campaign: NonZeroU128,
    pub version: Version,
    pub roster: Roster,
    pub inventory: Inventory,
    pub formation: Formation,
    pub assignments: assignments::Snapshot,
    pub continuation: Option<Checkpoint>,
}

#[derive(Clone, Debug, Eq, PartialEq)]
pub struct PartyState {
    data: Snapshot,
    starts: u64,
    current: Option<Ticket>,
}

/// Повторный вход в ту же попытку после Esc выдаёт другой ключ без записи.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct Ticket {
    campaign: NonZeroU128,
    version: Version,
    attempt: AttemptId,
    start: u64,
}

#[derive(Debug, Eq, PartialEq)]
pub struct Battle {
    pub ticket: Ticket,
    pub plan: Plan,
    pub stats: Vec<(HeroId, Stats)>,
}

impl PartyState {
    pub fn migrate(source: &State, generation: u64) -> Result<Self, Error> {
        source.validate().map_err(Error::InvalidSource)?;
        let founder = Hero {
            id: FOUNDER,
            name: source.founder.clone(),
            progress: source.progress,
        };
        let (roster, formation) =
            Roster::migrate(founder, &source.inventory).map_err(Error::Roster)?;
        let mut data = Snapshot {
            campaign: source.campaign,
            version: Version {
                generation,
                revision: source.revision,
            },
            roster,
            inventory: source.inventory.clone(),
            formation,
            assignments: assignments::Snapshot {
                last_attempt: source.last.map_or(0, |last| last.attempt),
                ..Default::default()
            },
            continuation: source.active,
        };
        if source.active.is_some() {
            // State::validate уже сверил номер точки со следующим после last.
            let mut groups = data.groups()?;
            groups
                .start(Group::Active, data.members()?)
                .map_err(Error::Assignment)?;
            data.assignments = groups.snapshot().clone();
        }
        Self::open(data)
    }

    /// Открывает подтверждённый снимок дома. Ревизия и попытка сохраняются,
    /// даже если прежний сеанс оборвался в бою. Владелец выдаёт строго
    /// возрастающие поколения, в том числе при повторном чтении одной записи.
    pub fn restore(saved: Snapshot, generation: u64) -> Result<Self, Error> {
        if generation <= saved.version.generation {
            return Err(Error::StaleVersion);
        }
        let mut party = Self::open(saved)?;
        party.data.version.generation = generation;
        Ok(party)
    }

    fn open(data: Snapshot) -> Result<Self, Error> {
        data.validate()?;
        Ok(Self {
            data,
            starts: 0,
            current: None,
        })
    }

    pub fn snapshot(&self) -> &Snapshot {
        &self.data
    }

    fn home(&self) -> Result<(), Error> {
        if self.current.is_some() {
            return Err(Error::InBattle);
        }
        Ok(())
    }

    fn check_version(&self, version: Version) -> Result<(), Error> {
        self.home()?;
        if self.data.version != version {
            return Err(Error::StaleVersion);
        }
        Ok(())
    }

    pub fn join(&mut self, version: Version, fact: JoinFact) -> Result<IssuedItem, Error> {
        self.check_version(version)?;
        let next = self.data.preparation_revision()?;
        let item = self
            .data
            .roster
            .join(&mut self.data.inventory, fact)
            .map_err(Error::Roster)?;
        self.data.version.revision = next;
        Ok(item)
    }

    pub fn preview(&self, version: Version, to: HeroId, item: ItemId) -> Result<Preview, Error> {
        self.check_version(version)?;
        self.data
            .roster
            .preview(&self.data.inventory, version, Busy::default(), to, item)
            .map_err(Error::Roster)
    }

    pub fn confirm(&mut self, preview: Preview) -> Result<(), Error> {
        self.home()?;
        let mut next = self.data.clone();
        next.roster
            .confirm(&mut next.inventory, next.version, Busy::default(), preview)
            .map_err(Error::Roster)?;
        if let Some(active) = &next.assignments.active {
            let mut groups = next.groups()?;
            groups
                .refit_active_at_home(active.attempt, next.members()?)
                .map_err(Error::Assignment)?;
            next.assignments = groups.snapshot().clone();
        }
        next.version.revision = next.preparation_revision()?;
        self.data = next;
        Ok(())
    }

    pub fn select(&mut self, version: Version, selection: Selection) -> Result<Change, Error> {
        self.check_version(version)?;
        let available = self
            .data
            .roster
            .available(&self.data.inventory, Busy::default())
            .map_err(Error::Roster)?;
        let phase = if self.data.assignments.active.is_some() {
            Phase::ActiveAttempt
        } else {
            Phase::BetweenAttempts
        };
        let mut formation = self.data.formation.clone();
        let change = formation
            .apply(
                selection,
                formation::Roster {
                    available: &available,
                    limit: PARTY_LIMIT,
                },
                phase,
            )
            .map_err(Error::Formation)?;
        if change == Change::Changed {
            self.data.version.revision = self.data.next_revision()?;
            self.data.formation = formation;
        }
        Ok(change)
    }

    /// Начинает назначение или продолжает его без изменения сохранённых мест.
    pub fn begin(&mut self, version: Version) -> Result<Battle, Error> {
        self.check_version(version)?;
        let start = self.starts.checked_add(1).ok_or(Error::Overflow)?;
        let mut groups = self.data.groups()?;
        let mut current = version;
        let attempt = match groups.group(Group::Active) {
            Some(active) => active.attempt,
            None => {
                current.revision = self.data.next_revision()?;
                groups
                    .start(Group::Active, self.data.members()?)
                    .map_err(Error::Assignment)?
            }
        };
        // Оставить хотя бы одну запись для окончательного исхода.
        current.revision.checked_add(1).ok_or(Error::Overflow)?;
        let ticket = Ticket {
            campaign: self.data.campaign,
            version: current,
            attempt,
            start,
        };
        let battle = self.data.battle(ticket)?;
        self.data.assignments = groups.snapshot().clone();
        self.data.version = current;
        self.starts = start;
        self.current = Some(ticket);
        Ok(battle)
    }

    fn check(&self, ticket: Ticket) -> Result<(), Error> {
        if self.current != Some(ticket) {
            return Err(Error::StaleBattle);
        }
        Ok(())
    }

    /// Выход посреди встречи отзывает только билет. Попытка и точка
    /// продолжения остаются в снимке без начислений и новой ревизии.
    pub fn leave(&mut self, ticket: Ticket) -> Result<(), Error> {
        self.check(ticket)?;
        self.current = None;
        Ok(())
    }

    /// Только подтверждённый итог всей попытки. Состав и величину опыта
    /// не принимает от интерфейса. Ошибка начисления оставляет ключ действующим.
    pub fn finish(&mut self, ticket: Ticket, won: bool) -> Result<(), Error> {
        self.check(ticket)?;
        let revision = self.data.next_revision()?;
        let mut groups = self.data.groups()?;
        groups
            .finish(Group::Active, ticket.attempt)
            .map_err(Error::Assignment)?;
        if won {
            self.data
                .roster
                .gain_experience(&self.data.formation, EXPERIENCE)
                .map_err(Error::Roster)?;
        }
        self.data.assignments = groups.snapshot().clone();
        self.data.continuation = None;
        self.data.version.revision = revision;
        self.current = None;
        Ok(())
    }
}

impl Snapshot {
    fn validate(&self) -> Result<(), Error> {
        if self.version.generation == 0 || self.version.revision == 0 {
            return Err(Error::InvalidSource("Некорректная версия отряда"));
        }
        if self.assignments.background.is_some() || self.assignments.intervening {
            return Err(Error::InvalidSource(
                "Фоновое назначение и вмешательство не поддерживаются в этом режиме",
            ));
        }
        if self.roster.founder() != FOUNDER {
            return Err(Error::InvalidSource("Неверный основатель отряда"));
        }
        // Даже корректные по отдельности список, имущество и строй могут
        // относиться к разным составам. Проверяем также тех, кто остался дома.
        let available = self
            .roster
            .available(&self.inventory, Busy::default())
            .map_err(Error::Roster)?;
        Formation::restore(
            self.formation.slots(),
            formation::Roster {
                available: &available,
                limit: PARTY_LIMIT,
            },
        )
        .map_err(Error::Formation)?;

        let groups = self.groups()?;
        if let Some(active) = groups.group(Group::Active) {
            // Без фоновых назначений у открытой попытки всегда последний номер.
            if active.attempt.get() != self.assignments.last_attempt {
                return Err(Error::Assignment(assignments::Error::InvalidAttempts));
            }
            if active
                .members
                .iter()
                .map(|member| member.hero)
                .ne(self.formation.participants())
            {
                return Err(Error::Assignment(assignments::Error::ChangedFormation));
            }
            if active.members != self.members()? {
                return Err(Error::Roster(roster::Error::OwnerMismatch));
            }
        }
        if let Some(point) = self.continuation {
            self.validate_continuation(point)?;
        }
        self.reserve_result(self.version.revision)
    }

    fn validate_continuation(&self, point: Checkpoint) -> Result<(), Error> {
        // Участник прежнего маршрута всегда один. В копии R03 он может
        // вернуться в одиночный поход после выбора любого места дома.
        if self.assignments.active.is_none()
            || point.attempt != self.assignments.last_attempt
            || self.formation.participants().ne([FOUNDER])
        {
            return Err(Error::InvalidSource(
                "Точка продолжения не соответствует отряду",
            ));
        }
        Ok(())
    }

    fn reserve_result(&self, revision: u64) -> Result<(), Error> {
        if self.assignments.active.is_some() {
            let remaining = match self.continuation {
                Some(point) => point
                    .remaining_writes()
                    .ok_or(Error::InvalidSource("Невозможно продолжить с этой точки"))?,
                None => 1,
            };
            revision.checked_add(remaining).ok_or(Error::Overflow)?;
        }
        Ok(())
    }

    fn preparation_revision(&self) -> Result<u64, Error> {
        let revision = self.next_revision()?;
        self.reserve_result(revision)?;
        Ok(revision)
    }

    fn next_revision(&self) -> Result<u64, Error> {
        self.version.revision.checked_add(1).ok_or(Error::Overflow)
    }

    fn groups(&self) -> Result<Assignments, Error> {
        Assignments::restore(self.assignments.clone()).map_err(Error::Assignment)
    }

    fn members(&self) -> Result<Vec<Member>, Error> {
        self.formation
            .participants()
            .map(|hero| {
                let gear = self
                    .inventory
                    .equipped(hero)
                    .ok_or(Error::Roster(roster::Error::OwnerMismatch))?;
                Ok(Member {
                    hero,
                    equipped: gear.items().map(Item::id).collect(),
                })
            })
            .collect()
    }

    fn battle(&self, ticket: Ticket) -> Result<Battle, Error> {
        let mut plan = Plan {
            formation: self.formation.clone(),
            equipment: Default::default(),
            policy: Policy::default(),
        };
        let mut fighters = Vec::new();
        for id in self.formation.participants() {
            let hero = self.roster.hero(id).map_err(Error::Roster)?;
            let gear = self
                .inventory
                .equipped(id)
                .ok_or(Error::Roster(roster::Error::OwnerMismatch))?;
            for item in gear.items() {
                plan.equipment
                    .insert((id, Slot(item.slot() as u16)), item.id());
            }
            fighters.push((id, stats(gear, &hero.progress)));
        }
        Ok(Battle {
            ticket,
            plan,
            stats: fighters,
        })
    }
}

#[cfg(test)]
#[path = "party_state/tests.rs"]
mod tests;
