//! R09. Владелец передаёт проекцию выбранного отряда и записывает результат одной
//! ревизией. Номер встречи сквозной в кампании, включая повторные старты. Уже
//! начатая встреча оставляет себе снимок приоритетов. Для прежнего профиля
//! достаточно Policy::default() и старого базового действия.
//!
//! Сравниваем готовые варианты от владельца экипировки, без перебора склада.
//! Разрешён только обмен между занятыми одноимёнными слотами этого отряда.
//! За это ограничение получаем проверку сохранности вещей без копии инвентаря.
//! Оценки относительные, без прогноза победы. Цели, стоимость и готовность
//! действий проверяет общее ядро боя для обоих источников команд.

use crate::formation::{Formation, FormationError, Phase, Position, Roster, Slots};
use crate::ids::{HeroId, ItemId};
use std::collections::{BTreeMap, BTreeSet};
use std::num::NonZeroU64;

pub const MAX_RULES: usize = 3;

#[derive(Clone, Copy, Debug, Eq, PartialEq, Ord, PartialOrd)]
pub struct Skill(pub u32);

#[derive(Clone, Copy, Debug, Eq, PartialEq, Ord, PartialOrd)]
pub struct Slot(pub u16);

pub type Equipment = BTreeMap<(HeroId, Slot), ItemId>;

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Goal {
    Reliable,
    Balanced,
    Risk,
    Challenge,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Purpose {
    Aid,
    Guard,
    Interrupt,
    Strike,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Condition {
    Always,
    AllyWounded,
    IncomingThreat,
    Interruptible,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct Rule {
    pub when: Condition,
    pub skill: Skill,
}

#[derive(Clone, Debug, Default, Eq, PartialEq)]
pub struct Limits {
    /// Можно закрепить и пустое место.
    pub fixed_positions: Vec<Position>,
    pub fixed_heroes: BTreeSet<HeroId>,
    /// Включая все экземпляры закреплённого комплекта.
    pub pinned: BTreeSet<ItemId>,
    pub busy: BTreeSet<ItemId>,
    pub known: BTreeMap<HeroId, BTreeMap<Skill, Purpose>>,
    pub forbidden: BTreeSet<(HeroId, Skill)>,
}

#[derive(Clone, Debug, Eq, PartialEq)]
pub enum Conflict {
    Busy,
    ActiveAttempt,
    Formation(FormationError),
    ParticipantsChanged,
    FixedPosition(Position),
    FixedHero(HeroId),
    InvalidEquipment,
    Pinned(ItemId),
    Occupied(ItemId),
    Outsider(HeroId),
    UnknownSkill(HeroId, Skill),
    Forbidden(HeroId, Skill),
    TooManyRules(HeroId),
    Stale,
    RevisionExhausted,
    TooEarly(NonZeroU64),
    ManualPending(HeroId),
    NotReady(Skill),
}

impl Limits {
    fn check(&self, hero: HeroId, skill: Skill) -> Result<(), Conflict> {
        if self.forbidden.contains(&(hero, skill)) {
            return Err(Conflict::Forbidden(hero, skill));
        }
        if !self
            .known
            .get(&hero)
            .is_some_and(|skills| skills.contains_key(&skill))
        {
            return Err(Conflict::UnknownSkill(hero, skill));
        }
        Ok(())
    }

    fn recommend(&self, hero: HeroId, goal: Goal) -> Vec<Rule> {
        use Purpose::*;
        let order: &[Purpose] = match goal {
            Goal::Reliable => &[Aid, Guard, Interrupt, Strike],
            Goal::Balanced => &[Interrupt, Aid, Strike, Guard],
            Goal::Risk => &[Strike, Interrupt, Guard, Aid],
            // Игрок явно выбрал испытание без автоматической помощи и защиты.
            Goal::Challenge => &[Strike, Interrupt],
        };
        let Some(skills) = self.known.get(&hero) else {
            return Vec::new();
        };
        order
            .iter()
            .filter_map(|purpose| {
                let (&skill, _) = skills
                    .iter()
                    .find(|&(skill, kind)| purpose == kind && self.check(hero, *skill).is_ok())?;
                let when = match purpose {
                    Aid => Condition::AllyWounded,
                    Guard => Condition::IncomingThreat,
                    Interrupt => Condition::Interruptible,
                    Strike => Condition::Always,
                };
                Some(Rule { when, skill })
            })
            .take(MAX_RULES)
            .collect()
    }
}

#[derive(Clone, Debug, Default, Eq, PartialEq)]
pub struct Policy {
    start: Option<NonZeroU64>,
    rules: BTreeMap<HeroId, Vec<Rule>>,
}

impl Policy {
    pub fn effective_from(&self) -> Option<NonZeroU64> {
        self.start
    }

    /// None означает прежнее поведение. Пустой список явно оставляет базовую атаку.
    pub fn rules(&self, hero: HeroId) -> Option<&[Rule]> {
        self.rules.get(&hero).map(Vec::as_slice)
    }
}

#[derive(Clone, Debug, Eq, PartialEq)]
pub struct Plan {
    pub formation: Formation,
    pub equipment: Equipment,
    pub policy: Policy,
}

/// Рабочий срез для одной операции владельца. Поколение меняется при смене сеанса.
#[derive(Clone, Debug, Eq, PartialEq)]
pub struct Setup {
    pub generation: u64,
    pub revision: u64,
    pub next_encounter: NonZeroU64,
    pub phase: Phase,
    pub limits: Limits,
    pub plan: Plan,
}

/// Оценки в одной шкале, чем больше, тем лучше. Среди вариантов следует передать и
/// текущий, если он участвует в сравнении. При равенстве сохраняем порядок входа.
#[derive(Clone, Debug, Eq, PartialEq)]
pub struct Candidate {
    pub positions: Slots,
    pub equipment: Equipment,
    pub safety: u16,
    pub tempo: u16,
}

impl Candidate {
    fn rank(&self, goal: Goal) -> (u16, u16) {
        let (s, t) = (self.safety, self.tempo);
        match goal {
            Goal::Reliable => (s, t),
            // Сначала усиливаем слабую сторону.
            Goal::Balanced => (s.min(t), s.max(t)),
            Goal::Risk => (t, s),
            // Лишь по явному запросу выбираем наименьшую защищённость.
            Goal::Challenge => (u16::MAX - s, t),
        }
    }
}

#[derive(Clone, Debug, Eq, PartialEq)]
pub struct Request {
    pub goal: Goal,
    /// Без оценок оставляем строй и вещи как есть.
    pub candidates: Vec<Candidate>,
    /// Замена списка целиком с сохранением указанного игроком порядка.
    pub overrides: BTreeMap<HeroId, Vec<Rule>>,
}

#[derive(Clone, Debug, Eq, PartialEq)]
pub enum Assessment {
    InsufficientData,
    /// Сравнение двух сторон одного варианта, без процентов успеха.
    Rated {
        index: usize,
        safety: u16,
        tempo: u16,
    },
}

#[derive(Debug)]
pub struct Preview {
    before: Setup,
    after: Plan,
    goal: Goal,
    assessment: Assessment,
    rejected: Vec<(usize, Conflict)>,
}

#[derive(Debug)]
pub struct Undo {
    expected: Setup,
    previous: Plan,
}

impl Preview {
    pub fn goal(&self) -> Goal {
        self.goal
    }

    pub fn assessment(&self) -> &Assessment {
        &self.assessment
    }

    pub fn rejected(&self) -> &[(usize, Conflict)] {
        &self.rejected
    }

    pub fn before(&self) -> &Plan {
        &self.before.plan
    }

    pub fn after(&self) -> &Plan {
        &self.after
    }

    /// Закрытый одноразовый просмотр. Отмена до подтверждения — drop.
    pub fn confirm(self, current: &mut Setup) -> Result<Undo, Conflict> {
        current
            .replace(self.before, self.after)
            .map(|previous| Undo {
                expected: current.clone(),
                previous,
            })
    }
}

impl Undo {
    pub fn revert(self, current: &mut Setup) -> Result<(), Conflict> {
        current.replace(self.expected, self.previous).map(drop)
    }
}

impl Setup {
    fn replace(&mut self, expected: Setup, next: Plan) -> Result<Plan, Conflict> {
        if *self != expected {
            return Err(Conflict::Stale);
        }
        self.revision = self
            .revision
            .checked_add(1)
            .ok_or(Conflict::RevisionExhausted)?;
        Ok(std::mem::replace(&mut self.plan, next))
    }

    fn check_layout(
        &self,
        candidate: &Candidate,
        mut remaining: BTreeMap<ItemId, Slot>,
    ) -> Result<Formation, Conflict> {
        let current = &self.plan.formation;
        let heroes: Vec<_> = current.participants().collect();
        let roster = Roster {
            available: &heroes,
            limit: heroes.len(),
        };
        if candidate.positions.iter().flatten().count() != heroes.len() {
            return Err(Conflict::ParticipantsChanged);
        }
        let next = Formation::restore(candidate.positions, roster).map_err(Conflict::Formation)?;
        if self.phase == Phase::ActiveAttempt
            && (current != &next || self.plan.equipment != candidate.equipment)
        {
            return Err(Conflict::ActiveAttempt);
        }
        for position in Position::ALL {
            if current.hero_at(position) == next.hero_at(position) {
                continue;
            }
            if self.limits.fixed_positions.contains(&position) {
                return Err(Conflict::FixedPosition(position));
            }
            if let Some(hero) = current.hero_at(position)
                && self.limits.fixed_heroes.contains(&hero)
            {
                return Err(Conflict::FixedHero(hero));
            }
        }
        for (&(hero, slot), &item) in &self.plan.equipment {
            if candidate.equipment.get(&(hero, slot)) != Some(&item) {
                if self.limits.pinned.contains(&item) {
                    return Err(Conflict::Pinned(item));
                }
                if self.limits.busy.contains(&item) {
                    return Err(Conflict::Occupied(item));
                }
            }
        }
        if self.plan.equipment.keys().ne(candidate.equipment.keys()) {
            return Err(Conflict::InvalidEquipment);
        }
        for (&(_, slot), &item) in &candidate.equipment {
            if remaining.remove(&item) != Some(slot) {
                return Err(Conflict::InvalidEquipment);
            }
        }
        Ok(next)
    }

    /// При полном конфликте возвращает первую причину в порядке входа.
    /// При частичном — выбранный вариант и причины пропуска недопустимых.
    pub fn preview(&self, mut request: Request) -> Result<Preview, Conflict> {
        if self.phase == Phase::Busy {
            return Err(Conflict::Busy);
        }
        let mut items = BTreeMap::new();
        for (&(hero, slot), &item) in &self.plan.equipment {
            if !self.plan.formation.participants().any(|id| id == hero)
                || items.insert(item, slot).is_some()
            {
                return Err(Conflict::InvalidEquipment);
            }
        }
        let mut after = self.plan.clone();
        let mut assessment = Assessment::InsufficientData;
        let mut rejected = Vec::new();
        let mut best = None;
        for (index, candidate) in request.candidates.into_iter().enumerate() {
            match self.check_layout(&candidate, items.clone()) {
                Err(reason) => rejected.push((index, reason)),
                Ok(formation) => {
                    let rank = candidate.rank(request.goal);
                    if best.is_none_or(|score| rank > score) {
                        best = Some(rank);
                        after.formation = formation;
                        after.equipment = candidate.equipment;
                        assessment = Assessment::Rated {
                            index,
                            safety: candidate.safety,
                            tempo: candidate.tempo,
                        };
                    }
                }
            }
        }
        if best.is_none() && !rejected.is_empty() {
            return Err(rejected.remove(0).1);
        }
        let mut rules = BTreeMap::new();
        for hero in after.formation.participants() {
            let list = request
                .overrides
                .remove(&hero)
                .unwrap_or_else(|| self.limits.recommend(hero, request.goal));
            if list.len() > MAX_RULES {
                return Err(Conflict::TooManyRules(hero));
            }
            for rule in &list {
                self.limits.check(hero, rule.skill)?;
            }
            rules.insert(hero, list);
        }
        if let Some((hero, _)) = request.overrides.first_key_value() {
            return Err(Conflict::Outsider(*hero));
        }
        after.policy = Policy {
            start: Some(self.next_encounter),
            rules,
        };
        Ok(Preview {
            before: self.clone(),
            after,
            goal: request.goal,
            assessment,
            rejected,
        })
    }
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Action {
    Attack,
    Use(Skill),
}

/// Состояние в момент выбора. В ready только применимые сейчас умения
/// с доступной целью, ресурсами и завершившейся перезарядкой.
#[derive(Clone, Debug, Default, Eq, PartialEq)]
pub struct Frame {
    pub ally_wounded: bool,
    pub incoming_threat: bool,
    pub interruptible: bool,
    pub ready: BTreeSet<Skill>,
    pub legacy_skill: Option<Skill>,
}

impl Frame {
    fn matches(&self, condition: Condition) -> bool {
        match condition {
            Condition::Always => true,
            Condition::AllyWounded => self.ally_wounded,
            Condition::IncomingThreat => self.incoming_threat,
            Condition::Interruptible => self.interruptible,
        }
    }
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Source {
    Manual,
    /// Индекс с нуля в показанном списке.
    Rule(usize),
    Legacy,
    Fallback,
}

#[derive(Clone, Debug, Eq, PartialEq)]
pub enum Skip {
    Condition,
    Unavailable(Conflict),
}

#[derive(Clone, Debug, Eq, PartialEq)]
pub struct Decision {
    pub action: Action,
    pub source: Source,
    pub skipped: Vec<(Source, Skip)>,
}

/// Снимок для текущей встречи. Очередь шагов и исполнение остаются у боя.
#[derive(Debug)]
pub struct Controls {
    formation: Formation,
    limits: Limits,
    policy: Policy,
    manual: Option<(HeroId, Action)>,
}

impl Setup {
    pub fn begin(&self, encounter: NonZeroU64) -> Result<Controls, Conflict> {
        if let Some(start) = self.plan.policy.start {
            if encounter < start {
                return Err(Conflict::TooEarly(start));
            }
            if self.plan.formation.participants().count() != self.plan.policy.rules.len()
                || self
                    .plan
                    .formation
                    .participants()
                    .any(|hero| self.plan.policy.rules(hero).is_none())
            {
                return Err(Conflict::ParticipantsChanged);
            }
        }
        Ok(Controls {
            formation: self.plan.formation.clone(),
            limits: self.limits.clone(),
            policy: self.plan.policy.clone(),
            manual: None,
        })
    }
}

impl Controls {
    fn participant(&self, hero: HeroId) -> Result<(), Conflict> {
        if !self.formation.participants().any(|id| id == hero) {
            return Err(Conflict::Outsider(hero));
        }
        Ok(())
    }

    /// Один приказ с паузы. Его проверяют повторно в момент действия героя.
    pub fn order(&mut self, hero: HeroId, action: Action) -> Result<(), Conflict> {
        self.participant(hero)?;
        if let Some((pending, _)) = self.manual {
            return Err(Conflict::ManualPending(pending));
        }
        if let Action::Use(skill) = action {
            self.limits.check(hero, skill)?;
        }
        self.manual = Some((hero, action));
        Ok(())
    }

    fn available(&self, hero: HeroId, skill: Skill, frame: &Frame) -> Result<(), Conflict> {
        self.limits.check(hero, skill)?;
        if !frame.ready.contains(&skill) {
            return Err(Conflict::NotReady(skill));
        }
        Ok(())
    }

    /// Вызывать для свободного участника, которому уже разрешена базовая атака.
    pub fn decide(&mut self, hero: HeroId, frame: &Frame) -> Result<Decision, Conflict> {
        self.participant(hero)?;
        let mut skipped = Vec::new();
        if let Some((_, action)) = self.manual.take_if(|(id, _)| *id == hero) {
            let check = match action {
                Action::Attack => Ok(()),
                Action::Use(skill) => self.available(hero, skill, frame),
            };
            match check {
                Ok(()) => {
                    return Ok(Decision {
                        action,
                        source: Source::Manual,
                        skipped,
                    });
                }
                Err(reason) => skipped.push((Source::Manual, Skip::Unavailable(reason))),
            }
        }

        let legacy = frame.legacy_skill.map(|skill| Rule {
            when: Condition::Always,
            skill,
        });
        let rules = self.policy.rules(hero);
        for (index, rule) in rules.unwrap_or(legacy.as_slice()).iter().enumerate() {
            let source = if rules.is_some() {
                Source::Rule(index)
            } else {
                Source::Legacy
            };
            if !frame.matches(rule.when) {
                skipped.push((source, Skip::Condition));
            } else if let Err(reason) = self.available(hero, rule.skill, frame) {
                skipped.push((source, Skip::Unavailable(reason)));
            } else {
                return Ok(Decision {
                    action: Action::Use(rule.skill),
                    source,
                    skipped,
                });
            }
        }
        Ok(Decision {
            action: Action::Attack,
            source: Source::Fallback,
            skipped,
        })
    }
}

#[cfg(test)]
#[path = "tactics/tests.rs"]
mod tests;
