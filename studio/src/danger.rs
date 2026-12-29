//! Один источник угроз в одной встрече. Бой выбирает моменты начала приёмов,
//! передаёт номер каждого шага SDK и живых участников с доступными действиями.
//! На паузе читаем `pending`, при ускорении обрабатываем каждый `Frame` по порядку.
//! Бой расходует действие по `Ok` в `Frame::replies`. Только `hit` идёт
//! в обычный расчёт урона, `blocked` даёт событие успешного блока.
//!
//! Храним неизменный строй встречи и последний результат для разбора поражения.
//! Для повторной попытки нужен новый экземпляр. Учёт замеченных приёмов снаружи
//! по `Event::Started`. Здесь нет таймеров клиента, очереди, текущего здоровья или
//! записи профиля. Порог, длительности и правила защиты пробные.

use crate::formation::{Formation, Slots};
use crate::ids::HeroId;
use std::num::NonZeroU32;

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Phase {
    First,
    Second,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Pattern {
    Directed,
    Group,
}

/// Два канала для отрисовки без цвета и звука. Положение берётся из `targets`,
/// ход движения — из текущего шага между `started_at` и `contact_at`.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Motion {
    LowerHead,
    RiseFromGround,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Shape {
    Lane,
    Area,
}

impl Pattern {
    pub fn signal(self) -> (Motion, Shape) {
        match self {
            Self::Directed => (Motion::LowerHead, Shape::Lane),
            Self::Group => (Motion::RiseFromGround, Shape::Area),
        }
    }

    /// Пробные интервалы в шагах симуляции при 60 шагах в игровую секунду.
    fn windup(self, phase: Phase) -> u64 {
        match (self, phase) {
            (Self::Directed, Phase::First) => 120,
            (Self::Directed, Phase::Second) => 90,
            (Self::Group, Phase::First) => 150,
            (Self::Group, Phase::Second) => 120,
        }
    }
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct Warning {
    pub pattern: Pattern,
    pub phase: Phase,
    pub started_at: u64,
    pub contact_at: u64,
    /// Места и ID живых на замахе. Цели выбывают без замены.
    pub targets: Slots,
}

/// Доступность умений с учётом героя, восстановления и занятости на этом шаге.
/// Стойка — действие героя без проверки отдельного слота предмета.
#[derive(Clone, Copy, Debug, Default, Eq, PartialEq)]
pub struct Ready {
    pub guard: bool,
    pub interrupt: bool,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Action {
    Guard,
    Interrupt,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct Response {
    /// Шаг из показанного предупреждения в пределах этой встречи и источника.
    pub started_at: u64,
    pub actor: HeroId,
    pub action: Action,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Rejection {
    NoWarning,
    StaleWarning,
    Unavailable,
}

/// ID возможных исполнителей по местам строя.
#[derive(Clone, Copy, Debug, Default, Eq, PartialEq)]
pub struct Counters {
    pub guard: Slots,
    pub interrupt: Slots,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct Pending {
    pub warning: Warning,
    pub ready: Counters,
    pub guarding: Slots,
    available: Counters,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Outcome {
    Interrupted {
        by: HeroId,
    },
    /// При потере всех целей оба массива пусты.
    Contact {
        hit: Slots,
        blocked: Slots,
    },
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct Report {
    pub warning: Warning,
    pub resolved_at: u64,
    /// Кто мог ответить хотя бы на одном шаге приёма команд, включая последний.
    pub available: Counters,
    pub outcome: Outcome,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Hint {
    GuardTarget,
    InterruptDuringWindup,
    KeepActionReady,
    NoHit,
}

impl Report {
    /// Подсказка только по состоявшемуся приёму. Текст выбирает клиент.
    pub fn hint(&self) -> Hint {
        let Outcome::Contact { hit, .. } = self.outcome else {
            return Hint::NoHit;
        };
        if hit.iter().all(Option::is_none) {
            Hint::NoHit
        } else if hit
            .iter()
            .flatten()
            .any(|&id| self.available.guard.contains(&Some(id)))
        {
            Hint::GuardTarget
        } else if self.available.interrupt.iter().any(Option::is_some) {
            Hint::InterruptDuringWindup
        } else {
            Hint::KeepActionReady
        }
    }
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Event {
    Started(Warning),
    Resolved(Report),
}

#[derive(Clone, Debug, Default, Eq, PartialEq)]
pub struct Frame {
    pub event: Option<Event>,
    /// Один результат на команду в исходном порядке.
    pub replies: Vec<Result<(), Rejection>>,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum StepError {
    OutOfOrder,
    InvalidHealth,
    OverlappingWindup,
    NoTargets,
    TickOverflow,
}

pub struct Danger {
    formation: Formation,
    max_hp: NonZeroU32,
    phase: Phase,
    last_tick: Option<u64>,
    pending: Option<Pending>,
    last: Option<Report>,
    defeated: bool,
}

impl Danger {
    /// Постоянный максимум из параметров противника, общий для любого состава.
    pub fn new(formation: &Formation, max_hp: NonZeroU32) -> Self {
        Self {
            formation: formation.clone(),
            max_hp,
            phase: Phase::First,
            last_tick: None,
            pending: None,
            last: None,
            defeated: false,
        }
    }

    pub fn phase(&self) -> Phase {
        self.phase
    }

    pub fn pending(&self) -> Option<&Pending> {
        self.pending.as_ref()
    }

    pub fn last(&self) -> Option<&Report> {
        self.last.as_ref()
    }

    /// `tick` — `step.tick.0` из SDK. `hp` — здоровье источника перед контактом.
    /// `start` передаётся однократно при выборе приёма, пока нет другого замаха.
    /// `status` возвращает None для выбывшего. Между шагами состав закреплён.
    /// Приказ применим со следующего шага после показа вплоть до шага контакта
    /// включительно. Так на последнем кадре перед ударом ещё работает пауза.
    /// Неверный шаг отклоняется целиком, его можно подать заново после исправления.
    pub fn step(
        &mut self,
        tick: u64,
        hp: u32,
        start: Option<Pattern>,
        commands: &[Response],
        status: impl Fn(HeroId) -> Option<Ready>,
    ) -> Result<Frame, StepError> {
        if self
            .last_tick
            .is_some_and(|last| last.checked_add(1) != Some(tick))
        {
            return Err(StepError::OutOfOrder);
        }
        if hp > self.max_hp.get() || (self.defeated && hp != 0) {
            return Err(StepError::InvalidHealth);
        }

        // Пробный порог. Переход необратим, уже объявленный замах не ускоряется.
        let phase = if hp > 0 && hp <= self.max_hp.get() / 2 {
            Phase::Second
        } else {
            self.phase
        };
        let without_response = |event| Frame {
            event,
            replies: vec![Err(Rejection::NoWarning); commands.len()],
        };
        let frame = if hp == 0 {
            self.defeated = true;
            self.pending = None;
            without_response(None)
        } else if let Some(pattern) = start {
            if self.pending.is_some() {
                return Err(StepError::OverlappingWindup);
            }
            let party = Party::read(&self.formation, status);
            let pending = Pending::begin(tick, pattern, phase, &self.formation, &party)?;
            self.pending = Some(pending);
            without_response(Some(Event::Started(pending.warning)))
        } else if let Some(pending) = &mut self.pending {
            let party = Party::read(&self.formation, status);
            let frame = pending.advance(tick, &party, commands);
            if let Some(Event::Resolved(report)) = frame.event {
                self.pending = None;
                self.last = Some(report);
            }
            frame
        } else {
            without_response(None)
        };
        self.phase = phase;
        self.last_tick = Some(tick);
        Ok(frame)
    }
}

impl Counters {
    fn remember(&mut self, ready: Self) {
        for index in 0..self.guard.len() {
            self.guard[index] = self.guard[index].or(ready.guard[index]);
            self.interrupt[index] = self.interrupt[index].or(ready.interrupt[index]);
        }
    }
}

/// Снимок ровно одного шага. Живой без готового умения всё равно может быть целью.
struct Party {
    alive: Slots,
    ready: Counters,
}

impl Party {
    fn read(formation: &Formation, status: impl Fn(HeroId) -> Option<Ready>) -> Self {
        let mut alive = formation.slots();
        let mut ready = Counters::default();
        for (index, slot) in alive.iter_mut().enumerate() {
            let Some(actor) = *slot else { continue };
            let Some(skills) = status(actor) else {
                *slot = None;
                continue;
            };
            ready.guard[index] = skills.guard.then_some(actor);
            ready.interrupt[index] = skills.interrupt.then_some(actor);
        }
        Self { alive, ready }
    }
}

impl Pending {
    fn begin(
        tick: u64,
        pattern: Pattern,
        phase: Phase,
        formation: &Formation,
        party: &Party,
    ) -> Result<Self, StepError> {
        let targets = match pattern {
            Pattern::Directed => {
                let (position, id) = formation
                    .first_target(|id| party.alive.contains(&Some(id)))
                    .ok_or(StepError::NoTargets)?;
                let mut targets = Slots::default();
                targets[position as usize] = Some(id);
                targets
            }
            Pattern::Group => party.alive,
        };
        if targets.iter().all(Option::is_none) {
            return Err(StepError::NoTargets);
        }
        let warning = Warning {
            pattern,
            phase,
            started_at: tick,
            contact_at: tick
                .checked_add(pattern.windup(phase))
                .ok_or(StepError::TickOverflow)?,
            targets,
        };
        let mut pending = Pending {
            warning,
            ready: Counters::default(),
            guarding: Slots::default(),
            available: Counters::default(),
        };
        pending.refresh(party);
        Ok(pending)
    }

    fn advance(&mut self, tick: u64, party: &Party, commands: &[Response]) -> Frame {
        self.refresh(party);
        self.available.remember(self.ready);
        let mut outcome = None;
        let mut replies = Vec::with_capacity(commands.len());
        for &command in commands {
            let result = if outcome.is_some() {
                Err(Rejection::NoWarning)
            } else {
                self.respond(command).map(|result| outcome = result)
            };
            replies.push(result);
        }

        if tick == self.warning.contact_at && outcome.is_none() {
            outcome = Some(self.contact(party));
        }
        let event = outcome.map(|outcome| {
            Event::Resolved(Report {
                warning: self.warning,
                resolved_at: tick,
                available: self.available,
                outcome,
            })
        });
        Frame { event, replies }
    }

    // Пробное правило: стойка полностью закрывает только самого исполнителя.
    // Направленную атаку можно вместо этого прервать любым готовым участником.
    fn refresh(&mut self, party: &Party) {
        self.ready = Counters::default();
        let mut exposed = false;
        for (index, target) in self.warning.targets.iter().enumerate() {
            if target.is_some() && *target == party.alive[index] && self.guarding[index].is_none() {
                self.ready.guard[index] = party.ready.guard[index];
                exposed = true;
            }
        }
        if exposed && self.warning.pattern == Pattern::Directed {
            self.ready.interrupt = party.ready.interrupt;
        }
    }

    fn respond(&mut self, command: Response) -> Result<Option<Outcome>, Rejection> {
        if command.started_at != self.warning.started_at {
            return Err(Rejection::StaleWarning);
        }
        let actor = Some(command.actor);
        match command.action {
            Action::Guard => {
                let index = self
                    .ready
                    .guard
                    .iter()
                    .position(|id| *id == actor)
                    .ok_or(Rejection::Unavailable)?;
                self.guarding[index] = self.ready.guard[index].take();
                self.ready.interrupt = Slots::default();
                Ok(None)
            }
            Action::Interrupt if self.ready.interrupt.contains(&actor) => {
                Ok(Some(Outcome::Interrupted { by: command.actor }))
            }
            Action::Interrupt => Err(Rejection::Unavailable),
        }
    }

    fn contact(&self, party: &Party) -> Outcome {
        let mut hit = Slots::default();
        let mut blocked = Slots::default();
        for (index, &target) in self.warning.targets.iter().enumerate() {
            if target.is_some() && target == party.alive[index] {
                if self.guarding[index] == target {
                    blocked[index] = target;
                } else {
                    hit[index] = target;
                }
            }
        }
        Outcome::Contact { hit, blocked }
    }
}

#[cfg(test)]
#[path = "danger/tests.rs"]
mod tests;
