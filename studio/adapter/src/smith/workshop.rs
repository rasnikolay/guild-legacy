//! Предложения принадлежат конкретному показу кузницы и карты.
//! Владелец сеанса использует новый префикс при отмене и потребляет ключ до записи.
use crate::arena::{Build, ORDER_VERSION, Order, strike_preview};
use guild_systems::{
    campaign::State,
    drops::atlas_data::{self, Offer},
    forge::workshop::{Action, Review, Workshop},
    formation::Formation,
    ids::{HeroId, ItemId},
    inventory::{Item, Location, Property, Quality, Slot},
    stats::stats,
};
use serde_json::{Value, json};

mod settlement;
pub use settlement::{Settlement, Stage};

const STALE: &str = "Обновите условия и подтвердите выбор ещё раз.";

pub fn trait_key(item: &Item) -> &'static str {
    property_key(item.effective_property())
}

pub(crate) fn property_key(property: Option<Property>) -> &'static str {
    match property {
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

pub(crate) fn route(s: &State, prefix: &str, id: u8) -> Option<Offer> {
    let v = atlas_data::get(id, 0)?;
    Offer::with_training(
        prefix,
        &s.trails.history.wins,
        v,
        s.skills.guild_drill,
        s.training_busy(),
        s.skills.training,
    )
    .ok()
}

fn three_tenths(percent: u32) -> u32 {
    (1_000_000 - (100 - percent).pow(3) + 500) / 1000
}

fn source(s: &State, prefix: &str, id: u8) -> Option<Value> {
    let o = route(s, prefix, id)?;
    let v = o.variant;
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
    let chance = (!loot.is_empty()).then(|| three_tenths(blue));
    Some(
        json!({"route_id":id,"difficulty":0,"title":v.title,"danger":v.danger,
          "locked_reason":o.locked_reason,"repeat_reason":o.repeat_reason,"loot":loot,
          "order":if id==7{"escort"}else{"mining"},"risk":if id==7{ESCORT}else{MINING},
          "gold":o.reward.gold,"xp":o.reward.experience,"blue_three_tenths":chance}),
    )
}

// Один и тот же экземпляр, две условные победы по отдельности. Предпросмотр
// не выбирает добычу, не создаёт заказ и не выдаёт ключ оплаты.
pub(crate) fn trip(s: &State, hero: HeroId, id: ItemId, prefix: &str) -> Option<Value> {
    use guild_systems::{forge, inventory::ItemDef};
    let w = s.trails.company.workshop;
    if s.sort_rules.automatic || w.alloy != 0 || !s.can_dispatch() {
        return None;
    }
    s.roster().ok()?.hero(hero).ok()?;
    let owner = match s.inventory.location(id)? {
        Location::Storage => String::new(),
        Location::Equipped(owner, _) => owner.get().to_string(),
    };
    let review = Review::new(s, w, id, Action::Alloy).ok()?;
    let item = review.before();
    let regular = *forge::PRICES.get(usize::from(item.level()))?;
    let reduced = review.cost();
    if s.treasury.balance().metal != reduced.metal {
        return None;
    }
    let mut routes = Vec::with_capacity(2);
    for (r, quality, cost) in [(3, Quality::Gray, regular), (4, Quality::Blue, reduced)] {
        let o = route(s, prefix, r)?;
        if !o.unlocked || !o.locked_reason.is_empty() || o.key.is_empty() {
            return None;
        }
        let mut candidates = o
            .loot
            .iter()
            .filter(|l| l.spec.quality == quality && l.spec.def == ItemDef::Gloves);
        let loot = candidates.next()?;
        if candidates.next().is_some() {
            return None;
        }
        let mut funds = s.treasury.after_victory(o.reward.gold).ok()?;
        let (order, alloy_cost, alloy_after) = if r == 3 {
            // Отдельная свободная копия без владельца и защиты, только на время расчёта.
            s.reward_preview(loot.spec).ok()?;
            let mut inventory = guild_systems::inventory::Inventory::new(hero);
            let spare = inventory.issue(loot.spec).ok()?;
            let preview = forge::preview(
                &inventory,
                &funds,
                s.revision,
                spare.id,
                forge::Action::Salvage,
            )
            .ok()?;
            let forge::Change::Salvage { metal_yield } = preview.change() else {
                return None;
            };
            funds = funds.after_salvage(metal_yield).ok()?;
            ("", 0, w.alloy)
        } else {
            if !mining_route(&o) {
                return None;
            }
            (
                "mining",
                review.alloy_cost(),
                w.alloy.checked_add(1)?.checked_sub(review.alloy_cost())?,
            )
        };
        let left = funds.pay(cost).ok()?.balance();
        routes.push(json!({"route_id":r,"difficulty":o.grant.difficulty,"grant_version":o.grant.version,
            "order":order,"percent":loot.percent,"three_tenths":three_tenths(u32::from(loot.percent)),
            "gold_cost":cost.gold,"metal_cost":cost.metal,"alloy_cost":alloy_cost,
            "gold_after":left.gold.to_string(),"metal_after":left.metal.to_string(),"alloy_after":alloy_after.to_string()}));
    }
    Some(
        json!({"item_id":id.get().to_string(),"hero_id":hero.get().to_string(),"owner_id":owner,
        "revision":s.revision.to_string(),"rank":format!("+{}", item.level()),"routes":routes}),
    )
}

// На карте заново выбираем источник. Ключ цели принадлежит только свежей карте.
pub(crate) fn attach_search(
    view: &mut Value,
    s: &State,
    hero: HeroId,
    id: ItemId,
    prefix: &str,
    unbound: bool,
) {
    if !unbound {
        return;
    }
    // Карта сверяет сравнение отдельно. В кузнице показываем его только
    // при таком же свободном переходе, как для поиска замены.
    if view["workshop_enabled"] == true
        && let Some(trip) = trip(s, hero, id, prefix)
    {
        view["workshop_trip"] = trip;
    }
    let change = &view["reforge"];
    if change["missing_alloy"] == 1
        && change["missing_gold"] == 0
        && change["missing_metal"] == 0
        && s.trails.company.workshop.unlocked()
        && s.can_dispatch()
        && !prefix.is_empty()
        && let Some(o) = route(s, prefix, 4)
        && mining_route(&o)
        && o.unlocked
        && o.locked_reason.is_empty()
        && !o.key.is_empty()
        && let Some(rows) = view["sources"].as_array_mut()
        && let Some(row) = rows.iter_mut().find(|r| {
            r["order"] == "mining"
                && r["route_id"] == o.grant.route
                && r["difficulty"] == o.grant.difficulty
                && r["locked_reason"] == ""
        })
    {
        row["can_order"] = true.into();
    }
    if view["workshop_enabled"] == true
        && let Some(steps) = crate::company::pairs::steps(s, hero, Some(id))
    {
        view["pair_steps"] = steps;
    }
    if let Some(plan) = crate::company::pairs::prepare(s, hero, Some((id, prefix))) {
        view["pair_plan"] = plan;
    }
    if let Some(search) = reforge_search(s, hero, id, prefix) {
        view["reforge_search"] = search;
    }
}

// Итог даёт адрес своей находки, но не ключ платежа. Кузница
// проверит доступность и цену заново после явного перехода.
pub(crate) fn attach_find(
    view: &mut Value,
    s: &State,
    hero: HeroId,
    end: Option<&guild_systems::campaign::Outcome>,
) {
    let Some(end) = end else { return };
    let Some(issue) = end.reward else { return };
    let run = s.assignment(end.attempt);
    if view["secured"] != true
        || view["alloy"] != "1"
        || view["bonus_pending"] != false
        || view["has_find"] != true
        || view["find_id"] != issue.id.get().to_string()
        || view["attempt_id"] != end.attempt.to_string()
        || view["run_id"] != run.to_string()
        || s.trails.company.targets.contains_key(&end.attempt)
        || !s.roster().is_ok_and(|r| r.hero(hero).is_ok())
    {
        return;
    }
    let owner = match s.inventory.location(issue.id) {
        Some(Location::Storage) => String::new(),
        Some(Location::Equipped(owner, _)) if owner == hero => owner.get().to_string(),
        _ => return,
    };
    let Ok(review) = Review::new(s, s.trails.company.workshop, issue.id, Action::Alloy) else {
        return;
    };
    if review.before().issued() != issue || review.payment().is_err() {
        return;
    }
    view["workshop_find"] = json!({"campaign_id":s.campaign.to_string(),"revision":s.revision.to_string(),
        "run_id":run.to_string(),"attempt_id":end.attempt.to_string(),"hero_id":hero.get().to_string(),
        "item_id":issue.id.get().to_string(),"owner_id":owner,"rank":format!("+{}",review.before().level()),"mode":0});
}

fn reforge_search(s: &State, hero: HeroId, id: ItemId, prefix: &str) -> Option<Value> {
    if !s.can_dispatch() || prefix.is_empty() {
        return None;
    }
    let review = Review::new(s, s.trails.company.workshop, id, Action::Reforge).ok()?;
    review.payment().ok()?;
    s.roster().ok()?.hero(hero).ok()?;
    let owner = match s.inventory.location(id)? {
        Location::Storage => String::new(),
        Location::Equipped(owner, _) => owner.get().to_string(),
    };
    let item = review.before();
    let issued = item.issued().spec;
    let wanted = guild_systems::inventory::ItemSpec {
        property: review.after().effective_property(),
        ..issued
    };
    let candidate = s.reward_preview(wanted).ok()?;
    if candidate.level() != 0 || wanted.property.is_none() {
        return None;
    }
    // Карта не открывает поиск на строке, занятой текущим походом.
    let active = s.run_ids();
    let training_busy = s.training_busy();
    let (percent, v, version, index) = atlas_data::variants()
        .filter_map(|v| {
            if active.iter().any(|&id| {
                s.context(id)
                    .is_some_and(|c| (c.key.route, c.key.difficulty) == (v.route, v.difficulty))
            }) {
                return None;
            }
            let o = Offer::with_training(
                prefix,
                &s.trails.history.wins,
                v,
                s.skills.guild_drill,
                training_busy,
                s.skills.training,
            )
            .ok()?;
            if !o.unlocked || !o.locked_reason.is_empty() || o.key.is_empty() {
                return None;
            }
            let (index, row) = o.loot.iter().enumerate().find(|(_, row)| {
                row.spec == wanted && row.percent > 0 && !row.goal_key.is_empty()
            })?;
            Some((row.percent, v, o.grant.version, index))
        })
        .max_by_key(|row| row.0)?;
    Some(json!({
        "campaign_id":s.campaign.to_string(), "revision":s.revision.to_string(),
        "item_id":id.get().to_string(), "hero_id":hero.get().to_string(), "owner_id":owner,
        "rank":format!("+{}", item.level()), "issued_trait":property_key(issued.property),
        "effective_trait":trait_key(&item), "wanted_trait":trait_key(&candidate),
        "route_id":v.route,"difficulty":v.difficulty,"grant_version":version,"index":index,
        "percent":percent,"base":wanted.base,"title":v.title,"condition":v.condition
    }))
}

fn offer(
    s: &State,
    w: Workshop,
    hero: HeroId,
    id: ItemId,
    prefix: &str,
    action: Action,
    place: Option<Slot>,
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
    let current = stats(s.inventory.equipped(owner).ok_or(STALE)?, &person.progress)
        .with_guild(s.circle.bonuses(owner));
    let selection = s
        .loadouts
        .iter()
        .find(|p| p.owner() == owner)
        .ok_or(STALE)?
        .selection();
    let build = Build::from_selection(owner, selection);
    let hit = |item: Item| -> Result<Value, String> {
        let st = current
            .compare_item_at(&item, place.unwrap_or_else(|| item.slot()))
            .map_err(|_| STALE)?
            .after;
        let strike = strike_preview(&st, build);
        Ok(
            json!({"group":strike.group,"shielded":strike.shielded,"effective_trait":trait_key(&item),
          "level":item.level(),"health":st.start_hp(30).saturating_add(selection.health_bonus())}),
        )
    };
    let payment = review.payment();
    let reason = payment.err().unwrap_or("");
    let remaining = payment.ok().map(|(treasury, workshop)| {
        let funds = treasury.balance();
        json!({"gold":funds.gold.to_string(),"metal":funds.metal.to_string(),"alloy":workshop.alloy.to_string()})
    });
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
        json!({"key":key,"id":mode,"hero":crate::company::identity::name(person),"hero_id":owner.get().to_string(),
        "remaining":remaining,"allowed":reason.is_empty(),"reason":reason,"before":hit(review.before())?,"after":hit(review.after())?,
        "alloy_cost":review.alloy_cost(),"gold":cost.gold,"metal":cost.metal,
        "missing_gold":cost.gold.saturating_sub(balance.gold),"missing_metal":cost.metal.saturating_sub(balance.metal),
        "missing_alloy":review.alloy_cost().saturating_sub(w.alloy)}),
    ))
}

pub fn attach(view: &mut Value, s: &State, w: Workshop, hero: HeroId, id: ItemId, prefix: &str) {
    attach_at(view, s, w, hero, id, prefix, None)
}

pub(crate) fn attach_at(
    view: &mut Value,
    s: &State,
    w: Workshop,
    hero: HeroId,
    id: ItemId,
    prefix: &str,
    place: Option<Slot>,
) {
    let funds = s.treasury.balance();
    view["workshop_stock"] = json!({"gold":funds.gold.to_string(),"metal":funds.metal.to_string()});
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
        view[field] = match offer(s, w, hero, id, prefix, action, place) {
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
    preview_at(s, w, hero, id, prefix, key, None)
}

pub(crate) fn preview_at(
    s: &State,
    w: Workshop,
    hero: HeroId,
    id: ItemId,
    prefix: &str,
    key: &str,
    place: Option<Slot>,
) -> Result<(Review, Value), String> {
    if !key.is_empty() {
        for action in [Action::Alloy, Action::Reforge] {
            if let Ok((review, row)) = offer(s, w, hero, id, prefix, action, place)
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

fn mining_route(o: &Offer) -> bool {
    (o.grant.route, o.grant.difficulty, o.grant.version) == (4, 0, 2)
}

fn options(o: &Offer, f: &Formation, repeat: bool, away: bool) -> Vec<(Order, Value)> {
    let choices = match (o.grant.route, o.grant.difficulty, o.grant.version) {
        _ if mining_route(o) => vec![Order::Mining, Order::Blueprint],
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
