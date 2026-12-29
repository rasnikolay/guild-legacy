//! Восстановление только при открытии записи. У правила нет ручных команд:
//! из проверенных входов и номера шага SDK воспроизводит также состояние RNG.
use super::*;
use serde::{Deserialize, Serialize};

pub const CLASSIC_RULES: u8 = 1;

#[derive(Clone, Debug, Eq, PartialEq)]
pub struct Plan {
    pub(super) route: u8,
    pub(super) room: u8,
    pub(super) stats: Stats,
    pub(super) seed: u64,
    pub(super) rules_version: u8,
    pub(super) build: Option<Build>,
    pub(super) first_slot: Option<u8>,
    pub(super) allies: Vec<party::Ally>,
    pub(super) scenario: Option<Scenario>,
    pub(super) specializations: Option<specializations::Choices>,
    pub(super) order: Option<orders::Stamp>,
    pub(super) pair_by_hero: Vec<pairs::Stamp>,
    pub(super) reaction_by_hero: Vec<options::Choice<Reaction>>,
    pub(super) reserve_by_hero: Vec<options::Choice<Secondary>>,
}

#[derive(Clone, Debug, Eq, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct BattleCheckpoint {
    route: u8,
    pub(super) room: u8,
    seed: u64,
    rules_version: u8,
    attack: u32,
    health_bonus: u32,
    basic: [u32; 4],
    #[serde(default, skip_serializing_if = "Option::is_none")]
    guild_timing: Option<(u8, bool)>,
    tick: u64,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    build: Option<Build>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    first_slot: Option<u8>,
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    allies: Vec<party::AllyStamp>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    scenario: Option<Scenario>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    specializations: Option<specializations::Choices>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub(super) order: Option<orders::Stamp>,
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pair_by_hero: Vec<pairs::Stamp>,
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    reaction_by_hero: Vec<options::Choice<Reaction>>,
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    reserve_by_hero: Vec<options::Choice<Secondary>>,
}

impl BattleCheckpoint {
    pub fn scenario(&self) -> Option<&Scenario> {
        self.scenario.as_ref()
    }
    /// Выбор в точке не заменяет проверку по назначению похода.
    pub fn build(&self) -> Option<Build> {
        self.build
    }
}

impl Plan {
    pub fn new(
        route: u8,
        room: u8,
        stats: Stats,
        seed: u64,
        rules_version: u8,
    ) -> Result<Self, String> {
        if !matches!(rules_version, CLASSIC_RULES | GROUP_RULES)
            || route > 2
            || !(1..=ENCOUNTERS).contains(&room)
            || stats.attack() == 0
        {
            return Err("Неизвестные правила или параметры встречи.".into());
        }
        Ok(Self {
            route,
            room,
            stats,
            seed,
            rules_version,
            build: None,
            first_slot: None,
            allies: Vec::new(),
            scenario: None,
            specializations: None,
            order: None,
            pair_by_hero: Vec::new(),
            reaction_by_hero: Vec::new(),
            reserve_by_hero: Vec::new(),
        })
    }

    /// Версии 1 и 2 сохраняют прежнюю схему без ячеек умений.
    pub fn with_build(
        route: u8,
        room: u8,
        stats: Stats,
        seed: u64,
        build: Build,
    ) -> Result<Self, String> {
        let mut plan = Self::new(route, room, stats, seed, GROUP_RULES)?;
        build.validate()?;
        plan.rules_version = BUILD_RULES;
        plan.build = Some(build);
        Ok(plan)
    }

    pub fn start(&self) -> Result<BattleState, String> {
        Arena::from_plan(self.clone())
    }

    pub(crate) fn checkpoint(&self, tick: u64) -> BattleCheckpoint {
        BattleCheckpoint {
            route: self.route,
            room: self.room,
            seed: self.seed,
            rules_version: self.rules_version,
            attack: self.stats.attack(),
            health_bonus: self.stats.health_bonus(),
            basic: party::basic_values(&self.stats),
            guild_timing: self.stats.guild_timing(),
            first_slot: self.first_slot,
            allies: self.allies.iter().map(party::Ally::stamp).collect(),
            scenario: self.scenario.clone(),
            specializations: self.specializations,
            order: self.order,
            pair_by_hero: self.pair_by_hero.clone(),
            reaction_by_hero: self.reaction_by_hero.clone(),
            reserve_by_hero: self.reserve_by_hero.clone(),
            tick,
            build: self.build,
        }
    }

    pub fn restore(&self, saved: &BattleCheckpoint) -> Result<BattleState, String> {
        // Отводим время на замены целей после гибели и восстановление каждого героя.
        // Не доверяем номеру шага из файла и не выделяем память под историю.
        let mut state = self.start()?;
        let health: u64 = state
            .visible
            .targets
            .iter()
            .map(|f| u64::from(f.base.hp))
            .sum();
        // Между двумя лечениями есть время как минимум для одной атаки,
        // даже если усиление снято. Оставляем запас на ускорения и замены целей.
        let stride = WINDUP_TICKS + RECOVERY_TICKS + 8;
        let max_steps = health
            * if self.rules_version == SUPPORT_RULES {
                stride * 3
            } else {
                stride
            };
        if self.checkpoint(saved.tick) != *saved || saved.tick > max_steps {
            return Err("Точка боя несовместима с планом.".into());
        }
        state.run(saved.tick, None);
        if state.tick() != saved.tick {
            return Err("Точка боя находится за границей встречи.".into());
        }
        Ok(state)
    }
}

pub type BattleState = Arena;

#[derive(Clone, Copy, Debug, Eq, PartialEq, Serialize)]
pub struct BattleReport {
    #[serde(with = "skills::hero_id")]
    pub hero_id: guild_systems::ids::HeroId,
    pub brace_blocked: u32,
    /// Только дополнительное снятие щита пробитием, без базового урона.
    #[serde(skip_serializing_if = "is_zero")]
    pub shield_bonus: u32,
    #[serde(skip_serializing_if = "Healing::empty")]
    pub healing: Healing,
    pub won: bool,
    pub steps: u64,
    pub hero_hp: u32,
    pub damage_taken: u32,
    pub blocked: u32,
    pub interrupted: u32,
    pub useful: Uses,
    /// Порядок счётчиков школ — cover, sunder. Старый Uses остаётся отдельным.
    #[serde(skip_serializing_if = "super::schools::empty")]
    pub school_uses: [u32; 2],
    #[serde(skip_serializing_if = "super::schools::empty")]
    pub school_mastery: [u32; 2],
    pub mastery: Uses,
}

fn is_zero(value: &u32) -> bool {
    *value == 0
}

pub struct Advance {
    pub used: u64,
    pub state: BattleState,
    pub events: Vec<Value>,
    pub result: Option<BattleReport>,
}

impl Arena {
    pub fn checkpoint(&self) -> BattleCheckpoint {
        self.plan.checkpoint(self.tick())
    }

    pub fn tick(&self) -> u64 {
        self.encounter.next_tick().0
    }

    pub fn report(&self) -> Option<BattleReport> {
        let (won, steps) = self.result()?;
        Some(self.report_member(&self.visible.heroes[0], won, steps))
    }

    pub(super) fn run(&mut self, ticks: u64, mut events: Option<&mut Vec<Value>>) -> u64 {
        let before = self.tick();
        if ticks != 0 {
            self.preview = None;
        }
        for i in 0..ticks {
            if self.result().is_some() {
                break;
            }
            let mode: &[Quiet] = if events.is_some() {
                &[]
            } else if i + 1 == ticks {
                &[Quiet::Flush]
            } else {
                &[Quiet::Defer]
            };
            if let Some((snapshot, batch, windups)) = self.encounter.advance(mode) {
                #[cfg(test)]
                {
                    self.published += 1;
                }
                self.visible = snapshot;
                self.windups = windups;
                if let Some(out) = events.as_mut() {
                    out.extend(batch);
                }
            }
        }
        self.tick() - before
    }
}

/// Останавливается сразу после последнего шага зала. Неиспользованное время
/// и запись награды принадлежат планировщику похода.
pub fn advance(plan: &Plan, mut state: BattleState, ticks: u64) -> Result<Advance, String> {
    if plan != &state.plan {
        return Err("План этой встречи изменился.".into());
    }
    let mut events = Vec::new();
    let used = state.run(ticks, Some(&mut events));
    let result = if used == 0 { None } else { state.report() };
    Ok(Advance {
        used,
        state,
        events,
        result,
    })
}

impl Plan {
    /// Только для сопоставления наблюдений в одной кампании. Не заменяет
    /// проверку назначения и не даёт прав на выдачу или возобновление.
    pub fn comparison_key(&self) -> Result<[u8; 32], String> {
        self.equipment_key(false)
    }

    fn equipment_key(&self, legacy: bool) -> Result<[u8; 32], String> {
        use guild_systems::inventory::Slot;
        use sha2::{Digest, Sha256};

        if self.scenario.is_none() || self.order.is_some() {
            return Err("Для сравнения нужен обычный поход по карте.".into());
        }
        // Общие для всех залов правила, места, навыки и эффективные числа.
        // Сравниваем разные попытки, поэтому случайность не входит в ключ.
        let mut stamp = self.checkpoint(0);
        stamp.room = 1;
        stamp.seed = 0;
        let mut hash = Sha256::new();
        hash.update(if legacy {
            b"guild/arena/comparison/v1\0"
        } else {
            b"guild/arena/comparison/v2\0"
        });
        hash.update(serde_json::to_vec(&stamp).map_err(|_| "Не удалось сравнить планы.")?);
        // Одинаковая атака не доказывает, что сохранены те же экземпляры.
        for stats in std::iter::once(&self.stats).chain(self.allies.iter().map(|a| &a.stats)) {
            let slots = if legacy {
                &Slot::ALL[..4]
            } else {
                &Slot::ALL[..]
            };
            for &slot in slots {
                let item = stats.equipment().get(slot);
                hash.update(item.map_or(0, |i| i.id().get()).to_le_bytes());
                hash.update([
                    item.map_or(0, |i| i.level()),
                    u8::from(item.is_some_and(|i| i.reforged())),
                ]);
            }
        }
        Ok(hash.finalize().into())
    }
}

impl Arena {
    /// Прежний ключ допустим только для завершения начатого наблюдения.
    /// При сравнении разных попыток требуем полное подтверждение v2.
    pub(crate) fn continues_sample(&self, key: [u8; 32]) -> bool {
        self.comparison_key() == Ok(key) || self.plan.equipment_key(true) == Ok(key)
    }

    #[cfg(test)]
    pub(crate) fn legacy_key(&self) -> [u8; 32] {
        self.plan.equipment_key(true).unwrap()
    }

    /// Брать до замены арены и начисления личного роста.
    pub fn comparison_key(&self) -> Result<[u8; 32], String> {
        self.plan.comparison_key()
    }
}
