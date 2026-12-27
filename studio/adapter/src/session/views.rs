use crate::{gear, names};
use guild_systems::{
    campaign::{FOUNDER, State},
    ids::ItemId,
    inventory::{Item, Property, Quality, Slot},
    stats::stats,
};
use serde_json::{Value, json};

pub(super) fn home(s: &State) -> Value {
    let Some(worn) = s.inventory.equipped(FOUNDER) else {
        return Value::Null;
    };
    let Some(blade) = worn.get(Slot::Blade) else {
        return Value::Null;
    };
    let current = stats(worn, &s.progress);
    let account = s.treasury.balance();
    let shape = |slot| worn.get(slot).map(names::shape).unwrap_or("");
    json!({
        "guild":s.guild, "founder":s.founder, "revision":s.revision.to_string(),
        "level":s.progress.level().to_string(), "wins":s.treasury.wins().to_string(),
        "gold":account.gold.to_string(), "metal":account.metal.to_string(),
        "attack":current.attack().to_string(),"health":current.start_hp(30).to_string(),
        "room":s.active.map_or(0, |p| p.encounter), "last":s.last.is_some(),
        "route_id":s.trails.current,
        "weapon":gear::item_title(blade), "forge":s.treasury.progress().forge_unlocked(),
        "equipment":{
            "wide":gear::wide(blade), "chest":worn.get(Slot::Chest).is_some(),
            "gloves":worn.get(Slot::Gloves).is_some(),"boots":worn.get(Slot::Boots).is_some(),
            "shapes":{"blade":shape(Slot::Blade), "chest":shape(Slot::Chest),
                      "gloves":shape(Slot::Gloves), "boots":shape(Slot::Boots)}
        }
    })
}

pub(super) fn run(s: &State) -> Option<Value> {
    let point = s.active?;
    let run = s.playback()?;
    Some(json!({"id":point.attempt.to_string(),"speed":run.speed as u8,"paused":run.paused}))
}

pub(super) fn last_item(s: &State) -> Option<ItemId> {
    s.last
        .filter(|end| !end.salvaged)?
        .reward
        .map(|item| item.id)
}

pub(super) fn receipt(s: &State) -> Result<Value, String> {
    let end = s.last.ok_or("Вылазок ещё не было.")?;
    // Число шагов хранится точно, на экран выводим секунды с десятыми.
    let deci = (u128::from(end.steps) + 3) / 6;
    let mut result = json!({
        "won":end.reward.is_some(),"has_find":last_item(s).is_some(),"room":end.encounter,"steps":end.steps.to_string(),
        "seconds":format!("{},{} с",deci/10,deci%10),
        "title":"","quality":"","description":"","experience":"","gold":"","metal":"",
        "fame":"","message":"Выберите другое снаряжение и повторите вылазку."
    });
    let Some(issue) = end.reward else {
        return Ok(result);
    };
    let original = Item::restore(issue, 0, false).map_err(|_| "Не удалось прочитать награду.")?;
    let plural = matches!(original.slot(), Slot::Gloves | Slot::Boots);
    let quality = match (issue.spec.quality, plural) {
        (Quality::Gray, false) => "Серый",
        (Quality::Green, false) => "Зелёный",
        (Quality::Blue, false) => "Синий",
        (Quality::Gray, true) => "Серые",
        (Quality::Green, true) => "Зелёные",
        (Quality::Blue, true) => "Синие",
    };
    let stat = match original.slot() {
        Slot::Blade | Slot::Gloves => "Атака",
        Slot::Chest | Slot::Boots => "Здоровье",
    };
    let property = match issue.spec.property {
        Some(Property::Group(n)) => format!(" · +{n} к урону при двух и более врагах"),
        Some(Property::Shield(n)) => format!(" · +{n} к урону против щита"),
        None => String::new(),
    };
    result["title"] = gear::item_title(&original).into();
    result["quality"] = quality.into();
    result["color"] = gear::color(issue.spec.quality).into();
    result["slot"] = (original.slot() as usize).into();
    result["wide"] = gear::wide(&original).into();
    result["shape"] = names::shape(&original).into();
    result["description"] = format!("{stat} +{}{property}", issue.spec.base).into();
    let reward = s.trails.history.last_grant.ok_or("Нет записи о выдаче.")?;
    result["experience"] = format!("+{} опыта", reward.xp).into();
    result["gold"] = format!("+{} золота", reward.gold).into();
    if s.treasury.wins() == 1 {
        result["metal"] = format!("+{} металла", reward.metal).into();
        result["fame"] = "+1 славы".into();
    }
    result["message"] = if end.salvaged {
        "Награда показана на момент выдачи. Вещь уже разобрана."
    } else if s.treasury.wins() == 1 {
        "Кузница доступна в снаряжении."
    } else {
        "Вещь можно сравнить в снаряжении."
    }
    .into();
    Ok(result)
}
