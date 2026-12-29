//! Для новой отправки. Продолжение боя использует выбор из снимка.
use crate::arena::Specialization;
use guild_systems::{
    campaign::State,
    formation::Formation,
    ids::HeroId,
    skills::{Mode, Study},
};

// Включить вместе с записью и чтением необязательного блока профиля.
pub const ENABLED: bool = true;
pub const WAIT: &str = "Сохранение специализаций пока недоступно.";

pub fn choices(s: &State, formation: &Formation) -> Result<Vec<(HeroId, Specialization)>, String> {
    let mut result = Vec::new();
    for hero in formation.participants() {
        let pair = s
            .loadouts
            .iter()
            .find(|pair| pair.owner() == hero)
            .ok_or("Нет наборов героя.")?;
        if let Some(mode) = pair.effective(s)? {
            let choice = match mode {
                Mode::Rescue => Specialization::Rescue,
                Mode::Finish => Specialization::Finish,
                Mode::Rally => Specialization::Rally,
                Mode::Relay => Specialization::Relay,
            };
            result.push((hero, choice));
        }
    }
    Ok(result)
}

pub fn study(node: Study) -> (String, String) {
    let (condition, effect) = match node {
        Study::Rescue => (
            "После школы Стража.",
            "В кузнице откроется перенос одного заряда прикрытия раненому союзнику.",
        ),
        Study::Finish => (
            "После школы Пробойника.",
            "В кузнице откроется обмен части урона по щиту на урон по одиночной цели без щита.",
        ),
        Study::Joint => (
            "После учений гильдии и хотя бы одного исследования специализации.",
            "В кузнице откроются альтернативы своей школы. Нужны уровень 7 и 24 личных зачёта приёма.",
        ),
    };
    (condition.into(), effect.into())
}

use guild_systems::{
    loadouts::{Loadouts, Preset},
    skills::{Action, Branch, Plan},
};
use serde_json::{Value, json};
const MODES: [(&str, &str, Option<Mode>); 5] = [
    ("normal", "Обычный режим", None),
    ("rescue", "Спасение", Some(Mode::Rescue)),
    ("finish", "Добивание", Some(Mode::Finish)),
    ("rally", "Воодушевление", Some(Mode::Rally)),
    ("relay", "Эстафета", Some(Mode::Relay)),
];

pub(super) fn labels(mode: Option<Mode>) -> (&'static str, &'static str) {
    MODES
        .into_iter()
        .find(|row| row.2 == mode)
        .map(|row| (row.0, row.1))
        .unwrap_or_default()
}

pub fn title(pair: &Loadouts, preset: Preset) -> &'static str {
    labels(pair.mode(preset)).1
}

pub(super) fn describe(mode: Option<Mode>, branch: Option<Branch>) -> String {
    match mode {
        None=>"Приём действует без специализации.".into(),
        Some(Mode::Rescue) if branch==Some(Branch::Warden)=>"По одному заряду себе и раненому союзнику без защиты с наибольшей потерей здоровья, ещё два третьему. В паре остаются 2 + 2.".into(),
        Some(Mode::Rescue)=>"По одному заряду себе и раненому союзнику без прикрытия с наибольшей потерей здоровья. Без такого союзника действует обычное прикрытие.".into(),
        Some(Mode::Finish)=>{
            let cap=if branch==Some(Branch::Breaker){10}else{6};
            format!("Пробой по одиночной цели без щита с начала удара наносит ещё 2 урона. При щите предел бонуса снижается с {cap} до {}.",cap-2)
        },
        Some(Mode::Rally)=>"После последнего блока прикрытия один раз за зал сокращает восстановление второго приёма защищённого героя с 90 до 60 шагов. Работает и на себе.".into(),
        Some(Mode::Relay)=>"При разрушении щита ближайший живой союзник получает +3 к одному обычному удару один раз за зал. В одиночку выберите «Добивание».".into(),
    }
}

fn condition(mode: Option<Mode>, level: u64, uses: [u64; 2]) -> String {
    let Some(mode) = mode else {
        return "Бесплатно, без требований к вещам.".into();
    };
    let (base, n) = match mode {
        Mode::Rescue | Mode::Rally => (
            "Исследование Стража, «Прикрытие», нагрудник и обувь от +1.",
            uses[0],
        ),
        Mode::Finish | Mode::Relay => (
            "Исследование Пробойника, «Пробой», клинок и перчатки от +1.",
            uses[1],
        ),
    };
    if matches!(mode, Mode::Rally | Mode::Relay) {
        format!("{base} Совместное исследование, уровень {level}/7, владение {n}/24.")
    } else {
        base.into()
    }
}

fn key(prefix: &str, hero: HeroId, preset: Preset, id: &str) -> String {
    format!(
        "{prefix}:specialize:{}:{}:{id}",
        hero.get(),
        preset as usize
    )
}

pub fn view(s: &State, hero: HeroId, prefix: &str) -> Option<Value> {
    let pair = s.loadouts.iter().find(|pair| pair.owner() == hero)?;
    let level = s.roster().ok()?.hero(hero).ok()?.progress.level();
    let uses = s.skills.schools.uses(hero);
    let mut sets = Vec::new();
    for preset in [Preset::First, Preset::Second] {
        let set = pair.get(preset);
        let mode = pair.mode(preset);
        let before = describe(mode, set.selection.branch);
        let mut rows = Vec::new();
        let unavailable = mode.and_then(|m| {
            pair.allowed(&s.skills, level, &s.inventory, preset, m)
                .err()
        });
        for (id, title, choice) in MODES {
            let plan = Plan::new(s, &s.skills, hero, Action::Specialize(preset, choice)).ok()?;
            let reason = if plan.selected() {
                unavailable.or(plan.reason())
            } else {
                plan.reason().or((!ENABLED).then_some(WAIT))
            };
            let key = if reason.is_none() && !prefix.is_empty() {
                key(prefix, hero, preset, id)
            } else {
                String::new()
            };
            rows.push(
                json!({"id":id,"title":title,"key":key,"selected":plan.selected(),
                "condition":condition(choice,level,uses),"reason":reason.unwrap_or(""),
                "before":before,"after":describe(choice,set.selection.branch)}),
            );
        }
        sets.push(json!({"name":set.name,"preset":preset as usize,"selected":labels(mode).0,
            "reason":unavailable.unwrap_or(""),"choices":rows,
            "active":pair.specialization_ids()[0]==preset as u8+1 && pair.effective(s).ok().flatten().is_some()}));
    }
    Some(Value::Array(sets))
}

pub fn preview(
    s: &State,
    hero: HeroId,
    prefix: &str,
    token: &str,
) -> Result<(Plan, String, String), String> {
    if !ENABLED {
        return Err(WAIT.into());
    }
    let pair = s
        .loadouts
        .iter()
        .find(|pair| pair.owner() == hero)
        .ok_or("Нет наборов героя.")?;
    for preset in [Preset::First, Preset::Second] {
        for (id, title, mode) in MODES {
            if token != key(prefix, hero, preset, id) {
                continue;
            }
            let plan = Plan::new(s, &s.skills, hero, Action::Specialize(preset, mode))?;
            if let Some(reason) = plan.reason() {
                return Err(reason.into());
            }
            let set = pair.get(preset);
            let branch = set.selection.branch;
            let effect = format!(
                "Было · {}\nСтанет · {}\nДействует при применении набора. Вещи не меняются.",
                describe(pair.mode(preset), branch),
                describe(mode, branch)
            );
            return Ok((plan, format!("{} · {title}", set.name), effect));
        }
    }
    Err("Откройте кузницу заново.".into())
}

#[cfg(test)]
mod tests {
    use super::*;
    use guild_systems::{
        campaign::FOUNDER,
        formation::Roster,
        inventory::{ItemDef, ItemSpec, Quality, Slot},
        loadouts::Loadout,
        skills::Secondary,
    };

    fn sample() -> (State, Formation) {
        let s = State::new(std::num::NonZeroU128::MIN, "test", "Г", "А").unwrap();
        let f = Formation::restore(
            [Some(FOUNDER), None, None, None, None],
            Roster {
                available: &[FOUNDER],
                limit: 1,
            },
        )
        .unwrap();
        (s, f)
    }

    #[test]
    fn старый_профиль_должен_оставить_версию_боя_без_изменений() {
        let (s, f) = sample();
        assert_eq!(s.loadouts[0].specialization_ids(), [0; 3]);
        assert!(choices(&s, &f).unwrap().is_empty());
        let rows = view(&s, FOUNDER, "p").unwrap();
        assert_eq!(rows[0]["selected"], "normal");
        assert_eq!(rows[1]["choices"][1]["key"], "");
    }

    #[test]
    fn план_должен_получить_только_активный_режим_совместимого_набора() {
        let (mut s, f) = sample();
        s.skills.training = true;
        s.skills.schools.nodes[1] = true;
        s.skills.studies[1] = true;
        let id = s
            .inventory
            .issue(ItemSpec {
                def: ItemDef::Gloves,
                base: 3,
                quality: Quality::Green,
                property: None,
            })
            .unwrap()
            .id;
        s.inventory.equip(FOUNDER, id).unwrap();
        let blade = s
            .inventory
            .equipped(FOUNDER)
            .unwrap()
            .get(Slot::Blade)
            .unwrap()
            .id();
        s.inventory.sharpen(id).unwrap();
        s.inventory.sharpen(blade).unwrap();
        let mut set = Loadout::capture("Один", s.inventory.equipped(FOUNDER).unwrap());
        set.selection.secondary = Some(Secondary::Sunder);
        let pair = &mut s.loadouts[0];
        pair.save(Preset::First, set, &s.inventory).unwrap();
        pair.activate(Preset::First);
        pair.restore_specializations([1, 2, 0]).unwrap();
        assert_eq!(
            choices(&s, &f).unwrap(),
            vec![(FOUNDER, Specialization::Finish)]
        );
        s.inventory.unequip(FOUNDER, id).unwrap();
        assert!(choices(&s, &f).unwrap().is_empty());
        let rows = view(&s, FOUNDER, "page").unwrap();
        assert_eq!(rows[0]["active"], false);
        assert_eq!(rows[0]["selected"], "finish");
    }
}
