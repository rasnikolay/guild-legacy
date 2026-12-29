//! Тренировка без ответных ударов, расхода ресурсов и наград.
//! `view(s, None)` — два учебных комплекта без личных бонусов.
//! `view(s, Some(id))` — основатель сейчас и после замены одной вещью со склада.
//! Сеанс проверяет ключ и ревизию до вызова. Ошибка выбора возвращает Err.
//!
//! UI может показать готовый многострочный `text` или построить таблицу из JSON.
//! `mode` = control | candidate, `candidate_id` = null | десятичная строка,
//! `before_label`, `after_label` — заголовки колонок. `attack`, `start_hp` и
//! `scenarios[].forecast` — числа {before, after, delta}. Прогноз первого удара
//! дан до поглощения и ограничения остатком здоровья.
//! `scenarios[]` в порядке single, group, shield — {id, label, forecast, before,
//! after}. В каждой колонке {hits, shield_hits, contacts[]}, где shield_hits —
//! число контактов со щитом до пробития (0 при старте без щита). Каждый контакт
//! содержит числа alive, hp, shield на момент удара, forecast для этих условий,
//! фактические hp_loss, shield_loss и остатки hp_left, shield_left.

use guild_systems::{
    campaign::{FOUNDER, State},
    circle::Bonuses,
    growth::PersonalProgress,
    ids::{HeroId, ItemId},
    inventory::{Inventory, InventoryError, Item, ItemDef, ItemSpec, Property, Quality, Slot},
    stats::{self, Change, Comparison, Stats, Target},
};
use serde::Serialize;
use serde_json::{Value, json};

const BASE_HP: u32 = 30;
// Часть здоровья заменена щитом. Общий запас у всех целей одинаков.
const DURABILITY: u32 = 45;
const SHIELD: u32 = 24;
const PLAIN: Target = Target {
    hp: DURABILITY,
    shield: 0,
};
const GUARDED: Target = Target {
    hp: DURABILITY - SHIELD,
    shield: SHIELD,
};
const MISMATCH: &str = "Прогноз не совпал с результатом тренировки.";

pub fn view(s: &State, candidate: Option<ItemId>) -> Result<Value, String> {
    view_for(s, FOUNDER, candidate)
}

pub fn view_for(s: &State, hero: HeroId, candidate: Option<ItemId>) -> Result<Value, String> {
    view_at(s, hero, candidate, None)
}

pub(crate) fn view_at(
    s: &State,
    hero: HeroId,
    candidate: Option<ItemId>,
    slot: Option<Slot>,
) -> Result<Value, String> {
    let roster = s.roster()?;
    let person = roster.hero(hero).map_err(|_| "Герой недоступен.")?;
    let (mode, before_label, after_label, comparison) = match candidate {
        None => (
            "control",
            "Комплект А",
            "Комплект Б",
            control().map_err(|_| "Учебные комплекты недоступны.")?,
        ),
        Some(id) => (
            "candidate",
            "Надето",
            "После замены",
            replacement(
                &s.inventory,
                hero,
                &person.progress,
                s.circle.bonuses(hero),
                id,
                slot,
            )
            .map_err(|_| "Для сравнения выберите вещь со склада.")?,
        ),
    };
    let attack = comparison.attack();
    let hp = comparison.start_hp(BASE_HP);
    let (before_name, after_name) = match candidate {
        None => (
            "Против группы · +0".to_owned(),
            "Против щита · +0".to_owned(),
        ),
        Some(id) => {
            let next = s.inventory.item(id).ok_or("Вещь не найдена.")?;
            let current = comparison
                .before
                .equipment()
                .get(slot.unwrap_or(next.slot()));
            (
                current.map_or_else(|| "Место свободно".to_owned(), label),
                label(next),
            )
        }
    };
    let mut lines = vec![
        format!("{before_label} → {after_label}"),
        format!(
            "Атака {} → {} · Здоровье {} → {}",
            attack.before, attack.after, hp.before, hp.after
        ),
    ];
    let mut scenarios = Vec::new();
    let single = comparison.basic(1, false);
    for (id, label, targets) in [
        ("single", "Одна цель", &[PLAIN][..]),
        ("group", "Две цели", &[PLAIN, PLAIN][..]),
        ("shield", "Цель со щитом", &[GUARDED][..]),
    ] {
        let forecast = comparison.basic(targets.len(), targets[0].shield > 0);
        let before = run(&comparison.before, targets, forecast.before, single.before)?;
        let after = run(&comparison.after, targets, forecast.after, single.after)?;
        lines.push(format!(
            "{label} · Прогноз {} → {} · Всего ударов {} → {}",
            forecast.before, forecast.after, before.hits, after.hits,
        ));
        if before.shield_hits > 0 {
            lines.push(format!(
                "Ударов до снятия щита {} → {} · Урон следующим ударом {} → {}",
                before.shield_hits,
                after.shield_hits,
                before.next_damage(),
                after.next_damage()
            ));
        }
        scenarios.push(json!({
            "id": id, "label": label, "forecast": change(forecast),
            "before": before, "after": after,
        }));
    }
    lines.push("Прогноз до поглощения проверен на каждом ударе. Тренировка без наград.".to_owned());
    let mut result = json!({
        "mode": mode, "candidate_id": candidate.map(|id| id.get().to_string()),
        "before_label": before_label, "after_label": after_label,
        "before_name":before_name, "after_name":after_name,
        "attack": change(attack), "start_hp": change(hp), "text": lines.join("\n"),
    });
    result["scenarios"] = Value::Array(scenarios);
    Ok(result)
}

fn change(value: Change) -> Value {
    json!({"before": value.before, "after": value.after, "delta": value.delta})
}

fn label(item: &Item) -> String {
    format!("{} · +{}", crate::names::short(item), item.level())
}

fn replacement(
    inventory: &Inventory,
    hero: HeroId,
    progress: &PersonalProgress,
    guild: Bonuses,
    id: ItemId,
    slot: Option<Slot>,
) -> Result<Comparison, InventoryError> {
    let equipped = inventory
        .equipped(hero)
        .ok_or(InventoryError::UnknownHero)?;
    let item = inventory
        .storage()
        .iter()
        .find(|item| item.id() == id)
        .ok_or(InventoryError::NotInStorage)?;
    stats::stats(equipped, progress)
        .with_guild(guild)
        .compare_item_at(item, slot.unwrap_or(item.slot()))
}

// Только учебный инвентарь. Обе вещи проходят те же проверки, что и при выдаче.
fn control() -> Result<Comparison, InventoryError> {
    let mut inventory = Inventory::new(FOUNDER);
    let blade = |quality, property| ItemSpec {
        def: ItemDef::Blade,
        base: 8,
        quality,
        property: Some(property),
    };
    let first = inventory.issue(blade(Quality::Green, Property::Group(3)))?;
    inventory.equip(FOUNDER, first.id)?;
    let other = inventory.issue(blade(Quality::Blue, Property::Shield(4)))?;
    replacement(
        &inventory,
        FOUNDER,
        &PersonalProgress::default(),
        Bonuses::default(),
        other.id,
        None,
    )
}

#[derive(Serialize)]
struct Run {
    hits: usize,
    shield_hits: usize,
    contacts: Vec<Hit>,
}

impl Run {
    // Если цель пала при пробитии, следующего удара нет.
    fn next_damage(&self) -> String {
        self.contacts
            .get(self.shield_hits)
            .map_or_else(|| "—".to_owned(), |hit| hit.hp_loss.to_string())
    }
}

#[derive(Serialize)]
struct Hit {
    alive: usize,
    hp: u32,
    shield: u32,
    forecast: u32,
    hp_loss: u32,
    shield_loss: u32,
    hp_left: u32,
    shield_left: u32,
}

fn run(stats: &Stats, targets: &[Target], initial: u32, single: u32) -> Result<Run, &'static str> {
    let mut contacts = Vec::new();
    let mut shield_hits = 0;
    for (index, mut target) in targets.iter().copied().enumerate() {
        let alive = targets.len() - index;
        // Минимальная атака равна 1. В каждой пробе максимум 45 ударов на цель.
        for _ in 0..DURABILITY {
            let start = target;
            // После гибели первой цели или пробития щита действует одиночный прогноз.
            let forecast = if alive == 1 && start.shield == 0 {
                single
            } else {
                initial
            };
            let mut expected = start;
            let actual = stats.basic_contact(alive, &mut target);
            if actual != expected.hit(forecast) || target != expected {
                return Err(MISMATCH);
            }
            if start.shield > 0 {
                shield_hits += 1;
            }
            contacts.push(Hit {
                alive,
                hp: start.hp,
                shield: start.shield,
                forecast,
                hp_loss: actual.hp_loss,
                shield_loss: actual.shield_loss,
                hp_left: target.hp,
                shield_left: target.shield,
            });
            if target.hp == 0 {
                break;
            }
        }
        if target.hp != 0 {
            return Err(MISMATCH);
        }
    }
    Ok(Run {
        hits: contacts.len(),
        shield_hits,
        contacts,
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use guild_systems::growth::PersonalChoice;
    use std::num::NonZeroU128;

    fn state(inventory: Inventory) -> State {
        State {
            campaign: NonZeroU128::MIN,
            story: String::new(),
            guild: String::new(),
            founder: "А".into(),
            revision: 1,
            treasury: Default::default(),
            progress: Default::default(),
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

    fn sample() -> Value {
        view(&state(Inventory::new(FOUNDER)), None).unwrap()
    }

    #[test]
    fn прогноз_должен_совпасть_с_первым_попаданием_в_каждой_пробе() {
        let trial = sample();
        for row in trial["scenarios"].as_array().unwrap() {
            for side in ["before", "after"] {
                let hit = &row[side]["contacts"][0];
                let loss = hit["hp_loss"].as_u64().unwrap() + hit["shield_loss"].as_u64().unwrap();
                assert_eq!(row["forecast"][side], loss);
            }
        }
    }

    #[test]
    fn расчёт_должен_отклонить_несовпадающий_прогноз() {
        let pair = control().unwrap();
        assert!(matches!(run(&pair.before, &[GUARDED], 9, 8), Err(MISMATCH)));
    }

    #[test]
    fn контрольный_бой_должен_показать_смену_преимущества() {
        let trial = sample();
        let rows = &trial["scenarios"];
        assert_eq!(rows[0]["forecast"], json!({"before":8,"after":8,"delta":0}));
        assert_eq!(
            rows[1]["forecast"],
            json!({"before":11,"after":8,"delta":-3})
        );
        assert_eq!(
            rows[2]["forecast"],
            json!({"before":8,"after":12,"delta":4})
        );
        assert_eq!(rows[1]["before"]["hits"], 11);
        assert_eq!(rows[1]["after"]["hits"], 12);
        assert_eq!(rows[2]["before"]["shield_hits"], 3);
        assert_eq!(rows[2]["after"]["shield_hits"], 2);
    }

    #[test]
    fn удар_должен_потерять_бонус_группы_после_первой_цели() {
        let trial = sample();
        let hits = &trial["scenarios"][1]["before"]["contacts"];
        assert_eq!(hits[4]["hp_left"], 0);
        assert_eq!(hits[5]["alive"], 1);
        assert_eq!(hits[5]["hp_loss"], 8);
    }

    #[test]
    fn удар_должен_потерять_бонус_щита_после_пробития() {
        let trial = sample();
        let hits = &trial["scenarios"][2]["after"]["contacts"];
        assert_eq!(hits[1]["shield_loss"], 12);
        assert_eq!(hits[1]["hp_loss"], 0);
        assert_eq!(hits[2]["shield"], 0);
        assert_eq!(hits[2]["hp_loss"], 8);
    }

    #[test]
    fn примерка_должна_учесть_круг_выбранного_героя_на_обоих_клинках() {
        use guild_systems::{campaign::Command, circle::Circle, roster::company::Change};

        let ally = HeroId::new(2).unwrap();
        let s = State::new(NonZeroU128::MIN, "test", "Г", "А").unwrap();
        let mut s = s
            .apply(s.revision, Command::Company(Change::Join(ally)))
            .unwrap()
            .unwrap();
        let id = s
            .inventory
            .issue(ItemSpec {
                def: ItemDef::Blade,
                base: 8,
                quality: Quality::Gray,
                property: None,
            })
            .unwrap()
            .id;
        // Разные прибавки основателю и спутнику, вещь для примерки одна и та же.
        s.circle = Circle::restore(&[(75, 1), (110, 2)], 1, 0, 0).unwrap();
        let founder = view_for(&s, FOUNDER, Some(id)).unwrap();
        let guest = view_for(&s, ally, Some(id)).unwrap();
        assert_eq!(
            founder["scenarios"][2]["forecast"],
            json!({"before":4,"after":9,"delta":5})
        );
        assert_eq!(
            guest["scenarios"][2]["forecast"],
            json!({"before":5,"after":10,"delta":5})
        );
        assert_eq!(guest["scenarios"][1]["forecast"]["after"], 8);
        assert_eq!(guest["start_hp"]["after"], 31);
    }

    #[test]
    fn контакт_должен_учесть_заточку_и_личный_выбор_при_пробитии() {
        let mut s = state(Inventory::migrate(FOUNDER, (u64::MAX, 3), []).unwrap());
        s.progress = PersonalProgress::restore(400, Some(PersonalChoice::Attack)).unwrap();
        let id = s
            .inventory
            .issue(ItemSpec {
                def: ItemDef::Blade,
                base: 8,
                quality: Quality::Blue,
                property: Some(Property::Shield(4)),
            })
            .unwrap()
            .id;
        s.inventory.sharpen(id).unwrap();
        let trial = view(&s, Some(id)).unwrap();
        assert_eq!(trial["candidate_id"], id.get().to_string());
        let hit = &trial["scenarios"][2]["after"]["contacts"][1];
        assert_eq!(hit["forecast"], 14);
        assert_eq!(hit["shield_loss"], 10);
        assert_eq!(hit["hp_loss"], 4);
    }

    #[test]
    fn выбор_брони_должен_изменить_только_здоровье_героя() {
        let mut s = state(Inventory::new(FOUNDER));
        let id = s
            .inventory
            .issue(ItemSpec {
                def: ItemDef::Chest,
                base: 8,
                quality: Quality::Gray,
                property: None,
            })
            .unwrap()
            .id;
        let trial = view(&s, Some(id)).unwrap();
        assert_eq!(trial["start_hp"], json!({"before":30,"after":38,"delta":8}));
        for row in trial["scenarios"].as_array().unwrap() {
            assert_eq!(row["before"], row["after"]);
        }
    }

    #[test]
    fn тренировка_должна_завершаться_на_обеих_границах_урона() {
        let s = state(Inventory::migrate(FOUNDER, (1, 1), [(2, u32::MAX)]).unwrap());
        let trial = view(&s, ItemId::new(2)).unwrap();
        let rows = &trial["scenarios"];
        assert_eq!(rows[1]["before"]["hits"], 90);
        assert_eq!(rows[2]["forecast"]["delta"], i64::from(u32::MAX) - 1);
        let hits = &rows[2]["after"]["contacts"];
        assert_eq!(hits.as_array().unwrap().len(), 1);
        assert_eq!(hits[0]["shield_loss"], 24);
        assert_eq!(hits[0]["hp_loss"], 21);
    }

    #[test]
    fn просмотр_не_должен_менять_состояние() {
        let initial = || state(Inventory::migrate(FOUNDER, (1, 3), [(2, 5)]).unwrap());
        let s = initial();
        view(&s, ItemId::new(2)).unwrap();
        assert_eq!(s, initial());
    }

    #[test]
    fn повтор_должен_дать_тот_же_результат() {
        let s = state(Inventory::migrate(FOUNDER, (1, 3), [(2, 5)]).unwrap());
        let first = view(&s, ItemId::new(2)).unwrap();
        assert_eq!(first, view(&s, ItemId::new(2)).unwrap());
    }

    #[test]
    fn выбор_исчезнувшей_вещи_не_должен_запускать_учебную_пару() {
        let s = state(Inventory::new(FOUNDER));
        assert!(view(&s, ItemId::new(2)).is_err());
    }

    #[test]
    fn выбор_надетой_вещи_не_должен_подменять_замену() {
        let s = state(Inventory::new(FOUNDER));
        assert!(view(&s, ItemId::new(1)).is_err());
    }
}
