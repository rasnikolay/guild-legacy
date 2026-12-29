//! Исходные параметры встреч. HP в Setup включает щит, в снимке они разделены.
use super::*;
use guild_systems::{drops::atlas_data, formation::Formation, grants::Key};
use serde::{Deserialize, Serialize};

pub const SCENARIO_RULES: u8 = 5;
const PRACTICE: u8 = 6;
const CROSSFIRE: u8 = 7;
const WATER: u8 = 8;
const WORKSHOP: u8 = 9;

/// Подтверждённое предложение карты. Кампания сохраняет его до конца попытки.
/// Внутри арены нет таблицы наград, проверки допуска или выбора новой версии.
#[derive(Clone, Debug, Eq, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Scenario {
    rules_version: u8,
    #[serde(default, skip_serializing_if = "std::ops::Not::not")]
    pub(crate) focused_power: bool,
    route: u8,
    difficulty: u8,
    grant_version: u16,
    location_id: u8,
    scene_id: u8,
    pub(super) battle_id: u8,
    title: String,
}

/// Остаток после стартовых усилений всего выбранного строя, без остальных атак.
#[derive(Clone, Copy, Debug, Eq, PartialEq, Serialize)]
pub struct Opening {
    pub room: u8,
    pub targets: usize,
    /// Причина невозможности Размаха. Отсутствие причины не обещает зачёта.
    #[serde(skip_serializing_if = "Option::is_none")]
    pub sweep_excluded: Option<&'static str>,
    #[serde(serialize_with = "volley::remaining")]
    pub remaining: [Option<Remaining>; 5],
    pub shield: u32,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub risk: Option<OpeningRisk>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub first_threat: Option<FirstThreat>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub(super) first_target: Option<FirstTarget>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub first_exchange: Option<FirstExchange>,
}

/// Ближайшие совпадающие контакты без учёта ответов и защиты героев.
/// Сумма по отряду, не прогноз потери здоровья одного участника.
#[derive(Clone, Copy, Debug, Eq, PartialEq, Serialize)]
pub struct FirstThreat {
    pub contact_tick: u64,
    pub hits: u8,
    pub raw_damage: u32,
}

/// Адрес замаха на момент выбора, без обещания попадания.
#[derive(Clone, Copy, Debug, Eq, PartialEq, Serialize)]
pub(super) struct FirstTarget {
    hero_id: Recipient,
    slot: u8,
}

impl Opening {
    // Все усиления приходят раньше первого выбора Размаха. В этих залах
    // нет подкреплений, а появление щита не меняет число живых целей.
    pub(super) fn sweep_reason(targets: usize) -> Option<&'static str> {
        match targets {
            0 => Some("volley_end"),
            1 => Some("single_target"),
            _ => None,
        }
    }

    /// Причина невозможности применения в зале. None не гарантирует контакт.
    pub fn exclusion(&self, skill: Secondary) -> Option<&'static str> {
        Self::exclusion_for(self.targets, skill)
    }

    pub(super) fn exclusion_for(targets: usize, skill: Secondary) -> Option<&'static str> {
        match skill {
            Secondary::Sweep | Secondary::Cover => Self::sweep_reason(targets),
            _ if targets == 0 => Some("volley_end"),
            _ => None,
        }
    }

    /// Только строки одного прогноза для одного состава обычного маршрута.
    /// Неполные данные и повтор одного зала не доказывают отсутствие цели.
    pub fn excluded_on_route(rows: &[Self], skill: Secondary) -> bool {
        rows.len() == usize::from(ENCOUNTERS)
            && (1..=ENCOUNTERS).all(|room| {
                rows.iter()
                    .any(|row| row.room == room && row.exclusion(skill).is_some())
            })
    }

    pub fn sweep_excluded_on_route(rows: &[Self]) -> bool {
        Self::excluded_on_route(rows, Secondary::Sweep)
    }

    pub(super) fn include_threat(
        &mut self,
        mut clock: Clock,
        foe: &Foe,
        solo: bool,
        heroes: &[Member],
    ) {
        let Some(risk) = self.risk.as_mut() else {
            return;
        };
        let intent = clock.decide(foe, solo);
        risk.include(intent);
        let contact_tick = clock.first_ready() + intent.duration();
        let target = || {
            if heroes.is_empty() {
                return None;
            }
            let actor = intent.victim(heroes);
            let hero = heroes.iter().find(|h| h.actor == actor)?;
            Some(FirstTarget {
                hero_id: Recipient(hero.id()),
                slot: hero.slot,
            })
        };
        match self.first_threat.as_mut() {
            Some(first) if first.contact_tick < contact_tick => {}
            Some(first) if first.contact_tick == contact_tick => {
                first.hits += 1;
                first.raw_damage += intent.damage;
                if self.first_target != target() {
                    self.first_target = None;
                }
            }
            _ => {
                self.first_target = target();
                self.first_threat = Some(FirstThreat {
                    contact_tick,
                    hits: 1,
                    raw_damage: intent.damage,
                })
            }
        }
    }
}

/// Сила первых объявляемых атак по типу угрозы, до блоков и прерываний.
/// Назначение конкретного получателя зависит от расстановки живых героев.
#[derive(Clone, Copy, Default, Debug, Eq, PartialEq, Serialize)]
pub struct OpeningRisk {
    pub front: u32,
    pub back: u32,
    pub heavy: u32,
}

impl OpeningRisk {
    pub(super) fn include(&mut self, intent: Intent) {
        match intent.threat {
            Threat::Pressure => self.front += intent.damage,
            Threat::Flank => self.back += intent.damage,
            Threat::Heavy => self.heavy += intent.damage,
        }
    }
}

pub(super) fn power_damage(stats: &Stats) -> u32 {
    stats.attack().saturating_mul(2)
}

const FORTIFIED_DIVISOR: u32 = 4;

impl Scenario {
    /// Щит до залпа и процент прибавки к здоровью с округлением вверх по цели.
    pub fn risk(&self) -> Result<(u32, u32), String> {
        let (_, shield) = self.room(ENCOUNTERS)?;
        let percent = if self.condition() == "fortified" {
            100 / FORTIFIED_DIVISOR
        } else {
            0
        };
        Ok((shield, percent))
    }

    /// Участники идут по занятым местам, как в company::members.
    pub fn formation_opening(
        &self,
        members: &[(Stats, Build)],
        formation: &Formation,
    ) -> Result<Vec<Opening>, String> {
        if !formation
            .participants()
            .eq(members.iter().map(|(_, b)| b.hero_id))
        {
            return Err("Состав и места для сравнения не совпадают.".into());
        }
        let slots = formation
            .slots()
            .iter()
            .enumerate()
            .filter_map(|(index, id)| id.map(|_| index as u8))
            .collect::<Vec<_>>();
        self.opening_at(members, &slots)
    }

    /// Чистое сравнение до отправки. Не создаёт арену и не расходует генератор.
    /// Передавать участников по занятым местам строя. При подъёме щита между
    /// усилениями порядок ударов влияет на остаток даже при равной сумме атак.
    pub fn opening(&self, members: &[(Stats, Build)]) -> Result<Vec<Opening>, String> {
        self.opening_at(members, &[])
    }

    pub(super) fn opening_at(
        &self,
        members: &[(Stats, Build)],
        slots: &[u8],
    ) -> Result<Vec<Opening>, String> {
        self.validate()?;
        if self.focused_power && slots.len() != members.len() {
            return Err("Для выбора цели нужны места участников.".into());
        }
        if !(1..=party::ACTORS.len()).contains(&members.len())
            || members.iter().enumerate().any(|(i, (stats, build))| {
                stats.attack() == 0 || members[..i].iter().any(|(_, b)| b.hero_id == build.hero_id)
            })
        {
            return Err("Для сравнения нужны разные участники с известной атакой.".into());
        }
        for (_, build) in members {
            build.validate()?;
        }
        (1..=ENCOUNTERS)
            .map(|room| {
                let (setup, shield) = self.room(room)?;
                let aims = self.opening_aims(room, &setup, shield, slots);
                if self.retinue() && room == ENCOUNTERS {
                    return Ok(retinue::opening(setup, members, &aims));
                }
                let mut row = Opening {
                    room,
                    targets: 0,
                    sweep_excluded: None,
                    remaining: [None; 5],
                    shield: 0,
                    first_threat: None,
                    first_target: None,
                    first_exchange: self.first_exchange(room, &setup, shield, members, &aims),
                    risk: matches!(self.battle_id, CROSSFIRE | WATER | WORKSHOP)
                        .then(OpeningRisk::default),
                };
                // Только первый зал новых предложений. У воды выбор на 26 и 38
                // предшествует контакту на 46, у мастерских оба на 24 до 40.
                // Залп на 24 уже учтён. Срыв позже не меняет адрес замаха.
                let mut heroes = Vec::new();
                if room == 1 && self.focused_power && matches!(self.battle_id, WATER | WORKSHOP) {
                    for (i, (stats, build)) in members.iter().enumerate() {
                        heroes.push(Member::new(
                            party::ACTORS[i],
                            slots[i],
                            stats,
                            Some(*build),
                            setup.hero_hp,
                        )?);
                    }
                }
                let count = setup.enemies.len();
                let solo = count == 1;
                for (slot, enemy) in setup.enemies.into_iter().enumerate() {
                    let mut target = Target {
                        hp: enemy.hp - shield,
                        shield,
                    };
                    let initial = target;
                    for (i, (stats, build)) in members.iter().enumerate() {
                        if build.opens_with_power(!solo) && aims[i].is_none_or(|id| id == enemy.id)
                        {
                            target.hit(power_damage(stats));
                        }
                    }
                    row.remaining[slot] = Some(Remaining {
                        id: enemy.id,
                        hp: target.hp,
                        shield: target.shield,
                    });
                    row.targets += usize::from(target.hp > 0);
                    row.shield += target.shield;
                    // В финале прямой удар уже готов в момент первого контакта
                    // героя. Даже смертельный залп не отменит его.
                    let simultaneous = matches!(self.battle_id, WATER | WORKSHOP) && solo;
                    if (target.hp > 0 || simultaneous) && row.risk.is_some() {
                        let foe = Foe {
                            base: enemy,
                            health: if simultaneous { initial } else { target },
                            max_shield: shield,
                        };
                        row.include_threat(
                            self.clock(room, foe.base.id, slot, count),
                            &foe,
                            solo,
                            &heroes,
                        );
                    }
                }
                row.sweep_excluded = Opening::sweep_reason(row.targets);
                Ok(row)
            })
            .collect()
    }

    /// Только для нового отправления после проверки ключа командой карты.
    /// При продолжении берём сохранённый Scenario, не обращаясь к latest.
    pub fn for_departure(departure: atlas_data::Departure) -> Result<Self, String> {
        let key = departure.key;
        let v = atlas_data::get(key.route, key.difficulty).ok_or("Неизвестный вариант карты.")?;
        if atlas_data::latest(v.route, v.difficulty) != Some(key) {
            return Err("Предложение карты изменилось.".into());
        }
        let scenario = Self::new(key, v.location_id, v.scene_id, v.battle_id, v.title)?;
        if scenario.condition() != v.condition {
            return Err("Условие карты не совпадает с правилами встречи.".into());
        }
        Ok(scenario)
    }

    pub fn new(
        key: Key,
        location_id: u8,
        scene_id: u8,
        battle_id: u8,
        title: &str,
    ) -> Result<Self, String> {
        let scenario = Self {
            focused_power: false,
            rules_version: if matches!(battle_id, PRACTICE | CROSSFIRE | WATER | WORKSHOP)
                || (battle_id, key.difficulty) == (2, 1)
            {
                TACTICS_RULES
            } else {
                SCENARIO_RULES
            },
            route: key.route,
            difficulty: key.difficulty,
            grant_version: key.version,
            location_id,
            scene_id,
            battle_id,
            title: title.into(),
        };
        scenario.validate()?;
        Ok(scenario)
    }

    /// Явный выбор при создании следующего похода. Старые точки не обновляются.
    #[must_use]
    pub fn with_tactics(mut self) -> Self {
        self.rules_version = TACTICS_RULES;
        self
    }

    /// Только для нового назначения. Версия сохраняется в сценарии всех залов.
    #[must_use]
    pub fn with_focused_power(mut self) -> Self {
        self.focused_power = true;
        self
    }

    fn validate(&self) -> Result<(), String> {
        if !matches!(self.rules_version, SCENARIO_RULES | TACTICS_RULES)
            || (self.focused_power && self.rules_version != TACTICS_RULES)
            || self.grant_version == 0
            || !self.valid_variant()
            || self.title.trim().is_empty()
            || self.title.chars().any(char::is_control)
        {
            return Err("Неизвестные условия встречи.".into());
        }
        Ok(())
    }

    fn valid_variant(&self) -> bool {
        // Один бой используется разными предложениями. В сохранённой точке
        // проверяем историческую пару без обращения к текущей версии карты.
        if self.route == 10 || self.grant_version == 7 {
            return (
                self.route,
                self.difficulty,
                self.grant_version,
                self.location_id,
                self.scene_id,
                self.battle_id,
            ) == (10, 0, 7, 10, 4, 4);
        }
        let special = |id, location, version| {
            self.route == id
                && self.battle_id == id
                && self.scene_id == id
                && self.location_id == location
                && self.grant_version == version
                && self.rules_version == TACTICS_RULES
        };
        match (self.battle_id, self.difficulty) {
            (2, 1) => special(2, 2, 6),
            (WATER | WORKSHOP, 0) => special(self.battle_id, 14, 5),
            (CROSSFIRE, 0) => special(CROSSFIRE, 13, 4),
            (PRACTICE, 0 | 1) => special(PRACTICE, 12, 3),
            (0..=5, 0) | (3 | 4, 1) => {
                !matches!(self.route, PRACTICE | CROSSFIRE | WATER | WORKSHOP)
            }
            _ => false,
        }
    }

    pub fn key(&self) -> Key {
        Key {
            route: self.route,
            difficulty: self.difficulty,
            version: self.grant_version,
        }
    }

    fn base(&self) -> u8 {
        match self.battle_id {
            3..=5 => self.battle_id - 3,
            PRACTICE => 1 + self.difficulty,
            CROSSFIRE | WATER | WORKSHOP => 1,
            other => other,
        }
    }

    pub(super) fn retinue(&self) -> bool {
        (self.battle_id, self.difficulty) == (2, 1)
    }

    fn room(&self, room: u8) -> Result<(Setup, u32), String> {
        let (mut setup, shield) = base_room(self.base(), room, true)?;
        if self.retinue() {
            if room == ENCOUNTERS {
                setup.enemies = retinue::enemies();
                return Ok((setup, 0));
            }
            return Ok((setup, shield));
        }
        if matches!(self.battle_id, CROSSFIRE | WATER | WORKSHOP) {
            let enemy = |id, hp, damage| Enemy { id, hp, damage };
            let shield = if self.battle_id == CROSSFIRE { 38 } else { 24 };
            // Первые замахи определяются номером врага и фазой после залпа.
            setup.enemies = match room {
                1 if self.battle_id == WATER => vec![enemy(3, 60, 6), enemy(1, 60, 2)],
                1 if self.battle_id == WORKSHOP => vec![enemy(1, 60, 4), enemy(4, 60, 4)],
                1 => vec![enemy(3, 44, 3), enemy(1, 44, 2)],
                2 => vec![enemy(1, 44, 2), enemy(4, 44, 2)],
                ENCOUNTERS if self.battle_id != CROSSFIRE => vec![enemy(1, 120 + shield, 5)],
                ENCOUNTERS => vec![enemy(1, 42 + shield, 3)],
                _ => return Err("Неизвестный зал.".into()),
            };
            return Ok((setup, if room == ENCOUNTERS { shield } else { 0 }));
        }
        if self.battle_id == PRACTICE {
            // Средний зал сохраняет обычную группу базового пути. Обе
            // сложности задаются целиком, без множителя укрепления.
            return match room {
                1 => {
                    let hp = if self.difficulty == 0 { 40 } else { 112 };
                    setup.enemies = [1, 4].map(|id| Enemy { id, hp, damage: 2 }).to_vec();
                    Ok((setup, 0))
                }
                ENCOUNTERS => {
                    let (hp, shield) = if self.difficulty == 0 {
                        (32, 36)
                    } else {
                        (56, 100)
                    };
                    setup.enemies[0].hp = hp + shield;
                    Ok((setup, shield))
                }
                _ => Ok((setup, shield)),
            };
        }
        let extra = if room != ENCOUNTERS {
            0
        } else if self.battle_id == 5 {
            12
        } else if self.difficulty == 1 {
            8
        } else {
            0
        };
        for enemy in &mut setup.enemies {
            // В Setup исходное hp включает щит. Отдельно увеличиваем здоровье,
            // затем возвращаем в сумму прежний щит с прибавкой условия.
            let health = enemy.hp - shield;
            let bonus = if self.difficulty == 1 {
                health.div_ceil(FORTIFIED_DIVISOR)
            } else {
                0
            };
            enemy.hp += bonus + extra;
        }
        Ok((setup, shield + extra))
    }

    // Все участники начинают на 0/4/8 до первого возможного контакта.
    // Достаточно исходных приоритетов и уже объявленных к каждому старту угроз.
    fn opening_aims(&self, room: u8, setup: &Setup, shield: u32, slots: &[u8]) -> [Option<u32>; 3] {
        let mut aims = [None; 3];
        if !self.focused_power {
            return aims;
        }
        let mut foes = setup
            .enemies
            .iter()
            .map(|&base| Foe {
                health: Target {
                    hp: base.hp - shield,
                    shield,
                },
                base,
                max_shield: shield,
            })
            .collect::<Vec<_>>();
        foes.sort_unstable_by_key(|f| f.base.id);
        for (index, &slot) in slots.iter().enumerate() {
            let tick = party::start_delay(index);
            let pending = foes.iter().enumerate().filter_map(|(i, foe)| {
                let mut clock = self.clock(room, foe.base.id, i, foes.len());
                let start = clock.first_ready();
                if start > tick {
                    return None;
                }
                let intent = clock.decide(foe, foes.len() == 1);
                Some((foe.base.id, start + intent.duration(), intent))
            });
            aims[index] =
                tactics::intercept_at(tick, pending).or_else(|| Member::priority_at(slot, &foes));
        }
        aims
    }

    fn first_exchange(
        &self,
        room: u8,
        setup: &Setup,
        shield: u32,
        members: &[(Stats, Build)],
        aims: &[Option<u32>; 3],
    ) -> Option<FirstExchange> {
        if (self.battle_id, room, shield) != (4, 1, 0)
            || self.rules_version != TACTICS_RULES
            || members.iter().any(|(_, b)| !b.opens_with_power(true))
        {
            return None;
        }
        let [first, second] = setup.enemies.as_slice() else {
            return None;
        };
        let mut foes = [*first, *second].map(|base| Foe {
            health: Target {
                hp: base.hp,
                shield: 0,
            },
            base,
            max_shield: 0,
        });
        let tick = WINDUP_TICKS + party::start_delay(0);
        let mut clock = self.clock(room, first.id, 0, 2);
        let mut next = self.clock(room, second.id, 1, 2);
        let start_tick = next.first_ready();
        let next_hit = WINDUP_TICKS + party::start_delay(1);
        let intent = clock.decide(&foes[0], false);
        if clock.first_ready() + intent.duration() != tick
            || !(tick < start_tick && start_tick < next_hit)
        {
            return None;
        }
        let (stats, build) = members.first()?;
        let remaining = foes.each_mut().map(|foe| {
            if aims[0].is_none_or(|id| id == foe.base.id) {
                foe.health.hit(power_damage(stats));
            }
            Remaining {
                id: foe.base.id,
                hp: foe.health.hp,
                shield: foe.health.shield,
            }
        });
        // Решение второго врага уже принято до следующего усиления.
        // Как в Combat::cancel, гибель имеет приоритет над срывом.
        let reply = (foes[1].health.hp > 0).then(|| {
            let intent = next.decide(&foes[1], false);
            let contact_tick = start_tick + intent.duration();
            let reason = members
                .get(1)
                .filter(|_| next_hit < contact_tick && aims[1].is_none_or(|id| id == second.id))
                .map(|(stats, _)| {
                    let mut target = foes[1].health;
                    target.hit(power_damage(stats));
                    if target.hp == 0 { "death" } else { "stagger" }
                });
            OpeningReply {
                actor_id: second.id,
                start_tick,
                contact_tick,
                threat: intent.threat.into(),
                stop_tick: reason.map(|_| next_hit),
                reason,
            }
        });
        Some(FirstExchange {
            hero_id: build.hero_id,
            tick,
            remaining,
            incoming: intent.damage,
            reply,
        })
    }

    fn clock(&self, room: u8, id: u32, slot: usize, count: usize) -> Clock {
        // Укрепление не меняет момент контакта или силу удара. Парные атаки
        // противников и поочерёдные атаки различаются только выбором боя.
        use timeline::Pattern;
        if self.retinue() && room == ENCOUNTERS {
            return retinue::clock(id);
        }
        if matches!(self.battle_id, WATER | WORKSHOP) {
            match room {
                1 => {
                    let (start, threat) = match (self.battle_id, id) {
                        (WATER, 3) => (26, Threat::Flank),
                        (WATER, _) => (38, Threat::Pressure),
                        _ => (24, Threat::Pressure),
                    };
                    return Clock::new(id, 60)
                        .delayed(start)
                        .with_pattern(Pattern::First(threat));
                }
                ENCOUNTERS => {
                    return Clock::new(id, 40).with_pattern(Pattern::Shield { announced: false });
                }
                _ => {}
            }
        }
        let (start, recovery) = match (self.battle_id, count) {
            (CROSSFIRE, 2) if room == 1 => (if id == 3 { 26 } else { 38 }, 44 + 8 * slot as u64),
            (CROSSFIRE, 1) => (54, 52),
            (3, 5) => [(0, 56), (0, 56), (18, 62), (18, 62), (36, 68)][slot],
            (4, 2) => [(0, 54), (18, 54)][slot],
            (4, 5) => [(0, 74), (18, 74), (36, 74), (54, 74), (72, 74)][slot],
            (5 | PRACTICE, 1) => (24, 52),
            (PRACTICE | CROSSFIRE | WATER | WORKSHOP, 2) => (70, 44 + 8 * slot as u64),
            _ => return groups::clock(id, slot, count, true),
        };
        Clock::new(id, recovery).delayed(start)
    }

    pub(super) fn describe(&self, view: &mut Value) {
        view["location_id"] = self.location_id.into();
        view["scene_id"] = self.scene_id.into();
        view["battle_id"] = self.battle_id.into();
        view["difficulty"] = self.difficulty.into();
        view["grant_version"] = self.grant_version.into();
        view["condition"] = self.condition().into();
    }

    fn condition(&self) -> &'static str {
        if self.retinue() {
            "retinue"
        } else if self.battle_id == WATER {
            "water"
        } else if self.battle_id == WORKSHOP {
            "workshop"
        } else if self.battle_id == CROSSFIRE {
            "crossfire"
        } else if self.battle_id == PRACTICE {
            if self.difficulty == 0 {
                "practice"
            } else {
                "practice_hard"
            }
        } else if self.difficulty == 1 {
            "fortified"
        } else if self.battle_id == 5 {
            "trial"
        } else {
            "normal"
        }
    }
}

impl Plan {
    /// Один и тот же строй для одиночки и отряда. Версия 5 не выбирается
    /// автоматически у уже начатых походов версий 1–4.
    pub fn with_scenario(
        scenario: Scenario,
        room: u8,
        seed: u64,
        formation: &Formation,
        members: Vec<(Stats, Build)>,
    ) -> Result<Self, String> {
        scenario.validate()?;
        let mut plan = Self::with_party(scenario.base(), room, seed, formation, members)?;
        plan.route = scenario.route;
        plan.rules_version = if plan.needs_support() {
            if scenario.rules_version != TACTICS_RULES {
                return Err("Поддержка требует тактического плана.".into());
            }
            SUPPORT_RULES
        } else {
            scenario.rules_version
        };
        plan.scenario = Some(scenario);
        Ok(plan)
    }

    pub(super) fn setup(&self) -> Result<(Setup, u32), String> {
        if self.is_bonus() {
            let shield = 32;
            return Ok((
                Setup {
                    hero_hp: 30,
                    enemies: vec![Enemy {
                        id: 1,
                        hp: 48 + shield,
                        damage: 4,
                    }],
                },
                shield,
            ));
        }
        match &self.scenario {
            Some(data) => data.room(self.room),
            None => base_room(self.route, self.room, self.varied()),
        }
    }

    pub(super) fn enemy_clock(&self, id: u32, slot: usize, count: usize) -> Clock {
        match &self.scenario {
            Some(data) => data.clock(self.room, id, slot, count),
            None => groups::clock(id, slot, count, self.varied()),
        }
    }

    pub(super) fn title(&self) -> &str {
        match &self.scenario {
            Some(data) => &data.title,
            None => crate::session::atlas::TITLES[self.route as usize],
        }
    }
}

pub(super) fn base_room(route: u8, room: u8, varied: bool) -> Result<(Setup, u32), String> {
    let mut setup = encounter(room).ok_or("Неизвестная встреча.")?;
    let enemy = |id, hp, damage| Enemy { id, hp, damage };
    // У каждого маршрута свой порядок угроз. Последний зал всегда с одной целью.
    setup.enemies = match (route, room) {
        (0..=2, 2) if varied => groups::crowd(route),
        (0, _) => setup.enemies,
        (1, 1) => vec![enemy(1, 28, 5), enemy(2, 31, 2)],
        (1, 2) => vec![enemy(1, 37, 3), enemy(2, 29, 4)],
        (1, 3) => vec![enemy(1, 76, 4)],
        (2, 1) => vec![enemy(1, 41, 4), enemy(2, 40, 3)],
        (2, 2) => vec![enemy(1, 34, 6), enemy(2, 57, 3)],
        (2, 3) => vec![enemy(1, 104, 4)],
        _ => return Err("Неизвестный маршрут.".into()),
    };
    let shield = if room == ENCOUNTERS {
        [SHIELD, 32, 48][usize::from(route)]
    } else {
        0
    };
    Ok((setup, shield))
}

impl Plan {
    pub(super) fn varied(&self) -> bool {
        matches!(
            self.rules_version,
            GROUP_RULES
                | BUILD_RULES
                | PARTY_RULES
                | SCENARIO_RULES
                | TACTICS_RULES
                | SPECIALIZATION_RULES
                | SUPPORT_RULES
        )
    }
}

impl Scenario {
    /// Только при чтении оплаченной дополнительной встречи. Кампания передаёт
    /// исторический ключ квитанции и сверяет весь пересобранный checkpoint(0).
    pub fn for_bonus(saved: &BattleCheckpoint, key: Key) -> Result<Self, String> {
        let data = saved.scenario().ok_or("В точке нет сценария.")?;
        data.validate()?;
        if !saved.is_bonus()
            || data.key() != key
            || data.rules_version != TACTICS_RULES
            || (
                key.route,
                key.difficulty,
                key.version,
                data.location_id,
                data.scene_id,
                data.battle_id,
            ) != (4, 0, 2, 10, 4, 4)
            || atlas_data::reward(key).is_none()
        {
            return Err("Сценарий не соответствует оплаченной встрече.".into());
        }
        Ok(data.clone())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn прежние_версии_должны_сохранить_состав_второго_зала() {
        let (original, _) = base_room(1, 2, false).unwrap();
        let (group, _) = base_room(1, 2, true).unwrap();
        assert_eq!(original.enemies.len(), 2);
        assert_eq!(group.enemies.len(), 5);
    }

    #[test]
    fn исходные_финальные_значения_должны_различать_здоровье_и_щит() {
        for (route, hp, shield) in [(0, 21, 24), (1, 44, 32), (2, 56, 48)] {
            let (room, guard) = base_room(route, 3, true).unwrap();
            assert_eq!((room.enemies[0].hp - guard, guard), (hp, shield));
        }
    }
}

#[cfg(test)]
mod conditions {
    use super::*;

    #[test]
    fn новая_запись_не_должна_подменять_версию_на_общей_сцене() {
        let old = scenario(4, 0);
        let mut data = old.clone();
        data.route = 10;
        data.grant_version = 7;
        assert!(data.validate().is_ok());
        for (route, difficulty, version) in [(4, 0, 7), (10, 0, 2), (10, 1, 7)] {
            let key = Key {
                route,
                difficulty,
                version,
            };
            assert!(
                Scenario::for_departure(atlas_data::Departure {
                    key,
                    completed: 1,
                    goal: None
                })
                .is_err()
            );
            assert!(Scenario::new(key, 10, 4, 4, "Пример").is_err());
        }
        let key = data.key();
        for (place, scene, battle) in [(11, 4, 4), (10, 3, 4), (10, 4, 3)] {
            assert!(Scenario::new(key, place, scene, battle, "Пример").is_err());
        }
    }

    fn scenario(route: u8, difficulty: u8) -> Scenario {
        Scenario::new(
            Key {
                route,
                difficulty,
                version: 2,
            },
            if route == 5 { 11 } else { 10 },
            route,
            route,
            "Проверка",
        )
        .unwrap()
    }

    #[test]
    fn обычный_вариант_должен_брать_исходную_группу_без_смены_силы_атаки() {
        for (route, base) in [(3, 0), (4, 1)] {
            let (room, shield) = scenario(route, 0).room(2).unwrap();
            let (original, guard) = base_room(base, 2, true).unwrap();
            assert_eq!((room, shield), (original, guard));
        }
    }

    #[test]
    fn укрепление_должно_округлять_четверть_вверх_для_каждой_цели() {
        let (room, shield) = scenario(3, 1).room(1).unwrap();
        assert_eq!(room.enemies[0].hp, 23);
        assert_eq!(room.enemies[1].hp, 23);
        assert_eq!(shield, 0);
    }

    #[test]
    fn риск_должен_показывать_исходный_щит_до_залпа() {
        assert_eq!(scenario(4, 0).risk().unwrap(), (32, 0));
        assert_eq!(scenario(4, 1).risk().unwrap(), (40, 25));
    }

    #[test]
    fn укрепление_не_должно_умножать_щит_вместе_со_здоровьем() {
        let (room, shield) = scenario(4, 1).room(3).unwrap();
        assert_eq!((room.enemies[0].hp - shield, shield), (55, 40));
    }

    #[test]
    fn укрепление_не_должно_увеличить_урон_группы() {
        let damage = |difficulty| {
            scenario(4, difficulty)
                .room(2)
                .unwrap()
                .0
                .enemies
                .into_iter()
                .map(|e| e.damage)
                .collect::<Vec<_>>()
        };
        assert_eq!(damage(1), damage(0));
    }

    #[test]
    fn испытание_должно_усилить_только_финальный_щит() {
        let (room, shield) = scenario(5, 0).room(3).unwrap();
        assert_eq!((room.enemies[0].hp - shield, shield), (56, 60));
        assert_eq!(
            scenario(5, 0).room(1).unwrap(),
            base_room(2, 1, true).unwrap()
        );
    }

    #[test]
    fn неизвестное_условие_не_должно_подменяться_обычным() {
        assert!(
            Scenario::new(
                Key {
                    route: 4,
                    difficulty: 2,
                    version: 1
                },
                10,
                4,
                4,
                "Проверка"
            )
            .is_err()
        );
    }
}
