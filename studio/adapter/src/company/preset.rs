//! Один необязательный план. При сохранении ключ карты заменяется описанием
//! цели. Подтверждение просмотра принадлежит только сеансу и не сериализуется.
use super::{STALE, hero, slots};
use guild_systems::{
    campaign::State,
    drops::atlas_data::{self, Offer},
    ids::HeroId,
    inventory::{ItemDef, ItemSpec, Property, Quality},
    loadouts::{Preset, target::Target},
    roster::company::preset::{MISSING, Plan, TargetRef},
    stats::stats,
};
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};
use std::collections::BTreeMap;

#[derive(Clone, Debug, Eq, PartialEq, Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
struct Choice {
    hero_id: String,
    choice: String,
}
#[derive(Clone, Debug, Eq, PartialEq, Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
struct GoalSet {
    hero_id: String,
    preset: u8,
    stop: bool,
}
#[derive(Debug, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Input {
    key: String,
    slots: [String; 5],
    choices: Vec<Choice>,
    target: Option<GoalSet>,
}

#[derive(Clone, Debug, Eq, PartialEq, Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
pub struct SavedPlan {
    route: u8,
    difficulty: u8,
    slots: [String; 5],
    choices: Vec<Choice>,
    goal: Option<Goal>,
    target: Option<GoalSet>,
}

// Фиксированные коды профиля не зависят от порядка вариантов Rust.
#[derive(Clone, Debug, Eq, PartialEq, Deserialize, Serialize)]
struct Goal(u8, u32, u8, Option<(u8, u32)>);
impl From<ItemSpec> for Goal {
    fn from(s: ItemSpec) -> Self {
        let def = match s.def {
            ItemDef::Blade => 1,
            ItemDef::Chest => 2,
            ItemDef::Gloves => 3,
            ItemDef::Boots => 4,
            ItemDef::LegacyBlade => 5,
            ItemDef::StarterBlade => 6,
            ItemDef::Helm => 7,
            ItemDef::Belt => 8,
            ItemDef::Cloak => 9,
            ItemDef::Amulet => 10,
            ItemDef::Offhand => 11,
            ItemDef::Bracers => 12,
            ItemDef::Shoulders => 13,
            ItemDef::Brooch => 14,
            ItemDef::Ring => 15,
            ItemDef::Seal => 16,
            ItemDef::Relic => 17,
        };
        let grade = match s.quality {
            Quality::Gray => 1,
            Quality::Green => 2,
            Quality::Blue => 3,
        };
        let effect = s.property.map(|p| match p {
            Property::Group(v) => (1, v),
            Property::Shield(v) => (2, v),
        });
        Self(def, s.base, grade, effect)
    }
}
impl Goal {
    fn spec(self) -> Result<ItemSpec, String> {
        let def = match self.0 {
            1 => ItemDef::Blade,
            2 => ItemDef::Chest,
            3 => ItemDef::Gloves,
            4 => ItemDef::Boots,
            5 => ItemDef::LegacyBlade,
            7 => ItemDef::Helm,
            8 => ItemDef::Belt,
            9 => ItemDef::Cloak,
            10 => ItemDef::Amulet,
            11 => ItemDef::Offhand,
            12 => ItemDef::Bracers,
            13 => ItemDef::Shoulders,
            14 => ItemDef::Brooch,
            15 => ItemDef::Ring,
            16 => ItemDef::Seal,
            17 => ItemDef::Relic,
            _ => return Err(STALE.into()),
        };
        let quality = match self.2 {
            1 => Quality::Gray,
            2 => Quality::Green,
            3 => Quality::Blue,
            _ => return Err(STALE.into()),
        };
        let property = match self.3 {
            None => None,
            Some((1, v)) => Some(Property::Group(v)),
            Some((2, v)) => Some(Property::Shield(v)),
            _ => return Err(STALE.into()),
        };
        Ok(ItemSpec {
            def,
            quality,
            property,
            base: self.1,
        })
    }
}

pub fn capture(p: &Plan) -> SavedPlan {
    SavedPlan {
        route: p.route,
        difficulty: p.difficulty,
        slots: p
            .slots
            .map(|id| id.map(|id| id.get().to_string()).unwrap_or_default()),
        choices: p
            .choices
            .iter()
            .map(|(id, choice)| Choice {
                hero_id: id.get().to_string(),
                choice: match choice {
                    None => "current",
                    Some(Preset::First) => "first",
                    Some(Preset::Second) => "second",
                }
                .into(),
            })
            .collect(),
        goal: p.goal.map(Goal::from),
        target: p.target.map(|t| GoalSet {
            hero_id: t.hero.get().to_string(),
            preset: t.preset as u8,
            stop: t.stop,
        }),
    }
}
pub fn restore(saved: SavedPlan, s: &State) -> Result<Plan, String> {
    let mut choices = BTreeMap::new();
    for row in saved.choices {
        let choice = match row.choice.as_str() {
            "current" => None,
            "first" => Some(Preset::First),
            "second" => Some(Preset::Second),
            _ => return Err(STALE.into()),
        };
        if choices.insert(hero(&row.hero_id)?, choice).is_some() {
            return Err("Герой указан дважды.".into());
        }
    }
    let target = match saved.target {
        None => None,
        Some(t) => Some(TargetRef {
            hero: hero(&t.hero_id)?,
            preset: match t.preset {
                0 => Preset::First,
                1 => Preset::Second,
                _ => return Err(STALE.into()),
            },
            stop: t.stop,
        }),
    };
    let p = Plan {
        route: saved.route,
        difficulty: saved.difficulty,
        slots: slots(saved.slots)?,
        choices,
        goal: saved.goal.map(Goal::spec).transpose()?,
        target,
    };
    p.validate(s)?;
    Ok(p)
}

/// Не переодевает и не отправляет. Владелец профиля сохраняет результат
/// при отличии от прежнего и меняет поколение ключей страницы.
pub fn remember(s: &State, prefix: &str, input: Input) -> Result<Plan, String> {
    for v in atlas_data::variants() {
        let o = Offer::with_training(
            prefix,
            &s.trails.history.wins,
            v,
            s.skills.guild_drill,
            s.training_busy(),
            s.skills.training,
        )?;
        if let Some(d) = o.select(&input.key) {
            let p = restore(
                SavedPlan {
                    route: v.route,
                    difficulty: v.difficulty,
                    slots: input.slots,
                    choices: input.choices,
                    goal: d.goal.map(Goal::from),
                    target: input.target,
                },
                s,
            )?;
            p.prepare(s, false)?;
            return Ok(p);
        }
    }
    Err(STALE.into())
}

fn describe(s: &State, id: HeroId) -> Result<String, String> {
    let gear = s.inventory.equipped(id).ok_or(STALE)?;
    let pair = s.loadouts.iter().find(|p| p.owner() == id).ok_or(STALE)?;
    let set = pair.capture_current("", gear);
    let progress = s.roster()?.hero(id).map_err(|_| STALE)?.progress;
    let stats = stats(gear, &progress).with_guild(s.circle.bonuses(id));
    let mode = match pair.effective(s)? {
        Some(_) => super::specialties::title(
            pair,
            if pair.specialization_ids()[0] == 1 {
                Preset::First
            } else {
                Preset::Second
            },
        ),
        None => "Обычный режим",
    };
    let mode = if super::pairs::ENABLED {
        format!("{mode} · {}", super::pairs::title(pair.effective_pair(s)?))
    } else {
        mode.to_owned()
    };
    Ok(format!(
        "Атака {} · здоровье {}\n{}\n{} · {}",
        stats.attack(),
        stats
            .start_hp(30)
            .saturating_add(set.selection.health_bonus()),
        super::set_items(&s.inventory, &set).join(" · "),
        super::set_skills(&set),
        mode
    ))
}

#[derive(Debug, PartialEq)]
pub struct Review {
    nonce: u64,
    campaign: std::num::NonZeroU128,
    revision: u64,
    prefix: String,
    plan: Plan,
    view: Value,
}
impl Review {
    pub fn open(s: &State, prefix: &str, p: &Plan) -> Self {
        use std::sync::atomic::{AtomicU64, Ordering};
        static NEXT: AtomicU64 = AtomicU64::new(1);
        let nonce = NEXT
            .try_update(Ordering::Relaxed, Ordering::Relaxed, |n| n.checked_add(1))
            .unwrap_or(0);
        Self::build(s, prefix, p, nonce)
    }
    fn build(s: &State, prefix: &str, p: &Plan, nonce: u64) -> Self {
        let saved = capture(p);
        let resolved = p.resolve(s, prefix);
        let (goal_key, percent, repeat_reason) = match &resolved {
            Ok((_, key, percent, reason)) => (key.as_str(), *percent, *reason),
            Err(reason) => ("", None, *reason),
        };
        let apply = p.prepare(s, false);
        let current = p.prepare(s, true);
        let token = |enabled: bool, kind: &str| {
            if enabled && !prefix.is_empty() && nonce != 0 {
                format!("{prefix}:preset:{nonce}:{}:{kind}", s.revision)
            } else {
                String::new()
            }
        };
        let roster = s.roster().ok();
        let mut members = Vec::new();
        for &id in p.slots.iter().flatten() {
            let name = roster
                .as_ref()
                .and_then(|r| r.hero(id).ok())
                .map_or("", super::identity::name);
            let before = describe(s, id).unwrap_or_default();
            let after = apply
                .as_ref()
                .ok()
                .and_then(|a| describe(a.state(), id).ok())
                .unwrap_or_default();
            let selected = p.choices.get(&id).copied().flatten().and_then(|choice| {
                s.loadouts
                    .iter()
                    .find(|pair| pair.owner() == id)
                    .map(|pair| pair.get(choice).name.as_str())
            });
            members.push(json!({"hero_id":id.get().to_string(),"name":name,"set_name":selected.unwrap_or("Текущее"),
                "before":before,"after":after,"changed":!after.is_empty()&&before!=after}));
        }
        let view = json!({"route_id":p.route,"difficulty":p.difficulty,"slots":saved.slots,"choices":saved.choices,"target":saved.target,
            "goal_key":goal_key,"has_goal":p.goal.is_some(),"goal_missing":matches!(resolved,Err(MISSING)),"percent":percent,"repeat_reason":repeat_reason,
            "members":members,"apply_key":token(apply.is_ok(),"apply"),"current_key":token(current.is_ok(),"current"),
            "reason":apply.as_ref().err().map_or("",String::as_str),"current_reason":current.as_ref().err().map_or("",String::as_str)});
        Self {
            nonce,
            campaign: s.campaign,
            revision: s.revision,
            prefix: prefix.into(),
            plan: p.clone(),
            view,
        }
    }
    pub fn view(&self) -> Value {
        self.view.clone()
    }

    /// У сеанса один Review на поколение карты. Забрать через take до записи.
    pub fn confirm(
        self,
        s: &State,
        prefix: &str,
        p: &Plan,
        key: &str,
        background: bool,
    ) -> Result<(State, Option<Target>), String> {
        if key.is_empty()
            || self.campaign != s.campaign
            || self.revision != s.revision
            || self.prefix != prefix
            || &self.plan != p
        {
            return Err(STALE.into());
        }
        let current = if self.view["current_key"] == key {
            true
        } else if self.view["apply_key"] == key {
            false
        } else {
            return Err(STALE.into());
        };
        if self != Self::build(s, prefix, p, self.nonce) {
            return Err("Состав изменился. Сравните наборы заново.".into());
        }
        s.validate()?;
        p.prepare(s, current)?.dispatch(background)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use guild_systems::{
        campaign::FOUNDER,
        tempo::{Playback, Speed},
    };
    fn state() -> State {
        State::new(std::num::NonZeroU128::MIN, "test", "Г", "А").unwrap()
    }
    fn input(s: &State) -> Input {
        let o = Offer::new(
            "one",
            &s.trails.history.wins,
            atlas_data::VARIANTS[0],
            false,
            false,
        )
        .unwrap();
        serde_json::from_value(json!({"key":o.loot[0].goal_key,"slots":["","","1","",""],"choices":[{"hero_id":"1","choice":"first"}],"target":{"hero_id":"1","preset":1,"stop":true}})).unwrap()
    }
    #[test]
    fn сохранение_должно_переносить_только_ссылки_и_описание_цели() {
        let s = state();
        let before = s.clone();
        let p = remember(&s, "one", input(&s)).unwrap();
        let value = serde_json::to_value(capture(&p)).unwrap();
        assert_eq!(value.as_object().unwrap().len(), 6);
        for field in ["route", "difficulty", "slots", "choices", "goal", "target"] {
            assert!(value.get(field).is_some());
        }
        let loaded = restore(serde_json::from_value(value).unwrap(), &s).unwrap();
        assert_eq!(p, loaded);
        let view = Review::open(&s, "two", &loaded).view();
        assert_eq!(view["percent"], 100);
        assert!(view["goal_key"].as_str().unwrap().starts_with("two:"));
        assert_eq!(s, before);
    }
    #[test]
    fn повторное_открытие_должно_отклонять_прежний_ключ() {
        let s = state();
        let p = remember(&s, "one", input(&s)).unwrap();
        let old = Review::open(&s, "same", &p).view();
        assert!(
            Review::open(&s, "same", &p)
                .confirm(&s, "same", &p, old["apply_key"].as_str().unwrap(), false)
                .is_err()
        );
    }
    #[test]
    fn отправка_должна_взять_новый_темп_и_цель_без_разрешения_афк() {
        let mut s = state();
        let p = remember(&s, "one", input(&s)).unwrap();
        s.trails.defaults.new = Speed::Quad;
        let review = Review::open(&s, "two", &p);
        let view = review.view();
        let (next, target) = review
            .confirm(&s, "two", &p, view["apply_key"].as_str().unwrap(), false)
            .unwrap();
        assert_eq!(next.revision, s.revision + 1);
        assert_eq!(
            next.playback(),
            Some(Playback {
                speed: Speed::Quad,
                paused: false
            })
        );
        assert_eq!(next.run().unwrap().formation.slots(), p.slots);
        assert!(next.trails.company.series.orders.is_empty());
        assert_eq!(target.unwrap().found, None);
        assert_eq!(next.loadouts, s.loadouts);
    }
    #[test]
    fn изменение_заточки_должно_потребовать_нового_сравнения() {
        let mut s = state();
        let p = remember(&s, "one", input(&s)).unwrap();
        let review = Review::open(&s, "two", &p);
        let view = review.view();
        let id = s
            .inventory
            .equipped(FOUNDER)
            .unwrap()
            .items()
            .next()
            .unwrap()
            .id();
        s.inventory.sharpen(id).unwrap();
        let before = s.clone();
        assert!(
            review
                .confirm(&s, "two", &p, view["current_key"].as_str().unwrap(), false)
                .is_err()
        );
        assert_eq!(s, before);
    }
    #[test]
    fn применение_должно_взять_свежий_состав_набора_и_сохранить_ссылки() {
        let mut s = state();
        let p = remember(&s, "one", input(&s)).unwrap();
        let item = s.inventory.issue(p.goal.unwrap()).unwrap();
        let pair = &mut s.loadouts[0];
        let mut set = pair.get(Preset::First).clone();
        set.slots[0] = Some(item.id);
        pair.save(Preset::First, set, &s.inventory).unwrap();
        let review = Review::open(&s, "two", &p);
        let view = review.view();
        assert_eq!(view["members"][0]["changed"], true);
        let (next, _) = review
            .confirm(&s, "two", &p, view["apply_key"].as_str().unwrap(), false)
            .unwrap();
        assert_eq!(next.revision, s.revision + 1);
        assert_eq!(next.loadouts, s.loadouts);
        assert_eq!(next.run().unwrap().item_ids, vec![item.id]);
        assert!(s.inventory.storage().iter().any(|i| i.id() == item.id));
    }

    #[test]
    fn пустой_набор_должен_оставить_отправку_в_текущем() {
        let s = state();
        let mut p = remember(&s, "one", input(&s)).unwrap();
        p.choices.insert(FOUNDER, Some(Preset::Second));
        let review = Review::open(&s, "two", &p);
        let view = review.view();
        assert_eq!(view["apply_key"], "");
        assert_ne!(view["reason"], "");
        let (next, _) = review
            .confirm(&s, "two", &p, view["current_key"].as_str().unwrap(), true)
            .unwrap();
        assert_eq!(next.inventory, s.inventory);
        assert_eq!(next.playback(), Some(Playback::BACKGROUND));
    }

    #[test]
    fn подмена_героя_не_должна_пройти_при_сохранении() {
        let s = state();
        let mut bad = input(&s);
        bad.choices[0].hero_id = "2".into();
        assert!(remember(&s, "one", bad).is_err());
        let mut bad = input(&s);
        bad.choices.push(bad.choices[0].clone());
        assert!(remember(&s, "one", bad).is_err());
    }
}
