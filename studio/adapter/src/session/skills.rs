//! Условия и цены повторно проверяются в кампании. Клиент возвращает только ключ.
use super::{Page, STALE, Session};
use crate::{
    company::{options, pairs, specialties},
    progress::{TRAINING_EFFECT, TRAINING_REQUIRED, TRAINING_TITLE},
};
use guild_systems::{
    campaign::{Command, State},
    ids::HeroId,
    loadouts::skills::{Action, Branch, Passive, Plan, Secondary, Selection, Study},
    skills::focus::Research,
    stats::stats,
};
use serde_json::{Value, json};

#[cfg(test)]
mod battle_flight;
mod battle_set;
mod follow_up;
mod schools;
mod tree;
pub(super) use tree::gold_wins;

pub(super) fn research_title(node: Research) -> &'static str {
    ACTIONS
        .iter()
        .find(|r| r.2 == node.action())
        .map_or(node.id(), |r| r.1)
}

pub(super) fn can_focus(state: &State, id: &str) -> bool {
    Research::parse(id)
        .is_some_and(|node| !node.selected(&state.skills) && unavailable(node.action()).is_none())
}

pub(super) fn focus(state: &State, hero: HeroId, id: &str, prefix: &str) -> Result<Value, String> {
    tree::focus(state, hero, id, prefix)
}

/// Для двора, развития и отчёта без закреплённой цели. Просмотр без ключа оплаты.
pub(super) fn suggested(s: &State, hero: HeroId) -> Result<Value, String> {
    let selection = s
        .loadouts
        .iter()
        .find(|pair| pair.owner() == hero)
        .ok_or(STALE)?
        .selection();
    let preferred = match selection.secondary {
        Some(Secondary::Cover) => Research::Rescue,
        Some(Secondary::Sunder) => Research::Finish,
        Some(_) => Research::GuildDrill,
        None => Research::Training,
    };
    let next = Research::ALL
        .into_iter()
        .filter(|node| node.status(s).funded && unavailable(node.action()).is_none())
        .min_by_key(|&node| node != preferred);
    if let Some(node) = next {
        let row = focus(s, hero, node.id(), "")?;
        if row["available"] == true {
            return Ok(row);
        }
    }
    Ok(Value::Null)
}

const ACTIONS: [(&str, &str, Action); 29] = [
    ("training", TRAINING_TITLE, Action::Training),
    ("guild_drill", "Учения гильдии", Action::GuildDrill),
    ("watch", "Школа Стража", Action::Watch),
    ("breach", "Школа Пробойника", Action::Breach),
    ("infirmary", "Лазарет", Action::Infirmary),
    (
        "rescue_study",
        "Исследование Стража",
        Action::Study(Study::Rescue),
    ),
    (
        "finish_study",
        "Исследование Пробойника",
        Action::Study(Study::Finish),
    ),
    (
        "joint_study",
        "Совместное исследование",
        Action::Study(Study::Joint),
    ),
    ("pair_study", "Связки", Action::PairStudy),
    ("reaction_none", "Без реакции", Action::Reaction(None)),
    (
        "reaction_assault",
        "Натиск",
        Action::Reaction(Some(Branch::Assault)),
    ),
    (
        "reaction_defense",
        "Оборона",
        Action::Reaction(Some(Branch::Defense)),
    ),
    ("reserve_none", "Без резерва", Action::Reserve(None)),
    (
        "reserve_sweep",
        "Размах",
        Action::Reserve(Some(Secondary::Sweep)),
    ),
    (
        "reserve_brace_hit",
        "Защитный удар",
        Action::Reserve(Some(Secondary::BraceHit)),
    ),
    ("sweep", "Размах", Action::Secondary(Secondary::Sweep)),
    (
        "brace_hit",
        "Защитный удар",
        Action::Secondary(Secondary::BraceHit),
    ),
    ("cover", "Прикрытие", Action::Secondary(Secondary::Cover)),
    ("sunder", "Пробой", Action::Secondary(Secondary::Sunder)),
    ("mend", "Лечение", Action::Secondary(Secondary::Mend)),
    ("momentum", "Напор", Action::Passive(Passive::Momentum)),
    ("vigor", "Стойкость", Action::Passive(Passive::Vigor)),
    (
        "formation_guard",
        "Защита строя",
        Action::Passive(Passive::FormationGuard),
    ),
    ("focus", "Сосредоточение", Action::Passive(Passive::Focus)),
    ("assault", "Натиск", Action::Branch(Branch::Assault)),
    ("defense", "Оборона", Action::Branch(Branch::Defense)),
    ("warden", "Страж", Action::Branch(Branch::Warden)),
    ("breaker", "Пробойник", Action::Branch(Branch::Breaker)),
    ("medic", "Медик", Action::Branch(Branch::Medic)),
];

fn unavailable(action: Action) -> Option<&'static str> {
    match action {
        Action::Reaction(_) if !options::REACTIONS_ENABLED => Some("Реакция пока недоступна."),
        Action::Reserve(_) if !options::RESERVES_ENABLED => Some("Резерв пока недоступен."),
        Action::PairStudy if !pairs::ENABLED => Some("Сохранение связок пока недоступно."),
        Action::Study(_) if !specialties::ENABLED => Some(specialties::WAIT),
        Action::Infirmary | Action::Secondary(Secondary::Mend) | Action::Branch(Branch::Medic)
            if !crate::company::support::ENABLED =>
        {
            Some("Сохранение лазарета пока недоступно.")
        }
        _ => None,
    }
}

fn reason(plan: &Plan) -> Option<&'static str> {
    plan.reason().map(|message| match message {
        "Сначала откройте тренировку." => TRAINING_REQUIRED,
        other => other,
    })
}

struct Details {
    condition: String,
    effect: String,
    sweep_pair: Option<Value>,
}

fn details(
    state: &State,
    hero: HeroId,
    action: Action,
    after: Selection,
) -> Result<Details, String> {
    let progress = state.roster()?.hero(hero).map_err(|_| STALE)?.progress;
    let stats = stats(state.inventory.equipped(hero).ok_or(STALE)?, &progress)
        .with_guild(state.circle.bonuses(hero));
    let mastery = state.skills.record(hero).mastery;
    let [cover, sunder] = state.skills.schools.uses(hero);
    let watch = "Нужна школа Стража. Смена бесплатна.";
    let breach = "Нужна школа Пробойника. Смена бесплатна.";
    let sets = state
        .loadouts
        .iter()
        .find(|set| set.owner() == hero)
        .ok_or(STALE)?;
    let current = sets.selection();
    let mut sweep_pair = None;
    let (group, second) = after.sweep_damage(&stats);
    let block = if after.branch == Some(Branch::Defense) {
        "два следующих удара"
    } else {
        "следующий удар"
    };
    let training = "После открытия первых умений смена бесплатна.";
    let after_training = "После открытия первых умений. Один раз для гильдии.";
    let branch = |name: &str, count: u64| {
        format!(
            "Учения гильдии, уровень {}/5, владение «{name}» {}/12.",
            progress.level(),
            count
        )
    };
    let (condition,mut effect):(String,String)=match action {
        Action::Reaction(None) if sets.reaction() == Some(Branch::Defense) =>
            ("Бесплатно.".into(),"Оба заряда Защитного удара останутся герою. Ветвь сохранится.".into()),
        Action::Reaction(None)=>("Бесплатно.".into(),"Отключить реакцию без смены ветви.".into()),
        Action::Reaction(Some(Branch::Assault))=>(format!("{} Размах и ветвь «Натиск».",branch("Размах",mastery[2])),"Раз за зал Размах выбирает второй целью противника с наименьшим здоровьем. Не занимает пассивную ячейку.".into()),
        Action::Reaction(Some(Branch::Defense))=>(format!("{} Защитный удар и ветвь «Оборона».",branch("Защитный удар",mastery[3])),"Раз за зал один из двух зарядов может защитить союзника от обхода. В одиночку оба остаются герою.".into()),
        Action::Reaction(_)=>return Err(STALE.into()),
        Action::Reserve(None)=>("Бесплатно.".into(),"Оставить обычную атаку без замены.".into()),
        Action::Reserve(Some(Secondary::Sweep))=>(format!("Первые умения, уровень {}/2, основной приём — Защитный удар.",progress.level()),format!("Один раз за зал вместо обычной атаки по группе — {group} + {second}. Готовность основного приёма не меняется.")),
        Action::Reserve(Some(Secondary::BraceHit))=>(format!("Первые умения, уровень {}/2, основной приём — Размах.",progress.level()),format!("Один раз за зал вместо обычной атаки герой ударит и ослабит {block} на 2. Готовность основного приёма не меняется.")),
        Action::Reserve(_)=>return Err(STALE.into()),
        Action::Infirmary=>(after_training.into(),"Открывает лечение. Сохраните атаку для быстрых побед и поддержку для затяжного боя во втором наборе.".into()),
        Action::Secondary(Secondary::Mend)=>("Нужен лазарет. Смена бесплатна.".into(),format!("Вместо удара на {} по одиночной цели без щита восстанавливает до 5 здоровья. При потере от 3 выбирает наименьшую долю здоровья, в одиночку лечит себя. Стойкость даёт +5 здоровья, защита строя помогает в первом ряду.",after.single_damage(stats.basic(1,false)))),
        Action::Branch(Branch::Medic)=>(format!("Лазарет. {}",branch("Лечение",state.skills.support.healing(hero).mastery)),"Остаток тех же 5 единиц лечения переходит второму раненому. За 3 + 2 один зачёт.".into()),
        Action::Belt(_)|Action::Specialize(..)|Action::ChoosePair(..)=>return Err(STALE.into()),
        Action::PairStudy=>("После победы у воды или у мастерских.".into(),"В каждом наборе можно выбрать защиту или темп. Две первые заточки отдельно стоят 6 золота и 4 металла.".into()),
        Action::Study(node)=>crate::company::specialties::study(node),
        Action::Training => ("После первой полной победы. Оплата один раз для всей гильдии.".into(),TRAINING_EFFECT.into()),
        Action::GuildDrill => (after_training.into(),"Откроет ветви для всей гильдии. Урон не изменится. Герой выбирает ветвь отдельно и бесплатно при достаточном уровне и владении.".into()),
        Action::Watch => (after_training.into(),
            "Откроет «Прикрытие» и «Защиту строя». Для ветви Стража потребуются учения и личное владение.".into()),
        Action::Breach => (after_training.into(),
            "Откроет «Пробой» и «Сосредоточение». Для ветви Пробойника потребуются учения и личное владение.".into()),
        Action::Secondary(Secondary::Cover) => {
            let whom=if after.branch==Some(Branch::Warden) {"до двух живых участников строя"} else {"переднего живого союзника или себя"};
            (watch.into(),format!("Против пары без щитов — {group} по основной цели. Прикрывает {whom} до конца зала. Два попадания слабее на 2, прикрытия не складываются."))
        }
        Action::Secondary(Secondary::Sunder) => {
            let (shield,hp)=after.sunder_preview(stats.basic(1,true),12);
            let plain=after.single_damage(stats.basic(1,false));
            (breach.into(),format!("Против одной цели со щитом 12 снимет {shield} щита и {hp} здоровья. Без щита — {plain} здоровья."))
        }
        Action::Passive(Passive::FormationGuard) => (watch.into(),"Если по герою одновременно бьют двое или больше, каждый удар после блоков слабее ещё на 1, до нуля.".into()),
        Action::Passive(Passive::Focus) => (breach.into(),format!("Обычный урон против единственной цели +2. Без щита получится {}.",after.single_damage(stats.basic(1,false)))),
        Action::Branch(Branch::Warden) => (format!("Школа Стража. {}",branch("Прикрытие",cover)), "Прикрытие защитит ещё одного живого участника строя. Заменяет прежнюю ветвь.".into()),
        Action::Branch(Branch::Breaker) => (format!("Школа Пробойника. {}",branch("Пробой",sunder)), "Пробой снимет до 10 щита вместо 6. Остаток усиления не переходит в урон по здоровью. Заменяет прежнюю ветвь.".into()),
        Action::Secondary(Secondary::Sweep) => (training.into(),format!("Против пары без щитов — {group} и {second} урона.")),
        Action::Secondary(Secondary::BraceHit) => (training.into(),format!("Против пары без щитов — {group} урона одной цели. Ослабляет {block} на 2, до нуля.")),
        Action::Passive(Passive::Momentum) => (training.into(),format!("Против группы +1 к обычному урону до деления, без щитов получится {group}.")),
        Action::Passive(Passive::Vigor) => (training.into(),"Начальное здоровье +5.".into()),
        Action::Branch(Branch::Assault) => {
            let effect = if !current.has_secondary(Secondary::Sweep) {
                "Усиливает второе попадание Размаха. Ветвь сменится бесплатно. Основной приём останется прежним. Против одного врага Размах не срабатывает.".to_owned()
            } else if current.branch == Some(Branch::Assault) {
                format!("Размах уже усилен. По паре без щитов — {group} + {second}. Против одного врага не срабатывает.")
            } else {
                let (first, other) = current.sweep_damage(&stats);
                sweep_pair = Some(json!({"before":[first,other],"after":[group,second]}));
                format!("Размах по двум врагам без щитов · {first} + {other} → {group} + {second}, если хватает здоровья. Против одного не срабатывает. Смена ветви бесплатна.")
            };
            (branch("Размах",mastery[2]),effect)
        },
        Action::Branch(Branch::Defense) => (branch("Защитный удар",mastery[3]),"Защитный удар прикроет от двух следующих ударов вместо одного. Заменяет прежнюю ветвь.".into()),
    };
    if matches!(action, Action::Secondary(_) | Action::Passive(_)) {
        let before = current.slots();
        if let Some(i) = after
            .slots()
            .iter()
            .zip(before)
            .position(|(new, old)| *new != old)
        {
            let number = i + 1;
            if before[i] == 0 {
                effect.push_str(&format!(" Займёт место {number} в боевом наборе."));
            } else {
                let name = crate::company::skill_name(before[i]);
                effect.push_str(&format!(" В месте {number} заменит «{name}»."));
            }
        }
    }
    let changed = sets.selection().secondary != after.secondary;
    if sets
        .reserve()
        .is_some_and(|skill| changed || !after.fits_reserve(skill))
    {
        effect.push_str(" Текущий резерв снимется.");
    }
    if (changed || sets.selection().branch != after.branch) && sets.reaction().is_some() {
        effect.push_str(" Текущая реакция снимется.");
    }
    Ok(Details {
        condition,
        effect,
        sweep_pair,
    })
}

fn skill_offer(
    s: &State,
    hero: HeroId,
    plan: &Plan,
    id: &str,
    title: &str,
    key: &str,
) -> Result<Value, String> {
    let action = plan.action_for(hero)?;
    let effect = details(s, hero, action, plan.after())?.effect;
    let cost = plan.cost();
    let mut offer =
        json!({"key":key,"title":title,"effect":effect,"gold":cost.gold,"metal":cost.metal});
    if matches!(
        action,
        Action::Reaction(_) | Action::Secondary(Secondary::Cover | Secondary::Mend)
    ) {
        offer["id"] = id.into();
        offer["hero_id"] = hero.get().to_string().into();
    }
    Ok(offer)
}

impl Session {
    /// Тот же расчёт, что в древе, без ключа оплаты. Не предлагаем на металл
    /// части, которые только что подобрали для пути этого героя.
    pub(crate) fn path_rows(
        s: &State,
        hero: HeroId,
        keep: Vec<guild_systems::ids::ItemId>,
    ) -> impl Fn(Action) -> Result<Value, String> + '_ {
        let mut sources = tree::Sources::default();
        sources.keep = keep;
        move |action| {
            let entry = ACTIONS.iter().find(|row| row.2 == action).ok_or(STALE)?;
            sources.row(s, hero, "", *entry)
        }
    }

    pub(crate) fn path_materials(
        s: &State,
        missing: guild_systems::treasury::Amount,
    ) -> Option<Value> {
        tree::route_source(s, missing, false)
    }

    pub(super) fn add_skills(&self, view: &mut Value) -> Result<(), String> {
        self.add_outfits(view)?;
        let state = &self.state;
        let book = &state.skills;
        let sets = state
            .loadouts
            .iter()
            .find(|pair| pair.owner() == self.selected_hero)
            .ok_or(STALE)?;
        let current = sets.selection();
        self.add_battle_set(view, sets)?;
        let [basic, power, sweep, brace] = book
            .record(self.selected_hero)
            .mastery
            .map(|n| n.to_string());
        let sources = tree::Sources::default();
        let actions = ACTIONS
            .into_iter()
            .filter(|entry| options::REACTIONS_ENABLED || !matches!(entry.2, Action::Reaction(_)))
            .filter(|entry| options::RESERVES_ENABLED || !matches!(entry.2, Action::Reserve(_)))
            .filter(|entry| pairs::ENABLED || entry.2 != Action::PairStudy)
            .map(|entry| sources.row(state, self.selected_hero, &self.prefix, entry))
            .collect::<Result<Vec<_>, _>>()?;
        let suggestion = suggested(state, self.selected_hero)?;
        let selected = |action| {
            ACTIONS
                .iter()
                .find(|(_, _, a)| *a == action)
                .map_or("", |(id, _, _)| *id)
        };
        let [cover, sunder] = book.schools.uses(self.selected_hero).map(|n| n.to_string());
        let [watch, breach] = book.schools.nodes;
        view["path"] = crate::company::milestones::view(state, self.selected_hero)?;
        view["options_enabled"] = json!(options::RESERVES_ENABLED || options::REACTIONS_ENABLED);
        view["reserves_enabled"] = json!(options::RESERVES_ENABLED);
        view["reactions_enabled"] = json!(options::REACTIONS_ENABLED);
        view["pairs"] = pairs::view(state, self.selected_hero, &self.prefix)?;
        pairs::attach_search(state, self.selected_hero, view);
        view["skills"] = json!({"training":book.training,"guild_drill":book.guild_drill,
            "reserve":options::reserve_id(sets.reserve()),"reaction":options::reaction_id(sets.reaction()),
            "secondary":current.secondary.map(Action::Secondary).map(selected).unwrap_or(""),
            "passive":current.passive.map(Action::Passive).map(selected).unwrap_or(""),
            "branch":current.branch.map(Action::Branch).map(selected).unwrap_or(""),
            "watch":watch,"breach":breach,"rescue_study":book.studies[0],"finish_study":book.studies[1],"joint_study":book.studies[2],
            "infirmary":book.support.infirmary,"pair_study":book.pair_study,
            "mastery":{"mend":book.support.healing(self.selected_hero).mastery.to_string(),"cover":cover,"sunder":sunder,"basic":basic,"power_strike":power,"sweep":sweep,"brace_hit":brace},
            "suggested_id":suggestion.get("id"),"schools":schools::view(&actions),"actions":actions});
        Ok(())
    }

    fn forge_training(&self, token: &str) -> Result<Plan, String> {
        let id = self.gear_focus.ok_or(STALE)?;
        let (_, shown) = self
            .offers
            .iter()
            .find(|(issued, p)| issued == token && p.item().id() == id)
            .ok_or(STALE)?;
        crate::smith::training(&self.state, self.selected_hero, shown)
            .map(|(plan, _)| plan)
            .ok_or_else(|| STALE.into())
    }

    pub(super) fn skill_preview(&mut self, key: String) -> Result<Value, String> {
        if self.page == Page::Forge
            && let Some(token) = key.strip_suffix(":training")
        {
            self.skill_offer = None;
            let plan = self.forge_training(token)?;
            let id = self.gear_focus.ok_or(STALE)?;
            let mut reply = self.workshop(id, None)?;
            let token = reply["view"]["sharpen"]["token"].as_str().ok_or(STALE)?;
            let key = format!("{token}:confirm_training");
            reply["view"]["skill_offer"] =
                json!({"id":"training","title":TRAINING_TITLE,"key":key});
            self.skill_offer = Some((key, plan));
            return Ok(reply);
        }
        if matches!(self.page, Page::Progress | Page::Forge)
            && self.suffix(&key)?.starts_with("pair:")
        {
            self.skill_offer = None;
            let (plan, title, effect) =
                pairs::preview(&self.state, self.selected_hero, &self.prefix, &key)?;
            let mut reply = if self.page == Page::Forge {
                self.workshop(self.gear_focus.ok_or(STALE)?, None)?
            } else {
                self.development("")?
            };
            let key = format!("{}:pair_confirm", self.prefix);
            reply["view"]["skill_offer"] =
                json!({"key":key,"title":title,"effect":effect,"gold":0,"metal":0});
            self.skill_offer = Some((key, plan));
            return Ok(reply);
        }
        if self.page == Page::Forge {
            self.skill_offer = None;
            let (plan, title, effect) =
                specialties::preview(&self.state, self.selected_hero, &self.prefix, &key)?;
            let mut reply = self.workshop(self.gear_focus.ok_or(STALE)?, None)?;
            let key = format!("{}:specialize_confirm", self.prefix);
            reply["view"]["skill_offer"] =
                json!({"key":key,"title":title,"effect":effect,"gold":0,"metal":0});
            self.skill_offer = Some((key, plan));
            return Ok(reply);
        }
        if self.page != Page::Progress {
            return Err(STALE.into());
        }
        self.skill_offer = None;
        let id = self.suffix(&key)?.strip_prefix("skill:").ok_or(STALE)?;
        let (_, title, action) = ACTIONS
            .into_iter()
            .find(|(code, _, _)| *code == id)
            .ok_or(STALE)?;
        if let Some(reason) = unavailable(action) {
            return Err(reason.into());
        }
        let plan = Plan::new(&self.state, &self.state.skills, self.selected_hero, action)?;
        if let Some(reason) = reason(&plan) {
            return Err(reason.into());
        }
        let mut reply = self.development("")?;
        let key = format!("{}:skill_confirm", self.prefix);
        reply["view"]["skill_offer"] =
            skill_offer(&self.state, self.selected_hero, &plan, id, title, &key)?;
        self.skill_offer = Some((key, plan));
        Ok(reply)
    }

    pub(super) fn confirm_skill(&mut self, key: String) -> Result<Value, String> {
        if !matches!(self.page, Page::Progress | Page::Forge)
            || self
                .skill_offer
                .as_ref()
                .is_none_or(|(issued, _)| *issued != key)
        {
            return Err(STALE.into());
        }
        self.suffix(&key)?;
        let (_, plan) = self.skill_offer.take().ok_or(STALE)?;
        let action = plan.action_for(self.selected_hero)?;
        if self.page == Page::Forge {
            let id = self.gear_focus.ok_or(STALE)?;
            if action == Action::Training {
                let token = key.strip_suffix(":confirm_training").ok_or(STALE)?;
                if self.forge_training(token)? != plan {
                    return Err(STALE.into());
                }
            }
            self.commit(Command::Skill(Box::new(plan)))?;
            let mut reply = self.workshop(id, None)?;
            reply["view"]["message"] = if action == Action::Training {
                "Первые умения открыты для всей гильдии. Выберите их в «Развитии». Вещь не изменилась."
            } else {
                "Выбор сохранён для набора."
            }
            .into();
            return Ok(reply);
        }
        self.commit(Command::Skill(Box::new(plan)))?;
        let mut reply = self.development(if matches!(action, Action::ChoosePair(..)) {
            "Выбор сохранён. Примените набор для нового похода."
        } else if action == Action::Training {
            "Первые умения открыты для всей гильдии. Выберите приём и пассивное умение."
        } else if action.research().is_some() {
            "Исследование завершено."
        } else {
            "Личный выбор сохранён."
        })?;
        let next = follow_up::view(&self.state, self.selected_hero, action, &reply["view"]);
        if !next.is_null() {
            reply["view"]["follow_up"] = next;
        }
        Ok(reply)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use guild_systems::{campaign::FOUNDER, loadouts::Preset};
    use std::num::NonZeroU128;

    #[test]
    fn предложение_помощи_должно_назвать_приём_и_конкретного_спутника() {
        use guild_systems::roster::company::Change;
        let s = State::new(NonZeroU128::MIN, "test", "Г", "А").unwrap();
        let other = HeroId::new(2).unwrap();
        let mut s = s
            .apply(s.revision, Command::Company(Change::Join(other)))
            .unwrap()
            .unwrap();
        s.skills.training = true;
        s.skills.schools.nodes[0] = true;
        s.skills.support.infirmary = true;
        let before = s.clone();
        for (skill, expected) in [(Secondary::Cover, "cover"), (Secondary::Mend, "mend")] {
            let (id, title, action) = ACTIONS
                .into_iter()
                .find(|r| r.2 == Action::Secondary(skill))
                .unwrap();
            let plan = Plan::new(&s, &s.skills, other, action).unwrap();
            assert!(plan.reason().is_none());
            let offer = skill_offer(&s, other, &plan, id, title, "fresh").unwrap();
            assert_eq!(offer["id"], expected);
            assert_eq!(offer["hero_id"], "2");
            assert_eq!(offer["key"], "fresh");
            assert_eq!(offer["gold"], 0);
            assert_eq!(offer["metal"], 0);
            assert!(skill_offer(&s, FOUNDER, &plan, id, title, "fresh").is_err());
        }
        assert_eq!(s, before);
    }

    #[test]
    fn приёмы_должны_сравниваться_на_одной_паре_без_щитов() {
        let mut s = State::new(NonZeroU128::MIN, "test", "Г", "А").unwrap();
        s.skills.training = true;
        let item = s
            .inventory
            .issue(guild_systems::drops::for_win(std::num::NonZeroU64::MIN))
            .unwrap();
        s.inventory.equip(FOUNDER, item.id).unwrap();
        s.loadouts[0].set_selection(Selection {
            passive: Some(Passive::Momentum),
            ..Default::default()
        });
        for (skill, damage) in [
            (Secondary::Sweep, "12 и 6 урона."),
            (Secondary::BraceHit, "12 урона одной цели."),
        ] {
            let action = Action::Secondary(skill);
            let plan = Plan::new(&s, &s.skills, FOUNDER, action).unwrap();
            let effect = details(&s, FOUNDER, action, plan.after()).unwrap().effect;
            assert!(
                effect.starts_with(&format!("Против пары без щитов — {damage}")),
                "{effect}"
            );
        }
    }

    #[test]
    fn снимок_должен_сохранить_обе_школы_и_отдельный_текущий_выбор() {
        let mut s = State::new(NonZeroU128::MIN, "test", "Г", "А").unwrap();
        s.skills.training = true;
        s.skills.schools.nodes = [true, true];
        let pair = &mut s.loadouts[0];
        let first = pair.get(Preset::First).clone();
        for (preset, id, name) in [(Preset::First, 3, "А"), (Preset::Second, 4, "Б")] {
            let mut set = first.clone();
            set.name = name.into();
            set.selection = Selection::from_ids([id, id, 0]).unwrap();
            pair.save(preset, set, &s.inventory).unwrap();
        }
        pair.set_selection(Selection::from_ids([3, 4, 0]).unwrap());
        let bytes = crate::wire::encode(&s).unwrap();
        assert_eq!(crate::wire::decode(&bytes).unwrap(), s);
    }

    #[test]
    fn подсказка_ветви_должна_брать_личное_владение_её_приёмом() {
        let mut s = State::new(NonZeroU128::MIN, "test", "Г", "А").unwrap();
        s.skills.schools.uses_by_hero.insert(FOUNDER, [9, 4]);
        let Details { condition, .. } = details(
            &s,
            FOUNDER,
            Action::Branch(Branch::Breaker),
            Selection::from_ids([4; 3]).unwrap(),
        )
        .unwrap();
        assert!(condition.contains("4/12"));
    }
}

#[cfg(test)]
mod branch_preview {
    use super::*;
    use guild_systems::{
        campaign::FOUNDER,
        inventory::{ItemDef, ItemSpec, Quality},
        loadouts::Preset,
        treasury::{Amount, Treasury},
    };

    const BRANCH: Action = Action::Branch(Branch::Assault);

    fn trained() -> State {
        let mut s = State::new(std::num::NonZeroU128::MIN, "test", "Г", "А").unwrap();
        s.progress.gain_experience(400).unwrap();
        s.skills.training = true;
        s.skills.heroes.entry(FOUNDER).or_default().mastery[2] = 11;
        s.treasury = Treasury::from_validated(Amount { gold: 65, metal: 8 }, 1);
        let gloves = s
            .inventory
            .issue(ItemSpec {
                def: ItemDef::Gloves,
                base: 2,
                quality: Quality::Gray,
                property: None,
            })
            .unwrap();
        s.inventory.equip(FOUNDER, gloves.id).unwrap();
        s.loadouts[0].set_selection(Selection {
            secondary: Some(Secondary::Sweep),
            ..Default::default()
        });
        s
    }

    fn row(s: &State, action: Action) -> Value {
        let entry = ACTIONS.into_iter().find(|r| r.2 == action).unwrap();
        tree::Sources::default()
            .row(s, FOUNDER, "skills", entry)
            .unwrap()
    }

    fn damage(s: &State) -> (u32, u32) {
        let stats = stats(s.inventory.equipped(FOUNDER).unwrap(), &s.progress)
            .with_guild(s.circle.bonuses(FOUNDER));
        s.loadouts[0].selection().sweep_damage(&stats)
    }

    #[test]
    fn учения_должны_сохранить_урон_до_бесплатного_выбора() {
        let mut s = trained();
        let selection = s.loadouts[0].selection();
        s.skills
            .credit(FOUNDER, 1, 1, [0, 0, 1, 0], selection)
            .unwrap();
        let locked = row(&s, BRANCH);
        assert_eq!(locked["key"], "");
        assert_eq!(locked["sweep_pair"], json!({"before":[5,2],"after":[5,5]}));
        let price = row(&s, Action::GuildDrill);
        assert_eq!(price["gold"], 60);
        assert_eq!(price["metal"], 6);
        let plan = Plan::new(&s, &s.skills, FOUNDER, Action::GuildDrill).unwrap();
        let mut paid = s.clone();
        plan.apply(&mut paid).unwrap();
        assert_eq!(paid.treasury.balance(), Amount { gold: 5, metal: 2 });
        assert!(plan.apply(&mut paid).is_err());
        assert_eq!(paid.treasury.balance(), Amount { gold: 5, metal: 2 });
        assert_eq!(paid.loadouts, s.loadouts);
        assert_eq!(damage(&paid), (5, 2));
        let unchanged = paid.clone();
        let ready = row(&paid, BRANCH);
        assert_eq!(ready["key"], "skills:skill:assault");
        let page = json!({"skills":{"actions":[ready]}});
        let next = follow_up::view(&paid, FOUNDER, Action::GuildDrill, &page);
        assert_eq!(next["action_ids"], json!(["assault"]));
        let branch = Plan::new(&paid, &paid.skills, FOUNDER, BRANCH).unwrap();
        assert_eq!(branch.cost(), Amount::default());
        let shown = details(&paid, FOUNDER, BRANCH, branch.after()).unwrap();
        assert_eq!(shown.sweep_pair.as_ref(), Some(&locked["sweep_pair"]));
        assert_eq!(shown.effect, page["skills"]["actions"][0]["effect"]);
        assert_eq!(paid, unchanged);
        branch.apply(&mut paid).unwrap();
        assert_eq!(damage(&paid), (5, 5));
        assert_eq!(paid.treasury, unchanged.treasury);
        assert_eq!(paid.loadouts[0].selection().secondary, selection.secondary);
        for preset in [Preset::First, Preset::Second] {
            assert_eq!(paid.loadouts[0].get(preset), s.loadouts[0].get(preset));
        }
        assert!(row(&paid, BRANCH).get("sweep_pair").is_none());
    }

    #[test]
    fn последний_зачёт_должен_открыть_личную_ветвь_после_учений() {
        let mut s = trained();
        s.skills.guild_drill = true;
        assert_eq!(row(&s, BRANCH)["key"], "");
        s.skills
            .credit(FOUNDER, 1, 1, [0, 0, 1, 0], s.loadouts[0].selection())
            .unwrap();
        assert_eq!(row(&s, BRANCH)["available"], true);
    }

    #[test]
    fn другой_приём_не_должен_получить_прогноз_размаха() {
        let mut s = trained();
        s.loadouts[0].set_selection(Selection {
            secondary: Some(Secondary::BraceHit),
            ..Default::default()
        });
        assert!(row(&s, BRANCH).get("sweep_pair").is_none());
    }

    #[test]
    fn проверка_не_должна_переходить_к_другому_герою() {
        let s = trained();
        let plan = Plan::new(&s, &s.skills, FOUNDER, Action::GuildDrill).unwrap();
        assert!(plan.action_for(HeroId::new(2).unwrap()).is_err());
    }

    #[test]
    fn смена_казны_должна_закрыть_старую_проверку() {
        let mut s = trained();
        let plan = Plan::new(&s, &s.skills, FOUNDER, Action::GuildDrill).unwrap();
        s.treasury = Treasury::from_validated(Amount { gold: 66, metal: 8 }, 1);
        let before = s.clone();
        assert!(plan.apply(&mut s).is_err());
        assert_eq!(s, before);
    }
}
