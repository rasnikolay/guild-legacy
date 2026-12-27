//! Предложения принадлежат конкретному показу кузницы и карты.
//! Владелец сеанса использует новый префикс при отмене и потребляет ключ до записи.
use crate::arena::{Build, ORDER_VERSION, Order, strike_preview};
use guild_systems::{
    campaign::State,
    drops::atlas_data::{self, Offer},
    forge::workshop::{Action, Review, Workshop},
    formation::Formation,
    ids::{HeroId, ItemId},
    inventory::{Item, Location, Property, Quality},
    stats::stats,
};
use serde_json::{Value, json};

mod settlement;
pub use settlement::{Settlement, Stage};

const STALE: &str = "Обновите условия и подтвердите выбор ещё раз.";

pub fn trait_key(item: &Item) -> &'static str {
    match item.effective_property() {
        Some(Property::Group(_)) => "group",
        Some(Property::Shield(_)) => "shield",
        None => "",
    }
}

fn sources(s: &State, prefix: &str) -> Vec<Value> {
    [7, 4]
        .into_iter()
        .filter_map(|id| source(s, prefix, id))
        .collect()
}

fn source(s: &State, prefix: &str, id: u8) -> Option<Value> {
    let v = atlas_data::get(id, 0)?;
    let o = Offer::with_training(
        prefix,
        &s.trails.history.wins,
        v,
        s.skills.guild_drill,
        s.training_busy(),
        s.skills.training,
    )
    .ok()?;
    let mut loot = Vec::new();
    let mut blue = 0u32;
    for l in &o.loot {
        let item = s.reward_preview(l.spec).ok()?;
        let is_blue = l.spec.quality == Quality::Blue;
        if is_blue {
            blue += u32::from(l.percent);
        }
        loot.push(
            json!({"name":crate::gear::item_title(&item),"percent":l.percent,"base":l.spec.base,
              "blue":is_blue,"effective_trait":trait_key(&item)}),
        );
    }
    // Риск трёх промахов, округление вероятности успеха до десятых долей процента.
    let chance = (!loot.is_empty()).then(|| (1_000_000 - (100 - blue).pow(3) + 500) / 1000);
    Some(
        json!({"route_id":id,"difficulty":0,"title":v.title,"danger":v.danger,
          "locked_reason":o.locked_reason,"repeat_reason":o.repeat_reason,"loot":loot,
          "order":if id==7{"escort"}else{"mining"},"risk":if id==7{ESCORT}else{MINING},
          "gold":o.reward.gold,"xp":o.reward.experience,"blue_three_tenths":chance}),
    )
}

fn offer(
    s: &State,
    w: Workshop,
    hero: HeroId,
    id: ItemId,
    prefix: &str,
    action: Action,
) -> Result<(Review, Value), String> {
    if prefix.is_empty() {
        return Err(STALE.into());
    }
    let review = Review::new(s, w, id, action)?;
    let owner = match s.inventory.location(id).ok_or(STALE)? {
        Location::Storage => hero,
        Location::Equipped(owner, _) => owner,
    };
    let roster = s.roster()?;
    let person = roster.hero(owner).map_err(|_| STALE)?;
    let current = stats(s.inventory.equipped(owner).ok_or(STALE)?, &person.progress);
    let selection = s
        .loadouts
        .iter()
        .find(|p| p.owner() == owner)
        .ok_or(STALE)?
        .selection();
    let build = Build::from_selection(owner, selection);
    let hit = |item: Item| -> Result<Value, String> {
        let st = current.compare_item(&item).map_err(|_| STALE)?.after;
        let strike = strike_preview(&st, build);
        Ok(
            json!({"group":strike.group,"shielded":strike.shielded,"effective_trait":trait_key(&item),
          "level":item.level(),"health":st.start_hp(30).saturating_add(selection.health_bonus())}),
        )
    };
    let reason = review.payment().err().unwrap_or("");
    let mode = match action {
        Action::Alloy => "alloy_sharpen",
        Action::Reforge => "reforge",
    };
    let key = if reason.is_empty() {
        format!(
            "{prefix}:{}:{mode}:{}:{}:{}",
            s.revision,
            hero.get(),
            owner.get(),
            id.get()
        )
    } else {
        String::new()
    };
    let cost = review.cost();
    let balance = s.treasury.balance();
    Ok((
        review,
        json!({"key":key,"id":mode,"hero":person.name,"hero_id":owner.get().to_string(),
        "allowed":reason.is_empty(),"reason":reason,"before":hit(review.before())?,"after":hit(review.after())?,
        "alloy_cost":review.alloy_cost(),"gold":cost.gold,"metal":cost.metal,
        "missing_gold":cost.gold.saturating_sub(balance.gold),"missing_metal":cost.metal.saturating_sub(balance.metal),
        "missing_alloy":review.alloy_cost().saturating_sub(w.alloy)}),
    ))
}

pub fn attach(view: &mut Value, s: &State, w: Workshop, hero: HeroId, id: ItemId, prefix: &str) {
    view["workshop_enabled"] = json!(true);
    view["item_id"] = json!(id.get().to_string());
    view["alloy"] = json!(w.alloy.to_string());
    view["workshop"] = json!(w.unlocked());
    view["plan_escort"] = json!(w.plan_escort);
    view["plan_mining"] = json!(w.plan_mining);
    view["sources"] = json!(sources(s, prefix));
    for (field, action) in [
        ("alloy_sharpen", Action::Alloy),
        ("reforge", Action::Reforge),
    ] {
        view[field] = match offer(s, w, hero, id, prefix, action) {
            Ok((_, row)) => row,
            Err(reason) => json!({"key":"","allowed":false,"reason":reason}),
        }
    }
}

pub fn preview(
    s: &State,
    w: Workshop,
    hero: HeroId,
    id: ItemId,
    prefix: &str,
    key: &str,
) -> Result<(Review, Value), String> {
    if !key.is_empty() {
        for action in [Action::Alloy, Action::Reforge] {
            if let Ok((review, row)) = offer(s, w, hero, id, prefix, action)
                && row["key"] == key
            {
                return Ok((review, row));
            }
        }
    }
    Err(STALE.into())
}

const MINING: &str = "Один сплав за полную победу.";
const ESCORT: &str =
    "Защищаемый должен выжить в каждом зале. Иначе останется обычная награда, серия остановится.";
const EXTRA: &str =
    "После победы сплав сохранится. За второй чертёж предстоит отдельный бой без обычных наград.";

fn options(o: &Offer, f: &Formation, repeat: bool, away: bool) -> Vec<(Order, Value)> {
    let choices = match (o.grant.route, o.grant.difficulty, o.grant.version) {
        (4, 0, 2) => vec![Order::Mining, Order::Blueprint],
        (7, 0, 4) => f
            .participants()
            .map(|hero| Order::Escort {
                hero,
                failed: false,
            })
            .collect(),
        _ => return vec![],
    };
    let slots = f
        .slots()
        .map(|id| id.map_or(0, HeroId::get).to_string())
        .join(",");
    let mut rows = Vec::new();
    for choice in choices {
        let (id, hero, risk, plan) = match choice {
            Order::Mining => ("mining", String::new(), MINING, ""),
            Order::Blueprint => ("blueprint", String::new(), EXTRA, "plan_mining"),
            Order::Escort { hero, .. } => ("escort", hero.get().to_string(), ESCORT, "plan_escort"),
        };
        let reason = if !o.locked_reason.is_empty() {
            o.locked_reason
        } else if choice == Order::Blueprint && (repeat || away) {
            "За чертежом можно отправиться только один раз без АФК."
        } else if repeat && !o.repeat_reason.is_empty() {
            o.repeat_reason
        } else if o.key.is_empty()
            || atlas_data::get(o.grant.route, o.grant.difficulty) != Some(o.variant)
        {
            STALE
        } else {
            ""
        };
        let key = if reason.is_empty() {
            format!(
                "{}:order:{ORDER_VERSION}:{}:{slots}:{repeat}:{away}:{id}:{hero}",
                o.key, o.variant.condition
            )
        } else {
            String::new()
        };
        rows.push((choice,json!({"key":key,"id":id,"protected_hero_id":hero,"reason":reason,"allowed":reason.is_empty(),"risk":risk,"alloy":1,"plan":plan})));
    }
    rows
}

pub fn orders(o: &Offer, f: &Formation, repeat: bool, away: bool) -> Value {
    Value::Array(
        options(o, f, repeat, away)
            .into_iter()
            .map(|(_, row)| row)
            .collect(),
    )
}
pub fn order(
    o: &Offer,
    f: &Formation,
    repeat: bool,
    away: bool,
    key: &str,
) -> Result<Order, String> {
    options(o, f, repeat, away)
        .into_iter()
        .find(|(_, row)| !key.is_empty() && row["key"] == key)
        .map(|(choice, _)| choice)
        .ok_or_else(|| STALE.into())
}

#[cfg(test)]
mod tests;
