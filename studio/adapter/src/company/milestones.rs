//! Один актуальный расчёт для развития, карты и строки героя в отчёте.
//! Ссылки открывают обычную страницу, ключей оплаты и смены снаряжения нет.
use crate::arena::{Opening, Secondary as Attack};
use guild_systems::{
    campaign::State,
    formation::Formation,
    ids::HeroId,
    inventory::Slot,
    loadouts::{Loadouts, Preset},
    skills::{
        Action,
        focus::Research,
        milestones::{Goal, Milestone, Part, Path, Progress},
    },
    treasury::Amount,
};
use serde_json::{Value, json};

/// Одна условная победа, без предположений о полезных применениях приёма.
pub(super) fn experience(
    roster: &guild_systems::roster::Roster,
    formation: &Formation,
    each: u64,
) -> Option<Vec<Value>> {
    let mut after = roster.clone();
    after.gain_experience(formation, each).ok()?;
    formation.participants().map(|hero| {
        let xp=|r:&guild_systems::roster::Roster| r.hero(hero).ok().map(|h|h.progress.total_experience().to_string());
        Some(json!({"hero_id":hero.get().to_string(),"xp_before":xp(roster)?,"xp":each.to_string(),"xp_after":xp(&after)?}))
    }).collect()
}

fn money(a: Amount) -> Value {
    json!({"gold":a.gold,"metal":a.metal})
}

/// Рубеж исходного назначения, даже если позже выбрали другого героя или исследование.
pub(super) fn remaining(
    s: &State,
    formation: &Formation,
    goal: Goal,
    blocked: &str,
) -> Option<Value> {
    let m = goal.milestone;
    let reached = goal.reached(s, formation).ok()?;
    let p = Progress::for_goal(s, goal.hero, m).ok()?;
    let reason = goal.admit(s, formation).err().unwrap_or(blocked);
    Some(
        json!({"hero_id":goal.hero.get().to_string(),"id":m.id(),"reached":reached,
        "missing_level":m.level().saturating_sub(p.level),"missing_uses":m.uses().saturating_sub(p.uses),
        "available":reason.is_empty(),"reason":reason}),
    )
}

pub(super) fn funding(s: &State, node: Research, blocked: &str) -> Value {
    let status = node.status(s);
    let reason = if status.selected {
        "Исследование уже оплачено."
    } else if status.funded {
        "Средств достаточно. Подтвердите оплату в развитии."
    } else if s.trails.company.focus != Some(node) {
        "Общая цель изменилась."
    } else if !status.ready {
        "Проверьте условия исследования в развитии."
    } else {
        blocked
    };
    json!({"id":node.id(),"reached":status.selected||status.funded,"selected":status.selected,
        "funded":status.funded,"missing":money(status.missing),"available":reason.is_empty(),"reason":reason})
}
fn slot(p: Part) -> &'static str {
    match p.slot {
        Slot::Chest => "chest",
        Slot::Boots => "boots",
        Slot::Blade => "blade",
        Slot::Gloves => "gloves",
        Slot::Helm => "helm",
        Slot::Belt => "belt",
        Slot::Cloak => "cloak",
        Slot::Amulet => "amulet",
        Slot::Offhand => "offhand",
        Slot::Bracers => "bracers",
        Slot::Shoulders => "shoulders",
        Slot::Brooch => "brooch",
        Slot::Ring1 => "ring1",
        Slot::Ring2 => "ring2",
        Slot::Seal => "seal",
        Slot::Relic => "relic",
    }
}
fn item_id(p: Part) -> String {
    p.item
        .map(|item| item.id().get().to_string())
        .unwrap_or_default()
}
fn step(kind: &str, id: &str, reason: &str) -> Value {
    json!({"kind":kind,"id":id,"item_id":"","reason":reason})
}

type Row<'a> = dyn Fn(Action) -> Result<Value, String> + 'a;

fn skill(row: &Value) -> Value {
    let mut next = step(
        "skill",
        row["id"].as_str().unwrap_or_default(),
        row["reason"].as_str().unwrap_or_default(),
    );
    next["source"] = row["resource_source"].clone();
    next["title"] = row["title"].clone();
    next["available"] = row["available"].clone();
    next["cost"] = json!({"gold":row["gold"],"metal":row["metal"]});
    next
}

fn find(s: &State, part: Part) -> Value {
    let mut next = step("find", slot(part), "Нужна вещь этого типа.");
    let best = guild_systems::drops::atlas_data::variants()
        .filter_map(|v| super::targets::offer(s, "path", v).ok())
        .filter(|o| !o.key.is_empty())
        .filter_map(|o| {
            let percent: u16 = o
                .loot
                .iter()
                .filter(|x| x.spec.def.slot() == part.slot)
                .map(|x| u16::from(x.percent))
                .sum();
            (percent > 0
                || part.guaranteed_win.is_some() && (o.grant.route, o.grant.difficulty) == (0, 0))
                .then_some((percent, o))
        })
        .max_by_key(|(percent, _)| *percent);
    if let Some((percent, o)) = best {
        let text = if percent == 0 {
            format!(
                "{} · вещь появится в дальнейшей гарантированной выдаче.",
                o.variant.title
            )
        } else {
            format!(
                "{} · шанс вещи этого типа при следующей победе {percent}%.",
                o.variant.title
            )
        };
        next["source"] = json!({"kind":"route","route_id":o.grant.route,"difficulty":o.grant.difficulty,"condition":o.variant.condition,"percent":percent,"text":text});
    }
    next
}

fn next<const N: usize>(
    s: &State,
    sets: &Loadouts,
    p: &Path<N>,
    goal: Milestone,
    row: &Row<'_>,
    branch: &Value,
    active: &Value,
) -> Result<Value, String> {
    for &node in goal.studies() {
        if !node.selected(&s.skills) {
            return Ok(skill(&row(node.action())?));
        }
        if node != Research::GuildDrill
            && !p.progress.selected
            && !p.progress.in_reserve
            && p.progress.uses < goal.uses()
            && Action::Secondary(goal.secondary())
                .requires()
                .all_of
                .contains(&node)
        {
            return Ok(skill(active));
        }
    }
    if !p.progress.reached(goal) {
        let first = match goal {
            Milestone::Rally => Milestone::Warden,
            Milestone::Relay => Milestone::Breaker,
            _ => goal,
        };
        let m = if p.progress.reached(first) {
            goal
        } else {
            first
        };
        let reason = if p.progress.uses < m.uses() {
            format!(
                "Нужны полезные применения приёма «{}».",
                active["title"].as_str().unwrap_or_default()
            )
        } else {
            "Нужен опыт героя.".into()
        };
        return Ok(step("train", m.id(), &reason));
    }
    let Some(mode) = goal.mode() else {
        if !p.progress.selected && !p.progress.in_reserve {
            return Ok(skill(active));
        }
        return Ok(if branch["selected"] == true {
            step("done", goal.id(), "")
        } else {
            skill(branch)
        });
    };
    if sets.effective(s)? == Some(mode) {
        return Ok(step("done", goal.id(), ""));
    }
    for configured in [true, false] {
        for preset in [Preset::First, Preset::Second] {
            if (sets.mode(preset) == Some(mode)) != configured
                || sets
                    .allowed(&s.skills, p.progress.level, &s.inventory, preset, mode)
                    .is_err()
            {
                continue;
            }
            let mut next = step(
                if configured { "apply" } else { "specialize" },
                goal.id(),
                "",
            );
            next["preset"] = json!(preset as usize);
            return Ok(next);
        }
    }
    if !p.progress.selected {
        return Ok(skill(active));
    }
    for &part in &p.parts {
        let Some(item) = part.item else {
            return Ok(find(s, part));
        };
        if part.needs_sharpening() || !part.equipped {
            let mut next = step(
                if part.needs_sharpening() {
                    "sharpen"
                } else {
                    "equip"
                },
                slot(part),
                "",
            );
            next["item_id"] = json!(item.id().get().to_string());
            if part.needs_sharpening() {
                let price = guild_systems::forge::first_pair_cost();
                let missing = Amount {
                    gold: (price.gold / 2).saturating_sub(p.have.gold),
                    metal: (price.metal / 2).saturating_sub(p.have.metal),
                };
                if missing != Amount::default() {
                    next["reason"] = json!("Для обычной заточки не хватает ресурсов.");
                    next["missing"] = money(missing);
                    next["source"] = json!(crate::session::Session::path_materials(s, missing));
                }
            }
            return Ok(next);
        }
    }
    Ok(step(
        "save",
        goal.id(),
        "Сохраните состав с выбранным приёмом в набор.",
    ))
}

// Для карты, где состав ещё можно поменять, это только текст условия.
// К конкретному пути он относится лишь после проверки всех трёх залов.
fn sweep_warning(goal: Milestone, progress: Progress) -> String {
    let missing = goal.uses().saturating_sub(progress.uses);
    if goal != Milestone::Assault || missing == 0 || !(progress.selected || progress.in_reserve) {
        return String::new();
    }
    let slot = if progress.in_reserve {
        "в резерве"
    } else {
        "в основной ячейке"
    };
    format!(
        "Размах {slot}. До рубежа осталось {missing} из {} зачётов. После залпа во всех трёх залах останется меньше двух целей. Проверьте другой путь или строй.",
        goal.uses()
    )
}

/// Для карты и сравнения берём тот же строй до примерки. Не подменяем
/// отсутствующий расчёт отсутствием предупреждения.
pub(crate) fn forecast(
    s: &State,
    _roster: &guild_systems::roster::Roster,
    formation: &Formation,
    scenario: &crate::arena::Scenario,
) -> Result<(Vec<Opening>, Vec<Value>), String> {
    let members = super::guild_members(s, formation)?;
    let rows = scenario.formation_opening(&members, formation)?;
    let alerts = warnings(s, formation, &rows);
    Ok((rows, alerts))
}

/// Строки должны относиться к тому же строю и обычному маршруту.
/// Пустой ответ не гарантирует полезного применения.
pub fn warnings(s: &State, formation: &Formation, rows: &[Opening]) -> Vec<Value> {
    let mut result = Vec::new();
    for hero in formation.participants() {
        let Some(sets) = s.loadouts.iter().find(|set| set.owner() == hero) else {
            continue;
        };
        for goal in Milestone::ALL {
            if !sets.selection().has_secondary(goal.secondary())
                && sets.reserve() != Some(goal.secondary())
            {
                continue;
            }
            let (attack, title) = match goal {
                Milestone::Assault => (Attack::Sweep, "Размах"),
                Milestone::Defense => (Attack::BraceHit, "Защитный удар"),
                Milestone::Warden | Milestone::Rally => (Attack::Cover, "Прикрытие"),
                Milestone::Breaker | Milestone::Relay => (Attack::Sunder, "Пробой"),
                Milestone::Medic => (Attack::Mend, "Лечение"),
            };
            if !Opening::excluded_on_route(rows, attack) {
                continue;
            }
            let Ok(p) = Progress::for_goal(s, hero, goal) else {
                continue;
            };
            let missing = goal.uses().saturating_sub(p.uses);
            if missing == 0 || !(p.selected || p.in_reserve) {
                continue;
            }
            let slot = if p.in_reserve { "reserve" } else { "secondary" };
            let reason = if rows
                .iter()
                .any(|r| r.exclusion(attack) == Some("single_target"))
            {
                "single_target"
            } else {
                "volley_end"
            };
            let warning = if attack == Attack::Sweep && reason == "single_target" {
                sweep_warning(goal, p)
            } else {
                let position = if p.in_reserve {
                    "в резерве"
                } else {
                    "в основной ячейке"
                };
                let cause = if reason == "single_target" {
                    "После залпа ни в одном зале не останется двух целей."
                } else {
                    "Залп завершит все три зала до применения приёма."
                };
                let hint = if matches!(attack, Attack::Cover | Attack::Sweep) {
                    "Проверьте другой путь или строй."
                } else {
                    "Для зачёта смените состав или маршрут."
                };
                format!(
                    "{title} {position}. До рубежа осталось {missing} из {} зачётов. {cause} {hint}",
                    goal.uses()
                )
            };
            result.push(json!({"hero_id":hero.get().to_string(),"id":goal.id(),
                "skill":attack,"slot":slot,"exclusion":reason,
                "missing_uses":missing,"warning":warning}));
        }
    }
    result
}

fn change_hint(sets: &Loadouts, row: &Row<'_>, active: &Value) -> Result<String, String> {
    let target = active["title"].as_str().unwrap_or_default();
    let mut hint = if let Some(current) = sets.selection().secondary {
        let current = row(Action::Secondary(current))?;
        format!(
            "Вместо «{}» выберите «{target}».",
            current["title"].as_str().unwrap_or_default()
        )
    } else {
        format!("Выберите «{target}» во второй активной ячейке.")
    };
    if let Some(reserve) = sets.reserve() {
        let reserve = row(Action::Secondary(reserve))?;
        hint.push_str(&format!(
            " Сбросится резерв «{}».",
            reserve["title"].as_str().unwrap_or_default()
        ));
    }
    if let Some(reaction) = sets.reaction() {
        let reaction = row(Action::Branch(reaction))?;
        hint.push_str(&format!(
            " Сбросится реакция «{}».",
            reaction["title"].as_str().unwrap_or_default()
        ));
    }
    Ok(hint)
}

fn render<const N: usize>(
    s: &State,
    sets: &Loadouts,
    p: &Path<N>,
    goal: Milestone,
    row: &Row<'_>,
    busy: &str,
) -> Result<Value, String> {
    let nodes = goal
        .studies()
        .iter()
        .map(|node| {
            let st = node.status(s);
            json!({"id":node.id(),"selected":st.selected,"ready":st.ready,"funded":st.funded,
        "gold":st.cost.gold,"metal":st.cost.metal,"missing":money(st.missing)})
        })
        .collect::<Vec<_>>();
    let parts=p.parts.map(|part|json!({
        "slot":slot(part),"item_id":item_id(part),"level":part.item.map(|item|item.level()),
        "needed":part.needs_sharpening(),"equipped":part.equipped,"guaranteed_win":part.guaranteed_win
    }));
    let milestones = Milestone::ALL
        .into_iter()
        .filter(|m| m.branch() == goal.branch() && m.level() <= goal.level())
        .map(|m| {
            json!({"id":m.id(),"level":m.level(),"uses":m.uses(),
            "missing_level":m.level().saturating_sub(p.progress.level),"missing_xp":p.progress.missing_xp(m),
            "missing_uses":m.uses().saturating_sub(p.progress.uses),
            "sweep_warning":sweep_warning(m,p.progress),
            "reached":p.progress.reached(m),"reason":p.progress.admission_reason(m).unwrap_or("")})
        })
        .collect::<Vec<_>>();
    let branch = row(Action::Branch(goal.branch()))?;
    let active = row(Action::Secondary(goal.secondary()))?;
    let (title, effect) = match goal.mode() {
        Some(mode) => (
            json!(super::specialties::labels(Some(mode)).1),
            json!(super::specialties::describe(
                Some(mode),
                sets.selection().branch
            )),
        ),
        None => (branch["title"].clone(), branch["effect"].clone()),
    };
    let next = next(s, sets, p, goal, row, &branch, &active)?;
    let change = if !p.progress.selected && !p.progress.in_reserve && p.progress.uses < goal.uses()
    {
        change_hint(sets, row, &active)?
    } else {
        String::new()
    };
    // Рубеж останавливает серию. Исследование или выбор ветви остаётся
    // отдельным действием, которое нужно перечитать в развитии этого героя.
    let status = if next["kind"] == "done" {
        "done"
    } else if !busy.is_empty() {
        "busy"
    } else if next["kind"] == "skill" && next["available"] == true {
        "ready"
    } else {
        "pending"
    };
    let return_step = json!({
        "hero_id":sets.owner().get().to_string(), "id":goal.id(),
        "reached":p.progress.reached(goal), "status":status, "kind":next["kind"],
        "action_id":next["id"], "title":next.get("title").unwrap_or(&title)
    });
    let resume = if status == "busy" {
        format!(
            "После возвращения героя откройте «Развитие» → «{}» и проверьте остаток.",
            title.as_str().unwrap_or_default()
        )
    } else {
        String::new()
    };
    Ok(json!({
        "hero_id":sets.owner().get().to_string(),"id":goal.id(),"title":title,"skill":active["id"],"skill_title":active["title"],
        "cover_selected":p.progress.cover,"skill_selected":p.progress.selected,"in_reserve":p.progress.in_reserve,
        "effect":effect,"level":p.progress.level,"uses":p.progress.uses,"cost":money(p.cost),"study_cost":money(p.study_cost),
        "gear_cost":money(p.gear_cost),"have":money(p.have),"missing":money(p.missing),
        "change_hint":change,"resume_hint":resume,"return_step":return_step,
        "nodes":nodes,"parts":parts.as_slice(),"milestones":milestones,"busy_reason":busy,"next":next,
        "branch":{"id":branch["id"],"selected":branch["selected"],"reason":branch["reason"],"requires":Research::GuildDrill.id()}
    }))
}

/// Во дворе нужна только ветвь действующего приёма. Ни ключ действия,
/// ни начисления предыдущей попытки сюда не переносятся.
pub(crate) fn practice(s: &State, hero: HeroId, busy: &str) -> Option<Value> {
    let sets = s.loadouts.iter().find(|pair| pair.owner() == hero)?;
    let skill = sets.selection().secondary?;
    let goal = Milestone::ALL
        .into_iter()
        .find(|m| m.mode().is_none() && m.secondary() == skill)?;
    let path = Path::branch(s, hero, goal).ok()?;
    let row = crate::session::Session::path_rows(s, hero, Vec::new());
    let p = render(s, sets, &path, goal, &row, busy).ok()?;
    let mark = p["milestones"]
        .as_array()?
        .iter()
        .find(|m| m["id"] == goal.id())?;
    let reason = if busy.is_empty() {
        p["next"]["reason"].as_str()?
    } else {
        busy
    };
    let mut result = json!({
        "hero_id":p["hero_id"],"return_step":p["return_step"],"reason":reason,
        "skill_title":p["skill_title"],"effect":p["effect"],
        "uses":path.progress.uses.to_string(),"required_uses":mark["uses"],
        "missing_level":mark["missing_level"],"missing_xp":mark["missing_xp"],
        "missing_uses":mark["missing_uses"]
    });
    if let Some(cost) = p["next"].get("cost") {
        result["cost"] = cost.clone();
    }
    Some(result)
}

pub fn view(s: &State, hero: HeroId) -> Result<Value, String> {
    let sets = s
        .loadouts
        .iter()
        .find(|set| set.owner() == hero)
        .ok_or("Нет наборов героя.")?;
    let busy = s
        .locks()?
        .guard(&s.inventory, Some(hero), &[])
        .err()
        .unwrap_or("");
    let rally = Path::read(s, hero)?;
    let relay = Path::specialization(s, hero, Milestone::Relay)?;
    let keep = rally
        .parts
        .iter()
        .chain(&relay.parts)
        .filter_map(|p| p.item.map(|x| x.id()))
        .collect();
    let row = crate::session::Session::path_rows(s, hero, keep);
    let mut root = render(s, sets, &rally, Milestone::Rally, &row, busy)?;
    let mut alternatives = vec![render(s, sets, &relay, Milestone::Relay, &row, busy)?];
    for goal in [
        Milestone::Medic,
        Milestone::Assault,
        Milestone::Defense,
        Milestone::Warden,
        Milestone::Breaker,
    ] {
        alternatives.push(render(
            s,
            sets,
            &Path::branch(s, hero, goal)?,
            goal,
            &row,
            busy,
        )?);
    }
    root["alternatives"] = Value::Array(alternatives);
    Ok(root)
}

#[cfg(test)]
mod tests {
    use super::*;
    use guild_systems::{
        campaign::FOUNDER,
        drops, loadouts,
        skills::{Mode, Plan, Selection},
        treasury::Treasury,
    };
    fn state() -> State {
        State::new(std::num::NonZeroU128::MIN, "test", "Г", "А").unwrap()
    }
    fn read(s: &State) -> Value {
        view(s, FOUNDER).unwrap()
    }

    #[test]
    fn вклад_серии_не_должен_терять_остаток_зачётов_на_пределе_опыта() {
        let mut s = state();
        s.skills.training = true;
        s.skills.schools.nodes[0] = true;
        s.skills.schools.uses_by_hero.insert(FOUNDER, [23, 0]);
        s.loadouts[0].set_selection(Selection::from_ids([3, 0, 0]).unwrap());
        for (xp, levels) in [(375, 3), (u64::MAX, 0)] {
            s.progress = guild_systems::growth::PersonalProgress::restore(xp, None).unwrap();
            let path = read(&s);
            let mark = path["milestones"]
                .as_array()
                .unwrap()
                .iter()
                .find(|m| m["id"] == "rally")
                .unwrap();
            assert_eq!(path["hero_id"], "1");
            assert_eq!(path["uses"], 23);
            assert_eq!(mark["uses"], 24);
            assert_eq!(mark["missing_level"], levels);
            assert_eq!(mark["missing_uses"], 1);
            assert_eq!(mark["reached"], false);
        }
    }

    #[test]
    fn строка_отчёта_должна_пересчитывать_остаток_без_списания() {
        let mut s = state();
        s.treasury = Treasury::from_validated(Amount { gold: 5, metal: 2 }, 1);
        let p = read(&s);
        assert_eq!(p["next"]["id"], "training");
        assert_eq!(
            p["missing"],
            money(Amount {
                gold: 210,
                metal: 27
            })
        );
        let training = Plan::new(&s, &s.skills, FOUNDER, Action::Training).unwrap();
        training.apply(&mut s).unwrap();
        let before = s.clone();
        let p = read(&s);
        assert_eq!(p["next"]["id"], "watch");
        assert_eq!(p["cost"], p["missing"]);
        assert_eq!(
            p["cost"],
            money(Amount {
                gold: 210,
                metal: 27
            })
        );
        assert_eq!(p, read(&s));
        assert_eq!(s, before);
    }
    #[test]
    fn другая_школа_не_должна_заменять_исследование_стража() {
        let mut s = state();
        s.skills.training = true;
        s.skills.guild_drill = true;
        s.skills.schools.nodes = [true, true];
        s.skills.studies = [false, true, true];
        let p = read(&s);
        assert_eq!(p["study_cost"], money(Amount { gold: 36, metal: 4 }));
        assert_eq!(p["next"]["id"], "cover");
        s.loadouts[0].set_selection(Selection::from_ids([3, 0, 0]).unwrap());
        assert_eq!(read(&s)["next"]["id"], "rescue_study");
    }
    #[test]
    fn специализация_должна_открыться_без_обязательной_ветви() {
        let mut s = state();
        s.skills.training = true;
        s.skills.guild_drill = true;
        s.skills.schools.nodes = [true, false];
        s.skills.studies = [true, false, true];
        s.loadouts[0].set_selection(Selection::from_ids([3, 0, 0]).unwrap());
        s.progress.gain_experience(600).unwrap();
        s.skills.schools.uses_by_hero.insert(FOUNDER, [24, 0]);
        assert_eq!(read(&s)["next"]["kind"], "find");
        for n in [3, 5] {
            let issued = s
                .inventory
                .issue(drops::for_win(std::num::NonZeroU64::new(n).unwrap()))
                .unwrap();
            assert_eq!(read(&s)["next"]["item_id"], issued.id.get().to_string());
            assert_eq!(read(&s)["next"]["kind"], "sharpen");
            s.inventory.sharpen(issued.id).unwrap();
            assert_eq!(read(&s)["next"]["kind"], "equip");
            s.inventory.equip(FOUNDER, issued.id).unwrap();
        }
        let p = read(&s);
        assert_eq!(p["cost"], money(Amount::default()));
        assert_eq!(p["next"]["kind"], "save");
        loadouts::Plan::new(&s, FOUNDER, Preset::Second, Some("Группа"))
            .unwrap()
            .apply(&mut s)
            .unwrap();
        assert_eq!(read(&s)["next"]["kind"], "specialize");
        Plan::new(
            &s,
            &s.skills,
            FOUNDER,
            Action::Specialize(Preset::Second, Some(Mode::Rally)),
        )
        .unwrap()
        .apply(&mut s)
        .unwrap();
        assert_eq!(read(&s)["next"]["kind"], "apply");
        loadouts::Plan::new(&s, FOUNDER, Preset::Second, None)
            .unwrap()
            .apply(&mut s)
            .unwrap();
        let p = read(&s);
        assert_eq!(p["next"]["kind"], "done");
        assert_eq!(p["branch"]["selected"], false);
    }

    pub(super) fn alternative(s: &State, id: &str) -> Value {
        read(s)["alternatives"]
            .as_array()
            .unwrap()
            .iter()
            .find(|row| row["id"] == id)
            .unwrap()
            .clone()
    }

    #[test]
    fn путь_лекаря_должен_вести_к_недостающему_металлу_и_личному_зачёту() {
        let mut s = state();
        s.skills.training = true;
        s.skills.support.infirmary = true;
        s.progress.gain_experience(400).unwrap();
        s.treasury = Treasury::from_validated(Amount { gold: 60, metal: 5 }, 5);
        s.skills.support.by_hero.insert(
            FOUNDER,
            guild_systems::skills::Healing::from_counts([33, 0, 11, 11]),
        );
        assert_eq!(alternative(&s, "medic")["next"]["id"], "mend");
        s.loadouts[0].set_selection(Selection::from_ids([5, 0, 0]).unwrap());
        let before = s.clone();
        let p = alternative(&s, "medic");
        assert_eq!(p["parts"], json!([]));
        assert_eq!(p["missing"], json!({"gold":0,"metal":1}));
        assert_eq!(p["next"]["id"], "guild_drill");
        assert_eq!(p["next"]["source"]["kind"], "route");
        assert_eq!(p["milestones"][0]["missing_uses"], 1);
        assert_eq!(s, before);
        s.skills.guild_drill = true;
        assert_eq!(alternative(&s, "medic")["next"]["kind"], "train");
        s.skills.support.by_hero.insert(
            FOUNDER,
            guild_systems::skills::Healing::from_counts([36, 0, 12, 12]),
        );
        assert_eq!(alternative(&s, "medic")["next"]["id"], "medic");
        Plan::new(
            &s,
            &s.skills,
            FOUNDER,
            Action::Branch(guild_systems::skills::Branch::Medic),
        )
        .unwrap()
        .apply(&mut s)
        .unwrap();
        assert_eq!(alternative(&s, "medic")["next"]["kind"], "done");
    }

    #[test]
    fn эстафета_должна_сохранить_свой_комплект_и_прежний_путь() {
        let mut s = state();
        s.skills.training = true;
        s.skills.guild_drill = true;
        s.skills.schools.nodes = [true, true];
        s.skills.studies = [true, true, true];
        s.loadouts[0].set_selection(Selection::from_ids([4, 0, 0]).unwrap());
        s.progress.gain_experience(600).unwrap();
        s.skills.schools.uses_by_hero.insert(FOUNDER, [1, 24]);
        let root = read(&s);
        assert_eq!(root["id"], "rally");
        assert_eq!(root["uses"], 1);
        assert_eq!(root["milestones"].as_array().unwrap().len(), 2);
        let relay = alternative(&s, "relay");
        assert_eq!(relay["uses"], 24);
        assert_eq!(relay["parts"][0]["slot"], "blade");
        assert_eq!(relay["parts"][1]["slot"], "gloves");
        assert_eq!(relay["next"]["kind"], "sharpen");
        assert_eq!(relay["next"]["source"]["route_id"], 0);
        assert_eq!(relay["cost"], json!({"gold":6,"metal":4}));
        assert_eq!(alternative(&s, "breaker")["cost"], money(Amount::default()));
    }

    #[test]
    fn базовые_ветви_должны_различать_зачёты_без_заточки() {
        let mut s = state();
        s.skills.training = true;
        s.skills.guild_drill = true;
        s.loadouts[0].set_selection(Selection::from_ids([1, 0, 0]).unwrap());
        s.loadouts[0].restore_reserves([2, 0, 0]).unwrap();
        s.progress.gain_experience(400).unwrap();
        s.skills.heroes.entry(FOUNDER).or_default().mastery = [0, 0, 12, 11];
        let attack = alternative(&s, "assault");
        let defense = alternative(&s, "defense");
        assert_eq!(attack["next"]["id"], "assault");
        assert_eq!(defense["next"]["kind"], "train");
        assert_eq!(defense["in_reserve"], true);
        assert_eq!(defense["cost"], money(Amount::default()));
    }

    #[test]
    fn занятость_не_должна_изменить_остаток_или_разрешить_смену() {
        let mut s = state();
        s.skills.training = true;
        s.skills.guild_drill = true;
        s.progress.gain_experience(400).unwrap();
        s.skills.heroes.entry(FOUNDER).or_default().mastery = [0, 0, 12, 0];
        s.loadouts[0].set_selection(Selection::from_ids([1, 0, 0]).unwrap());
        let before = alternative(&s, "assault");
        s.active = Some(guild_systems::campaign::Checkpoint {
            attempt: 6,
            encounter: 1,
            completed_steps: 0,
        });
        let busy = alternative(&s, "assault");
        assert_eq!(before["cost"], busy["cost"]);
        assert_eq!(before["next"]["reason"], "");
        assert_ne!(busy["busy_reason"], "");
        assert_eq!(busy["next"]["reason"], busy["busy_reason"]);
    }

    #[test]
    fn источник_металла_не_должен_предложить_саму_часть_эстафеты() {
        let mut s = state();
        s.skills.training = true;
        s.skills.schools.nodes[1] = true;
        s.loadouts[0].set_selection(Selection::from_ids([4, 0, 0]).unwrap());
        s.treasury = Treasury::from_validated(Amount { gold: 60, metal: 5 }, 5);
        let spec = guild_systems::inventory::ItemSpec {
            def: guild_systems::inventory::ItemDef::Gloves,
            base: 3,
            quality: guild_systems::inventory::Quality::Green,
            property: None,
        };
        let first = s.inventory.issue(spec).unwrap();
        let p = alternative(&s, "relay");
        assert_eq!(p["parts"][1]["item_id"], first.id.get().to_string());
        assert_eq!(p["next"]["source"]["kind"], "route");
        let spare = s.inventory.issue(spec).unwrap();
        let p = alternative(&s, "relay");
        assert_eq!(p["next"]["source"]["kind"], "salvage");
        assert_eq!(p["next"]["source"]["item_id"], spare.id.get().to_string());
    }
}

#[cfg(test)]
mod warning_tests {
    use super::*;
    use guild_systems::{
        campaign::{Command, FOUNDER},
        drops::{self, atlas_data},
        roster::company::Change,
        skills::{Branch, Secondary, Selection},
    };

    fn team() -> State {
        let mut s = State::new(std::num::NonZeroU128::MIN, "test", "Г", "А").unwrap();
        for n in 2..=3 {
            s = s
                .apply(
                    s.revision,
                    Command::Company(Change::Join(HeroId::new(n).unwrap())),
                )
                .unwrap()
                .unwrap();
        }
        s.skills.training = true;
        for n in 1..=3 {
            let item = s
                .inventory
                .issue(drops::for_win(std::num::NonZeroU64::MIN))
                .unwrap();
            s.inventory.equip(HeroId::new(n).unwrap(), item.id).unwrap();
        }
        s.loadouts[0].set_selection(Selection::from_ids([1, 0, 0]).unwrap());
        // Две пары и одиночка. Три удара по 16 снимают одну цель в каждой паре.
        for r in [0, 1] {
            s.trails
                .history
                .wins
                .insert(atlas_data::latest(r, 0).unwrap(), 1);
        }
        s.skills.heroes.entry(FOUNDER).or_default().mastery[2] = 11;
        s
    }

    fn route(s: &State, ids: &[u64]) -> (Formation, Vec<Opening>) {
        let mut slots = [None; 5];
        for (slot, n) in slots.iter_mut().zip(ids) {
            *slot = HeroId::new(*n);
        }
        let roster = s.roster().unwrap();
        let (formation, _) = s
            .locks()
            .unwrap()
            .prepare(&roster, &s.inventory, slots)
            .unwrap();
        let offer = super::super::targets::offer(s, "m", atlas_data::get(7, 0).unwrap()).unwrap();
        let scenario =
            super::super::comparison::manual_scenario(offer.select(&offer.key).unwrap()).unwrap();
        let members = super::super::guild_members(s, &formation).unwrap();
        let rows = scenario.formation_opening(&members, &formation).unwrap();
        (formation, rows)
    }

    #[test]
    fn тройка_должна_предупредить_только_героя_с_остатком() {
        let mut s = team();
        let (f, rows) = route(&s, &[2, 1, 3]);
        let result = warnings(&s, &f, &rows);
        assert_eq!(result.len(), 1);
        assert_eq!(result[0]["hero_id"], FOUNDER.get().to_string());
        assert_eq!(result[0]["missing_uses"], 1);
        assert_eq!(
            result[0]["warning"],
            super::tests::alternative(&s, "assault")["milestones"][0]["sweep_warning"]
        );
        s.skills.heroes.get_mut(&FOUNDER).unwrap().mastery[2] = 12;
        assert!(warnings(&s, &f, &rows).is_empty());
    }

    #[test]
    fn пара_не_должна_получить_предупреждение_тройки() {
        let s = team();
        let (f, rows) = route(&s, &[1, 2]);
        assert!(warnings(&s, &f, &rows).is_empty());
    }

    #[test]
    fn неполный_прогноз_не_должен_исключать_зачёт() {
        let s = team();
        let (f, rows) = route(&s, &[1, 2, 3]);
        assert!(warnings(&s, &f, &rows[..2]).is_empty());
    }

    #[test]
    fn отсутствующий_герой_не_должен_получить_предупреждение() {
        use guild_systems::inventory::{ItemDef, ItemSpec, Quality};
        let mut s = team();
        for n in [2, 3] {
            let gloves = s
                .inventory
                .issue(ItemSpec {
                    def: ItemDef::Gloves,
                    base: 4,
                    quality: Quality::Blue,
                    property: None,
                })
                .unwrap();
            s.inventory
                .equip(HeroId::new(n).unwrap(), gloves.id)
                .unwrap();
        }
        let (f, rows) = route(&s, &[2, 3]);
        assert!(Opening::sweep_excluded_on_route(&rows));
        assert!(warnings(&s, &f, &rows).is_empty());
    }

    #[test]
    fn прикрытие_должно_предупредить_только_по_недостигнутому_рубежу() {
        let mut s = team();
        s.skills.schools.nodes[0] = true;
        s.loadouts[0].set_selection(Selection::from_ids([3, 0, 0]).unwrap());
        s.skills.schools.uses_by_hero.insert(FOUNDER, [12, 0]);
        let (f, rows) = route(&s, &[2, 1, 3]);
        let result = warnings(&s, &f, &rows);
        assert_eq!(result.len(), 1);
        assert_eq!(result[0]["id"], "rally");
        assert_eq!(result[0]["skill"], "cover");
        assert_eq!(result[0]["slot"], "secondary");
        assert_eq!(result[0]["exclusion"], "single_target");
        assert_eq!(result[0]["missing_uses"], 12);
    }

    #[test]
    fn резервный_заслон_должен_учитывать_свои_зачёты_и_свой_слот() {
        let mut s = team();
        s.progress.gain_experience(400).unwrap();
        s.loadouts[0].restore_reserves([2, 0, 0]).unwrap();
        s.skills.heroes.get_mut(&FOUNDER).unwrap().mastery = [0, 0, 12, 10];
        let (f, mut rows) = route(&s, &[1, 2, 3]);
        assert!(warnings(&s, &f, &rows).is_empty());
        // Синтетический полный прогноз без живых целей.
        for r in &mut rows {
            r.targets = 0;
            r.sweep_excluded = Some("volley_end");
            r.remaining = [None; 5];
            r.shield = 0;
        }
        let result = warnings(&s, &f, &rows);
        assert_eq!(result.len(), 1);
        assert_eq!(result[0]["id"], "defense");
        assert_eq!(result[0]["skill"], "brace_hit");
        assert_eq!(result[0]["slot"], "reserve");
        assert_eq!(result[0]["exclusion"], "volley_end");
        assert_eq!(result[0]["missing_uses"], 2);
    }

    #[test]
    fn резерв_и_замена_должны_учитывать_текущий_выбор_при_занятости() {
        let mut s = team();
        s.progress.gain_experience(400).unwrap();
        s.skills.guild_drill = true;
        s.skills.support.infirmary = true;
        s.skills.heroes.get_mut(&FOUNDER).unwrap().mastery[3] = 12;
        s.loadouts[0].set_selection(Selection {
            belt: None,
            secondary: Some(Secondary::BraceHit),
            branch: Some(Branch::Defense),
            passive: None,
        });
        s.loadouts[0].restore_reserves([1, 0, 0]).unwrap();
        s.loadouts[0]
            .restore_reactions([Branch::Defense as u8 + 1, 0, 0])
            .unwrap();
        let (f, rows) = route(&s, &[1, 2, 3]);
        assert!(
            warnings(&s, &f, &rows)[0]["warning"]
                .as_str()
                .unwrap()
                .contains("резерве")
        );
        let assault = super::tests::alternative(&s, "assault");
        assert_eq!(assault["change_hint"], "");
        s.active = Some(guild_systems::campaign::Checkpoint {
            attempt: 6,
            encounter: 1,
            completed_steps: 0,
        });
        let p = super::tests::alternative(&s, "medic");
        let text = p["change_hint"].as_str().unwrap();
        for name in ["Защитный удар", "Лечение", "Размах", "Оборона"]
        {
            assert!(text.contains(name), "{text}");
        }
        assert_eq!(p["next"]["id"], "mend");
        assert_ne!(p["resume_hint"], "");
        assert_ne!(p["busy_reason"], "");
        s.active = None;
        let free = super::tests::alternative(&s, "medic");
        assert_eq!(free["resume_hint"], "");
        assert_eq!(free["next"]["id"], "mend");
    }
}

#[cfg(test)]
#[path = "milestones/return_tests.rs"]
mod return_tests;
