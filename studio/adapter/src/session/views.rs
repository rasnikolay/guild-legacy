use crate::{gear, names};
use guild_systems::{
    campaign::{FOUNDER, State},
    chapters::{LENGTH, Stage},
    ids::ItemId,
    inventory::{Equipment, Item, Property, Quality, Slot},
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
    let selection = s
        .loadouts
        .iter()
        .find(|pair| pair.owner() == FOUNDER)
        .map(|pair| pair.selection())
        .unwrap_or_default();
    let account = s.treasury.balance();
    let Ok(locks) = s.locks() else {
        return Value::Null;
    };
    let busy = locks.busy();
    let heroes=s.inventory.heroes().map(|(hero,gear)|{
        let mut row = json!({"hero_id":hero.get().to_string(),"free":!busy.heroes.contains(&hero),"equipment":equipment(gear)});
        if gear.get(Slot::Blade).is_some()
            && let Some(sets) = s.loadouts.iter().find(|pair| pair.owner() == hero)
            && let Some(hits) = crate::company::identity::brace_capacity(sets.selection())
        {
            row["brace_capacity"] = hits.into();
        }
        row
    }).collect::<Vec<_>>();
    let road = &s.trails.chapters;
    let Ok(end) = Stage::new(road.entered.saturating_mul(LENGTH)) else {
        return Value::Null;
    };
    let line: Vec<_> = road
        .line_at(end)
        .into_iter()
        .map(|hero| hero.get().to_string())
        .collect();
    let workshop = s.trails.company.workshop;
    // У вылазок есть итог за серию, но нет постоянной ставки за минуту.
    let mut view = json!({
        "briefing":crate::company::chapter::view(s,None),
        "tempo":{"new_speed":s.trails.defaults.new as u8,"cleared_speed":s.trails.defaults.cleared as u8},
        "has_preset":s.trails.company.preset.is_some(),"runs":super::runs::list(s),"reports":super::runs::reports(s),
        "guild":s.guild, "founder_id":FOUNDER.get().to_string(), "founder":s.founder, "revision":s.revision.to_string(),
        "level":s.progress.level().to_string(), "wins":s.treasury.wins().to_string(),
        "gold":account.gold.to_string(), "metal":account.metal.to_string(),
        "attack":current.attack().to_string(),"health":current.start_hp(30).saturating_add(selection.health_bonus()).to_string(),
        "room":s.active.map_or(0, |p| p.encounter), "last":!s.trails.company.series.continuing && s.last.is_some() || !s.trails.company.previous.is_empty(),
        "route_id":s.trails.current,
        "weapon":gear::item_title(blade), "forge":s.treasury.progress().forge_unlocked(),
        "equipment":equipment(worn),
        "yard":{"heroes":heroes,"line":line,"flows":{"gold":[],"metal":[]},
            "workshop":workshop.unlocked(),"training":s.skills.training,"guild_drill":s.skills.guild_drill,"infirmary":s.skills.support.infirmary}
    });
    if workshop.unlocked() {
        view["alloy"] = workshop.alloy.to_string().into();
        view["yard"]["flows"]["alloy"] = json!([]);
    }
    view
}

fn equipment(worn: &Equipment) -> Value {
    let shape = |slot| worn.get(slot).map(names::shape).unwrap_or("");
    json!({
        "wide":worn.get(Slot::Blade).is_some_and(gear::wide),
        "chest":worn.get(Slot::Chest).is_some(),
        "gloves":worn.get(Slot::Gloves).is_some(),"boots":worn.get(Slot::Boots).is_some(),
        "shapes":{"blade":shape(Slot::Blade), "chest":shape(Slot::Chest),
                  "gloves":shape(Slot::Gloves), "boots":shape(Slot::Boots)}

    })
}

pub(super) fn slots(s: &State) -> Value {
    let formation = s.run().map(|run| &run.formation).or_else(|| {
        if s.active.is_some() {
            None
        } else {
            s.trails.company.last_team.as_ref().map(|(f, _)| f)
        }
    });
    let slots = formation.map_or([Some(FOUNDER), None, None, None, None], |f| f.slots());
    json!(slots.map(|id| id.map_or_else(String::new, |id| id.get().to_string())))
}

#[cfg(test)]
pub(super) fn run(s: &State) -> Option<Value> {
    run_by_id(s, s.active?.attempt)
}

pub(super) fn loot_name(spec: guild_systems::inventory::ItemSpec) -> String {
    // Отделка будущей вещи зависит от следующего номера выдачи, который
    // может занять другая группа. Цель фиксирует только характеристики.
    let slot = match spec.def.slot() {
        Slot::Blade => "Клинок",
        Slot::Gloves => "Перчатки",
        Slot::Chest => "Нагрудник",
        Slot::Boots => "Обувь",
    };
    let mut title = format!("{slot} +{}", spec.base);
    match spec.property {
        Some(Property::Group(n)) => title.push_str(&format!(" · по группе +{n}")),
        Some(Property::Shield(n)) => title.push_str(&format!(" · по щиту +{n}")),
        None => (),
    }
    title
}

pub(super) fn run_by_id(s: &State, id: u64) -> Option<Value> {
    if let Some(b) = s.trails.company.bonuses.get(&id) {
        let v = guild_systems::drops::atlas_data::get(4, 0)?;
        let mut view = json!({"id":id.to_string(),"cycle":1,"speed":b.playback.speed as u8,"paused":b.playback.paused,"room":4,"tick":b.tick,"route_id":4,"difficulty":0,"scene_id":v.scene_id,"title":v.title,"goal_selected":false,"goal_name":null,"condition":v.condition,"slots":b.formation.slots().map(|id|id.map_or_else(String::new,|id|id.get().to_string()))});
        super::runs::rotation::describe(&mut view, s, id);
        return Some(view);
    }
    let ctx = s.context(id)?;
    let v = guild_systems::drops::atlas_data::get(ctx.key.route, ctx.key.difficulty)?;
    let run = s.trails.company.runs.get(&id);
    let tick = run.map_or_else(
        || s.trails.resume.as_ref().map_or(0, |r| r.tick),
        |r| r.tick,
    );
    let slots = run.map_or([Some(FOUNDER), None, None, None, None], |r| {
        r.formation.slots()
    });
    let goal = run
        .and_then(|r| r.mission.as_ref())
        .and_then(|m| m.departure.goal);
    let goal_name = goal.map(loot_name);
    let mut view = json!({"id":id.to_string(),"cycle":s.cycle(id),"speed":ctx.playback.speed as u8,"paused":ctx.playback.paused,
        "room":ctx.point.encounter,"tick":tick,"route_id":ctx.key.route,"difficulty":ctx.key.difficulty,
        "scene_id":v.scene_id,"title":v.title,"goal_selected":goal.is_some(),"goal_name":goal_name,
        "slots":slots.map(|id|id.map_or_else(String::new,|id|id.get().to_string()))});
    if guild_systems::drops::atlas_data::latest(v.route, v.difficulty) == Some(ctx.key) {
        view["condition"] = v.condition.into();
    }
    super::runs::rotation::describe(&mut view, s, id);
    Some(view)
}

pub(super) fn report_for(s: &State, id: u64) -> Option<&guild_systems::campaign::Outcome> {
    s.last
        .iter()
        .filter(|_| !s.trails.company.series.continuing)
        .chain(s.trails.company.previous.iter().map(|r| &r.end))
        .find(|e| s.assignment(e.attempt) == id)
}

pub(super) fn last_item(s: &State) -> Option<ItemId> {
    s.last
        .and_then(|end| end.reward)
        .filter(|i| s.inventory.item(i.id).is_some())
        .map(|i| i.id)
}

fn owner(s: &State, id: ItemId) -> Option<guild_systems::ids::HeroId> {
    match s.inventory.location(id)? {
        guild_systems::inventory::Location::Equipped(hero, _) => Some(hero),
        guild_systems::inventory::Location::Storage => None,
    }
}
pub(super) fn foreign_owner(s: &State, id: ItemId, selected: guild_systems::ids::HeroId) -> bool {
    owner(s, id).is_some_and(|hero| hero != selected)
}

pub(super) fn can_return(s: &State, id: &str) -> bool {
    id.parse().ok().and_then(ItemId::new).is_some_and(|item| {
        item.get().to_string() == id
            && s.sort_history
                .offer(guild_systems::sorting::automatic::stock(s), item)
                .is_ok()
    })
}

pub(super) fn archived(s: &State, id: u64) -> Result<Value, String> {
    let mut v = single(s, id)?;
    // У архива свой состав, но путь гильдии вычисляется по нынешней записи.
    v["briefing"] = crate::company::chapter::view(s, Some(id));
    super::company::paths(s, &mut v["members"], "hero_id")?;
    // Очередность завершений может отличаться от нумерации отправок.
    let rows = &s.trails.company.previous;
    let skip = rows
        .iter()
        .position(|a| a.end.attempt == id)
        .map_or(0, |i| i + 1);
    let origin = s.trails.company.retries.get(&id).copied();
    v["retry_attempt_id"] = origin.map(|n| n.to_string()).into();
    v["previous"] = Value::Null;
    let mut reason = if origin.is_some() {
        "Исходная попытка уже вышла из архива."
    } else {
        "Нет предыдущей попытки на этом маршруте и сложности."
    };
    if let Some(old) = rows
        .iter()
        .skip(skip)
        .filter(|a| origin.is_none_or(|n| n == a.end.attempt))
        .find(|a| v["route_id"] == a.key.route && v["difficulty"] == a.key.difficulty)
    {
        let prior = single(s, old.end.attempt)?;
        reason = comparison(s, id, old.end.attempt, &v, &prior);
        v["previous"] = json!({
            "route_id":old.key.route,"difficulty":old.key.difficulty,"grant_version":old.key.version,
            "attempt_id":prior["attempt_id"],"slots":prior["slots"],"won":prior["won"],
            "steps":prior["steps"],"battle":prior["battle"],"members":prior["members"]
        });
    }
    v["comparable"] = reason.is_empty().into();
    v["compare_reason"] = reason.into();
    Ok(v)
}

fn comparison(s: &State, n: u64, old: u64, now: &Value, prior: &Value) -> &'static str {
    if [n, old]
        .iter()
        .any(|id| s.trails.company.contracts.contains_key(id))
    {
        return "В одной из попыток был заказ.";
    }
    if now["grant_version"] != prior["grant_version"] {
        return "Изменилась версия наград.";
    }
    if [now, prior].iter().any(|v| {
        v["battle"]["rules_version"].is_null()
            || !v["battle"]["focused_power"].is_boolean()
            || v["members"].as_array().is_none_or(Vec::is_empty)
    }) {
        return "Нет сохранённых условий боя.";
    }
    if now["battle"]["room"] != prior["battle"]["room"]
        || now["battle"]["rules_version"] != prior["battle"]["rules_version"]
        || now["battle"]["focused_power"] != prior["battle"]["focused_power"]
    {
        return "Разные залы или правила боя.";
    }
    let ids = |v: &Value| {
        v["members"]
            .as_array()
            .into_iter()
            .flatten()
            .map(|m| m["hero_id"].as_str().unwrap_or_default().to_owned())
            .collect::<std::collections::BTreeSet<_>>()
    };
    if ids(now) != ids(prior) {
        return "Изменился состав отряда.";
    }
    ""
}
fn single(s: &State, id: u64) -> Result<Value, String> {
    if s.last.is_some_and(|end| end.attempt == id) {
        return receipt(s);
    }
    let row = s
        .trails
        .company
        .previous
        .iter()
        .find(|r| r.end.attempt == id)
        .ok_or(super::STALE)?;
    let mut snapshot = s.clone();
    snapshot.last = Some(row.end);
    snapshot.trails.history.last_grant = row.grant;
    snapshot.trails.loss = row.grant.is_none().then_some(row.key);
    snapshot.trails.last_selection = row.selection;
    snapshot.trails.company.last_team = Some(row.team.clone());
    snapshot.trails.company.threats = row.threats.clone();
    snapshot.trails.company.school_uses = row.schools.clone();
    receipt(&snapshot)
}

pub(super) fn receipt(s: &State) -> Result<Value, String> {
    let end = s.last.ok_or("Вылазок ещё не было.")?;
    // Число шагов хранится точно, на экран выводим секунды с десятыми.
    let deci = (u128::from(end.steps) + 3) / 6;
    let mut result = json!({
        "run_id":end.attempt.to_string(),"won":end.reward.is_some(),"has_find":last_item(s).is_some(),"room":end.encounter,"steps":end.steps.to_string(),
        "seconds":format!("{},{} с",deci/10,deci%10),
        "title":"","quality":"","description":"","experience":"","gold":"","metal":"",
        "find_owner_id":"","find_id":"","auto_metal":"","auto_reason":"","auto_available":false,
        "fame":"","message":"Выберите другое снаряжение и повторите вылазку."
    });
    let key = s
        .trails
        .last_key()
        .ok_or("Нет маршрута последнего итога.")?;
    result["route_id"] = key.route.into();
    result["difficulty"] = key.difficulty.into();
    result["grant_version"] = key.version.into();
    let goal = s.trails.last_selection.and_then(|d| d.goal);
    result["goal_selected"] = goal.is_some().into();
    result["goal_name"] = goal.map(loot_name).into();
    result["goal_met"] = end
        .reward
        .is_some_and(|item| Some(item.spec) == goal)
        .into();
    result["battle"] = s
        .trails
        .last_battle
        .map_or(Value::Null, |summary| battle(end.encounter, summary));
    // run_id у серии общий, а эта квитанция принадлежит одной попытке.
    result["attempt_id"] = end.attempt.to_string().into();
    result["members"] = json!([]);
    if let Some((formation, reports)) = &s.trails.company.last_team {
        result["slots"] = json!(
            formation
                .slots()
                .map(|id| id.map_or_else(String::new, |id| id.get().to_string()))
        );
        let roster = s.roster()?;
        let xp = s.trails.history.last_grant.map_or(0, |grant| grant.xp);
        let decisions = crate::wire::decisions::read(s, end.attempt)?;
        let mut members = Vec::new();
        for (id, &summary) in formation.participants().zip(reports) {
            let mut row = battle(end.encounter, summary);
            row["hero_id"] = id.get().to_string().into();
            if let Some(e) = s.trails.company.pair_results.get(&(end.attempt, id)) {
                row["pair"] = crate::company::pairs::id(Some(e.pair)).into();
                row["pair_spent"] = e.spent.into();
                row["pair_blocked"] = e.blocked.into();
                row["pair_ticks"] = e.ticks.into();
            }
            row["name"] = roster
                .hero(id)
                .map_err(|_| "Нет участника похода.")?
                .name
                .clone()
                .into();
            row["xp"] = xp.into();
            let h = s
                .trails
                .company
                .healing
                .get(&end.attempt)
                .and_then(|v| v.get(members.len()))
                .copied()
                .unwrap_or_default();
            row["healing"] = json!({"given":h[0].to_string(),"received":h[1].to_string(),"uses":h[2].to_string(),"mastery":h[3].to_string()});
            row["shield_bonus"] = s
                .trails
                .company
                .shield_bonus
                .get(&end.attempt)
                .and_then(|v| v.get(members.len()))
                .copied()
                .unwrap_or_default()
                .into();
            row["threat_report"] = s
                .trails
                .company
                .threats
                .get(members.len())
                .map_or(Value::Null, crate::wire::threat::view);
            if let Some(t) = s.trails.company.threats.get(members.len()) {
                let facts = decisions.get(members.len());
                row["leading_threats"] = json!(crate::arena::leading_threats(t));
                row["decision_hints"] =
                    json!(crate::arena::decision_hints(end.reward.is_some(), t, facts));
                if let Some(f) = facts {
                    row["facts"] = json!(f);
                }
            }
            let schools = s
                .trails
                .company
                .school_uses
                .get(members.len())
                .copied()
                .unwrap_or_default();
            for (action, count) in ["cover", "sunder"].into_iter().zip(schools) {
                row["useful"][action] = count.into();
                row["mastery"][action] = count.min(3).into();
            }
            members.push(row);
        }
        result["battle"] = team_battle(end.encounter, end.reward.is_some(), &members);
        result["members"] = Value::Array(members);
        let after = crate::wire::volley::attach(s, end.attempt, &mut result)?;
        if !s.trails.company.contracts.contains_key(&end.attempt) {
            for (i, f) in decisions.iter().enumerate() {
                let row = &mut result["members"][i];
                use crate::arena::Secondary::*;
                for skill in [f.secondary, f.reserve].into_iter().flatten() {
                    let name = match skill {
                        Sweep => "sweep",
                        BraceHit => "brace_hit",
                        Cover => "cover",
                        Sunder => "sunder",
                        Mend => "mend",
                    };
                    let counts = if skill == Mend {
                        s.trails
                            .company
                            .healing
                            .get(&end.attempt)
                            .and_then(|v| v.get(i))
                            .map(|h| (h[2], h[3]))
                    } else {
                        row["useful"][name]
                            .as_u64()
                            .zip(row["mastery"][name].as_u64())
                    };
                    let Some((uses, gain)) =
                        counts.and_then(|(u, g)| Some((u.try_into().ok()?, g.try_into().ok()?)))
                    else {
                        continue;
                    };
                    if let Some(reason) = f.mastery_reason(skill, uses, gain, after.as_deref()) {
                        row["mastery_reason"][name] = reason.into();
                    }
                }
            }
        }
        crate::wire::moments::attach(s, end.attempt, &mut result["battle"])?;
    }
    let Some(issue) = end.reward else {
        if !result["battle"].is_null() {
            result["message"] = "".into();
        }
        return Ok(result);
    };
    let id = issue.id.get().to_string();
    result["find_id"] = id.clone().into();
    result["find_owner_id"] = owner(s, issue.id)
        .map(|hero| hero.get().to_string())
        .unwrap_or_default()
        .into();
    if let Some(entry) = s
        .sort_history
        .entry(issue.id)
        .filter(|e| e.receipt.item.issued() == issue)
    {
        let info = super::automatic::receipt_view(s, entry);
        if !entry.returned {
            result["auto_metal"] = entry.receipt.metal.get().to_string().into();
            result["auto_available"] = (info["status"] == "available").into();
            result["auto_reason"] = match info["status"].as_str() {
                Some("available") => "Вернуть вещь можно до отправления в следующий поход.".into(),
                Some("missing") => {
                    "Не хватает металла. Возврат доступен до отправления в следующий поход.".into()
                }
                _ => info["reason"].clone(),
            };
        }
        result["return_info"] = info;
    }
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
    if let Some(id) = crate::book::receipt_entry(s) {
        result["journal_id"] = id.into();
        if let Some(link) = crate::book::receipt_link(s) {
            result["journal_link"] = link;
        }
    }
    result["experience"] = format!("+{} опыта", reward.xp).into();
    result["gold"] = format!("+{} золота", reward.gold).into();
    if reward.metal > 0 {
        result["metal"] = format!("+{} металла", reward.metal).into();
        result["fame"] = "+1 славы".into();
    }
    result["message"] = if s.inventory.item(issue.id).is_none() {
        "Награда показана на момент выдачи. Вещь уже разобрана."
    } else if reward.metal > 0 {
        "Кузница доступна в снаряжении."
    } else {
        "Вещь можно сравнить в снаряжении."
    }
    .into();
    Ok(result)
}

fn team_threats(members: &[Value]) -> Value {
    if members.first().is_none_or(|m| m["threat_report"].is_null()) {
        return Value::Null;
    }
    let mut total = json!({"pressure":{},"flank":{},"heavy":{},"fatal":null});
    for threat in ["pressure", "flank", "heavy"] {
        for field in ["contacts", "hp_loss", "blocked", "interrupted"] {
            total[threat][field] = members
                .iter()
                .map(|m| {
                    m["threat_report"][threat][field]
                        .as_u64()
                        .unwrap_or_default()
                })
                .sum::<u64>()
                .into();
        }
    }
    if let Some(member) = members
        .iter()
        .filter(|m| m["threat_report"]["fatal"].is_object())
        .max_by_key(|m| {
            let hit = &m["threat_report"]["fatal"];
            (hit["tick"].as_u64(), hit["action_id"].as_u64())
        })
    {
        let mut hit = member["threat_report"]["fatal"].clone();
        hit["hero_id"] = member["hero_id"].clone();
        total["fatal"] = hit;
    }
    total
}

fn team_battle(room: u8, won: bool, members: &[Value]) -> Value {
    let (reason, advice) = if won {
        (
            "Отряд победил",
            "Сравните вклад участников и сохраните удачные наборы на карте.",
        )
    } else {
        (
            "У всех участников закончилось здоровье",
            "Поставьте героя с большим запасом здоровья впереди и проверьте снаряжение отряда.",
        )
    };
    let mut total = json!({"room":room,"threat_report":team_threats(members),"reason":reason,"advice":advice,"useful":{},"mastery":{}});
    for field in [
        "hero_hp",
        "damage_taken",
        "blocked",
        "brace_blocked",
        "interrupted",
    ] {
        total[field] = members
            .iter()
            .map(|row| row[field].as_u64().unwrap_or_default())
            .sum::<u64>()
            .into();
    }
    // Лимит владения действует на человека. Складываем уже ограниченные значения.
    for field in ["useful", "mastery"] {
        for action in [
            "basic",
            "power_strike",
            "sweep",
            "brace_hit",
            "cover",
            "sunder",
        ] {
            total[field][action] = members
                .iter()
                .map(|row| row[field][action].as_u64().unwrap_or_default())
                .sum::<u64>()
                .into();
        }
    }
    total
}

fn battle(room: u8, facts: guild_systems::room::Summary) -> Value {
    let [basic, power_strike, sweep, brace_hit] = facts.useful;
    let useful = crate::arena::Uses {
        basic,
        power_strike,
        sweep,
        brace_hit,
    };
    let (reason, advice) = if facts.hero_hp == 0 {
        if facts.blocked == 0 {
            (
                "Здоровье закончилось, урон не удалось заблокировать",
                "Перед повтором сравните доспехи и обувь в снаряжении. Выберите вещи с большей прибавкой к здоровью.",
            )
        } else {
            (
                "Защита смягчила удары, но здоровья не хватило",
                "Сравните оружие и перчатки. Более высокая атака поможет раньше вывести противника из боя.",
            )
        }
    } else if facts.interrupted > 0 {
        (
            "Герой прервал атаки противника",
            "Сохраните этот набор в снаряжении, чтобы повторить подготовку.",
        )
    } else {
        (
            "Все противники побеждены",
            "Сравните находку с надетыми вещами перед следующей вылазкой.",
        )
    };
    json!({"room":room,"hero_hp":facts.hero_hp,"damage_taken":facts.damage_taken,
        "blocked":facts.blocked,"brace_blocked":facts.brace_blocked,"interrupted":facts.interrupted,
        "useful":useful,"mastery":useful.mastery(),"reason":reason,"advice":advice})
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::wire::{decode, encode};
    use guild_systems::{campaign::Command, room::Summary};
    use std::num::NonZeroU128;

    fn start() -> State {
        let state = State::new(NonZeroU128::MIN, "test", "А", "Б").unwrap();
        state
            .apply(state.revision, Command::Begin)
            .unwrap()
            .unwrap()
    }

    #[test]
    fn плашка_должна_отделять_строй_главы_от_занятости() {
        use guild_systems::{ids::HeroId, roster::company::Change};
        let other = HeroId::new(2).unwrap();
        let joined = apply(&won(start()), Command::Company(Change::Join(other)));
        let mut s = apply(
            &joined,
            Command::SendParty(0, [Some(other), None, None, None, None]),
        );
        let yard = &home(&s)["yard"];
        assert_eq!(yard["line"], json!([FOUNDER.get().to_string()]));
        let busy = yard["heroes"]
            .as_array()
            .unwrap()
            .iter()
            .find(|h| h["hero_id"] == "2")
            .unwrap();
        assert_eq!(busy["free"], false);
        s.trails.chapters.entered = 4;
        s.trails.chapters.line = vec![other, FOUNDER];
        assert_eq!(
            home(&s)["yard"]["line"],
            json!(["2", FOUNDER.get().to_string()])
        );
    }

    #[test]
    fn плашка_не_должна_выдавать_награду_за_постоянный_поток() {
        let view = home(&won(start()));
        assert_eq!(view["yard"]["flows"], json!({"gold":[], "metal":[]}));
        assert!(view.get("alloy").is_none());
    }

    #[test]
    fn плашка_должна_сохранять_каждый_разряд_открытых_запасов() {
        use guild_systems::treasury::{Amount, Treasury};
        let mut s = start();
        s.treasury = Treasury::from_validated(
            Amount {
                gold: 9_007_199_254_740_993,
                metal: u64::MAX,
            },
            1,
        );
        let workshop = &mut s.trails.company.workshop;
        workshop.plan_escort = true;
        workshop.plan_mining = true;
        workshop.alloy = u64::MAX - 1;
        let view = home(&s);
        assert_eq!(view["gold"], "9007199254740993");
        assert_eq!(view["metal"], "18446744073709551615");
        assert_eq!(view["alloy"], "18446744073709551614");
        assert_eq!(view["yard"]["flows"]["alloy"], json!([]));
    }
    #[test]
    fn исходная_цель_должна_различать_силу_одного_слота_без_номера_выдачи() {
        use guild_systems::inventory::{ItemDef, ItemSpec};

        let goal = ItemSpec {
            def: ItemDef::Gloves,
            base: 4,
            quality: Quality::Blue,
            property: None,
        };
        assert_eq!(loot_name(goal), "Перчатки +4");
        assert_eq!(loot_name(ItemSpec { base: 3, ..goal }), "Перчатки +3");
    }

    #[test]
    fn повторное_чтение_должно_показать_причину_и_фактический_зачёт() {
        let state = start();
        let command = Command::Report {
            point: state.active.unwrap(),
            won: false,
            steps: 240,
            summary: Summary {
                hero_hp: 0,
                damage_taken: 30,
                blocked: 1,
                brace_blocked: 0,
                interrupted: 2,
                useful: [4, 1, 0, 0],
            },
        };
        let next = state
            .apply(state.revision, command.clone())
            .unwrap()
            .unwrap();
        let copy = decode(&encode(&next).unwrap()).unwrap();
        let view = receipt(&copy).unwrap();
        let report = &view["battle"];
        assert_eq!(report["useful"]["basic"], 4);
        assert_eq!(
            report["mastery"]["basic"],
            copy.skills.record(FOUNDER).mastery[0]
        );
        assert_eq!(report["interrupted"], 2);
        assert!(report["reason"].as_str().unwrap().contains("здоровья"));
        assert!(report["advice"].as_str().unwrap().contains("оружие"));
        assert!(copy.apply(copy.revision, command).is_err());
    }
    #[test]
    fn итог_без_отчёта_не_должен_показывать_вымышленные_действия() {
        let state = start();
        let next = state
            .apply(
                state.revision,
                Command::Finish {
                    point: state.active.unwrap(),
                    won: false,
                    steps: 100,
                },
            )
            .unwrap()
            .unwrap();
        assert_eq!(receipt(&next).unwrap()["battle"], Value::Null);
    }

    fn apply(s: &State, c: Command) -> State {
        s.apply(s.revision, c).unwrap().unwrap()
    }
    fn won(mut s: State) -> State {
        for _ in 0..3 {
            s = apply(
                &s,
                Command::Finish {
                    point: s.active.unwrap(),
                    won: true,
                    steps: 50,
                },
            );
        }
        decode(&encode(&s).unwrap()).unwrap()
    }
    #[test]
    fn двор_должен_сохранить_первое_поручение_после_отмены_подготовки() {
        let s = State::new(NonZeroU128::MIN, "test", "Г", "А").unwrap();
        let before = encode(&s).unwrap();
        let first = home(&s);
        assert_eq!(first["briefing"]["stage"], "vaults");
        assert_eq!(first["briefing"]["founder_id"], first["founder_id"]);
        assert!(first["briefing"]["founder_present"].is_null());
        let map = super::super::atlas::view(&s, "map").unwrap();
        let route = map["routes"]
            .as_array()
            .unwrap()
            .iter()
            .find(|r| {
                r["id"] == first["briefing"]["next_route_id"]
                    && r["difficulty"] == first["briefing"]["difficulty"]
            })
            .unwrap();
        let _draft =
            super::super::atlas::depart(&s, "map", route["key"].as_str().unwrap(), None).unwrap();
        assert_eq!(first, home(&s));
        assert!(before == encode(&s).unwrap());
    }

    #[test]
    fn старый_итог_должен_открыть_путь_без_приписывания_участия() {
        let s = won(start());
        let view = archived(&s, s.last.unwrap().attempt).unwrap();
        assert_eq!(home(&s)["briefing"]["stage"], "pass");
        assert_eq!(view["briefing"]["next_route_id"], 1);
        assert!(view["briefing"]["founder_present"].is_null());
        assert_eq!(view["briefing"], home(&s)["briefing"]);
    }

    #[test]
    fn итог_должен_показать_сумму_и_срок_только_до_возврата() {
        use guild_systems::sorting::{Rule, automatic::Change};
        let mut s = start();
        s.sort_rules.automatic = true;
        s.sort_rules.green = Rule::Salvage;
        let s = won(s);
        let view = receipt(&s).unwrap();
        assert_eq!(view["auto_metal"], "1");
        assert_eq!(view["auto_available"], true);
        assert!(
            view["auto_reason"]
                .as_str()
                .unwrap()
                .contains("до отправления")
        );
        let id = s.last.unwrap().reward.unwrap().id;
        assert_eq!(view["find_id"], id.get().to_string());
        let change = Change::restore(&s, &s.sort_history, id).unwrap();
        let returned = apply(&s, Command::Sorting(Box::new(change)));
        let copy = decode(&encode(&returned).unwrap()).unwrap();
        assert_eq!(receipt(&copy).unwrap()["auto_available"], false);
        assert_eq!(last_item(&copy), Some(id));
        assert_eq!(receipt(&copy).unwrap()["return_info"]["status"], "returned");
        let expired = receipt(&apply(&s, Command::Begin)).unwrap();
        assert_eq!(expired["auto_metal"], "");
        assert!(expired.get("return_info").is_none());
    }
    #[test]
    fn совпадение_номера_без_совпадения_выдачи_не_должно_показывать_квитанцию() {
        let mut s = start();
        s.sort_rules.automatic = true;
        s.sort_rules.green = guild_systems::sorting::Rule::Salvage;
        let mut s = won(s);
        let issue = s.last.as_mut().unwrap().reward.as_mut().unwrap();
        assert!(s.sort_history.entry(issue.id).is_some());
        issue.spec.base = if issue.spec.base == 9 { 8 } else { 9 };
        let view = receipt(&s).unwrap();
        assert!(view.get("return_info").is_none());
        assert_eq!(view["auto_available"], false);
    }
    #[test]
    fn повторный_итог_должен_называть_текущего_владельца() {
        use guild_systems::{
            ids::HeroId,
            roster::company::{Change, Exchange},
        };
        let other = HeroId::new(2).unwrap();
        let s = apply(&won(start()), Command::Company(Change::Join(other)));
        let id = last_item(&s).unwrap();
        let s = apply(&s, Command::Equip(id));
        let exchange = Exchange::new(
            &s.roster().unwrap(),
            &s.inventory,
            &s.locks().unwrap(),
            s.revision,
            other,
            id,
        )
        .unwrap();
        let changed = apply(&s, Command::Company(Change::Exchange(exchange)));
        let saved = decode(&encode(&changed).unwrap()).unwrap();
        assert_eq!(receipt(&saved).unwrap()["find_owner_id"], "2");
        assert!(foreign_owner(&saved, id, FOUNDER));
        assert!(!foreign_owner(&saved, id, other));
    }
    #[test]
    fn здоровье_двора_должно_учитывать_стойкость() {
        use guild_systems::skills::{Passive, Selection};
        let mut s = won(start());
        s.skills.training = true;
        s.loadouts[0].set_selection(Selection {
            passive: Some(Passive::Vigor),
            ..Default::default()
        });
        assert_eq!(home(&s)["health"], "35");
    }
    #[test]
    fn занятая_вещь_должна_объяснить_недоступность_действий() {
        let s = apply(
            &won(start()),
            Command::SendParty(0, [Some(FOUNDER), None, None, None, None]),
        );
        let view = gear::view(&s, "p");
        let row = &view["slots"][0]["worn"];
        assert_eq!(row["can_pin"], false);
        assert_eq!(row["can_forge"], false);
        assert!(!row["busy_reason"].as_str().unwrap().is_empty());
    }
}
