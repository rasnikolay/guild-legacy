//! Снимок для Progress.present во дворе. Сеанс проверяет ключ при подтверждении.
use guild_systems::{
    campaign::State,
    growth::{ChoiceChange, ChoiceContext, PersonalChoice},
    ids::HeroId,
    treasury::GuildProgress,
};
use serde_json::{Value, json};

pub(crate) const TRAINING_TITLE: &str = "Открыть первые умения";
pub(crate) const TRAINING_REQUIRED: &str = "Сначала откройте первые умения в разделе «Развитие».";
pub(crate) const TRAINING_EFFECT: &str = "Откроет два приёма и два пассивных умения. Для каждого героя можно бесплатно составить свой набор из пяти умений.";

pub fn view(s: &State, prefix: &str) -> Value {
    view_for(s, guild_systems::campaign::FOUNDER, prefix).unwrap_or(Value::Null)
}

pub fn view_for(s: &State, hero: HeroId, prefix: &str) -> Result<Value, String> {
    let roster = s.roster()?;
    let person = roster.hero(hero).map_err(|_| "Герой недоступен.")?;
    let guild = s.treasury.progress();
    let fame = match guild {
        GuildProgress::Founded => "0",
        GuildProgress::Renowned => "1",
    };
    let unlocks: &[&str] = if guild.forge_unlocked() {
        &["Кузница"]
    } else {
        &[]
    };

    let farming = s
        .trails
        .chapters
        .farms
        .iter()
        .any(|f| f.slots.contains(&Some(hero)));
    let busy = farming
        || s.on_guard(hero)
        || ((!s.trails.company.runs.is_empty() || !s.trails.company.bonuses.is_empty())
            && s.locks()?.busy().heroes.contains(&hero));
    // Прежняя одиночная попытка разрешает подготовку после Esc.
    let context = if s.active.is_some() {
        ChoiceContext::HomeAfterEsc
    } else {
        ChoiceContext::Home
    };
    let mut current = String::new();
    let mut options = Vec::new();
    for (choice, suffix) in [
        (PersonalChoice::Attack, "attack"),
        (PersonalChoice::Health, "health"),
    ] {
        // Сравниваем независимые копии, включая уже действующий вариант.
        let mut preview = person.progress;
        let Ok(change) = preview.choose(context, choice) else {
            continue;
        };
        let bonuses = preview.bonuses();
        let effect = match choice {
            PersonalChoice::Attack => format!("Атака +{}", bonuses.attack),
            PersonalChoice::Health => format!("Здоровье +{}", bonuses.health),
        };
        let active = change == ChoiceChange::Unchanged;
        if active {
            current.clone_from(&effect);
        }
        options.push(json!({
            "key": format!("{prefix}:{suffix}"),
            "effect": effect,
            "enabled": !active && !busy,
            "active": active,
        }));
    }
    let hint = if let Some(site) = s.guard_site(hero) {
        site.guard_reason
    } else if farming {
        "Герой на фарме. Чтобы сменить бонус, отзовите отряд."
    } else if busy {
        "Герой в походе. Изменить бонус можно после возвращения."
    } else if options.is_empty() {
        "Бонус можно выбрать дома с 5-го уровня героя."
    } else if current.is_empty() {
        "Выберите один бонус или решите позже. Дома смена бесплатна."
    } else {
        "Дома можно бесплатно заменить один бонус другим."
    };

    // Числа из JSON в Godot могут потерять точность на большом опыте.
    Ok(json!({
        "hero_name": crate::company::identity::name(person),
        "guild_name": s.guild,
        "hero_level": person.progress.level().to_string(),
        "experience": person.progress.total_experience().to_string(),
        "guild_level": guild_systems::circle::level(s.treasury.wins()).to_string(),
        "fame": fame,
        "unlocks": unlocks,
        "hint": hint,
        "current": current,
        "options": options,
    }))
}

#[cfg(test)]
mod tests {
    use super::*;
    use guild_systems::{
        campaign::{Checkpoint, FOUNDER},
        growth::PersonalProgress,
        inventory::Inventory,
        treasury::{Amount, Treasury},
    };
    use std::num::NonZeroU128;

    fn state(progress: PersonalProgress) -> State {
        let inventory = Inventory::new(FOUNDER);
        State {
            campaign: NonZeroU128::MIN,
            story: "Поход".into(),
            guild: "Соколы".into(),
            founder: "Мира".into(),
            revision: 1,
            treasury: Treasury::default(),
            progress,
            loadouts: vec![
                guild_systems::loadouts::Loadouts::migrate(FOUNDER, &inventory).unwrap(),
            ],
            inventory,
            active: None,
            last: None,
            journal: None,
            trails: Default::default(),
            skills: Default::default(),
            circle: Default::default(),
            sort_rules: Default::default(),
            sort_history: Default::default(),
        }
    }

    #[test]
    fn снимок_до_пятого_уровня_должен_содержать_поля_экрана_без_вариантов() {
        let s = state(PersonalProgress::from_legacy(399));
        assert_eq!(
            view(&s, "r1"),
            json!({
                "hero_name": "Мира",
                "guild_name": "Соколы",
                "hero_level": "4",
                "experience": "399",
                "guild_level": "1",
                "fame": "0",
                "unlocks": [],
                "hint": "Бонус можно выбрать дома с 5-го уровня героя.",
                "current": "",
                "options": [],
            })
        );
    }

    #[test]
    fn дополнительная_встреча_без_основного_похода_должна_блокировать_смену_бонуса() {
        let mut s = state(PersonalProgress::from_legacy(400));
        let (formation, item_ids) = s
            .locks()
            .unwrap()
            .prepare(
                &s.roster().unwrap(),
                &s.inventory,
                [Some(FOUNDER), None, None, None, None],
            )
            .unwrap();
        s.trails.company.bonuses.insert(
            1,
            guild_systems::campaign::company::Bonus {
                formation,
                item_ids,
                playback: guild_systems::tempo::Defaults::default().watched(false),
                tick: 0,
                stamp: vec![],
            },
        );
        let page = view(&s, "busy");
        assert_eq!(page["options"][0]["enabled"], false);
        assert_eq!(page["options"][1]["enabled"], false);
        s.trails.company.bonuses.clear();
        assert_eq!(view(&s, "free")["options"][0]["enabled"], true);
    }

    #[test]
    fn пятый_уровень_должен_открыть_два_варианта_без_автовыбора() {
        let mut s = state(PersonalProgress::from_legacy(375));
        s.progress.gain_experience(25).unwrap();
        let snapshot = view(&s, "home:7");
        assert_eq!(snapshot["hero_level"], "5");
        assert_eq!(snapshot["current"], "");
        assert_eq!(
            snapshot["options"],
            json!([
                {"key": "home:7:attack", "effect": "Атака +1", "active": false, "enabled": true},
                {"key": "home:7:health", "effect": "Здоровье +5", "active": false, "enabled": true},
            ])
        );
    }

    #[test]
    fn перенос_должен_сразу_открыть_выбор_по_опыту_без_славы() {
        let s = state(PersonalProgress::from_legacy(525));
        let snapshot = view(&s, "r1");
        assert_eq!(snapshot["hero_level"], "6");
        assert_eq!(snapshot["fame"], "0");
        assert_eq!(snapshot["current"], "");
        assert_eq!(snapshot["options"][0]["enabled"], true);
        assert_eq!(snapshot["options"][1]["enabled"], true);
    }

    #[test]
    fn первая_победа_до_переноса_должна_дать_славу_и_доступ_гильдии() {
        let mut s = state(PersonalProgress::from_legacy(25));
        s.treasury = Treasury::from_validated_v3(5).unwrap();
        let snapshot = view(&s, "r1");
        assert_eq!(snapshot["guild_level"], "2");
        assert_eq!(snapshot["fame"], "1");
        assert_eq!(snapshot["unlocks"], json!(["Кузница"]));
        assert_eq!(snapshot["options"], json!([]));
    }

    #[test]
    fn повторные_победы_не_должны_умножать_славу_даже_при_пустой_казне() {
        let mut s = state(PersonalProgress::from_legacy(50));
        s.treasury = Treasury::from_validated(Amount::default(), 2);
        let snapshot = view(&s, "r1");
        assert_eq!(snapshot["fame"], "1");
        assert_eq!(snapshot["unlocks"], json!(["Кузница"]));
    }

    #[test]
    fn возврат_домой_с_точкой_маршрута_должен_разрешить_замену_бонуса() {
        let mut s = state(PersonalProgress::restore(525, Some(PersonalChoice::Attack)).unwrap());
        s.active = Some(Checkpoint {
            attempt: 22,
            encounter: 2,
            completed_steps: 120,
        });
        let before = view(&s, "r1");
        assert_eq!(before["current"], before["options"][0]["effect"]);
        assert_eq!(before["options"][0]["active"], true);
        assert_eq!(before["options"][0]["enabled"], false);
        assert_eq!(before["options"][1]["enabled"], true);

        assert_eq!(
            s.progress
                .choose(ChoiceContext::HomeAfterEsc, PersonalChoice::Health),
            Ok(ChoiceChange::Changed)
        );
        let after = view(&s, "r2");
        assert_eq!(after["current"], "Здоровье +5");
        assert_eq!(after["options"][1]["active"], true);
        assert_eq!(after["options"][1]["enabled"], false);
        assert_eq!(after["options"][0]["enabled"], true);
        assert_eq!(after["options"][0]["key"], "r2:attack");
    }

    #[test]
    fn снимок_должен_сохранить_точность_опыта_и_уровня_на_пределе() {
        let s = state(PersonalProgress::restore(u64::MAX, Some(PersonalChoice::Health)).unwrap());
        let snapshot = view(&s, "r1");
        assert_eq!(snapshot["experience"], "18446744073709551615");
        assert_eq!(snapshot["hero_level"], "184467440737095517");
        assert_eq!(snapshot["current"], "Здоровье +5");
    }
}
