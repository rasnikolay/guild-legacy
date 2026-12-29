//! Встречи глав. Сценарий задаёт противников и темп. Действия, урон,
//! отмены, снаряжение и приёмы остаются у общей боевой арены.
use super::{
    Arena, Clock, Enemy, FOUNDER, Plan, SUPPORT_RULES, Setup, State, TACTICS_RULES,
    tactics::Threat, timeline::Pattern,
};
use crate::company;
use guild_systems::chapters::Stage;
use serde_json::{Value, json};

pub const REGION: [&str; guild_systems::chapters::COUNT as usize] = [
    "Янтарная долина",
    "Море фонарей",
    "Каменный пояс",
    "Небесный сад",
    "Ледяная корона",
];
pub const SITES: [&str; guild_systems::chapters::COUNT as usize * 4] = [
    "Лисий брод",
    "Дозорная мельница",
    "Вересковый круг",
    "Золотые ворота",
    "Коса кораблей",
    "Солёные сваи",
    "Грот прилива",
    "Огненный маяк",
    "Медные карьеры",
    "Мост великанов",
    "Чёрная кузня",
    "Пасть вулкана",
    "Висячие сады",
    "Поющие чаши",
    "Крылатый храм",
    "Ступени ветра",
    "Синий разлом",
    "Северный порт",
    "Зеркало зимы",
    "Венец зари",
];
const WARDENS: [&str; 20] = [
    "Лесной рогач",
    "Бурый дозорный",
    "Вожак чащи",
    "Янтарный рыцарь",
    "Клешня отлива",
    "Капитан отмели",
    "Певец глубин",
    "Хозяин огня",
    "Медный бур",
    "Пламенный бык",
    "Искра горна",
    "Камнеглот",
    "Ловчий сада",
    "Страж истока",
    "Вихрекрыл",
    "Небесный лев",
    "Охотник льда",
    "Синий великан",
    "Снежный змей",
    "Зимний король",
];
const MOBS: [[&str; 3]; 5] = [
    ["Степной волк", "Дикий кабан", "Стая волков"],
    ["Береговой краб", "Летучий скат", "Крабы отмели"],
    ["Угольный жук", "Железный голем", "Огненный выводок"],
    ["Грифон", "Лунная мантикора", "Пара грифонов"],
    ["Ледяной вепрь", "Снежный дракон", "Северное стадо"],
];

#[derive(Clone, Copy)]
enum Style {
    Shell,
    Strike,
    Rear,
    Rush,
}
struct Encounter {
    stage: Stage,
    name: &'static str,
    art: u8,
    hp: u32,
    shield: u32,
    damage: u32,
    count: u32,
    style: Style,
    seconds: u64,
}
impl Encounter {
    fn new(s: Stage) -> Self {
        use Style::*;
        let tier = u32::from(s.tier());
        let region = (s.chapter() - 1) as usize;
        // Ориентир — стартовое оружие, опыт только за первые победы и по
        // ступени обучения на участок. Экипировка игрока цену встречи не меняет.
        let rank = (92 * tier + 72) / 300;
        let atk = 5 + tier + rank;
        let life = 36 + 6 * tier + 2 * rank;
        if s.boss() {
            let style = [
                Rush, Strike, Rear, Shell, Rear, Shell, Rush, Strike, Shell, Rush, Strike, Shell,
                Rear, Strike, Rear, Rush, Strike, Shell, Rush, Rear,
            ][tier as usize];
            let (power, divisor, seconds) = match style {
                Rush => (13, 10, 10),
                Strike => (12, 6, 12),
                Rear => (13, 7, 11),
                Shell => (14, 9, 11),
            };
            let hp = atk * power;
            let shield = if matches!(style, Shell) { hp / 3 } else { 0 };
            Self {
                stage: s,
                name: WARDENS[tier as usize],
                art: 3 + tier as u8 % 4,
                hp,
                shield,
                damage: life / divisor,
                count: 1,
                style,
                seconds,
            }
        } else {
            let kind = [0, 1, 0, 2, 1, 0, 2, 1, 2][usize::from((s.local() - 1) % 10)];
            let count = if kind == 2 { 2 } else { 1 };
            let style = match (region, kind) {
                (_, 2) | (3, _) => Rear,
                (1 | 2, 1) => Shell,
                (_, 1) => Strike,
                _ => Rush,
            };
            let hp = atk * ([3, 5, 3][kind]) + tier / 2;
            let shield = if matches!(style, Shell) { hp / 3 } else { 0 };
            Self {
                stage: s,
                name: MOBS[region][kind],
                art: if kind == 1 { 2 } else { 1 },
                hp,
                shield,
                damage: (life / (if kind == 2 { 26 } else { 17 })).max(1),
                count,
                style,
                seconds: 12,
            }
        }
    }
    fn clock(&self, id: u32, slot: usize) -> Clock {
        let (delay, recovery, pattern) = match self.style {
            Style::Shell => (0, 56, Pattern::Shield { announced: false }),
            Style::Strike => {
                // Атака 6 раньше запускает натиск. Два такта сохраняют победу после урока.
                let recovery = if self.stage.number() == 20 { 58 } else { 56 };
                (22, recovery, Pattern::First(Threat::Heavy))
            }
            Style::Rear => (5, 50, Pattern::First(Threat::Flank)),
            Style::Rush => (0, 40, Pattern::First(Threat::Pressure)),
        };
        Clock::new(id, recovery)
            .delayed(delay + slot as u64 * 25)
            .with_pattern(pattern)
    }
    fn view(&self) -> Value {
        let s = self.stage;
        let hint = match self.style {
            Style::Shell => "После потери щита бьёт тяжело.",
            Style::Strike => "Тяжёлый удар по самому здоровому.",
            Style::Rear => "Первый удар направлен в тыл.",
            Style::Rush => "Быстрый натиск на передний ряд.",
        };
        json!({"name":self.name,"art":self.art,"hp":self.hp-self.shield,"shield":self.shield,
  "damage":self.damage,"count":self.count,"seconds":self.seconds,"hint":hint,
  "first":s.prize(true),"repeat":s.prize(false)})
    }
}
pub fn describe(stage: Stage) -> Value {
    Encounter::new(stage).view()
}

pub struct ResultRow {
    pub won: bool,
    pub ticks: u64,
    pub replay: Value,
    pub reports: Vec<super::BattleReport>,
}
pub fn fight(s: &State, stage: Stage, record: bool) -> Result<ResultRow, String> {
    let formation = s.road_formation(stage)?;
    fight_in(s, stage, formation, record)
}

/// Одинаковые противники и правила при личном запуске и работе отряда.
pub(crate) fn fight_in(
    s: &State,
    stage: Stage,
    formation: guild_systems::formation::Formation,
    record: bool,
) -> Result<ResultRow, String> {
    let e = Encounter::new(stage);
    let roster = s.roster()?;
    let mut members = company::guild_members(s, &formation)?;
    let road = &s.trails.chapters;
    for (stats, build) in &mut members {
        let level = roster
            .hero(build.hero_id)
            .map_err(|_| "Герой недоступен.")?
            .progress
            .level();
        let training = if build.hero_id == FOUNDER {
            road.lessons
        } else {
            [0; 2]
        };
        *stats = stats
            .clone()
            .for_chapter(level, training, road.guard && build.hero_id == FOUNDER);
    }
    // Ранний натиск после усиления атаки даёт лишний контакт у одиночки.
    // Компенсируем его после контакта, сохраняя темп при срыве замаха.
    let pressure_delay = match (
        members.len(),
        stage.boss(),
        e.style,
        road.guard && formation.participants().any(|id| id == FOUNDER),
    ) {
        (1, true, Style::Rear, _) | (1, true, Style::Strike, true) => 11,
        _ => 0,
    };
    let mut plan = Plan::with_party(0, 1, 17, &formation, members)?;
    plan.rules_version = if plan.needs_support() {
        SUPPORT_RULES
    } else {
        TACTICS_RULES
    };
    let plan = plan
        .with_specializations(company::specialties::choices(s, &formation)?)?
        .with_pairs(company::pairs::choices(s, &formation)?)?
        .with_reserves(company::options::reserves(s, &formation)?)?
        .with_reactions(company::options::reactions(s, &formation)?)?;
    let setup = Setup {
        hero_hp: 30,
        enemies: (1..=e.count)
            .map(|id| Enemy {
                id,
                hp: e.hp,
                damage: e.damage,
            })
            .collect(),
    };
    let mut arena = Arena::with_clocks(plan, setup, e.shield, |_, id, i, _| {
        e.clock(id, i).with_pressure_delay(pressure_delay)
    })?;
    let opening = record.then(|| arena.view());
    let mut events = vec![];
    let ticks = arena.run(e.seconds * 60, record.then_some(&mut events));
    let won = arena.result().is_some_and(|(won, _)| won);
    let replay = if let Some(view) = opening {
        let rest: u32 = arena
            .visible
            .targets
            .iter()
            .map(|t| t.health.hp + t.health.shield)
            .sum();
        let status = if won {
            "win"
        } else if arena.result().is_none() {
            "timeout"
        } else {
            "fallen"
        };
        let final_hit = events
            .iter()
            .rev()
            .find(|ev| ev["kind"] == "contact" && ev["hp"] == 0 && ev.get("threat").is_some());
        json!({"stage":stage.number(),"ticks":ticks,"status":status,"rest":rest,"total":e.hp*e.count,
    "hit":final_hit,"heroes":view["heroes"],"targets":view["targets"],"events":events})
    } else {
        Value::Null
    };
    let reports = if won {
        arena.member_reports()
    } else {
        Vec::new()
    };
    Ok(ResultRow {
        won,
        ticks,
        replay,
        reports,
    })
}
