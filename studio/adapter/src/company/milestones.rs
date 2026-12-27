//! Один актуальный расчёт для развития, карты и строки героя в отчёте.
//! Ссылки открывают обычную страницу, ключей оплаты и смены снаряжения нет.
use guild_systems::{
    campaign::State,
    ids::HeroId,
    inventory::Slot,
    loadouts::{Loadouts, Preset},
    skills::{
        Action, Branch, Mode, Plan, Secondary,
        focus::Research,
        milestones::{Milestone, Part, Path, STUDIES},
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

fn next(s: &State, sets: &Loadouts, p: &Path) -> Result<Value, String> {
    let hero = sets.owner();
    let skill = |id: &str, action| -> Result<Value, String> {
        let plan = Plan::new(s, &s.skills, hero, action)?;
        Ok(step("skill", id, plan.reason().unwrap_or("")))
    };
    for node in STUDIES {
        if !node.selected(&s.skills) {
            return skill(node.id(), node.action());
        }
        // После открытия школы можно набирать владение параллельно с накоплением.
        if node == Research::Watch && !p.progress.cover && p.progress.uses < Milestone::Rally.uses()
        {
            return skill("cover", Action::Secondary(Secondary::Cover));
        }
    }
    if !p.progress.reached(Milestone::Rally) {
        let m = if p.progress.reached(Milestone::Warden) {
            Milestone::Rally
        } else {
            Milestone::Warden
        };
        return Ok(step(
            "train",
            m.id(),
            if p.progress.uses < m.uses() {
                "Нужны полезные применения «Прикрытия»."
            } else {
                "Нужен опыт героя."
            },
        ));
    }
    if sets.effective(s)? == Some(Mode::Rally) {
        return Ok(step("done", "rally", ""));
    }
    // При готовом наборе не предлагаем заново надевать или затачивать вещи.
    for configured in [true, false] {
        for preset in [Preset::First, Preset::Second] {
            if (sets.mode(preset) == Some(Mode::Rally)) != configured
                || sets
                    .allowed(
                        &s.skills,
                        p.progress.level,
                        &s.inventory,
                        preset,
                        Mode::Rally,
                    )
                    .is_err()
            {
                continue;
            }
            let mut row = step(if configured { "apply" } else { "specialize" }, "rally", "");
            row["preset"] = json!(preset as usize);
            return Ok(row);
        }
    }
    if !p.progress.cover {
        return skill("cover", Action::Secondary(Secondary::Cover));
    }
    for part in p.parts {
        let Some(item) = part.item else {
            return Ok(step("find", slot(part), "Нужна вещь этого типа."));
        };
        if part.needs_sharpening() || !part.equipped {
            let mut row = if part.needs_sharpening() {
                let price = guild_systems::forge::first_pair_cost();
                step(
                    "sharpen",
                    slot(part),
                    if p.have.gold < price.gold / 2 || p.have.metal < price.metal / 2 {
                        "Для обычной заточки не хватает ресурсов."
                    } else {
                        ""
                    },
                )
            } else {
                step("equip", slot(part), "")
            };
            row["item_id"] = json!(item.id().get().to_string());
            return Ok(row);
        }
    }
    Ok(step(
        "save",
        "rally",
        "Сохраните состав с «Прикрытием» в набор.",
    ))
}

pub fn view(s: &State, hero: HeroId) -> Result<Value, String> {
    let p = Path::read(s, hero)?;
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
    let nodes = STUDIES.map(|node| {
        let st = node.status(s);
        json!({"id":node.id(),"selected":st.selected,"ready":st.ready,"funded":st.funded,
 "gold":st.cost.gold,"metal":st.cost.metal,"missing":money(st.missing)})
    });
    let parts=p.parts.map(|part|json!({
 "slot":slot(part),"item_id":item_id(part),"level":part.item.map(|i|i.level()),
 "needed":part.needs_sharpening(),"equipped":part.equipped,"guaranteed_win":part.guaranteed_win
 }));
    let mut milestones = Vec::new();
    for m in Milestone::ALL {
        let reached = p.progress.reached(m);
        let reason = if !p.progress.cover && p.progress.uses < m.uses() {
            "Выберите «Прикрытие» для личного зачёта."
        } else if reached {
            "Личный рубеж уже достигнут."
        } else {
            ""
        };
        milestones.push(json!({"id":m.id(),"level":m.level(),"uses":m.uses(),
 "missing_level":m.level().saturating_sub(p.progress.level),"missing_uses":m.uses().saturating_sub(p.progress.uses),
 "reached":reached,"reason":reason}));
    }
    let branch = Plan::new(s, &s.skills, hero, Action::Branch(Branch::Warden))?;
    Ok(
        json!({"hero_id":hero.get().to_string(),"id":"rally","skill":"cover","cover_selected":p.progress.cover,
 "effect":super::specialties::describe(Some(Mode::Rally),sets.selection().branch),
 "level":p.progress.level,"uses":p.progress.uses,"cost":money(p.cost),"study_cost":money(p.study_cost),
 "gear_cost":money(p.gear_cost),"have":money(p.have),"missing":money(p.missing),
 "nodes":nodes,"parts":parts,"milestones":milestones,"busy_reason":busy,"next":next(s,sets,&p)?,
 "branch":{"id":"warden","selected":branch.selected(),"reason":branch.reason().unwrap_or(""),"requires":Research::GuildDrill.id()}}),
    )
}

#[cfg(test)]
mod tests {
    use super::*;
    use guild_systems::{
        campaign::FOUNDER, drops, loadouts, skills::Selection, treasury::Treasury,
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
}
