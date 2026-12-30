//! Одна встреча. Владелец сеанса сам решает, к какой точке применить итог.
//! tick снимка — число выполненных шагов, tick события — номер шага с нуля.

use guild_core::{battle::Enemy, route::Setup};
mod rules;

use guild_sdk::{Mechanic, Simulation, Step};
use guild_systems::{
    campaign::{ENCOUNTERS, FOUNDER, State},
    stats::{Stats, Target, stats},
};
use rules::{WINDUP_TICKS, encounter};
use serde_json::{Value, json};

pub(crate) mod chapters;
mod continuation;
pub use continuation::{
    Advance, BattleCheckpoint, BattleReport, BattleState, CLASSIC_RULES, Plan, advance,
};
mod decisions;
mod rear;
pub use rear::{RearReply, RearWindow};
mod moment;
pub use decisions::{
    BestGuard, DecisionFacts, HeavyStagger, Recipient, ShieldBreak, decision_hints, leading_threats,
};
pub use moment::Moment;
mod orders;
mod preview;
pub use orders::{BONUS_ROOM, ORDER_VERSION, Order};
pub use preview::{
    ComparisonPreview, Exchange, FirstExchange, OpeningReply, StrikePreview, strike_preview,
};
mod groups;
pub use groups::GROUP_RULES;
mod schools;
mod support;
pub use support::{BestHeal, HealTarget, Healing, SUPPORT_RULES};
mod specializations;
pub use specializations::{SPECIALIZATION_RULES, Specialization};
mod skills;
pub use skills::{BUILD_RULES, Branch, Build, Passive, Secondary};
use skills::{Brace, SECONDARY_TICKS, useful_change};
mod options;
pub use options::Reaction;
mod pairs;
pub use pairs::Pair;
mod party;
pub use party::PARTY_RULES;
mod member;
use member::Member;
mod resolution;
mod retinue;
mod scenarios;
pub mod scheduler;
pub use scenarios::{FirstThreat, Opening, OpeningRisk, SCENARIO_RULES, Scenario};
mod tactics;
pub use tactics::TACTICS_RULES;
use tactics::{Intent, Threat};
mod volley;
pub use volley::{Remaining, SweepPair, VolleyHit};
mod timeline;
use timeline::{Action, Clock, HERO, Move};

const RECOVERY_TICKS: u64 = 44;
const SHIELD: u32 = 24;
const COOLDOWN_TICKS: u64 = 180;
// Пробный предел на один приём в одной встрече. Применение к профилю — у владельца кампании.
const MASTERY_LIMIT: u32 = 3;

fn hero_string<S: serde::Serializer>(
    hero: &guild_systems::ids::HeroId,
    s: S,
) -> Result<S::Ok, S::Error> {
    s.collect_str(&hero.get())
}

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
    #[cfg(test)]
    published: usize,
    encounter: Simulation<Combat>,
    windups: Vec<Action>,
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
    retinue: bool,
    volley: volley::Volley,
    moment: Option<moment::Candidate>,
    last_break: Option<(u32, ShieldBreak)>,
    heroes: Vec<Member>,
    targets: Vec<Foe>,
    result: Option<(bool, u64)>,
}

struct Combat {
    unpublished: bool,
    stats: Vec<Stats>,
    state: Snapshot,
    clocks: Vec<Clock>,
    next_id: u64,
    varied: bool,
    party: bool,
    tactical: bool,
}

pub(crate) fn specialized_version(support: bool) -> u8 {
    if support {
        SUPPORT_RULES
    } else {
        SPECIALIZATION_RULES
    }
}

pub(crate) fn tactical_version(version: u8) -> bool {
    matches!(
        version,
        TACTICS_RULES | SPECIALIZATION_RULES | SUPPORT_RULES
    )
}

impl Arena {
    pub(crate) fn rules_version(&self) -> u8 {
        self.plan.rules_version
    }
    pub fn new(s: &State) -> Result<Self, String> {
        s.validate()?;
        let point = s.active.ok_or("Нет активной встречи.")?;
        let route = s.trails.current;
        let gear = s
            .inventory
            .equipped(FOUNDER)
            .ok_or("Снаряжение недоступно.")?;
        let stats = stats(gear, &s.progress).with_guild(s.circle.bonuses(FOUNDER));
        if let Some(selection) = s
            .loadouts
            .iter()
            .find(|set| set.owner() == FOUNDER)
            .map(|set| set.selection())
            .filter(|s| s.belt.is_some())
        {
            let build = Build::from_selection(FOUNDER, selection);
            return Plan::with_build(route, point.encounter, stats, 17, build)?.start();
        }
        Plan::new(route, point.encounter, stats, 17, CLASSIC_RULES)?.start()
    }

    fn from_plan(plan: Plan) -> Result<Self, String> {
        rules::check(plan.rules_version)?;
        if plan.needs_support() && plan.rules_version != SUPPORT_RULES {
            return Err("Для поддержки нужен тактический сценарий.".into());
        }
        let (setup, shield) = plan.setup()?;
        Self::from_setup(plan, setup, shield)
    }

    fn from_setup(plan: Plan, setup: Setup, shield: u32) -> Result<Self, String> {
        Self::with_clocks(plan, setup, shield, Plan::enemy_clock)
    }

    fn with_clocks(
        plan: Plan,
        setup: Setup,
        shield: u32,
        enemy_clock: impl Fn(&Plan, u32, usize, usize) -> Clock,
    ) -> Result<Self, String> {
        let mut heroes = vec![Member::new(
            HERO,
            plan.first_slot.unwrap_or(0),
            &plan.stats,
            plan.build,
            setup.hero_hp,
        )?];
        let mut stats = vec![plan.stats.clone()];
        for ally in &plan.allies {
            heroes.push(Member::new(
                party::ACTORS[heroes.len()],
                ally.slot,
                &ally.stats,
                Some(ally.build),
                setup.hero_hp,
            )?);
            stats.push(ally.stats.clone());
        }
        let mut targets = Vec::<Foe>::new();
        for base in setup.enemies {
            if party::ACTORS.contains(&base.id)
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
        if let Some(choices) = plan.specializations {
            for (hero, choice) in heroes.iter_mut().zip(choices) {
                hero.effects.choice = choice;
            }
        }
        plan.assign_pairs(&mut heroes);
        let tactical = plan.tactical();
        let mut volley = volley::Volley::default();
        if tactical {
            volley.remember_order(&targets);
            targets.sort_unstable_by_key(|e| e.base.id);
        }
        for hero in &mut heroes {
            hero.focused_power = plan.scenario.as_ref().is_some_and(|s| s.focused_power);
            plan.assign_options(hero);
            hero.selected = hero.priority(&targets).ok_or("Нет живых целей.")?;
        }
        let visible = Snapshot {
            retinue: plan.room == ENCOUNTERS
                && plan.scenario.as_ref().is_some_and(Scenario::retinue),
            volley,
            moment: None,
            last_break: None,
            heroes,
            targets,
            result: None,
        };
        let varied = plan.varied();
        let mut clocks: Vec<_> = visible
            .targets
            .iter()
            .enumerate()
            .map(|(i, foe)| enemy_clock(&plan, foe.base.id, i, visible.targets.len()))
            .collect();
        for (index, hero) in visible.heroes.iter().enumerate() {
            let delay = party::start_delay(index);
            clocks.push(Clock::new(hero.actor, RECOVERY_TICKS + delay).delayed(delay));
        }
        let combat = Combat {
            unpublished: false,
            stats,
            state: visible.clone(),
            clocks,
            next_id: 1,
            varied,
            party: plan.first_slot.is_some(),
            tactical,
        };
        Ok(Self {
            #[cfg(test)]
            published: 0,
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
        self.visible.heroes[0].useful
    }

    pub fn view(&self) -> Value {
        let state = &self.visible.heroes[0];
        let result = self.result();
        let tick = self.tick();
        let remaining = state.cooldown_until.saturating_sub(tick);
        let targets = self
            .visible
            .targets
            .iter()
            .map(|e| {
                let mut target = json!({
                    "id": e.base.id, "hp": e.health.hp, "max_hp": e.base.hp - e.max_shield,
                    "shield": e.health.shield, "max_shield": e.max_shield,
                });
                if self.plan.tactical() {
                    target["phase"] = e.phase().into();
                }
                target
            })
            .collect();
        let mastery = self.useful_actions().mastery();
        let mut view = json!({
            "tick": tick, "windups": self.windups.iter().map(Action::started).collect::<Vec<_>>(), "hero_hp": state.hero.hp, "hero_max": state.hero_max,
            "rules_version":self.plan.rules_version, "room":self.plan.room,
            "route_id":self.plan.route,"location":self.plan.title(),
            "selected": self.preview.unwrap_or(state.selected), "finished": result.is_some(),
            "can_strike": false,
            "auto_strike":state.build.is_none_or(Build::has_power), "cooldown_ticks":remaining,
            "cooldown_total":state.power_total.max(1),
            "useful_actions":{"basic":state.useful.basic,"power_strike":state.useful.power_strike},
            "mastery":{"basic":mastery.basic,"power_strike":mastery.power_strike,"limit":MASTERY_LIMIT},
        });
        if let Some(build) = self.plan.build {
            view["build"] = json!(build);
            state.describe_slots(&mut view, tick);
            view["secondary_ticks"] = state.secondary_ticks(tick).into();
            view["secondary_total"] = state.secondary_total.max(1).into();
            view["brace_remaining"] = state.brace.remaining.into();
            view["brace_blocked"] = state.brace_blocked.into();
            view["useful_actions"] = json!(state.useful);
            view["mastery"] = json!(mastery);
            view["mastery"]["limit"] = MASTERY_LIMIT.into();
        }
        state.describe_school(&mut view);
        if let Some(data) = &self.plan.scenario {
            data.describe(&mut view);
        }
        if self.plan.first_slot.is_some() {
            let stats =
                std::iter::once(&self.plan.stats).chain(self.plan.allies.iter().map(|a| &a.stats));
            let mut heroes: Vec<_> = self
                .visible
                .heroes
                .iter()
                .zip(stats)
                .map(|(h, s)| h.view(tick, s))
                .collect();
            for (row, member) in heroes.iter_mut().zip(&self.visible.heroes) {
                member.describe_school(row);
                if self.plan.tactical() {
                    row["threat_report"] = json!(member.evidence);
                }
            }
            view["build"] = heroes[0]["build"].clone();
            view["heroes"] = Value::Array(heroes);
        }
        self.describe_order(&mut view);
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
        self.encounter.next_tick().0 == 0
            && self.visible.alive().any(|e| e.base.id == id)
            && self.visible.heroes[0].next_active(&self.visible.targets, 0, false)
                == Some(skills::Active::Power)
    }

    pub fn strike_selected(&mut self) -> bool {
        self.strike(self.preview.unwrap_or(self.visible.heroes[0].selected))
    }

    pub fn set_auto(&mut self, _enabled: bool) -> bool {
        self.result().is_none() && self.visible.heroes[0].build.is_none_or(Build::has_power)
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

enum Quiet {
    Defer,
    Flush,
}

impl Mechanic for Combat {
    type Command = Quiet;
    type Output = Option<(Snapshot, Vec<Value>, Vec<Action>)>;

    fn step(&mut self, step: &mut Step<'_>, mode: &[Quiet]) -> Self::Output {
        if self.state.result.is_some() {
            return None;
        }
        let tick = step.tick.0;
        let changes = self.advance(step, mode.is_empty());
        self.unpublished |= changes.is_some();
        // Внутри порции никто не читает промежуточный снимок. Исход
        // публикуем сразу, даже если выделенные шаги ещё не исчерпаны.
        if !self.unpublished || (matches!(mode, [Quiet::Defer]) && self.state.result.is_none()) {
            return None;
        }
        self.unpublished = false;
        let mut events = changes.unwrap_or_default();
        for event in &mut events {
            event["tick"] = tick.into();
        }
        let windups = self
            .clocks
            .iter()
            .filter_map(Clock::pending)
            .cloned()
            .collect();
        Some((self.state.clone(), events, windups))
    }
}

#[cfg(test)]
mod tests;

#[cfg(test)]
mod guild_tests {
    use super::*;
    use guild_systems::{
        circle::Bonuses,
        drops::atlas_data::{Departure, latest},
        formation::{Formation, Roster},
        growth::PersonalProgress,
        inventory::Inventory,
        skills::Selection,
    };

    const BONUS: Bonuses = Bonuses {
        attack: 2,
        health: 3,
        single: 1,
        group: 4,
        shield: 5,
        pace: 0,
        echo: false,
    };

    fn plan(room: u8, slots: [u8; 5], guild: Bonuses) -> Plan {
        let inventory = Inventory::new(FOUNDER);
        let stats = stats(
            inventory.equipped(FOUNDER).unwrap(),
            &PersonalProgress::default(),
        )
        .with_guild(guild);
        let build = Build::from_selection(FOUNDER, Selection::default().with_slots(slots).unwrap());
        let formation = Formation::restore(
            [Some(FOUNDER), None, None, None, None],
            Roster {
                available: &[FOUNDER],
                limit: 1,
            },
        )
        .unwrap();
        let scenario = Scenario::for_departure(Departure {
            key: latest(0, 0).unwrap(),
            completed: 0,
            goal: None,
        })
        .unwrap()
        .with_tactics()
        .with_focused_power();
        Plan::with_scenario(scenario, room, 17, &formation, vec![(stats, build)]).unwrap()
    }

    #[test]
    fn круг_должен_дать_одинаковые_числа_в_прогнозе_и_при_обычном_ударе() {
        for room in [1, ENCOUNTERS] {
            let p = plan(room, [0; 5], BONUS);
            let preview = p.comparison(FOUNDER).unwrap();
            let mut battle = p.start().unwrap();
            assert_eq!(preview.max_hp, 33);
            assert_eq!(battle.visible.heroes[0].hero_max, preview.max_hp);
            assert_eq!((preview.group, preview.shielded), (9, 11));
            let expected = if room == 1 {
                preview.group
            } else {
                preview.shielded
            };
            // При нескольких живых целях тактика может выбрать любую строку.
            let health = |b: &Snapshot| {
                b.targets
                    .iter()
                    .map(|enemy| enemy.health.hp + enemy.health.shield)
                    .sum::<u32>()
            };
            let before = health(&battle.visible);
            battle.run(WINDUP_TICKS + 1, None);
            assert_eq!(before - health(&battle.visible), expected);
        }
    }

    #[test]
    fn уровень_круга_должен_сокращать_откат_и_основного_и_второго_приёма() {
        let b = Bonuses {
            pace: 10,
            ..Default::default()
        };
        let mut a = plan(ENCOUNTERS, [1, 0, 0, 0, 0], b).start().unwrap();
        a.run(1, None);
        assert_eq!(a.visible.heroes[0].cooldown_until, 162);
        let mut a = plan(1, [2, 0, 0, 0, 0], b).start().unwrap();
        a.run(1, None);
        assert_eq!(a.visible.heroes[0].secondary_until, 81);
    }

    #[test]
    fn эхо_должно_дать_повтор_одному_приёму_и_удвоить_его_следующий_откат() {
        let b = Bonuses {
            pace: 10,
            echo: true,
            ..Default::default()
        };
        let p = plan(ENCOUNTERS, [3, 0, 0, 0, 0], b);
        let mut a = p.start().unwrap();
        a.run(1, None);
        assert_eq!(a.visible.heroes[0].secondary_until, 0);
        let stamp = a.checkpoint();
        assert!(
            plan(ENCOUNTERS, [3, 0, 0, 0, 0], Bonuses { echo: false, ..b })
                .restore(&stamp)
                .is_err()
        );
        let mut restored = p.restore(&stamp).unwrap();
        a.run(60, None);
        restored.run(60, None);
        assert_eq!(a.view(), restored.view());
        assert_eq!(a.visible.heroes[0].secondary_total, 162);
    }

    #[test]
    fn усиление_должно_удвоить_только_суммарную_атаку_с_кругом() {
        let p = plan(ENCOUNTERS, [1, 0, 0, 0, 0], BONUS);
        let opening = p.comparison(FOUNDER).unwrap().opening;
        let mut battle = p.start().unwrap();
        let shield = battle.visible.targets[0].health.shield;
        battle.run(WINDUP_TICKS + 1, None);
        assert_eq!(shield - opening.shield, 10);
        assert_eq!(battle.visible.targets[0].health.shield, opening.shield);
    }

    #[test]
    fn план_должен_восстановить_бой_с_прибавками_круга_после_контакта() {
        let p = plan(ENCOUNTERS, [0; 5], BONUS);
        let mut battle = p.start().unwrap();
        battle.run(WINDUP_TICKS + 1, None);
        let bytes = serde_json::to_vec(&battle.checkpoint()).unwrap();
        let saved = serde_json::from_slice(&bytes).unwrap();
        assert_eq!(p.restore(&saved).unwrap().view(), battle.view());
    }

    #[test]
    fn смена_прибавки_к_урону_по_щиту_должна_изменить_план_даже_при_той_же_атаке() {
        let p = plan(ENCOUNTERS, [0; 5], BONUS);
        let other = plan(ENCOUNTERS, [0; 5], Bonuses { shield: 0, ..BONUS });
        assert_ne!(p.comparison_key().unwrap(), other.comparison_key().unwrap());
        assert!(other.restore(&p.checkpoint(0)).is_err());
    }
}
