//! Выбор в атласе ничего не изменяет. Ключ проверяется при подтверждении.
use crate::{gear, names};
use guild_systems::{
    campaign::State,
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
const DANGER: [&str; 3] = [
    "В третьем зале щит поглощает 24 ед. урона.",
    "В первом зале опаснее первая цель. В третьем щит поглощает 32 ед. урона.",
    "Во втором зале опаснее первая цель. В третьем щит поглощает 48 ед. урона.",
];
const LOCKED: [&str; 3] = ["", "Победите в первом походе", "Пройдите второй маршрут"];

fn loot(s: &State, route: u8) -> Result<Vec<Value>, String> {
    let table = s.loot(route).map_err(|_| "Награды недоступны.")?;
    table.entries().iter().map(|&(spec, chance)| {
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
            "percent":chance
        }))
    }).collect()
}

pub(super) fn view(s: &State, prefix: &str) -> Value {
    let total = s.treasury.wins();
    let wins = [0, 1, 2].map(|r| s.trails.completed(r, 0).expect("проверенная кампания"));
    let opened = s.trails.current;
    let mut routes = Vec::new();
    for (i, title) in TITLES.iter().enumerate() {
        let id = i as u8;
        let unlocked = s.trails.unlocked(id, 0);
        let active = s.active.is_some() && opened == id;
        let available = unlocked && (s.active.is_none() || active);
        let pool = if unlocked {
            loot(s, id)
        } else {
            Ok(Vec::new())
        };
        let key = if available && pool.is_ok() {
            format!("{prefix}:route:{id}")
        } else {
            String::new()
        };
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
            LOCKED[i].to_owned()
        } else if active {
            format!("Продолжить с зала {} из 3", s.active.unwrap().encounter)
        } else if !available {
            "Сначала завершите начатую вылазку.".into()
        } else if wins[i] == 0 && i < 2 {
            format!("Победа откроет маршрут №{}.", i + 2)
        } else if i == 0 && wins[i] < 6 {
            format!("Победы с гарантированной добычей — {} из 6.", wins[i])
        } else {
            "Пройдите три зала быстрее.".into()
        };
        let (_, earned) = s.reward_for(id, CURRENT).expect("проверенный маршрут");
        let mut reward = format!("{} золота · {} опыта", earned.gold, earned.experience);
        if total == 0 && unlocked {
            reward.push_str(&format!(" · {FIRST_WIN_METAL} металла"))
        }
        let best = match s.trails.records.get(&(id, 0)).copied().unwrap_or_default() {
            0 => "—".to_string(),
            n => {
                let d = (u128::from(n) + 3) / 6;
                format!("{},{} с", d / 10, d % 10)
            }
        };
        routes.push(json!({
            "id":id,"title":title,"unlocked":unlocked,"active":active,"key":key,
            "run":if active { super::views::run(s) } else { None },
            "cleared":wins[i] > 0,"start_speed":s.trails.defaults.watched(wins[i] > 0).speed as u8,
            "wins":wins[i].to_string(),"best":best,"detail":if unlocked {HINT[i]} else {LOCKED[i]},
            "goal":goal,"reward":reward,"danger":if unlocked { DANGER[i] } else { "" },
            "loot_note":note,"loot":pool.unwrap_or_default(),
        }));
    }
    json!({"routes":routes,"selected":opened,"message":"",
        "tempo":{"new_speed":s.trails.defaults.new as u8,"cleared_speed":s.trails.defaults.cleared as u8,
            "key":format!("{prefix}:tempo")}})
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
        let map = view(&s, "key");
        assert_eq!(
            map["routes"][0]["run"],
            json!({"id":"1","speed":4,"paused":true})
        );
        assert!(map["routes"][1]["run"].is_null());
    }
}
