//! Занятость в одной кампании. Два небольших состава проще проверять целиком,
//! чем хранить ещё один изменяемый индекс владельцев. Порядок участников сохраняется.
//!
//! Кампания передаёт полный список надетых экземпляров из инвентаря и подтверждает
//! изменения вместе с ним. После Esc в R03 можно обновить вещи активного состава
//! дома. В R06 эта операция по-прежнему не затрагивает фоновый отряд и его вещи.
//! Режим дома, ревизию и актуальность ответа внутри попытки проверяет вызывающий код.
//! Здесь нет состояния боя, расчёта времени, списания или выдачи наград.

use crate::ids::{HeroId, ItemId};
use std::collections::BTreeSet;
use std::num::NonZeroU64;

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Group {
    Active,
    Background,
}

/// Номер назначения уникален в истории кампании и не меняется при смене управления.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct AttemptId(NonZeroU64);

impl AttemptId {
    pub fn new(value: u64) -> Option<Self> {
        NonZeroU64::new(value).map(Self)
    }

    pub fn get(self) -> u64 {
        self.0.get()
    }
}

#[derive(Clone, Debug, Eq, PartialEq)]
pub struct Member {
    pub hero: HeroId,
    pub equipped: Vec<ItemId>,
}

#[derive(Clone, Debug, Eq, PartialEq)]
pub struct Assignment {
    pub attempt: AttemptId,
    pub members: Vec<Member>,
}

/// Подтверждается вместе с точками продолжения. Даже при двух пустых местах
/// сохраняем наибольший выданный номер, иначе старый ответ совпадёт с новым.
#[derive(Clone, Debug, Default, Eq, PartialEq)]
pub struct Snapshot {
    pub last_attempt: u64,
    pub active: Option<Assignment>,
    pub background: Option<Assignment>,
    pub intervening: bool,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Error {
    Occupied(Group),
    EmptyGroup,
    HeroBusy(HeroId),
    ItemBusy(ItemId),
    ChangedFormation,
    NotInBackground(HeroId),
    ActivePaused,
    StaleAttempt,
    InvalidAttempts,
    MissingBackground,
    AttemptsExhausted,
}

#[derive(Debug, Default)]
pub struct Assignments(Snapshot);

impl Assignments {
    /// Загружаем единый подтверждённый снимок. Старый поход без фона остаётся один.
    pub fn restore(snapshot: Snapshot) -> Result<Self, Error> {
        if snapshot.intervening && snapshot.background.is_none() {
            return Err(Error::MissingBackground);
        }
        let mut attempts = BTreeSet::new();
        for assignment in snapshot.active.iter().chain(&snapshot.background) {
            let id = assignment.attempt.get();
            if id > snapshot.last_attempt || !attempts.insert(id) {
                return Err(Error::InvalidAttempts);
            }
        }
        validate_groups(
            snapshot.active.as_ref().map(|a| a.members.as_slice()),
            snapshot.background.as_ref().map(|a| a.members.as_slice()),
        )?;
        Ok(Self(snapshot))
    }

    pub fn snapshot(&self) -> &Snapshot {
        &self.0
    }

    pub fn group(&self, group: Group) -> Option<&Assignment> {
        match group {
            Group::Active => self.0.active.as_ref(),
            Group::Background => self.0.background.as_ref(),
        }
    }

    pub fn hero_group(&self, hero: HeroId) -> Option<Group> {
        self.find_group(|member| member.hero == hero)
    }

    pub fn item_group(&self, item: ItemId) -> Option<Group> {
        self.find_group(|member| member.equipped.contains(&item))
    }

    fn find_group(&self, matches: impl Fn(&Member) -> bool) -> Option<Group> {
        [Group::Active, Group::Background]
            .into_iter()
            .find(|&group| {
                self.group(group)
                    .is_some_and(|a| a.members.iter().any(&matches))
            })
    }

    pub fn start(&mut self, group: Group, members: Vec<Member>) -> Result<AttemptId, Error> {
        if self.group(group).is_some() {
            return Err(Error::Occupied(group));
        }
        let other = match group {
            Group::Active => &self.0.background,
            Group::Background => &self.0.active,
        };
        validate_groups(Some(&members), other.as_ref().map(|a| a.members.as_slice()))?;
        let attempt = self.next_attempt()?;
        let assignment = Some(Assignment { attempt, members });
        match group {
            Group::Active => self.0.active = assignment,
            Group::Background => self.0.background = assignment,
        }
        self.0.last_attempt = attempt.get();
        Ok(attempt)
    }

    /// Только при разрешённой дома смене вещей. Владелец кампании передаёт весь
    /// предлагаемый результат обмена, включая неизменённых участников.
    pub fn refit_active_at_home(
        &mut self,
        attempt: AttemptId,
        members: Vec<Member>,
    ) -> Result<(), Error> {
        let active = self.current(Group::Active, attempt)?;
        if active
            .members
            .iter()
            .map(|m| m.hero)
            .ne(members.iter().map(|m| m.hero))
        {
            return Err(Error::ChangedFormation);
        }
        validate_groups(
            Some(&members),
            self.0.background.as_ref().map(|a| a.members.as_slice()),
        )?;
        self.0.active = Some(Assignment { attempt, members });
        Ok(())
    }

    /// Пока игрок управляет фоном, активная попытка остаётся на паузе.
    /// Самостоятельное фоновое задание без активного похода не требует управления.
    pub fn controlled_group(&self) -> Option<Group> {
        if self.0.intervening {
            Some(Group::Background)
        } else {
            self.0.active.as_ref().map(|_| Group::Active)
        }
    }

    pub fn intervene(&mut self, background: AttemptId) -> Result<(), Error> {
        self.current(Group::Background, background)?;
        self.0.intervening = true;
        Ok(())
    }

    pub fn return_control(&mut self, background: AttemptId) -> Result<(), Error> {
        self.current(Group::Background, background)?;
        self.0.intervening = false;
        Ok(())
    }

    /// Явный отзыв на подтверждённой границе встречи. Остаток получает новый
    /// номер, чтобы ответ прежнего состава не завершил изменённое задание.
    pub fn recall_member(
        &mut self,
        background: AttemptId,
        hero: HeroId,
    ) -> Result<Option<AttemptId>, Error> {
        let assignment = self.current(Group::Background, background)?;
        let index = assignment
            .members
            .iter()
            .position(|m| m.hero == hero)
            .ok_or(Error::NotInBackground(hero))?;
        if assignment.members.len() == 1 {
            self.finish(Group::Background, background)?;
            return Ok(None);
        }
        let attempt = self.next_attempt()?;
        let mut members = assignment.members.clone();
        members.remove(index);
        self.0.background = Some(Assignment { attempt, members });
        self.0.last_attempt = attempt.get();
        Ok(Some(attempt))
    }

    /// Завершение, поражение или явный отзыв всего отряда освобождают только
    /// указанную попытку. Результаты завершённых встреч остаются у кампании.
    pub fn finish(&mut self, group: Group, attempt: AttemptId) -> Result<(), Error> {
        self.current(group, attempt)?;
        match group {
            Group::Active => self.0.active = None,
            Group::Background => {
                self.0.background = None;
                self.0.intervening = false;
            }
        }
        Ok(())
    }

    fn current(&self, group: Group, attempt: AttemptId) -> Result<&Assignment, Error> {
        let assignment = self
            .group(group)
            .filter(|a| a.attempt == attempt)
            .ok_or(Error::StaleAttempt)?;
        if group == Group::Active && self.0.intervening {
            return Err(Error::ActivePaused);
        }
        Ok(assignment)
    }

    fn next_attempt(&self) -> Result<AttemptId, Error> {
        self.0
            .last_attempt
            .checked_add(1)
            .and_then(AttemptId::new)
            .ok_or(Error::AttemptsExhausted)
    }
}

fn validate_groups(first: Option<&[Member]>, second: Option<&[Member]>) -> Result<(), Error> {
    let mut heroes = BTreeSet::new();
    let mut items = BTreeSet::new();
    for members in [first, second].into_iter().flatten() {
        if members.is_empty() {
            return Err(Error::EmptyGroup);
        }
        for member in members {
            if !heroes.insert(member.hero) {
                return Err(Error::HeroBusy(member.hero));
            }
            for &item in &member.equipped {
                if !items.insert(item) {
                    return Err(Error::ItemBusy(item));
                }
            }
        }
    }
    Ok(())
}

#[cfg(test)]
#[path = "assignments/tests.rs"]
mod tests;
