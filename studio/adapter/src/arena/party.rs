//! Версия 4. Порядок участников задаёт Formation. Устойчивый в рамках зала
//! actor_id отличен от HeroId кампании и от номеров противников.
use super::*;
use guild_systems::{formation::Formation, inventory::Slot};
use serde::{Deserialize, Serialize};

pub const PARTY_RULES: u8 = 4;
pub(super) const ACTORS: [u32; 3] = [HERO, 101, 102];

pub(super) fn start_delay(index: usize) -> u64 {
    4 * index as u64
}

#[derive(Clone, Debug, Eq, PartialEq)]
pub(super) struct Ally {
    pub slot: u8,
    pub stats: Stats,
    pub build: Build,
}

#[derive(Clone, Debug, Eq, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub(super) struct AllyStamp {
    slot: u8,
    build: Build,
    attack: u32,
    health_bonus: u32,
    basic: [u32; 4],
    #[serde(default, skip_serializing_if = "Option::is_none")]
    guild_timing: Option<(u8, bool)>,
}

impl Ally {
    pub fn stamp(&self) -> AllyStamp {
        AllyStamp {
            slot: self.slot,
            build: self.build,
            attack: self.stats.attack(),
            health_bonus: self.stats.health_bonus(),
            basic: basic_values(&self.stats),
            guild_timing: self.stats.guild_timing(),
        }
    }
}

pub(super) fn basic_values(stats: &Stats) -> [u32; 4] {
    [
        stats.basic(1, false),
        stats.basic(1, true),
        stats.basic(2, false),
        stats.basic(2, true),
    ]
}

impl Plan {
    /// Список характеристик можно передать в любом порядке. Выдачу вещей и
    /// занятость проверяет кампания, здесь сверяем полный состав и владельцев.
    pub fn with_party(
        route: u8,
        room: u8,
        seed: u64,
        formation: &Formation,
        mut members: Vec<(Stats, Build)>,
    ) -> Result<Self, String> {
        if !(1..=ACTORS.len()).contains(&members.len())
            || formation.participants().count() != members.len()
        {
            return Err("Встреча рассчитана на одного, двух или трёх участников.".into());
        }
        let mut ordered = Vec::with_capacity(members.len());
        for (index, slot) in formation.slots().into_iter().enumerate() {
            let Some(id) = slot else { continue };
            let pos = members
                .iter()
                .position(|(_, build)| build.hero_id == id)
                .ok_or("Состав и наборы героев не совпадают.")?;
            let (stats, build) = members.swap_remove(pos);
            build.validate()?;
            if stats.attack() == 0 {
                return Err("Недопустимые параметры героя.".into());
            }
            ordered.push(Ally {
                slot: index as u8,
                stats,
                build,
            });
        }
        let first = ordered.remove(0);
        let mut plan = Self::with_build(route, room, first.stats, seed, first.build)?;
        plan.rules_version = PARTY_RULES;
        plan.first_slot = Some(first.slot);
        plan.allies = ordered;
        Ok(plan)
    }
}

impl Arena {
    /// Общий исход один. Личные строки служат для отчёта и зачёта владения.
    pub fn member_reports(&self) -> Vec<BattleReport> {
        let Some((won, steps)) = self.result() else {
            return Vec::new();
        };
        self.visible
            .heroes
            .iter()
            .map(|h| self.report_member(h, won, steps))
            .collect()
    }
}

impl Member {
    pub fn view(&self, tick: u64, stats: &Stats) -> Value {
        let worn = stats.equipment();
        let shape = |slot| worn.get(slot).map(crate::names::shape).unwrap_or("");
        let equipment = json!({
            "wide":worn.get(Slot::Blade).is_some_and(crate::gear::wide),
            "chest":worn.get(Slot::Chest).is_some(), "gloves":worn.get(Slot::Gloves).is_some(),
            "boots":worn.get(Slot::Boots).is_some(),
            "shapes":{"blade":shape(Slot::Blade),"chest":shape(Slot::Chest),"gloves":shape(Slot::Gloves),"boots":shape(Slot::Boots)}
        });
        let mut mastery = json!(self.useful.mastery());
        mastery["limit"] = MASTERY_LIMIT.into();
        let id = self.id().get().to_string();
        let mut build = json!(self.build);
        // Клиент читает JSON как числа с плавающей точкой. Не теряем ID старше 2^53.
        build["hero_id"] = id.clone().into();
        let mut view = json!({
            "actor_id":self.actor,"hero_id":id,"slot":self.slot,
            "role":if self.slot<2 {"front"} else {"back"},
            "hp":self.hero.hp,"max_hp":self.hero_max,"selected":self.selected,
            "equipment":equipment,"build":build,"cooldown_ticks":self.cooldown_until.saturating_sub(tick),
            "secondary_ticks":self.secondary_ticks(tick),
            "brace_remaining":self.brace.remaining,"brace_blocked":self.brace_blocked,
            "blocked":self.blocked,"interrupted":self.interrupted,
            "useful_actions":self.useful,"mastery":mastery
        });
        self.describe_slots(&mut view, tick);
        self.effects.describe(&mut view);
        self.pair.describe(&mut view);
        self.options.describe(&mut view);
        view
    }
}

impl Plan {
    pub(crate) fn with_current_choices(self, s: &State, f: &Formation) -> Result<Self, String> {
        use crate::company;
        self.with_specializations(company::specialties::choices(s, f)?)?
            .with_pairs(company::pairs::choices(s, f)?)?
            .with_reserves(company::options::reserves(s, f)?)?
            .with_reactions(company::options::reactions(s, f)?)
    }
}
