//! Одна встреча. Владелец сеанса сам решает, к какой точке применить итог.
//! tick снимка — число выполненных шагов, tick события — номер шага с нуля.

use guild_core::{
    Encounter, Playback,
    battle::{Attack, BattleCommand, Enemy, Rejection, WINDUP_TICKS},
    route::encounter,
};
use guild_sdk::{Mechanic, Step};
use guild_systems::{
    campaign::{ENCOUNTERS, FOUNDER, State},
    stats::{Stats, Target, stats},
};
use serde_json::{Value, json};

// В R01 интервал после контакта приватный (guild_core::battle).
const RECOVERY_TICKS: u64 = 14;
const SHIELD: u32 = 24;
const COOLDOWN_TICKS: u64 = 180;

pub struct Arena {
    encounter: Encounter<Combat>,
    visible: Snapshot,
    route: u8,
}

#[derive(Clone)]
struct Foe {
    base: Enemy,
    health: Target,
    max_shield: u32,
}

#[derive(Clone, Copy)]
enum Ability {
    Ready,
    Queued(u32),
    Cooling(u64),
}

#[derive(Clone, Copy)]
enum Order {
    Manual(BattleCommand),
    Auto(bool),
}

#[derive(Clone, Copy)]
enum Phase {
    Hero,
    Enemy(u32),
    Windup(Attack),
    Finished { won: bool, steps: u64 },
}

#[derive(Clone)]
struct Snapshot {
    hero: Target,
    hero_max: u32,
    targets: Vec<Foe>,
    selected: u32,
    ability: Ability,
    automatic: bool,
    phase: Phase,
}

struct Combat {
    stats: Stats,
    state: Snapshot,
    next_action: u64,
}

impl Arena {
    pub fn new(s: &State) -> Result<Self, String> {
        s.validate()?;
        let point = s.active.ok_or("Нет активной встречи.")?;
        let route = s.trails.current;
        let mut setup = encounter(point.encounter).ok_or("Неизвестная встреча.")?;
        let enemy = |id, hp, damage| Enemy { id, hp, damage };
        // У каждого маршрута свой порядок угроз. Последний зал всегда с одной целью.
        setup.enemies = match (route, point.encounter) {
            (0, _) => setup.enemies,
            (1, 1) => vec![enemy(1, 28, 5), enemy(2, 31, 2)],
            (1, 2) => vec![enemy(1, 37, 3), enemy(2, 29, 4)],
            (1, 3) => vec![enemy(1, 76, 4)],
            (2, 1) => vec![enemy(1, 41, 4), enemy(2, 40, 3)],
            (2, 2) => vec![enemy(1, 34, 6), enemy(2, 57, 3)],
            (2, 3) => vec![enemy(1, 104, 4)],
            _ => return Err("Неизвестный маршрут.".into()),
        };
        let gear = s
            .inventory
            .equipped(FOUNDER)
            .ok_or("Снаряжение недоступно.")?;
        let stats = stats(gear, &s.progress);
        let hero_max = stats.start_hp(setup.hero_hp);
        let selected = setup.enemies.first().ok_or("Нет целей.")?.id;
        let shield = if point.encounter == ENCOUNTERS {
            [SHIELD, 32, 48][usize::from(route)]
        } else {
            0
        };
        if hero_max == 0 || stats.attack() == 0 {
            return Err("Недопустимые параметры героя.".into());
        }
        let mut targets = Vec::<Foe>::new();
        for base in setup.enemies {
            if base.hp <= shield || base.damage == 0 || targets.iter().any(|e| e.base.id == base.id)
            {
                return Err("Недопустимые параметры цели.".into());
            }
            targets.push(Foe {
                base,
                health: Target {
                    hp: base.hp - shield,
                    shield,
                },
                max_shield: shield,
            });
        }
        let visible = Snapshot {
            hero: Target {
                hp: hero_max,
                shield: 0,
            },
            hero_max,
            targets,
            selected,
            ability: Ability::Ready,
            automatic: false,
            phase: Phase::Hero,
        };
        let combat = Combat {
            stats,
            state: visible.clone(),
            next_action: 0,
        };
        Ok(Self {
            route,
            encounter: Encounter::new(combat, 17),
            visible,
        })
    }

    pub fn result(&self) -> Option<(bool, u64)> {
        match self.visible.phase {
            Phase::Finished { won, steps } => Some((won, steps)),
            _ => None,
        }
    }

    pub fn view(&self) -> Value {
        let state = &self.visible;
        let result = self.result();
        let tick = result.map_or_else(|| self.encounter.next_tick().0, |(_, steps)| steps);
        let remaining = match state.ability {
            Ability::Cooling(until) => until.saturating_sub(tick),
            _ => 0,
        };
        let targets = state
            .targets
            .iter()
            .map(|e| {
                json!({
                    "id": e.base.id, "hp": e.health.hp, "max_hp": e.base.hp - e.max_shield,
                    "shield": e.health.shield, "max_shield": e.max_shield,
                })
            })
            .collect();
        let mut view = json!({
            "tick": tick, "hero_hp": state.hero.hp, "hero_max": state.hero_max,
            "route_id":self.route,"location":crate::session::atlas::TITLES[self.route as usize],
            "selected": state.selected, "finished": result.is_some(),
            "can_strike": result.is_none() && matches!(state.ability, Ability::Ready),
            "auto_strike":state.automatic, "cooldown_ticks":remaining,
            "cooldown_total":COOLDOWN_TICKS,
        });
        view["targets"] = Value::Array(targets);
        view
    }

    pub fn select(&mut self, id: u32) -> bool {
        self.issue(BattleCommand::Select(id))
    }

    pub fn strike(&mut self, id: u32) -> bool {
        self.issue(BattleCommand::PowerStrike(id))
    }

    pub fn strike_selected(&mut self) -> bool {
        self.strike(self.visible.selected)
    }

    pub fn set_auto(&mut self, enabled: bool) -> bool {
        if self.result().is_some() {
            return false;
        }
        if self.visible.automatic != enabled {
            self.visible.automatic = enabled;
            self.encounter.issue(Order::Auto(enabled));
        }
        true
    }

    fn issue(&mut self, command: BattleCommand) -> bool {
        // На паузе виден выбор игрока. Сама механика примет приказы на первом шаге.
        if self.result().is_some() || self.visible.apply(command).is_err() {
            return false;
        }
        self.encounter.issue(Order::Manual(command));
        true
    }

    pub fn pulse(&mut self, speed: u8) -> Result<Value, String> {
        let playback = match speed {
            0 => Playback::Paused,
            1 => Playback::Normal,
            2 => Playback::Double,
            4 => Playback::Quad,
            _ => return Err("Недопустимая скорость боя.".into()),
        };
        let mut events = Vec::new();
        if self.result().is_none() {
            for (snapshot, batch) in self.encounter.pulse(playback).into_iter().flatten() {
                self.visible = snapshot;
                events.extend(batch);
            }
            if self.result().is_none() {
                self.visible.refresh(self.encounter.next_tick().0);
            }
        }
        let mut view = self.view();
        view["events"] = Value::Array(events);
        Ok(view)
    }
}

impl Snapshot {
    // На границе шага ручной приказ уже доступен, в том числе на паузе.
    fn refresh(&mut self, tick: u64) {
        if matches!(self.ability, Ability::Cooling(until) if tick >= until) {
            self.ability = Ability::Ready;
        }
    }

    fn alive(&self) -> impl Iterator<Item = &Foe> {
        self.targets.iter().filter(|e| e.health.hp > 0)
    }

    fn is_alive(&self, id: u32) -> bool {
        self.alive().any(|e| e.base.id == id)
    }

    fn apply(&mut self, command: BattleCommand) -> Result<(), Rejection> {
        let (BattleCommand::Select(id) | BattleCommand::PowerStrike(id)) = command;
        if !self.is_alive(id) {
            return Err(Rejection::TargetUnavailable);
        }
        match command {
            BattleCommand::Select(_) => self.selected = id,
            BattleCommand::PowerStrike(_) if matches!(self.ability, Ability::Ready) => {
                self.ability = Ability::Queued(id);
            }
            BattleCommand::PowerStrike(_) => return Err(Rejection::AbilityUnavailable),
        }
        Ok(())
    }

    fn contact(&mut self, stats: &Stats, attack: Attack, tick: u64, events: &mut Vec<Value>) {
        let alive = self.alive().count();
        let (Attack::Counter(id) | Attack::Basic(id) | Attack::PowerStrike(id)) = attack;
        let foe = self
            .targets
            .iter_mut()
            .find(|e| e.base.id == id)
            .expect("цель зафиксирована при замахе");
        let hit = match attack {
            Attack::Counter(_) => self.hero.hit(foe.base.damage),
            Attack::Basic(_) => stats.basic_contact(alive, &mut foe.health),
            Attack::PowerStrike(_) => foe.health.hit(stats.attack().saturating_mul(2)),
        };
        // damage — потеря HP, как в R01. Поглощённую часть показываем отдельно.
        let mut event = attack_event("contact", attack);
        event["damage"] = hit.hp_loss.into();
        event["hp"] = hit.remaining.hp.into();
        event["shield_loss"] = hit.shield_loss.into();
        event["shield"] = hit.remaining.shield.into();
        events.push(event);

        if let Ability::Queued(id) = self.ability
            && !self.is_alive(id)
        {
            self.ability = Ability::Ready;
            events.push(rejected(
                BattleCommand::PowerStrike(id),
                Rejection::TargetUnavailable,
            ));
        }
        let first = self.alive().next().map(|e| e.base.id);
        let Some(id) = first.filter(|_| self.hero.hp > 0) else {
            let won = self.hero.hp > 0;
            self.phase = Phase::Finished {
                won,
                steps: tick + 1,
            };
            events.push(
                json!({"kind": "finished", "outcome": if won { "victory" } else { "defeat" }}),
            );
            return;
        };
        if !self.is_alive(self.selected) {
            self.selected = id;
            events.push(json!({"kind": "selected", "target_id": id}));
        }
        self.phase = match attack {
            Attack::Counter(_) => Phase::Hero,
            _ => Phase::Enemy(id),
        };
    }
}

impl Combat {
    fn advance(&mut self, tick: u64, events: &mut Vec<Value>) {
        let state = &mut self.state;
        let attack = match state.phase {
            Phase::Hero => match state.ability {
                Ability::Queued(id) => Attack::PowerStrike(id),
                Ability::Ready if state.automatic => Attack::PowerStrike(state.selected),
                _ => Attack::Basic(state.selected),
            },
            Phase::Enemy(id) => Attack::Counter(id),
            Phase::Windup(attack) => {
                state.contact(&self.stats, attack, tick, events);
                self.next_action = tick + RECOVERY_TICKS;
                return;
            }
            Phase::Finished { .. } => return,
        };
        if matches!(attack, Attack::PowerStrike(_)) {
            state.ability = Ability::Cooling(tick.saturating_add(COOLDOWN_TICKS));
        }
        state.phase = Phase::Windup(attack);
        self.next_action = tick + WINDUP_TICKS;
        events.push(attack_event("started", attack));
    }
}

impl Mechanic for Combat {
    type Command = Order;
    // Encounter владеет механикой. Возвращаем снимок только на шагах с изменениями.
    type Output = Option<(Snapshot, Vec<Value>)>;

    fn step(&mut self, step: &mut Step<'_>, commands: &[Order]) -> Self::Output {
        let tick = step.tick.0;
        let state = &mut self.state;
        if matches!(state.phase, Phase::Finished { .. }) {
            return None;
        }
        let mut events = Vec::new();
        state.refresh(tick);
        for &order in commands {
            let command = match order {
                Order::Manual(command) => command,
                Order::Auto(enabled) => {
                    state.automatic = enabled;
                    continue;
                }
            };
            events.push(match state.apply(command) {
                Err(reason) => rejected(command, reason),
                Ok(()) => match command {
                    BattleCommand::Select(id) => json!({"kind": "selected", "target_id": id}),
                    BattleCommand::PowerStrike(id) => {
                        attack_event("queued", Attack::PowerStrike(id))
                    }
                },
            });
        }
        if tick >= self.next_action {
            self.advance(tick, &mut events);
        }
        if events.is_empty() {
            return None;
        }
        for event in &mut events {
            event["tick"] = tick.into();
        }
        Some((self.state.clone(), events))
    }
}

fn attack_event(kind: &str, attack: Attack) -> Value {
    let (name, id) = match attack {
        Attack::Basic(id) => ("basic", id),
        Attack::PowerStrike(id) => ("power_strike", id),
        Attack::Counter(id) => ("counter", id),
    };
    json!({"kind": kind, "attack": name, "target_id": id})
}

fn rejected(command: BattleCommand, reason: Rejection) -> Value {
    let mut event = match command {
        BattleCommand::Select(id) => json!({"kind": "rejected", "target_id": id}),
        BattleCommand::PowerStrike(id) => attack_event("rejected", Attack::PowerStrike(id)),
    };
    event["reason"] = match reason {
        Rejection::TargetUnavailable => "target_unavailable",
        Rejection::AbilityUnavailable => "ability_unavailable",
    }
    .into();
    event
}

#[cfg(test)]
mod tests;
