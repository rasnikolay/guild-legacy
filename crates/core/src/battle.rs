//! A single encounter reports its outcome. Only the campaign may grant rewards.

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum BattleOutcome {
    Victory,
    Defeat,
}

use guild_sdk::{Mechanic, Step};

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Enemy {
    pub id: u32,
    pub hp: u32,
    pub damage: u32,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum BattleCommand {
    Select(u32),
    PowerStrike(u32),
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Rejection {
    TargetUnavailable,
    AbilityUnavailable,
}

/// The ID always identifies the enemy involved in the exchange.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Attack {
    Basic(u32),
    PowerStrike(u32),
    Counter(u32),
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum BattleEvent {
    Selected(u32),
    QueuedPowerStrike(u32),
    Rejected(BattleCommand, Rejection),
    Started(Attack),
    /// Actual health lost and health left on the recipient.
    Contact {
        attack: Attack,
        damage: u32,
        hp: u32,
    },
    Finished(BattleOutcome),
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, thiserror::Error)]
pub enum InvalidBattle {
    #[error("expected positive health and damage")]
    InvalidStats,
    #[error("expected at least one enemy")]
    EmptyGroup,
    #[error("duplicate enemy ID {0}")]
    DuplicateId(u32),
}

enum Ability {
    Ready,
    Queued(u32),
    Spent,
}

enum Phase {
    Hero,
    Enemy,
    Windup(Attack),
    Finished,
}

/// Prototype timing in simulation ticks. One group response per hero attack.
pub const WINDUP_TICKS: u64 = 16;
pub(crate) const RECOVERY_TICKS: u64 = 14;

pub struct Battle {
    hero_hp: u32,
    damage: u32,
    enemies: Vec<Enemy>,
    selected: u32,
    ability: Ability,
    phase: Phase,
    next_action: u64,
}

impl Battle {
    /// Input order breaks ties. IDs remain stable when enemies fall.
    pub fn new(hero_hp: u32, damage: u32, enemies: Vec<Enemy>) -> Result<Self, InvalidBattle> {
        let selected = enemies.first().ok_or(InvalidBattle::EmptyGroup)?.id;
        if hero_hp == 0 || damage == 0 || enemies.iter().any(|e| e.hp == 0 || e.damage == 0) {
            return Err(InvalidBattle::InvalidStats);
        }
        for (i, enemy) in enemies.iter().enumerate() {
            if enemies[..i].iter().any(|other| other.id == enemy.id) {
                return Err(InvalidBattle::DuplicateId(enemy.id));
            }
        }
        Ok(Self {
            hero_hp,
            damage,
            enemies,
            selected,
            ability: Ability::Ready,
            phase: Phase::Hero,
            next_action: 0,
        })
    }

    fn issue(&mut self, command: BattleCommand) -> BattleEvent {
        use BattleCommand::*;
        let (Select(id) | PowerStrike(id)) = command;
        if !self.enemies.iter().any(|e| e.id == id) {
            return BattleEvent::Rejected(command, Rejection::TargetUnavailable);
        }
        match command {
            Select(_) => {
                self.selected = id;
                BattleEvent::Selected(id)
            }
            PowerStrike(_) if matches!(self.ability, Ability::Ready) => {
                self.ability = Ability::Queued(id);
                BattleEvent::QueuedPowerStrike(id)
            }
            PowerStrike(_) => BattleEvent::Rejected(command, Rejection::AbilityUnavailable),
        }
    }

    fn contact(&mut self, attack: Attack, events: &mut Vec<BattleEvent>) {
        let (hp, damage) = match attack {
            Attack::Counter(_) => (&mut self.hero_hp, self.enemies[0].damage),
            Attack::Basic(id) | Attack::PowerStrike(id) => {
                let enemy = self
                    .enemies
                    .iter_mut()
                    .find(|e| e.id == id)
                    .expect("only this contact can remove its target");
                let damage = match attack {
                    Attack::PowerStrike(_) => self.damage.saturating_mul(2),
                    _ => self.damage,
                };
                (&mut enemy.hp, damage)
            }
        };
        let damage = damage.min(*hp);
        *hp -= damage;
        events.push(BattleEvent::Contact {
            attack,
            damage,
            hp: *hp,
        });

        self.enemies.retain(|e| e.hp > 0);
        if let Ability::Queued(id) = self.ability
            && !self.enemies.iter().any(|e| e.id == id)
        {
            self.ability = Ability::Ready;
            events.push(BattleEvent::Rejected(
                BattleCommand::PowerStrike(id),
                Rejection::TargetUnavailable,
            ));
        }
        if self.hero_hp == 0 || self.enemies.is_empty() {
            self.phase = Phase::Finished;
            events.push(BattleEvent::Finished(if self.hero_hp == 0 {
                BattleOutcome::Defeat
            } else {
                BattleOutcome::Victory
            }));
            return;
        }
        if !self.enemies.iter().any(|e| e.id == self.selected) {
            self.selected = self.enemies[0].id;
            events.push(BattleEvent::Selected(self.selected));
        }
        self.phase = match attack {
            Attack::Counter(_) => Phase::Hero,
            _ => Phase::Enemy,
        };
    }
}

impl Mechanic for Battle {
    type Command = BattleCommand;
    type Output = Vec<BattleEvent>;

    fn step(&mut self, step: &mut Step<'_>, commands: &[BattleCommand]) -> Self::Output {
        if matches!(self.phase, Phase::Finished) {
            return Vec::new();
        }
        let mut events: Vec<_> = commands.iter().map(|&cmd| self.issue(cmd)).collect();
        if step.tick.0 < self.next_action {
            return events;
        }
        let attack = match self.phase {
            Phase::Hero => match self.ability {
                Ability::Queued(id) => {
                    self.ability = Ability::Spent;
                    Attack::PowerStrike(id)
                }
                _ => Attack::Basic(self.selected),
            },
            Phase::Enemy => Attack::Counter(self.enemies[0].id),
            Phase::Windup(attack) => {
                self.contact(attack, &mut events);
                self.next_action = step.tick.0 + RECOVERY_TICKS;
                return events;
            }
            Phase::Finished => unreachable!(),
        };
        self.phase = Phase::Windup(attack);
        self.next_action = step.tick.0 + WINDUP_TICKS;
        events.push(BattleEvent::Started(attack));
        events
    }
}
