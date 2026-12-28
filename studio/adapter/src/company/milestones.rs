//! Один актуальный расчёт для развития, карты и строки героя в отчёте.
//! Ссылки открывают обычную страницу, ключей оплаты и смены снаряжения нет.
use guild_systems::{
    campaign::State,
    ids::HeroId,
    inventory::Slot,
    loadouts::{Loadouts, Preset},
    skills::{
        Action, Mode,
        focus::Research,
        milestones::{Milestone, Part, Path},
    },
    treasury::Amount,
};
use serde_json::{Value, json};

fn money(a: Amount) -> Value {
    json!({"gold":a.gold,"metal":a.metal})
}
fn slot(p: Part) -> &'static str {
    match p.slot {
        Slot::Chest => "chest",
        Slot::Boots => "boots",
        Slot::Blade => "blade",
        Slot::Gloves => "gloves",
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
        next["source"] = json!({"kind":"route","route_id":o.grant.route,"difficulty":o.grant.difficulty,"percent":percent,"text":text});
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
            "missing_level":m.level().saturating_sub(p.progress.level),
            "missing_uses":m.uses().saturating_sub(p.progress.uses),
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
    Ok(json!({
        "hero_id":sets.owner().get().to_string(),"id":goal.id(),"title":title,"skill":active["id"],"skill_title":active["title"],
        "cover_selected":p.progress.cover,"skill_selected":p.progress.selected,"in_reserve":p.progress.in_reserve,
        "effect":effect,"level":p.progress.level,"uses":p.progress.uses,"cost":money(p.cost),"study_cost":money(p.study_cost),
        "gear_cost":money(p.gear_cost),"have":money(p.have),"missing":money(p.missing),
        "nodes":nodes,"parts":parts.as_slice(),"milestones":milestones,"busy_reason":busy,"next":next,
        "branch":{"id":branch["id"],"selected":branch["selected"],"reason":branch["reason"],"requires":Research::GuildDrill.id()}
    }))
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
        skills::{Plan, Selection},
        treasury::Treasury,
    };
    fn state() -> State {
        State::new(std::num::NonZeroU128::MIN, "test", "Г", "А").unwrap()
    }
    fn read(s: &State) -> Value {
        view(s, FOUNDER).unwrap()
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

    fn alternative(s: &State, id: &str) -> Value {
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
