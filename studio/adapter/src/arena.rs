//! Одна встреча. Владелец сеанса сам решает, к какой точке применить итог.
//! tick снимка — число выполненных шагов, tick события — номер шага с нуля.

use guild_core::{
    battle::{Enemy, WINDUP_TICKS},
    route::{Setup, encounter},
};
use guild_sdk::{Mechanic, Simulation, Step};
use guild_systems::{
    campaign::{ENCOUNTERS, FOUNDER, State},
    stats::{Stats, Target, stats},
};
use serde_json::{Value, json};

mod continuation;
pub use continuation::{
    Advance, BattleCheckpoint, BattleReport, BattleState, CLASSIC_RULES, Plan, advance,
};
mod groups;
pub use groups::GROUP_RULES;
mod skills;
pub use skills::{BUILD_RULES, Branch, Build, Passive, Secondary};
use skills::{Brace, SECONDARY_TICKS, useful_change};
mod timeline;
use timeline::{Action, Clock, HERO, Move};

const RECOVERY_TICKS: u64 = 44;
const SHIELD: u32 = 24;
const COOLDOWN_TICKS: u64 = 180;
// Пробный предел на один приём в одной встрече. Применение к профилю — у владельца кампании.
const MASTERY_LIMIT: u32 = 3;

#[derive(Default, Clone, Copy, Debug, Eq, PartialEq, serde::Serialize)]
pub struct Uses {
    pub basic: u32,
    pub power_strike: u32,
    pub sweep: u32,
    pub brace_hit: u32,
}

impl Uses {
    /// Порядок счётчиков для Book::credit. Лимит применяет владелец записи.
    pub fn counts(self) -> [u32; 4] {
        [self.basic, self.power_strike, self.sweep, self.brace_hit]
    }

    pub fn mastery(self) -> Self {
        Self {
            basic: self.basic.min(MASTERY_LIMIT),
            power_strike: self.power_strike.min(MASTERY_LIMIT),
            sweep: self.sweep.min(MASTERY_LIMIT),
            brace_hit: self.brace_hit.min(MASTERY_LIMIT),
        }
    }
}

pub struct Arena {
    encounter: Simulation<Combat>,
    windups: Vec<Value>,
    plan: Plan,
    visible: Snapshot,
    preview: Option<u32>,
}

#[derive(Clone)]
struct Foe {
    base: Enemy,
    health: Target,
    max_shield: u32,
}

#[derive(Clone)]
struct Snapshot {
    hero: Target,
    hero_max: u32,
    targets: Vec<Foe>,
    selected: u32,
    cooldown_until: u64,
    secondary_until: u64,
    brace: Brace,
    brace_blocked: u32,
    result: Option<(bool, u64)>,
    useful: Uses,
    blocked: u32,
    interrupted: u32,
}

struct Combat {
    stats: Stats,
    state: Snapshot,
    clocks: Vec<Clock>,
    next_id: u64,
    varied: bool,
    build: Option<Build>,
}

impl Arena {
    pub fn new(s: &State) -> Result<Self, String> {
        s.validate()?;
        let point = s.active.ok_or("Нет активной встречи.")?;
        let route = s.trails.current;
        let gear = s
            .inventory
            .equipped(FOUNDER)
            .ok_or("Снаряжение недоступно.")?;
        let stats = stats(gear, &s.progress);
        Plan::new(route, point.encounter, stats, 17, CLASSIC_RULES)?.start()
    }

    fn from_plan(plan: Plan) -> Result<Self, String> {
        let route = plan.route;
        let mut setup = encounter(plan.room).ok_or("Неизвестная встреча.")?;
        let enemy = |id, hp, damage| Enemy { id, hp, damage };
        // У каждого маршрута свой порядок угроз. Последний зал всегда с одной целью.
        setup.enemies = match (route, plan.room) {
            (_, 2) if matches!(plan.rules_version, GROUP_RULES | BUILD_RULES) => {
                groups::crowd(route)
            }
            (0, _) => setup.enemies,
            (1, 1) => vec![enemy(1, 28, 5), enemy(2, 31, 2)],
            (1, 2) => vec![enemy(1, 37, 3), enemy(2, 29, 4)],
            (1, 3) => vec![enemy(1, 76, 4)],
            (2, 1) => vec![enemy(1, 41, 4), enemy(2, 40, 3)],
            (2, 2) => vec![enemy(1, 34, 6), enemy(2, 57, 3)],
            (2, 3) => vec![enemy(1, 104, 4)],
            _ => return Err("Неизвестный маршрут.".into()),
        };
        let shield = if plan.room == ENCOUNTERS {
            [SHIELD, 32, 48][usize::from(route)]
        } else {
            0
        };
        Self::from_setup(plan, setup, shield)
    }

    fn from_setup(plan: Plan, setup: Setup, shield: u32) -> Result<Self, String> {
        let stats = plan.stats.clone();
        let hero_max = stats
            .start_hp(setup.hero_hp)
            .saturating_add(plan.build.map_or(0, Build::health_bonus));
        if hero_max == 0 || stats.attack() == 0 {
            return Err("Недопустимые параметры героя.".into());
        }
        let mut targets = Vec::<Foe>::new();
        for base in setup.enemies {
            if base.id == HERO
                || base.hp <= shield
                || base.damage == 0
                || targets.iter().any(|e| e.base.id == base.id)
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
        let mut visible = Snapshot {
            hero: Target {
                hp: hero_max,
                shield: 0,
            },
            hero_max,
            targets,
            selected: HERO,
            cooldown_until: 0,
            secondary_until: 0,
            brace: Brace::default(),
            brace_blocked: 0,
            result: None,
            useful: Uses::default(),
            blocked: 0,
            interrupted: 0,
        };
        visible.selected = visible.priority().ok_or("Нет живых целей.")?;
        let varied = matches!(plan.rules_version, GROUP_RULES | BUILD_RULES);
        let mut clocks: Vec<_> = visible
            .targets
            .iter()
            .enumerate()
            .map(|(i, foe)| groups::clock(foe.base.id, i, visible.targets.len(), varied))
            .collect();
        clocks.push(Clock::new(HERO, RECOVERY_TICKS));
        let combat = Combat {
            stats,
            state: visible.clone(),
            clocks,
            next_id: 1,
            varied,
            build: plan.build,
        };
        Ok(Self {
            preview: None,
            encounter: Simulation::new(combat, plan.seed),
            plan,
            windups: Vec::new(),
            visible,
        })
    }

    pub fn result(&self) -> Option<(bool, u64)> {
        self.visible.result
    }

    pub fn useful_actions(&self) -> Uses {
        self.visible.useful
    }

    pub fn view(&self) -> Value {
        let state = &self.visible;
        let result = self.result();
        let tick = self.tick();
        let remaining = state.cooldown_until.saturating_sub(tick);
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
        let mastery = self.useful_actions().mastery();
        let mut view = json!({
            "tick": tick, "windups": self.windups, "hero_hp": state.hero.hp, "hero_max": state.hero_max,
            "rules_version":self.plan.rules_version, "room":self.plan.room,
            "route_id":self.plan.route,"location":crate::session::atlas::TITLES[self.plan.route as usize],
            "selected": self.preview.unwrap_or(state.selected), "finished": result.is_some(),
            "can_strike": false,
            "auto_strike":true, "cooldown_ticks":remaining,
            "cooldown_total":COOLDOWN_TICKS,
            "useful_actions":{"basic":state.useful.basic,"power_strike":state.useful.power_strike},
            "mastery":{"basic":mastery.basic,"power_strike":mastery.power_strike,"limit":MASTERY_LIMIT},
        });
        if let Some(build) = self.plan.build {
            view["build"] = json!(build);
            view["secondary_ticks"] = state.secondary_until.saturating_sub(tick).into();
            view["secondary_total"] = SECONDARY_TICKS.into();
            view["brace_remaining"] = state.brace.remaining.into();
            view["brace_blocked"] = state.brace_blocked.into();
            view["useful_actions"] = json!(state.useful);
            view["mastery"] = json!(mastery);
            view["mastery"]["limit"] = MASTERY_LIMIT.into();
        }
        view["targets"] = Value::Array(targets);
        view
    }

    // Старый интерфейс может подсветить цель на паузе. Подсветка не попадает
    // в расчёт, следующий шаг восстанавливает выбор героя.
    pub fn select(&mut self, id: u32) -> bool {
        if self.result().is_some() || !self.visible.alive().any(|e| e.base.id == id) {
            return false;
        }
        self.preview = Some(id);
        true
    }

    // Совместимость с запросом уже запланированного первого усиления.
    pub fn strike(&mut self, id: u32) -> bool {
        self.encounter.next_tick().0 == 0 && self.visible.alive().any(|e| e.base.id == id)
    }

    pub fn strike_selected(&mut self) -> bool {
        self.strike(self.preview.unwrap_or(self.visible.selected))
    }

    pub fn set_auto(&mut self, _enabled: bool) -> bool {
        self.result().is_none()
    }

    pub fn pulse(&mut self, speed: u8) -> Result<Value, String> {
        if !matches!(speed, 0 | 1 | 2 | 4) {
            return Err("Недопустимая скорость боя.".into());
        }
        let mut events = Vec::new();
        self.run(u64::from(speed), Some(&mut events));
        let mut view = self.view();
        view["events"] = Value::Array(events);
        Ok(view)
    }
}

impl Snapshot {
    fn alive(&self) -> impl Iterator<Item = &Foe> {
        self.targets.iter().filter(|e| e.health.hp > 0)
    }

    fn standing(&self, actor: u32) -> bool {
        if actor == HERO {
            self.hero.hp > 0
        } else {
            self.alive().any(|e| e.base.id == actor)
        }
    }

    fn priority(&self) -> Option<u32> {
        self.alive()
            .min_by_key(|e| (std::cmp::Reverse(e.base.damage), e.health.hp, e.base.id))
            .map(|e| e.base.id)
    }
}

impl Combat {
    fn begin(&mut self, tick: u64, events: &mut Vec<Value>) {
        for clock in &mut self.clocks {
            if !clock.ready(tick) || !self.state.standing(clock.actor) {
                continue;
            }
            let (skill, victims) = if clock.actor != HERO {
                (Move::Counter, vec![HERO])
            } else if tick >= self.state.cooldown_until {
                self.state.cooldown_until = tick + COOLDOWN_TICKS;
                let mut ids = vec![self.state.selected];
                ids.extend(
                    self.state
                        .alive()
                        .map(|e| e.base.id)
                        .filter(|id| *id != self.state.selected),
                );
                (Move::Power, ids)
            } else if let Some(attack) = self
                .build
                .and_then(|b| b.secondary_attack(&self.state, tick))
            {
                self.state.secondary_until = tick + SECONDARY_TICKS;
                attack
            } else {
                (Move::Basic, vec![self.state.selected])
            };
            events.push(clock.start(tick, self.next_id, skill, victims));
            self.next_id += 1;
        }
    }

    fn resolve(&mut self, due: &[Action], events: &mut Vec<Value>) {
        let alive = self.state.alive().count();
        // При перекрытии контратак герой прикрывается от первого удара сильнее единицы.
        let mut guard = due.iter().filter(|a| a.skill == Move::Counter).count() > 1;
        for action in due {
            let mut useful = false;
            let ordinary = if action.actor == HERO && action.skill != Move::Power {
                let primary = self
                    .state
                    .alive()
                    .find(|f| f.base.id == action.victims[0])
                    .expect("основная цель замаха");
                let shielded = primary.health.shield > 0;
                match self.build {
                    Some(build) => build.damage(&self.stats, alive, shielded),
                    None => self.stats.basic(alive, shielded),
                }
            } else {
                0
            };
            for (index, &victim) in action.victims.iter().enumerate() {
                let mut event = action.event("contact", victim);
                let enemy = if victim == HERO { action.actor } else { victim };
                let foe = self
                    .state
                    .targets
                    .iter_mut()
                    .find(|e| e.base.id == enemy)
                    .expect("участник зафиксирован в начале замаха");
                let before = foe.health;
                let hit = match action.skill {
                    Move::Counter => {
                        let brace = self.state.brace.absorb(
                            if self.state.hero.hp == 0 {
                                0
                            } else {
                                foe.base.damage
                            },
                            &mut self.state.useful,
                            &mut event,
                        );
                        self.state.brace_blocked += brace;
                        let automatic = u32::from(guard && foe.base.damage - brace > 1);
                        guard &= automatic == 0;
                        let blocked = brace + automatic;
                        self.state.blocked += blocked;
                        event["blocked"] = blocked.into();
                        self.state.hero.hit(foe.base.damage - blocked)
                    }
                    Move::Basic | Move::BraceHit => foe.health.hit(ordinary),
                    Move::Sweep => {
                        let full = index == 0
                            || self
                                .build
                                .is_some_and(|b| b.branch == Some(Branch::Assault));
                        foe.health.hit(if full { ordinary } else { ordinary / 2 })
                    }
                    Move::Power => foe.health.hit(self.stats.attack().saturating_mul(2)),
                };
                event["damage"] = hit.hp_loss.into();
                event["hp"] = hit.remaining.hp.into();
                event["shield_loss"] = hit.shield_loss.into();
                event["shield"] = hit.remaining.shield.into();
                useful |= action.actor == HERO && useful_change(before, hit.remaining);
                events.push(event);
            }
            if action.skill == Move::BraceHit {
                self.state.brace.start(
                    action.id,
                    self.build
                        .is_some_and(|b| b.branch == Some(Branch::Defense)),
                    useful,
                );
            }
            if useful {
                match action.skill {
                    Move::Basic => self.state.useful.basic += 1,
                    Move::Power => self.state.useful.power_strike += 1,
                    Move::Sweep => self.state.useful.sweep += 1,
                    Move::BraceHit => self.state.useful.brace_hit += 1,
                    Move::Counter => {}
                }
            }
        }
    }

    fn advance(&mut self, step: &mut Step<'_>) -> Vec<Value> {
        let tick = step.tick.0;
        let mut events = Vec::new();
        let due: Vec<_> = self
            .clocks
            .iter_mut()
            .filter_map(|c| {
                let action = c.take_due(tick)?;
                if self.varied && c.actor != HERO {
                    // Один выбор на состоявшийся контакт врага в порядке расстановки.
                    c.delay_recovery(u64::from(step.draw() % 5));
                }
                Some(action)
            })
            .collect();
        if !due.is_empty() {
            self.resolve(&due, &mut events);
            let priority = self.state.priority();
            let finished = self.state.hero.hp == 0 || priority.is_none();
            for clock in &mut self.clocks {
                let reason = if !self.state.standing(clock.actor) {
                    "death"
                } else if finished {
                    "finished"
                } else if due.iter().any(|a| {
                    a.actor == HERO
                        && a.victims.contains(&clock.actor)
                        && (a.skill == Move::Power || self.state.hero.hp <= self.state.hero_max / 2)
                }) {
                    "stagger"
                } else {
                    continue;
                };
                if let Some(event) = clock.interrupt(tick, reason) {
                    self.state.interrupted += u32::from(reason == "stagger");
                    events.push(event);
                }
            }
            if finished {
                let won = self.state.hero.hp > 0;
                self.state.result = Some((won, tick + 1));
                events
                    .push(json!({"kind":"finished", "outcome":if won {"victory"} else {"defeat"}}));
                return events;
            }
            if let Some(id) = priority
                && self.state.selected != id
            {
                self.state.selected = id;
                events.push(json!({"kind":"selected", "target_id":id}));
            }
        }
        self.begin(tick, &mut events);
        events
    }
}

impl Mechanic for Combat {
    type Command = ();
    type Output = Option<(Snapshot, Vec<Value>, Vec<Value>)>;

    fn step(&mut self, step: &mut Step<'_>, _: &[()]) -> Self::Output {
        if self.state.result.is_some() {
            return None;
        }
        let tick = step.tick.0;
        let mut events = self.advance(step);
        if events.is_empty() {
            return None;
        }
        for event in &mut events {
            event["tick"] = tick.into();
        }
        let windups = self.clocks.iter().filter_map(Clock::windup).collect();
        Some((self.state.clone(), events, windups))
    }
}

#[cfg(test)]
mod tests;
