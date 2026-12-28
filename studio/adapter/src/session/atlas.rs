//! Выбор в атласе ничего не изменяет. Ключ проверяется при подтверждении.
use crate::{arena::Scenario, company::comparison::manual_scenario, gear, names};
#[cfg(test)]
use guild_systems::grants::CURRENT;
use guild_systems::{
    campaign::{Command, FOUNDER, State, mission::Mission},
    drops::atlas_data::{Offer, Variant, open_edges, variants},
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
pub(super) fn offer(s: &State, prefix: &str, v: Variant) -> Result<Offer, String> {
    let busy = s.training_busy();
    Ok(Offer::with_training(
        prefix,
        &s.trails.history.wins,
        v,
        s.skills.guild_drill,
        busy,
        s.skills.training,
    )?)
}

pub(super) fn scenario(m: &Mission) -> Result<Scenario, String> {
    Scenario::new(m.departure.key, m.location, m.scene, m.battle, &m.title)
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

pub(super) fn opening(
    s: &State,
    prefix: &str,
    key: &str,
    slots: [String; 5],
) -> Result<Value, String> {
    let cmd = depart(s, prefix, key, Some(slots))?;
    let (offer, formation) = super::orders::options(s, prefix, &cmd)?;
    let d = offer.select(key).ok_or(super::STALE)?;
    opening_row(s, &s.roster()?, &formation, &manual_scenario(d)?)
}

fn opening_row(
    s: &State,
    roster: &guild_systems::roster::Roster,
    formation: &guild_systems::formation::Formation,
    scenario: &Scenario,
) -> Result<Value, String> {
    let (rows, warnings) = crate::company::milestones::forecast(s, roster, formation, scenario)?;
    let slots = formation
        .slots()
        .map(|id| id.map_or_else(String::new, |id| id.get().to_string()));
    let ids = formation
        .participants()
        .map(|h| h.get().to_string())
        .collect::<Vec<_>>();
    let key = scenario.key();
    Ok(json!({"route_id":key.route,"difficulty":key.difficulty,
        "slots":slots,"hero_ids":ids,"opening":rows,"personal_warnings":warnings}))
}

pub(super) fn compare(
    s: &State,
    prefix: &str,
    key: &str,
    slots: [String; 5],
    hero: &str,
    room: u8,
    memory: Option<(&super::runs::observation::Memory, Option<&Retry>)>,
) -> Result<Value, String> {
    let (offer, formation, id) = comparison_input(s, prefix, key, slots, hero)?;
    let slots = formation.slots();
    let confirmed = memory
        .filter(|_| {
            key == offer.key
                && offer.variant.difficulty == 0
                && offer.variant.condition == "normal"
                && !offer.loot.iter().any(|row| row.goal_key == key)
        })
        .and_then(|(m, retry)| {
            if let Some(r) = retry
                && Retry::capture(s, r.attempt).as_ref() != Some(r)
            {
                return None;
            }
            m.confirmed_plan(s, offer.grant, slots, room, retry.map(|r| r.attempt))
        });
    let mut row = crate::company::comparison::compared(s, &offer, slots, id, room, confirmed)?;
    row["slots"] = json!(slots.map(|id| id.map_or_else(String::new, |id| id.get().to_string())));
    row["campaign_id"] = s.campaign.to_string().into();
    row["revision"] = s.revision.to_string().into();
    row["grant_version"] = offer.grant.version.into();
    if let Some(index) = offer.loot.iter().position(|item| item.goal_key == key) {
        row["goal_index"] = index.into();
    }
    Ok(row)
}

pub(super) fn comparison_input(
    s: &State,
    prefix: &str,
    key: &str,
    slots: [String; 5],
    hero: &str,
) -> Result<
    (
        Offer,
        guild_systems::formation::Formation,
        guild_systems::ids::HeroId,
    ),
    String,
> {
    let id = hero
        .parse()
        .ok()
        .and_then(guild_systems::ids::HeroId::new)
        .filter(|id| id.get().to_string() == hero)
        .ok_or(super::STALE)?;
    let cmd = depart(s, prefix, key, Some(slots))?;
    let (offer, formation) = super::orders::options(s, prefix, &cmd)?;
    Ok((offer, formation, id))
}

pub(super) fn depart(
    s: &State,
    prefix: &str,
    key: &str,
    slots: Option<[String; 5]>,
) -> Result<Command, String> {
    if !s.can_dispatch() || key.is_empty() {
        return Err(super::STALE.into());
    }
    let slots = slots.map(crate::company::slots).transpose()?.unwrap_or([
        Some(FOUNDER),
        None,
        None,
        None,
        None,
    ]);
    for v in variants() {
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

// Сохраняем исходные ссылки открытого отчёта, даже когда его вытесняет
// завершившийся в фоне отряд. Ключ по ним пересобираем на каждой новой карте.
#[derive(Clone, PartialEq, Eq)]
pub(super) struct Retry {
    attempt: u64,
    key: guild_systems::grants::Key,
    slots: guild_systems::formation::Slots,
    goal: Option<guild_systems::inventory::ItemSpec>,
}
impl Retry {
    pub(super) fn matches(
        &self,
        key: guild_systems::grants::Key,
        slots: guild_systems::formation::Slots,
    ) -> bool {
        self.key == key && self.slots == slots
    }

    pub(super) fn capture(s: &State, n: u64) -> Option<Self> {
        let c = &s.trails.company;
        let (key, slots) = if s.last.is_some_and(|e| e.attempt == n) {
            (
                s.trails.last_key()?,
                c.last_team
                    .as_ref()
                    .map_or([Some(FOUNDER), None, None, None, None], |team| {
                        team.0.slots()
                    }),
            )
        } else {
            let r = c.previous.iter().find(|r| r.end.attempt == n)?;
            (r.key, r.team.0.slots())
        };
        Some(Self {
            attempt: n,
            key,
            slots,
            goal: s.target_departure(n).and_then(|d| d.goal),
        })
    }
    pub(super) fn resume(
        &self,
        s: &State,
        id: &str,
        cmd: &Command,
        personal: Option<guild_systems::skills::milestones::Goal>,
    ) -> Result<Option<guild_systems::loadouts::target::Target>, String> {
        let assignment = id
            .parse::<u64>()
            .ok()
            .filter(|n| n.to_string() == id)
            .ok_or(super::STALE)?;
        if Self::capture(s, self.attempt).as_ref() != Some(self)
            || super::views::report_for(s, assignment).is_none_or(|e| e.attempt != self.attempt)
        {
            return Err(super::STALE.into());
        }
        crate::company::targets::resume(s, self.attempt, assignment, cmd, personal)
    }
    pub(super) fn link(&self, s: &mut State) -> Result<(), String> {
        let n = s.active.ok_or(super::STALE)?.attempt;
        let key = s.target_departure(n).ok_or(super::STALE)?.key;
        if (key.route, key.difficulty) == (self.key.route, self.key.difficulty) {
            s.trails.company.retries.insert(n, self.attempt);
        }
        Ok(())
    }

    pub(super) fn view(&self, s: &State, prefix: &str) -> Result<Value, String> {
        let v = guild_systems::drops::atlas_data::get(self.key.route, self.key.difficulty)
            .ok_or(super::STALE)?;
        let current = offer(s, prefix, v)?;
        let key = current
            .loot
            .iter()
            .find(|r| Some(r.spec) == self.goal)
            .map_or("", |r| r.goal_key.as_str());
        let reason = if !current.locked_reason.is_empty() {
            current.locked_reason
        } else if self.goal.is_some() && key.is_empty() {
            "Прежней цели нет среди текущих наград. Выберите другую."
        } else if s
            .locks()?
            .prepare(&s.roster()?, &s.inventory, self.slots)
            .is_err()
        {
            "Прежний состав занят. Выберите свободных героев."
        } else {
            ""
        };
        Ok(
            json!({"continuation":crate::company::targets::continuation(s,self.attempt),"attempt_id":self.attempt.to_string(),"route_id":self.key.route,"difficulty":self.key.difficulty,"slots":self.slots.map(|id|id.map_or_else(String::new,|id|id.get().to_string())),"goal_key":key,"reason":reason}),
        )
    }
}

// Привязка живёт только до выхода из снаряжения и кузницы.
#[derive(Clone)]
pub(super) struct FindRetry {
    retry: Retry,
    pub(super) run: u64,
    hero: guild_systems::ids::HeroId,
    item: guild_systems::inventory::IssuedItem,
}
impl FindRetry {
    pub(super) fn stock_focus(
        find: Option<&Self>,
        s: &State,
        fallback: Option<guild_systems::ids::ItemId>,
    ) -> Option<guild_systems::ids::ItemId> {
        match find {
            Some(find) => find.focus(s),
            None => fallback,
        }
    }

    pub(super) fn capture(
        s: &State,
        retry: &Retry,
        run: u64,
        hero: guild_systems::ids::HeroId,
        view: &Value,
    ) -> Option<Self> {
        if !retry.slots.contains(&Some(hero)) || !view["has_find"].as_bool()? {
            return None;
        }
        let id = guild_systems::ids::ItemId::new(view["find_id"].as_str()?.parse().ok()?)?;
        let item = s.inventory.item(id)?.issued();
        Some(Self {
            retry: retry.clone(),
            run,
            hero,
            item,
        })
    }
    pub(super) fn focus(&self, s: &State) -> Option<guild_systems::ids::ItemId> {
        s.inventory
            .item(self.item.id)
            .filter(|i| i.issued() == self.item)
            .map(|i| i.id())
    }
    pub(super) fn check(
        &self,
        s: &State,
        hero: guild_systems::ids::HeroId,
        run: u64,
    ) -> Result<(), String> {
        let n = self.retry.attempt;
        if hero != self.hero
            || run != self.run
            || s.assignment(n) != run
            || Retry::capture(s, n).as_ref() != Some(&self.retry)
        {
            return Err("Исходный отчёт или состав изменился. Откройте итог заново.".into());
        }
        let reward = super::views::report_for(s, run)
            .filter(|e| e.attempt == n)
            .and_then(|e| e.reward);
        if reward != Some(self.item)
            || self.focus(s).is_none()
            || super::views::foreign_owner(s, self.item.id, hero)
        {
            return Err("Находка недоступна этому герою. Проверьте склад и владельца.".into());
        }
        s.locks()?
            .prepare(&s.roster()?, &s.inventory, self.retry.slots)?;
        Ok(())
    }
    pub(super) fn view(&self, s: &State, hero: guild_systems::ids::HeroId) -> Value {
        let r = &self.retry;
        json!({"run_id":self.run.to_string(),"attempt_id":r.attempt.to_string(),"hero_id":self.hero.get().to_string(),
           "item_id":self.item.id.get().to_string(),"route_id":r.key.route,"difficulty":r.key.difficulty,
           "slots":r.slots.map(|h|h.map_or_else(String::new,|v|v.get().to_string())),
           "reason":self.check(s,hero,self.run).err().unwrap_or_default()})
    }
}

fn loot(s: &State, offer: &Offer, offers: &[Offer]) -> Result<Vec<Value>, String> {
    offer.loot.iter().map(|row|{
        let spec=row.spec;
        let chance=row.percent;
        let goal_key=if s.can_dispatch(){row.goal_key.as_str()}else{""};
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
        let mut item_row = json!({
            "goal_name":super::views::loot_name(spec),
            "name":gear::item_title(&item),"quality":quality,"color":gear::color(spec.quality),
            "slot":item.slot() as usize,"shape":names::shape(&item),"wide":gear::wide(&item),
            "stat":format!("{stat} +{}", item.value()),"detail":detail,"chance":format!("{chance} %"),
            "percent":chance,"goal_key":goal_key
        });
        let mut alternatives = Vec::new();
        for other in offers {
            if !other.unlocked || other.grant == offer.grant
                || other.variant.location_id != offer.variant.location_id {
                continue;
            }
            let Some(index) = other.loot.iter().position(|l| l.spec == spec) else {
                continue;
            };
            let grant = other.grant;
            if offer.grant.difficulty > 0 && grant.route == offer.grant.route && grant.difficulty == 0 {
                item_row["normal_percent"] = other.loot[index].percent.into();
            }
            // Осмотр двух открытых источников не требует свободного отряда.
            if offer.unlocked {
                alternatives.push(json!({"route_id":grant.route,"difficulty":grant.difficulty,"index":index}));
            }
        }
        if !alternatives.is_empty() {
            item_row["alternatives"] = Value::Array(alternatives);
        }
        Ok(item_row)
    }).collect()
}

// Если защита меняется между попаданиями, нужен каждый порядок занятых мест.
fn openings(s: &State, offer: &Offer) -> Result<Vec<Value>, String> {
    let mut rows = Vec::new();
    let Some(d) = offer.select(&offer.key) else {
        return Ok(rows);
    };
    let scenario = manual_scenario(d)?;
    let roster = s.roster()?;
    let locks = s.locks()?;
    let free = roster
        .heroes()
        .iter()
        .map(|h| h.id)
        .filter(|id| !locks.busy().heroes.contains(id))
        .collect::<Vec<_>>();
    let orders = if (d.key.route, d.key.difficulty) == (2, 1) {
        crate::company::comparison::orders(&free)
    } else {
        (1..1usize << free.len())
            .map(|mask| {
                let mut slots = [None; 5];
                let selected = free
                    .iter()
                    .enumerate()
                    .filter(|(i, _)| mask & (1 << i) != 0);
                for (slot, (_, id)) in slots.iter_mut().zip(selected) {
                    *slot = Some(*id);
                }
                slots
            })
            .collect()
    };
    for slots in orders {
        let (formation, _) = locks.prepare(&roster, &s.inventory, slots)?;
        rows.push(opening_row(s, &roster, &formation, &scenario)?);
    }
    Ok(rows)
}

// Только одна текущая попытка. Уже выданное входит в казну, будущие
// повторы, добычу и авторазбор в условный расчёт не включаем.
fn active_contribution(
    s: &State,
    status: guild_systems::skills::focus::Status,
) -> Option<(u64, u64, &'static str, u64)> {
    use guild_systems::drops::atlas_data::{latest, reward};
    let company = &s.trails.company;
    let node = company.focus?;
    if !status.ready
        || status.selected
        || status.funded
        || status.missing.metal != 0
        || !s.can_dispatch()
        || !company.bonuses.is_empty()
        || company.runs.len() != 1
    {
        return None;
    }
    let (&attempt, run) = company.runs.iter().next()?;
    let context = s.context(attempt)?;
    let order = company.series.orders.get(&attempt)?;
    let snapshot = order.income.snapshot();
    let departure = run.mission.as_ref()?.departure;
    let key = departure.key;
    if snapshot.campaign != Some(s.campaign)
        || snapshot.slots != run.formation.slots()
        || context.point.attempt != attempt
        || context.playback.paused
        || order.until_focus != Some(node)
        || order.until_personal.is_some()
        || order.halt.is_some()
        || order.clock.interval_start().is_some()
        || departure.goal.is_some()
        || company.targets.contains_key(&attempt)
        || company.contracts.contains_key(&attempt)
        || context.key != key
        || latest(key.route, key.difficulty)? != key
    {
        return None;
    }
    let gold = reward(key)?.gold;
    (gold < status.missing.gold).then_some((attempt, order.id, node.id(), gold))
}

// В карте известны две доли при победе. Разрешение на разбор появляется
// только после выдачи, когда есть конкретный экземпляр и свежая цена.
fn two_outcomes(mut rows: impl Iterator<Item = (guild_systems::inventory::ItemSpec, u8)>) -> bool {
    let (Some((a, x)), Some((b, y)), None) = (rows.next(), rows.next(), rows.next()) else {
        return false;
    };
    a != b && x > 0 && y > 0 && x.checked_add(y) == Some(100)
}

fn salvage_find(s: &State, n: u64) -> Option<Value> {
    use guild_systems::{
        campaign::ENCOUNTERS, drops::atlas_data, grants::Grant, inventory::Source, salvage::Review,
    };

    let company = &s.trails.company;
    let node = company.focus?;
    let goal = node.status(s);
    if !goal.ready
        || goal.selected
        || goal.missing.gold != 0
        || goal.missing.metal != 1
        || s.sort_rules.automatic
        || n != s.sequence()
        || company.series.continuing
        || company.series.orders.contains_key(&n)
        || company.contracts.contains_key(&n)
        || company.targets.contains_key(&n)
    {
        return None;
    }
    let end = s.last?;
    let issue = end.reward?;
    let departure = s.trails.last_selection?;
    let wanted = departure.goal?;
    let key = departure.key;
    // У следующего выхода таблица уже может отличаться от исходной.
    if end.attempt != n
        || end.salvaged
        || end.encounter != ENCOUNTERS
        || issue.source != Source::Route
        || issue.spec == wanted
        || atlas_data::latest(key.route, key.difficulty)? != key
        || !two_outcomes(departure.pool().ok()?.entries().iter().copied())
        || departure.completed.checked_add(1)? != s.trails.completed(key.route, key.difficulty)?
        || departure.draw(s.campaign, n).ok()? != issue.spec
        || s.trails.history.last_grant?
            != Grant::new(key, atlas_data::reward(key)?, s.treasury.wins(), issue.id)
        || s.sort_history.entry(issue.id).is_some()
    {
        return None;
    }
    let item = s.inventory.item(issue.id)?;
    if item.issued() != issue || item.level() != 0 || item.reforged() {
        return None;
    }
    let metal = Review::new(s, &[issue.id]).ok()?.metal();
    let remaining = s
        .treasury
        .after_salvage(metal)
        .ok()?
        .pay(goal.cost)
        .ok()?
        .balance();
    Some(
        json!({"focus_id":node.id(),"item_id":issue.id.get().to_string(),"metal":metal,
        "remaining":{"gold":remaining.gold.to_string(),"metal":remaining.metal.to_string()}}),
    )
}

pub(super) fn attach_salvage(s: &State, n: u64, view: &mut Value) {
    if view["goal_selected"] == true
        && view["goal_met"] == false
        && view["has_find"] == true
        && view["attempt_id"] == n.to_string()
        && view["run_id"] == n.to_string()
        && view["focus"]["busy_reason"] == ""
        && let Some(find) = salvage_find(s, n)
        && view["find_id"] == find["item_id"]
        && view["focus"]["id"] == find["focus_id"]
    {
        view["salvage_find"] = find;
    }
}

pub(super) fn view(s: &State, prefix: &str) -> Result<Value, String> {
    let first_metal = if s.treasury.wins() == 0 {
        FIRST_WIN_METAL
    } else {
        0
    };
    let selected = s.trails.history.started.or_else(|| s.trails.last_key());
    let focus = s
        .trails
        .company
        .focus
        .map(|node| node.status(s))
        .filter(|goal| !goal.selected);
    let active_contribution = focus.and_then(|goal| active_contribution(s, goal));
    let mut open = Vec::new();
    let mut routes = Vec::new();
    let mut shown = Vec::new();
    let offers = variants()
        .map(|v| offer(s, prefix, v))
        .collect::<Result<Vec<_>, _>>()?;
    for offer in &offers {
        if !offer.visible_on_map() {
            continue;
        }
        let v = offer.variant;
        let id = v.route;
        let difficulty = v.difficulty;
        let current = s.run_ids().into_iter().find(|&n| {
            s.context(n)
                .is_some_and(|c| (c.key.route, c.key.difficulty) == (id, difficulty))
        });
        let active = current.is_some();
        let unlocked = active || offer.unlocked;
        let available = s.can_dispatch() && offer.locked_reason.is_empty();
        let pool = loot(s, offer, &offers);
        if offer.unlocked && pool.as_ref().is_ok_and(|rows| !rows.is_empty()) {
            shown.push((routes.len(), offer));
        }
        let key = if available && pool.is_ok() {
            offer.key.clone()
        } else {
            String::new()
        };
        let locked = if !offer.locked_reason.is_empty() {
            offer.locked_reason
        } else if !available {
            "Нет свободного отряда."
        } else {
            ""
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
        let goal = if !available {
            locked.to_owned()
        } else if offer.wins == 0 && id < 2 {
            format!("Победа откроет маршрут №{}.", id + 2)
        } else if id == 0 && offer.wins < 6 {
            format!("Победы с гарантированной добычей — {} из 6.", offer.wins)
        } else {
            "Пройдите три зала быстрее.".into()
        };
        let grant = offer.grant;
        let earned = offer.reward;
        // Одна условная победа, без разбора добычи и без вклада других групп.
        let payout = unlocked.then(|| {
            open.push(v);
            let after = s.treasury.after_victory(earned.gold).ok();
            let missing_after = focus.zip(after).map(|(goal, treasury)| {
                let have = treasury.balance();
                json!({
                    "gold":goal.cost.gold.saturating_sub(have.gold),
                    "metal":goal.cost.metal.saturating_sub(have.metal)
                })
            });
            let mut payout = json!({"gold":earned.gold,"xp":earned.experience,"metal":first_metal,"missing_after":missing_after});
            if !key.is_empty() && !s.sort_rules.automatic
                && two_outcomes(offer.loot.iter().map(|row| (row.spec,row.percent)))
                && focus.is_some_and(|g| g.ready)
                && payout["missing_after"]["gold"] == 0 && payout["missing_after"]["metal"] == 1
            {
                payout["check_salvage"] = true.into();
            }
            if !key.is_empty() && offer.repeat_reason.is_empty()
                && let Some((attempt, assignment, node, gold)) = active_contribution
                && let Some(goal) = focus
                && earned.gold < goal.missing.gold
                && after.and_then(|t| t.after_victory(gold).ok())
                    .is_some_and(|t| t.balance().gold >= goal.cost.gold)
            {
                payout["with_active"] = json!({"focus_id":node,"attempt_id":attempt.to_string(),
                    "assignment_id":assignment.to_string(),"gold":gold});
            }
            payout
        });
        let mut reward = format!("{} золота · {} опыта", earned.gold, earned.experience);
        if first_metal > 0 && unlocked {
            reward.push_str(&format!(" · {first_metal} металла"))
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
        } else if (id, difficulty) == (2, 1) {
            "Сравните порядок участников перед отправкой."
        } else {
            offer
                .detail()
                .or_else(|| HINT.get(usize::from(id)).copied())
                .unwrap_or(v.location)
        };
        let previews = if !key.is_empty() && matches!(id, 2 | 6..=9) {
            openings(s, offer)?
        } else {
            Vec::new()
        };
        let mut row = json!({"openings":previews,"payout":payout,
            "id":id,"difficulty":difficulty,"title":v.title,"location":v.location,"location_id":v.location_id,
            "scene_id":v.scene_id,"battle_id":v.battle_id,"condition":v.condition,"grant_version":grant.version,
            "repeat_condition":match v.repeat_gate {
                guild_systems::drops::atlas_data::RepeatGate::Victory=>"Победа на выбранной сложности.",
                guild_systems::drops::atlas_data::RepeatGate::GuildDrill=>"Победа на выбранной сложности и учения гильдии."
            },
            "locked_reason":locked,"repeat_reason":offer.repeat_reason,"unlocked":unlocked,"active":active,"key":key,
            "run":current.and_then(|id|super::views::run_by_id(s,id)),
            "cleared":offer.wins>0,"start_speed":offer.start_speed(s.trails.defaults) as u8,
            "wins":offer.wins.to_string(),"best":best,"detail":detail,
            "goal":goal,"reward":reward,"danger":if unlocked {v.danger}else{""},
            "loot_note":note,"loot":pool.unwrap_or_default()
        });
        // Начальные условия открытого пути доступны и при занятом строе.
        if let Some(risk) = crate::company::targets::risk(offer) {
            row["risk"] = risk;
        }
        routes.push(row);
    }
    for &(index, a) in &shown {
        // Один снимок казны для обеих сложностей. Доход соседей и возможный разбор не входят.
        if a.grant.difficulty == 0
            && let Some(goal) = focus.filter(|g| g.ready && g.missing.gold > 0)
            && let Some(&(other, b)) = shown.iter().find(|(_, b)| {
                b.grant.route == a.grant.route
                    && b.grant.difficulty == 1
                    && b.variant.location_id == a.variant.location_id
            })
            && let Some(normal) = super::skills::gold_wins(s, a, goal.missing.gold)
            && let Some(hard) = super::skills::gold_wins(s, b, goal.missing.gold)
        {
            routes[index]["payout"]["gold_wins"] = normal.into();
            routes[other]["payout"]["gold_wins"] = hard.into();
        }
        // Только адреса уже показанных работ. Источники одной вещи остаются в alternatives.
        let links: Vec<_> = shown
            .iter()
            .map(|&(_, b)| b)
            .filter(|b| {
                a.variant.location_id == b.variant.location_id && a.grant.route != b.grant.route
            })
            .filter(|b| {
                !a.loot
                    .iter()
                    .any(|x| b.loot.iter().any(|y| x.spec == y.spec))
            })
            .map(|b| json!({"route_id":b.grant.route,"difficulty":b.grant.difficulty}))
            .collect();
        if !links.is_empty() {
            routes[index]["tasks"] = Value::Array(links);
        }
    }
    let edges: Vec<_> = open_edges(&open)
        .into_iter()
        .map(|(from, to)| json!({"from":from,"to":to}))
        .collect();
    let mut page = json!({"edges":edges,"compare_enabled":true,"orders_enabled":super::orders::ENABLED,"repeat_enabled":true,"routes":routes,"selected":s.trails.current,"selected_difficulty":selected.map_or(0,|k|k.difficulty),"message":"",
        "tempo":{"new_speed":s.trails.defaults.new as u8,"cleared_speed":s.trails.defaults.cleared as u8,
            "key":format!("{prefix}:tempo")}});
    if let Some(note) = crate::book::shift::note(s) {
        page["note"] = note;
    }
    Ok(page)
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
    fn имя_цели_должно_сохраняться_при_смене_отделки_между_выдачами() {
        use guild_systems::drops::atlas_data::{get, latest};
        let mut s = State::new(NonZeroU128::new(17).unwrap(), "test", "А", "Б").unwrap();
        for r in [0, 3] {
            s.trails.history.wins.insert(latest(r, 0).unwrap(), 1);
        }
        let o = offer(&s, "map", get(3, 0).unwrap()).unwrap();
        let d = o.select(&o.loot[1].goal_key).unwrap();
        for _ in 2..13 {
            s.inventory.issue(o.loot[0].spec).unwrap();
        }
        let before = loot(&s, &o, &[]).unwrap();
        let first = s.inventory.issue(d.draw(s.campaign, 3).unwrap()).unwrap();
        assert_eq!(first.id.get(), 13);
        assert_ne!(Some(first.spec), d.goal);
        let after = loot(&s, &o, &[]).unwrap();
        let second = s.inventory.issue(d.draw(s.campaign, 4).unwrap()).unwrap();
        assert_eq!(second.id.get(), 14);
        assert_eq!(Some(second.spec), d.goal);
        assert_ne!(before[1]["name"], after[1]["name"]);
        assert_eq!(before[1]["goal_name"], "Нагрудник +2");
        assert_eq!(before[1]["goal_name"], after[1]["goal_name"]);
        assert_eq!(
            before[1]["goal_name"],
            crate::session::views::loot_name(second.spec)
        );
    }

    #[test]
    fn порог_золота_должен_обновлять_обе_сложности_по_одной_казне() {
        use guild_systems::{
            drops::atlas_data::latest,
            skills::focus::Research,
            treasury::{Amount, Treasury},
        };
        let mut s = State::new(NonZeroU128::MIN, "test", "А", "Б").unwrap();
        s.skills.training = true;
        s.trails.company.focus = Some(Research::GuildDrill);
        s.treasury = Treasury::from_validated(Amount { gold: 43, metal: 5 }, 3);
        s.trails.history.wins.insert(latest(0, 0).unwrap(), 1);
        let pair = |s: &State| {
            let v = view(s, "map").unwrap();
            [0, 1].map(|d| {
                v["routes"]
                    .as_array()
                    .unwrap()
                    .iter()
                    .find(|r| r["id"] == 4 && r["difficulty"] == d)
                    .unwrap()
                    .clone()
            })
        };
        assert!(pair(&s)[0]["payout"].get("gold_wins").is_none());
        s.trails.history.wins.insert(latest(4, 0).unwrap(), 1);
        let before = s.clone();
        let [a, b] = pair(&s);
        assert_eq!(a["payout"]["gold_wins"], 3);
        assert_eq!(b["payout"]["gold_wins"], 2);
        assert_ne!(b["repeat_reason"], "");
        assert_eq!(s, before);
        s.treasury = s.treasury.after_victory(10).unwrap();
        for row in pair(&s) {
            assert_eq!(row["payout"]["gold_wins"], 1);
            assert_eq!(row["payout"]["missing_after"], json!({"gold":0,"metal":1}));
        }
        s.treasury = s.treasury.after_victory(7).unwrap();
        assert!(
            pair(&s)
                .iter()
                .all(|row| row["payout"].get("gold_wins").is_none())
        );
    }

    mod first_target {
        use super::*;
        use guild_systems::{
            drops::atlas_data::{get, latest},
            ids::HeroId,
            roster::company::Change,
            skills::{Passive, Selection},
        };

        fn team() -> State {
            let mut s = State::new(NonZeroU128::MIN, "test", "А", "Б").unwrap();
            for id in [2, 3] {
                s = s
                    .apply(
                        s.revision,
                        Command::Company(Change::Join(HeroId::new(id).unwrap())),
                    )
                    .unwrap()
                    .unwrap();
            }
            s.founder = s.trails.company.companions[1].name.clone();
            for route in [0, 1, 7, 4] {
                s.trails.history.wins.insert(latest(route, 0).unwrap(), 1);
            }
            s
        }

        fn inspect(s: &State, route: u8, slots: [&str; 5]) -> Value {
            let row = offer(s, "map", get(route, 0).unwrap()).unwrap();
            opening(s, "map", &row.key, slots.map(String::from)).unwrap()
        }

        #[test]
        fn перестановка_тёзок_должна_изменить_адреса_двух_первых_угроз() {
            let s = team();
            let before = s.clone();
            let map = view(&s, "map").unwrap();
            for (front, back) in [("1", "3"), ("3", "1")] {
                let slots = [front, "2", back, "", ""];
                for (route, id, slot, tick, hits, damage) in
                    [(8, back, 2, 46, 1, 6), (9, front, 0, 40, 2, 8)]
                {
                    let row = inspect(&s, route, slots);
                    assert_eq!(row["slots"], json!(slots));
                    if front == "1" {
                        let cached = map["routes"]
                            .as_array()
                            .unwrap()
                            .iter()
                            .find(|r| r["id"] == route && r["difficulty"] == 0)
                            .unwrap();
                        assert!(cached["openings"].as_array().unwrap().contains(&row));
                    }
                    let rooms = row["opening"].as_array().unwrap();
                    assert_eq!(
                        rooms[0]["first_threat"],
                        json!({"contact_tick":tick,"hits":hits,"raw_damage":damage})
                    );
                    assert_eq!(rooms[0]["first_target"], json!({"hero_id":id,"slot":slot}));
                    assert!(rooms[1..].iter().all(|r| r.get("first_target").is_none()));
                }
            }
            assert_eq!(s, before);
        }

        #[test]
        fn обход_должен_учесть_пассивное_здоровье_и_место_при_равенстве() {
            let mut s = team();
            s.skills.training = true;
            let target = |s: &State| {
                inspect(s, 8, ["1", "", "3", "", "2"])["opening"][0]["first_target"].clone()
            };
            assert_eq!(target(&s), json!({"hero_id":"3","slot":2}));
            let third = s
                .loadouts
                .iter_mut()
                .find(|p| p.owner().get() == 3)
                .unwrap();
            third.set_selection(Selection {
                passive: Some(Passive::Vigor),
                ..Default::default()
            });
            assert_eq!(target(&s), json!({"hero_id":"2","slot":4}));
        }

        #[test]
        fn другой_сценарий_должен_сохранить_угрозу_без_адресата() {
            let row = inspect(&team(), 7, ["1", "", "2", "3", ""]);
            let room = &row["opening"][0];
            assert!(room["first_threat"].is_object());
            assert!(room.get("first_target").is_none());
        }
    }

    #[test]
    fn сравнение_задач_должно_связывать_только_открытые_работы_с_разной_добычей() {
        use guild_systems::drops::atlas_data::latest;
        let mut s = State::new(NonZeroU128::MIN, "test", "А", "Б").unwrap();
        for (r, d) in [(0, 0), (1, 0), (4, 0), (4, 1)] {
            s.trails.history.wins.insert(latest(r, d).unwrap(), 1);
        }
        let prior = view(&s, "prior").unwrap();
        assert!(prior["routes"].as_array().unwrap().iter().all(|r| {
            r["tasks"].as_array().is_none_or(|links| {
                links
                    .iter()
                    .all(|l| l["route_id"] != 8 && l["route_id"] != 9)
            })
        }));
        s.trails.history.wins.insert(latest(7, 0).unwrap(), 1);
        let before = s.clone();
        let map = view(&s, "show").unwrap();
        let rows = map["routes"].as_array().unwrap();
        let linked: Vec<_> = rows
            .iter()
            .filter(|row| row.get("tasks").is_some())
            .collect();
        for row in &linked {
            for link in row["tasks"].as_array().unwrap() {
                let other = rows
                    .iter()
                    .find(|r| r["id"] == link["route_id"] && r["difficulty"] == link["difficulty"])
                    .unwrap();
                assert_ne!(other["id"], row["id"]);
                assert_eq!(other["location_id"], row["location_id"]);
                assert_eq!(other["unlocked"], true);
                for item in row["loot"].as_array().unwrap() {
                    assert!(item["alternatives"].as_array().is_none_or(|links| {
                        links.iter().all(|l| {
                            l["route_id"] != other["id"] || l["difficulty"] != other["difficulty"]
                        })
                    }));
                }
            }
        }
        for (a, b) in [(8, 9), (9, 8)] {
            let row = linked.iter().find(|r| r["id"] == a).unwrap();
            assert_eq!(row["tasks"], json!([{"route_id":b,"difficulty":0}]));
            assert_eq!(row["unlocked"], true);
            let loot = row["loot"].as_array().unwrap();
            let variant = variants()
                .find(|v| v.route == a && v.difficulty == 0)
                .unwrap();
            let expected = offer(&s, "show", variant).unwrap();
            assert_eq!(row["payout"]["gold"], expected.reward.gold);
            assert_eq!(row["payout"]["xp"], expected.reward.experience);
            assert_eq!(loot.len(), expected.loot.len());
            for (item, target) in loot.iter().zip(expected.loot) {
                assert!(item.get("alternatives").is_none());
                let cmd = depart(&s, "show", item["goal_key"].as_str().unwrap(), None).unwrap();
                let Command::Dispatch(mission, _) = cmd else {
                    panic!()
                };
                assert_eq!(mission.departure.key, latest(a, 0).unwrap());
                assert_eq!(mission.departure.goal, Some(target.spec));
            }
        }
        assert_eq!(s, before);
    }

    #[test]
    fn осмотр_источников_должен_работать_без_ключей_при_занятом_отряде() {
        use guild_systems::drops::atlas_data::latest;
        let s = State::new(NonZeroU128::MIN, "test", "А", "Б").unwrap();
        let mut busy = s.apply(s.revision, Command::Begin).unwrap().unwrap();
        assert!(!busy.can_dispatch());
        for (r, d) in [(0, 0), (4, 0), (4, 1)] {
            busy.trails.history.wins.insert(latest(r, d).unwrap(), 1);
        }
        let map = view(&busy, "map").unwrap();
        let rows = map["routes"].as_array().unwrap();
        let source = rows.iter().find(|r| r["id"] == 10).unwrap();
        let links = source["loot"][1]["alternatives"].as_array().unwrap();
        assert_eq!(links.len(), 2);
        for link in links {
            let other = rows
                .iter()
                .find(|r| r["id"] == link["route_id"] && r["difficulty"] == link["difficulty"])
                .unwrap();
            assert_eq!(other["location_id"], source["location_id"]);
            assert_eq!(link["index"], 1);
            for row in [source, other] {
                assert_eq!(row["unlocked"], true);
                assert!(row["payout"].is_object());
                assert_eq!(row["key"], "");
                assert_eq!(row["loot"][1]["goal_key"], "");
            }
        }
        assert!(depart(&busy, "map", "", None).is_err());
    }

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
#[cfg(test)]
pub(super) use catalogue_tests::prepared_party;

#[cfg(test)]
mod overview_tests;
