//! Один шаг прототипа — обмен ударами с одним противником. Живые герои
//! атакуют в порядке строя до победы. Если противник выжил, он отвечает один
//! раз. Замах и контакт пока в одном шаге. Время и паузу задаёт вызывающий.
//! Итог встречи получает владелец попытки. Только он решает, когда вызывать
//! PartyState::finish или PartyState::leave, в том числе при исчерпании лимита.

use crate::{
    formation::{Formation, Position},
    ids::HeroId,
    party_state::{Battle, Ticket},
    stats::{Contact, Stats, Target},
};

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct Enemy {
    pub target: Target,
    pub damage: u32,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Error {
    InvalidBaseHp,
    InvalidEnemy,
    InvalidLimit,
    InvalidParty,
    InvalidHealer,
    AlreadyStarted,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Outcome {
    Victory,
    Defeat,
    StepLimit,
}

#[derive(Debug, Eq, PartialEq)]
pub struct Finished {
    pub ticket: Ticket,
    pub outcome: Outcome,
}

#[derive(Debug, Eq, PartialEq)]
pub struct Counter {
    pub position: Position,
    pub hero: HeroId,
    pub contact: Contact,
}

#[derive(Debug, Eq, PartialEq)]
pub struct Frame {
    /// Номер шага с нуля, как в SDK.
    pub tick: u64,
    pub attacks: Vec<(HeroId, Contact)>,
    /// Остаток HP в контакте относится к моменту удара, до лечения.
    pub counter: Option<Counter>,
    /// Фактически восстановленные HP в порядке мест строя, без нулей.
    pub heals: Vec<(HeroId, u32)>,
    pub finished: Option<Finished>,
}

#[derive(Debug)]
struct Fighter {
    id: HeroId,
    stats: Stats,
    max_hp: u32,
    target: Target,
}

#[derive(Debug)]
pub struct Encounter {
    ticket: Option<Ticket>,
    formation: Formation,
    fighters: Vec<Fighter>,
    healer: Option<HeroId>,
    enemy: Enemy,
    steps: u64,
    limit: u64,
}

impl Encounter {
    /// При отказе возвращаем ключ, чтобы владелец мог закрыть вход в бой.
    /// Для досрочного выхода владелец сохраняет battle.ticket перед вызовом.
    pub fn new(
        battle: Battle,
        enemy: Enemy,
        base_hp: u32,
        limit: u64,
    ) -> Result<Self, (Ticket, Error)> {
        let Battle {
            ticket,
            plan,
            mut stats,
        } = battle;
        if base_hp == 0 {
            return Err((ticket, Error::InvalidBaseHp));
        }
        if enemy.target.hp == 0 || enemy.damage == 0 {
            return Err((ticket, Error::InvalidEnemy));
        }
        if limit == 0 {
            return Err((ticket, Error::InvalidLimit));
        }

        let formation = plan.formation;
        if stats.len() != formation.participants().count() {
            return Err((ticket, Error::InvalidParty));
        }
        let mut fighters = Vec::with_capacity(stats.len());
        for id in formation.participants() {
            let index = stats
                .iter()
                .position(|&(hero, _)| hero == id)
                .ok_or((ticket, Error::InvalidParty))?;
            let (_, stats) = stats.swap_remove(index);
            let target = Target {
                hp: stats.start_hp(base_hp),
                shield: 0,
            };
            fighters.push(Fighter {
                id,
                stats,
                max_hp: target.hp,
                target,
            });
        }
        Ok(Self {
            ticket: Some(ticket),
            formation,
            fighters,
            healer: None,
            enemy,
            steps: 0,
            limit,
        })
    }

    /// По умолчанию лечения нет. До первого шага владелец боя может назначить
    /// или заменить одного лечащего из текущего строя. Отказ сохраняет выбор.
    pub fn set_healer(&mut self, id: HeroId) -> Result<(), Error> {
        if self.steps != 0 {
            return Err(Error::AlreadyStarted);
        }
        if self.hp(id).is_none() {
            return Err(Error::InvalidHealer);
        }
        self.healer = Some(id);
        Ok(())
    }

    /// Для выбывшего героя возвращаем Some(0), для отсутствующего — None.
    pub fn hp(&self, hero: HeroId) -> Option<u32> {
        self.fighters
            .iter()
            .find(|f| f.id == hero)
            .map(|f| f.target.hp)
    }

    pub fn enemy(&self) -> Target {
        self.enemy.target
    }

    /// Кому достанется ответ, если противник переживёт атаки отряда.
    pub fn next_target(&self) -> Option<(Position, HeroId)> {
        self.ticket?;
        self.formation
            .first_target(|id| self.hp(id).is_some_and(|hp| hp > 0))
    }

    /// После ответа врага на каждом третьем шаге (tick 2, 5, 8, …) живой
    /// лечащий восстанавливает до 2 HP всем живым в обоих рядах, включая себя.
    /// Последний шаг выдаёт ключ вместе с исходом без лечения. Дальше шагов нет.
    pub fn step(&mut self) -> Option<Frame> {
        let ticket = self.ticket?;
        let tick = self.steps;
        let mut attacks = Vec::with_capacity(self.fighters.len());
        for fighter in &self.fighters {
            if fighter.target.hp == 0 {
                continue;
            }
            // Число живых целей на стороне противника, включая саму цель.
            let contact = fighter.stats.basic_contact(1, &mut self.enemy.target);
            attacks.push((fighter.id, contact));
            if self.enemy.target.hp == 0 {
                break;
            }
        }

        let counter = if self.enemy.target.hp > 0 {
            let (position, hero) = self.next_target().expect("до ответа отряд ещё жив");
            let fighter = self
                .fighters
                .iter_mut()
                .find(|f| f.id == hero)
                .expect("цель выбрана из живых участников");
            Some(Counter {
                position,
                hero,
                contact: fighter.target.hit(self.enemy.damage),
            })
        } else {
            None
        };

        self.steps += 1;
        let outcome = if self.enemy.target.hp == 0 {
            Some(Outcome::Victory)
        } else if self.next_target().is_none() {
            Some(Outcome::Defeat)
        } else if self.steps == self.limit {
            Some(Outcome::StepLimit)
        } else {
            None
        };
        let heals = if outcome.is_none() && self.steps.is_multiple_of(3) {
            self.heal_party()
        } else {
            Vec::new()
        };
        let finished = outcome.map(|outcome| {
            self.ticket = None;
            Finished { ticket, outcome }
        });
        Some(Frame {
            tick,
            attacks,
            counter,
            heals,
            finished,
        })
    }

    fn heal_party(&mut self) -> Vec<(HeroId, u32)> {
        let mut heals = Vec::new();
        if self.healer.and_then(|id| self.hp(id)).unwrap_or(0) == 0 {
            return heals;
        }
        for fighter in &mut self.fighters {
            let hp = &mut fighter.target.hp;
            if *hp == 0 || *hp == fighter.max_hp {
                continue;
            }
            let restored = (fighter.max_hp - *hp).min(2);
            *hp += restored;
            heals.push((fighter.id, restored));
        }
        heals
    }
}

#[cfg(test)]
#[path = "party_encounter/tests.rs"]
mod tests;

#[cfg(test)]
#[path = "party_encounter/healing_tests.rs"]
mod healing_tests;
