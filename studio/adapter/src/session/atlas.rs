//! Выбор в атласе ничего не изменяет. Ключ проверяется при подтверждении.
use crate::{arena::Scenario, gear, names};
use guild_systems::{
    campaign::{Command, FOUNDER, State, mission::Mission},
    drops::atlas_data::{Offer, VARIANTS, Variant},
    grants::CURRENT,
    inventory::{Property, Quality, Slot},
    treasury::FIRST_WIN_METAL,
};
use serde_json::{Value, json};

pub(crate) const TITLES: [&str; 3] = ["Каменные своды", "Высокий перевал", "Затопленная роща"];
const HINT: [&str; 3] = [
    "Три зала. Начните здесь.",
    "Две цели и крепкая защита.",
    "Длинный бой. Нужна хорошая броня.",
];
fn offer(s: &State, prefix: &str, v: Variant) -> Result<Offer, String> {
    let busy = s
        .trails
        .history
        .started
        .is_some_and(|k| (k.route, k.difficulty) == (0, 0));
    Ok(Offer::new(
        prefix,
        &s.trails.history.wins,
        v,
        s.skills.guild_drill,
        busy,
    )?)
}

pub(super) fn scenario(m: &Mission) -> Result<Scenario, String> {
    Scenario::new(m.departure.key, m.location, m.scene, m.battle, &m.title)
}

fn resume_key(s: &State, prefix: &str) -> String {
    format!("{prefix}:route:{}:continue", s.trails.current)
}

pub(super) fn begin(s: &State, prefix: &str) -> Result<Command, String> {
    if s.active.is_some() {
        return Ok(Command::Begin);
    }
    let prefix = if prefix.is_empty() { "begin" } else { prefix };
    let difficulty = s.trails.last_key().map_or(0, |key| key.difficulty);
    let v =
        guild_systems::drops::atlas_data::get(s.trails.current, difficulty).ok_or(super::STALE)?;
    let offer = offer(s, prefix, v)?;
    let slots = s.trails.company.last_team.as_ref().map(|(f, _)| {
        f.slots()
            .map(|id| id.map_or_else(String::new, |id| id.get().to_string()))
    });
    depart(s, prefix, &offer.key, slots)
}

pub(super) fn depart(
    s: &State,
    prefix: &str,
    key: &str,
    slots: Option<[String; 5]>,
) -> Result<Command, String> {
    if s.active.is_some() {
        if slots.is_none() && key == resume_key(s, prefix) {
            return Ok(Command::Begin);
        }
        return Err(super::STALE.into());
    }
    let slots = slots.map(crate::company::slots).transpose()?.unwrap_or([
        Some(FOUNDER),
        None,
        None,
        None,
        None,
    ]);
    for v in VARIANTS {
        if let Some(d) = offer(s, prefix, v)?.select(key) {
            let mission = Mission::new(d)?;
            if Scenario::for_departure(d)? != scenario(&mission)? {
                return Err(super::STALE.into());
            }
            return Ok(Command::Dispatch(mission, slots));
        }
    }
    Err(super::STALE.into())
}

fn loot(s: &State, offer: &Offer) -> Result<Vec<Value>, String> {
    offer.loot.iter().map(|row|{
        let spec=row.spec;
        let chance=row.percent;
        let goal_key=if s.active.is_none(){row.goal_key.as_str()}else{""};
        let item = s.reward_preview(spec).map_err(|_| "На складе больше нет свободных номеров.")?;
        let stat = match item.slot() {
            Slot::Blade|Slot::Gloves=>"Атака",
            Slot::Chest|Slot::Boots=>"Здоровье",
        };
        let quality = match spec.quality {
            Quality::Gray => "Обычная",
            Quality::Green => "Необычная",
            Quality::Blue => "Редкая",
        };
        let part = match item.slot() {
            Slot::Blade => "Оружие", Slot::Chest => "Нагрудник", Slot::Gloves => "Перчатки", Slot::Boots => "Обувь",
        };
        let detail = match spec.property {
            Some(Property::Group(n)) => format!("{part} · +{n} к урону обычного удара, пока живы обе цели."),
            Some(Property::Shield(n)) => format!("{part} · +{n} к урону обычного удара по цели со щитом."),
            None => format!("{part} · Постоянный бонус после экипировки."),
        };
        Ok(json!({
            "name":gear::item_title(&item),"quality":quality,"color":gear::color(spec.quality),
            "slot":item.slot() as usize,"shape":names::shape(&item),"wide":gear::wide(&item),
            "stat":format!("{stat} +{}", item.value()),"detail":detail,"chance":format!("{chance} %"),
            "percent":chance,"goal_key":goal_key
        }))
    }).collect()
}

pub(super) fn view(s: &State, prefix: &str) -> Result<Value, String> {
    let total = s.treasury.wins();
    let selected = s.trails.history.started.or_else(|| s.trails.last_key());
    let mut routes = Vec::new();
    for v in VARIANTS {
        let id = v.route;
        let difficulty = v.difficulty;
        let active = s
            .trails
            .history
            .started
            .is_some_and(|k| (k.route, k.difficulty) == (id, difficulty));
        let mut offer = offer(s, prefix, v)?;
        if active && let Some(mission) = s.run().and_then(|r| r.mission.as_ref()) {
            offer.loot = mission
                .departure
                .pool()?
                .entries()
                .iter()
                .map(|&(spec, percent)| guild_systems::drops::atlas_data::Loot {
                    spec,
                    percent,
                    goal_key: String::new(),
                })
                .collect();
        }
        let unlocked = active || offer.locked_reason.is_empty();
        let available = unlocked && (s.active.is_none() || active);
        let pool = loot(s, &offer);
        let key = if active {
            resume_key(s, prefix)
        } else if available && pool.is_ok() {
            offer.key.clone()
        } else {
            String::new()
        };
        let locked = if active { "" } else { offer.locked_reason };
        let note = match &pool {
            Err(why) => why.clone(),
            Ok(items) if items.is_empty() => "Добыча откроется вместе с маршрутом.".into(),
            Ok(items) if items.len() == 1 => format!(
                "Гарантировано за победу — {} · 100 %",
                items[0]["name"].as_str().unwrap_or_default()
            ),
            Ok(_) => "За победу выпадет один предмет из списка.".into(),
        };
        let goal = if !unlocked {
            locked.to_owned()
        } else if active {
            format!("Продолжить с зала {} из 3", s.active.unwrap().encounter)
        } else if !available {
            "Сначала завершите начатую вылазку.".into()
        } else if offer.wins == 0 && id < 2 {
            format!("Победа откроет маршрут №{}.", id + 2)
        } else if id == 0 && offer.wins < 6 {
            format!("Победы с гарантированной добычей — {} из 6.", offer.wins)
        } else {
            "Пройдите три зала быстрее.".into()
        };
        let grant = if active {
            s.trails.history.started.ok_or(super::STALE)?
        } else {
            offer.grant
        };
        let earned = CURRENT.reward(grant).ok_or(super::STALE)?;
        let mut reward = format!("{} золота · {} опыта", earned.gold, earned.experience);
        if total == 0 && unlocked {
            reward.push_str(&format!(" · {FIRST_WIN_METAL} металла"))
        }
        let best = match s
            .trails
            .records
            .get(&(id, difficulty))
            .copied()
            .unwrap_or_default()
        {
            0 => "—".to_string(),
            n => {
                let d = (u128::from(n) + 3) / 6;
                format!("{},{} с", d / 10, d % 10)
            }
        };
        let detail = if !unlocked {
            locked
        } else {
            HINT.get(usize::from(id)).copied().unwrap_or(v.location)
        };
        routes.push(json!({
            "id":id,"difficulty":difficulty,"title":v.title,"location":v.location,"location_id":v.location_id,
            "scene_id":v.scene_id,"battle_id":v.battle_id,"condition":v.condition,"grant_version":grant.version,
            "locked_reason":locked,"repeat_reason":offer.repeat_reason,"unlocked":unlocked,"active":active,"key":key,
            "run":if active { super::views::run(s) } else { None },
            "cleared":offer.wins>0,"start_speed":offer.start_speed(s.trails.defaults) as u8,
            "wins":offer.wins.to_string(),"best":best,"detail":detail,
            "goal":goal,"reward":reward,"danger":if unlocked {v.danger}else{""},
            "loot_note":note,"loot":pool.unwrap_or_default()
        }));
    }
    Ok(
        json!({"routes":routes,"selected":s.trails.current,"selected_difficulty":selected.map_or(0,|k|k.difficulty),"message":"",
        "tempo":{"new_speed":s.trails.defaults.new as u8,"cleared_speed":s.trails.defaults.cleared as u8,
            "key":format!("{prefix}:tempo")}}),
    )
}

#[cfg(test)]
mod tests {
    use super::*;
    use guild_systems::{
        campaign::Command,
        tempo::{Playback, Speed},
    };
    use std::num::NonZeroU128;

    #[test]
    fn карта_должна_показывать_темп_только_активного_похода() {
        let s = State::new(NonZeroU128::MIN, "test", "А", "Б").unwrap();
        let s = s.apply(s.revision, Command::Begin).unwrap().unwrap();
        let s = s
            .apply(
                s.revision,
                Command::SetPlayback(Playback {
                    speed: Speed::Quad,
                    paused: true,
                }),
            )
            .unwrap()
            .unwrap();
        let map = view(&s, "key").unwrap();
        let run = &map["routes"][0]["run"];
        assert_eq!(run["id"], "1");
        assert_eq!(run["speed"], 4);
        assert_eq!(run["paused"], true);
        assert!(map["routes"][1]["run"].is_null());
    }
}

#[cfg(test)]
mod catalogue_tests;
