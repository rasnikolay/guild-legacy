//! План поселения R11. В небольшом каталоге у каждого будущего здания и
//! помещения свой постоянный ID. Два одинаковых помещения получают два ID.
//! Вместо второго индекса занятых мест проверяем всю пробную планировку.
//! В просмотре сохраняем правила целиком, чтобы не зависеть от версий каталога.
//!
//! Содержимое и эффекты ссылаются на RoomId. Назначение указывает домашнюю
//! комнату, а составы групп, их занятость и пересечения проверяет кампания.
//! Она же сверяет профиль и общую ревизию, проверяет остатки и одной записью
//! применяет предложение вместе с расходом и славой. Здесь только расчёт.

use crate::ids::HeroId;
use std::collections::{BTreeMap, BTreeSet};
use std::num::NonZeroU64;

#[derive(Clone, Copy, Debug, Eq, Ord, PartialEq, PartialOrd)]
pub struct PlotId(pub u32);

#[derive(Clone, Copy, Debug, Eq, Ord, PartialEq, PartialOrd)]
pub struct BuildingId(pub u32);

#[derive(Clone, Copy, Debug, Eq, Ord, PartialEq, PartialOrd)]
pub struct RoomId(pub u32);

#[derive(Clone, Copy, Debug, Eq, Ord, PartialEq, PartialOrd)]
pub struct Place {
    pub building: BuildingId,
    /// Номер внутри конкретного здания.
    pub slot: u16,
}

#[derive(Clone, Copy, Debug, Eq, Ord, PartialEq, PartialOrd)]
pub enum Resident {
    Hero(HeroId),
    /// Постоянный ключ группы, независимо от режима управления.
    Group(NonZeroU64),
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Presence {
    Home,
    Away,
}

/// Ключи ресурсов задаёт владелец экономики. Пустая цена означает бесплатное действие.
pub type Cost = BTreeMap<u32, u64>;

#[derive(Clone, Debug, Default, Eq, PartialEq)]
pub struct Terms {
    pub cost: Cost,
    pub fame: u64,
    pub min_guild_level: u16,
}

#[derive(Clone, Debug, Eq, PartialEq)]
pub struct BuildingPlan {
    pub name_key: String,
    pub plots: BTreeSet<PlotId>,
    pub slots: BTreeMap<u16, SlotPlan>,
    pub purchase: Terms,
}

#[derive(Clone, Debug, Eq, PartialEq)]
pub struct SlotPlan {
    pub compatible: BTreeSet<RoomId>,
    /// None означает, что место открыто при постройке здания.
    pub unlock: Option<Terms>,
}

#[derive(Clone, Debug, Eq, PartialEq)]
pub struct RoomPlan {
    pub name_key: String,
    /// Первая ступень задаёт покупку, остальные — последовательные улучшения.
    pub levels: Vec<Level>,
}

#[derive(Clone, Debug, Eq, PartialEq)]
pub struct Level {
    pub effect_key: String,
    pub terms: Terms,
}

#[derive(Clone, Debug, Default, Eq, PartialEq)]
pub struct Rules {
    pub buildings: BTreeMap<BuildingId, BuildingPlan>,
    pub rooms: BTreeMap<RoomId, RoomPlan>,
}

#[derive(Clone, Copy)]
pub struct Context<'a> {
    pub rules: &'a Rules,
    pub guild_level: u16,
    /// Все известные герои и группы, включая отсутствующих.
    pub residents: &'a BTreeMap<Resident, Presence>,
}

#[derive(Clone, Debug, Eq, PartialEq)]
pub struct Room {
    pub place: Place,
    pub level: u16,
    /// Фактические вложения, без переоценки при изменении цен.
    pub invested: Cost,
}

#[derive(Clone, Debug, Default, Eq, PartialEq)]
pub struct Snapshot {
    /// Номер изменения планировки или назначения. Не заменяет ревизию кампании.
    pub revision: u64,
    pub buildings: BTreeMap<BuildingId, PlotId>,
    pub unlocked: BTreeSet<Place>,
    pub rooms: BTreeMap<RoomId, Room>,
    pub bindings: BTreeMap<Resident, RoomId>,
}

#[derive(Clone, Debug, Eq, PartialEq)]
pub struct Village(Snapshot);

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Action {
    Build(BuildingId, PlotId),
    MoveBuilding(BuildingId, PlotId),
    Unlock(Place),
    Buy(RoomId, Place),
    Upgrade(RoomId),
    Move(RoomId, Place),
    Swap(RoomId, RoomId),
    Assign(Resident, Option<RoomId>),
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Error {
    UnknownBuilding(BuildingId),
    MissingBuilding(BuildingId),
    AlreadyBuilt(BuildingId),
    IncompatiblePlot(BuildingId, PlotId),
    OccupiedPlot(PlotId),
    UnknownPlace(Place),
    AlreadyOpen(Place),
    Locked(Place),
    Occupied(Place),
    IncompatibleRoom(RoomId, Place),
    UnknownRoom(RoomId),
    MissingRoom(RoomId),
    AlreadyOwned(RoomId),
    InvalidLevel(RoomId),
    MaxLevel(RoomId),
    UnknownResident(Resident),
    Away(Resident),
    GuildLevelRequired(u16),
    Unchanged,
    Stale,
    Overflow,
}

/// Только чтение. Отмена не требует обратной операции.
#[derive(Debug, Eq, PartialEq)]
pub struct Preview {
    before: Village,
    rules: Rules,
    proposal: Proposal,
}

#[derive(Debug, Eq, PartialEq)]
#[must_use = "Примените все части предложения к черновику кампании или отбросьте целиком"]
pub struct Proposal {
    pub action: Action,
    pub terms: Terms,
    pub next: Village,
}

impl Preview {
    pub fn action(&self) -> Action {
        self.proposal.action
    }

    pub fn terms(&self) -> &Terms {
        &self.proposal.terms
    }

    pub fn after(&self) -> &Snapshot {
        self.proposal.next.snapshot()
    }
}

impl Rules {
    fn building(&self, id: BuildingId) -> Result<&BuildingPlan, Error> {
        self.buildings.get(&id).ok_or(Error::UnknownBuilding(id))
    }

    fn slot(&self, place: Place) -> Result<&SlotPlan, Error> {
        self.building(place.building)?
            .slots
            .get(&place.slot)
            .ok_or(Error::UnknownPlace(place))
    }

    fn levels(&self, id: RoomId) -> Result<&[Level], Error> {
        let levels = &self.rooms.get(&id).ok_or(Error::UnknownRoom(id))?.levels;
        if levels.is_empty() || levels.len() > usize::from(u16::MAX) {
            return Err(Error::InvalidLevel(id));
        }
        Ok(levels)
    }
}

impl Snapshot {
    fn check(&self, ctx: Context<'_>) -> Result<(), Error> {
        let mut plots = BTreeSet::new();
        for (&id, &plot) in &self.buildings {
            if !ctx.rules.building(id)?.plots.contains(&plot) {
                return Err(Error::IncompatiblePlot(id, plot));
            }
            if !plots.insert(plot) {
                return Err(Error::OccupiedPlot(plot));
            }
        }
        for &place in &self.unlocked {
            self.check_building(place.building)?;
            if ctx.rules.slot(place)?.unlock.is_none() {
                return Err(Error::AlreadyOpen(place));
            }
        }
        let mut occupied = BTreeSet::new();
        for (&id, room) in &self.rooms {
            if !(1..=ctx.rules.levels(id)?.len()).contains(&usize::from(room.level)) {
                return Err(Error::InvalidLevel(id));
            }
            let place = room.place;
            self.check_building(place.building)?;
            let slot = ctx.rules.slot(place)?;
            if slot.unlock.is_some() && !self.unlocked.contains(&place) {
                return Err(Error::Locked(place));
            }
            if !slot.compatible.contains(&id) {
                return Err(Error::IncompatibleRoom(id, place));
            }
            if !occupied.insert(place) {
                return Err(Error::Occupied(place));
            }
        }
        for (&resident, &room) in &self.bindings {
            if !ctx.residents.contains_key(&resident) {
                return Err(Error::UnknownResident(resident));
            }
            self.room(room)?;
        }
        Ok(())
    }

    fn check_building(&self, id: BuildingId) -> Result<(), Error> {
        if self.buildings.contains_key(&id) {
            Ok(())
        } else {
            Err(Error::MissingBuilding(id))
        }
    }

    fn room(&self, id: RoomId) -> Result<&Room, Error> {
        self.rooms.get(&id).ok_or(Error::MissingRoom(id))
    }

    fn room_mut(&mut self, id: RoomId) -> Result<&mut Room, Error> {
        self.rooms.get_mut(&id).ok_or(Error::MissingRoom(id))
    }

    /// Черновик можно отбросить целиком, в том числе при переполнении
    /// второго ресурса или несовместимости второй стороны обмена.
    fn edit(&mut self, rules: &Rules, action: Action) -> Result<Terms, Error> {
        match action {
            Action::Build(id, plot) => {
                if self.buildings.contains_key(&id) {
                    return Err(Error::AlreadyBuilt(id));
                }
                self.buildings.insert(id, plot);
                Ok(rules.building(id)?.purchase.clone())
            }
            Action::MoveBuilding(id, plot) => {
                self.check_building(id)?;
                self.buildings.insert(id, plot);
                Ok(Terms::default())
            }
            Action::Unlock(place) => {
                let terms = rules
                    .slot(place)?
                    .unlock
                    .as_ref()
                    .ok_or(Error::AlreadyOpen(place))?;
                if !self.unlocked.insert(place) {
                    return Err(Error::AlreadyOpen(place));
                }
                Ok(terms.clone())
            }
            Action::Buy(id, place) => {
                if self.rooms.contains_key(&id) {
                    return Err(Error::AlreadyOwned(id));
                }
                let terms = &rules.levels(id)?[0].terms;
                self.rooms.insert(
                    id,
                    Room {
                        place,
                        level: 1,
                        invested: terms.cost.clone(),
                    },
                );
                Ok(terms.clone())
            }
            Action::Upgrade(id) => {
                let room = self.room_mut(id)?;
                let terms = &rules
                    .levels(id)?
                    .get(usize::from(room.level))
                    .ok_or(Error::MaxLevel(id))?
                    .terms;
                room.level = room.level.checked_add(1).ok_or(Error::Overflow)?;
                for (&resource, &amount) in &terms.cost {
                    let total = room.invested.entry(resource).or_default();
                    *total = total.checked_add(amount).ok_or(Error::Overflow)?;
                }
                Ok(terms.clone())
            }
            Action::Move(id, place) => {
                self.room_mut(id)?.place = place;
                Ok(Terms::default())
            }
            Action::Swap(a, b) => {
                let first = self.room(a)?.place;
                let second = self.room(b)?.place;
                self.room_mut(a)?.place = second;
                self.room_mut(b)?.place = first;
                Ok(Terms::default())
            }
            Action::Assign(resident, room) => {
                if let Some(id) = room {
                    self.bindings.insert(resident, id);
                } else {
                    self.bindings.remove(&resident);
                }
                Ok(Terms::default())
            }
        }
    }
}

impl Proposal {
    fn check_access(&self, ctx: Context<'_>) -> Result<(), Error> {
        if ctx.guild_level < self.terms.min_guild_level {
            return Err(Error::GuildLevelRequired(self.terms.min_guild_level));
        }
        if let Action::Assign(resident, _) = self.action {
            match ctx.residents.get(&resident) {
                None => return Err(Error::UnknownResident(resident)),
                Some(Presence::Away) => return Err(Error::Away(resident)),
                Some(Presence::Home) => {}
            }
        }
        Ok(())
    }
}

impl Village {
    pub fn restore(snapshot: Snapshot, ctx: Context<'_>) -> Result<Self, Error> {
        snapshot.check(ctx)?;
        Ok(Self(snapshot))
    }

    /// Однократный переход из профиля без планировки. Владелец передаёт
    /// ранее открытые комнаты. Переход не является покупкой и не даёт славы.
    pub fn from_legacy(
        buildings: BTreeMap<BuildingId, PlotId>,
        open: impl IntoIterator<Item = (RoomId, Place)>,
        ctx: Context<'_>,
    ) -> Result<Self, Error> {
        let mut snapshot = Snapshot {
            buildings,
            ..Snapshot::default()
        };
        for (id, place) in open {
            let room = Room {
                place,
                level: 1,
                invested: Cost::new(),
            };
            if snapshot.rooms.insert(id, room).is_some() {
                return Err(Error::AlreadyOwned(id));
            }
        }
        Self::restore(snapshot, ctx)
    }

    pub fn snapshot(&self) -> &Snapshot {
        &self.0
    }

    /// Для отображения дома. При отъезде привязка остаётся в снимке.
    pub fn location(&self, resident: Resident, ctx: Context<'_>) -> Option<(PlotId, Place)> {
        if ctx.residents.get(&resident) != Some(&Presence::Home) {
            return None;
        }
        let room = self.0.bindings.get(&resident)?;
        let place = self.0.rooms.get(room)?.place;
        Some((*self.0.buildings.get(&place.building)?, place))
    }

    pub fn preview(
        &self,
        expected_revision: u64,
        action: Action,
        ctx: Context<'_>,
    ) -> Result<Preview, Error> {
        if self.0.revision != expected_revision {
            return Err(Error::Stale);
        }
        self.0.check(ctx)?;
        let mut next = self.0.clone();
        let terms = next.edit(ctx.rules, action)?;
        if next == self.0 {
            return Err(Error::Unchanged);
        }
        next.revision = next.revision.checked_add(1).ok_or(Error::Overflow)?;
        let proposal = Proposal {
            action,
            terms,
            next: Self::restore(next, ctx)?,
        };
        proposal.check_access(ctx)?;
        Ok(Preview {
            before: self.clone(),
            rules: ctx.rules.clone(),
            proposal,
        })
    }

    /// После подтверждения игроком. Источник остаётся доступен при отказе
    /// казны или записи. Повтор проверяют по последнему принятому Village.
    pub fn confirm(&self, preview: Preview, ctx: Context<'_>) -> Result<Proposal, Error> {
        if preview.before != *self || preview.rules != *ctx.rules {
            return Err(Error::Stale);
        }
        preview.proposal.check_access(ctx)?;
        preview.proposal.next.0.check(ctx)?;
        Ok(preview.proposal)
    }
}

#[cfg(test)]
#[path = "building/tests.rs"]
mod tests;
