//! Условные две полные победы. Строй и маршрут игрок проверяет на карте.
//! Не переносим ключи экрана и не приписываем будущей вещи цену разбора.
use super::{Amount, Offer, State, Value, amount, atlas_data, json};
use crate::company::income::{CHANGED, Group, Tracking};
use guild_systems::{
    campaign::runs::MAX_CONCURRENT,
    formation::Slots,
    skills::focus::{Research, Status},
};

fn routes(s: &State, gold: u64) -> Option<[Offer; 2]> {
    let offers: Vec<_> = atlas_data::variants()
        .filter_map(|v| {
            let o = Offer::with_training(
                "estimate",
                &s.trails.history.wins,
                v,
                s.skills.guild_drill,
                s.training_busy(),
                s.skills.training,
            )
            .ok()?;
            (!o.key.is_empty()).then_some(o)
        })
        .collect();
    // Сначала закрываем нехватку. При равном остатке предпочитаем
    // меньший избыток и равный вклад разных маршрутов.
    let mut pairs = Vec::new();
    for (i, a) in offers.iter().enumerate() {
        for (j, b) in offers.iter().enumerate().skip(i + 1) {
            if a.variant.route == b.variant.route {
                continue;
            }
            let x = a.reward.gold;
            let y = b.reward.gold;
            let sum = x + y;
            pairs.push((
                (
                    gold.saturating_sub(sum),
                    sum.saturating_sub(gold),
                    x.abs_diff(y),
                    a.variant.difficulty + b.variant.difficulty,
                ),
                i,
                j,
            ));
        }
    }
    let (_, i, j) = pairs.into_iter().min()?;
    let mut offers = offers;
    let second = offers.swap_remove(j);
    Some([offers.swap_remove(i), second])
}

fn estimate(s: &State, node: Research) -> Result<Tracking, &'static str> {
    let status = node.status(s);
    if status.selected || status.funded {
        return Err("Дополнительная добыча не требуется.");
    }
    if !status.ready {
        return Err("Сначала выполните условия исследования.");
    }
    if status.missing.gold == 0 {
        return Err("Остался металл. Проверьте доступные вещи перед разбором.");
    }
    let roster = s.roster()?;
    let locks = s.locks()?;
    let available = roster
        .available(&s.inventory, locks.busy())
        .map_err(|_| "Проверьте снаряжение героев.")?;
    let company = &s.trails.company;
    if available.len() < 2
        || !s.can_dispatch()
        || company.runs.len() + company.bonuses.len() + 2 > MAX_CONCURRENT
    {
        return Err("Для двух отрядов нужны два свободных героя и два места для отправки.");
    }
    let offers = routes(s, status.missing.gold).ok_or("Нужны два доступных маршрута.")?;
    let mut groups = Vec::new();

    let mut used = Vec::new();
    for (offer, heroes) in offers.into_iter().zip([&available[..1], &available[1..]]) {
        let slots: Slots = std::array::from_fn(|i| heroes.get(i).copied());
        let (_, items) = locks.prepare(&roster, &s.inventory, slots)?;
        if items.iter().any(|id| used.contains(id)) {
            return Err("У отрядов общая вещь.");
        }
        used.extend(items);
        groups.push(Group::new(offer.grant, slots, offer.reward.gold));
    }
    Ok(Tracking::new(
        s,
        node,
        groups.try_into().map_err(|_| CHANGED)?,
    ))
}

fn available(s: &State, g: &Group, status: Status) -> Result<Offer, &'static str> {
    if g.started()
        || !status.ready
        || status.selected
        || status.funded
        || status.missing.gold == 0
        || !s.can_dispatch()
    {
        return Err(CHANGED);
    }
    let key = g.key();
    let v = atlas_data::get(key.route, key.difficulty).ok_or(CHANGED)?;
    let offer = Offer::with_training(
        "estimate",
        &s.trails.history.wins,
        v,
        s.skills.guild_drill,
        s.training_busy(),
        s.skills.training,
    )?;
    if offer.key.is_empty() || offer.grant != key || offer.reward.gold != g.expected {
        return Err(CHANGED);
    }
    s.locks()?.prepare(&s.roster()?, &s.inventory, g.slots())?;
    Ok(offer)
}

fn token(s: &State, node: Research, i: usize, g: &Group) -> String {
    let key = g.key();
    let slots = g.slots().map(|id| id.map_or(0, |h| h.get()));
    format!(
        "group:{}:{}:{}:{i}:{}:{}:{}:{slots:?}",
        s.campaign,
        s.revision,
        node.id(),
        key.route,
        key.difficulty,
        key.version
    )
}

fn missing_after(status: Status, have: Amount) -> Amount {
    Amount {
        gold: status.cost.gold.saturating_sub(have.gold),
        metal: status.cost.metal.saturating_sub(have.metal),
    }
}

// Отдельная примерка не получает group_key и не входит в Tracking.
impl crate::company::teams::Review {
    pub(crate) fn if_won(s: &State, offer: &Offer, members: Vec<Value>) -> Option<Value> {
        let reward = offer.reward;
        let have = s.treasury.after_victory(reward.gold).ok()?.balance();
        let focus = s
            .trails
            .company
            .focus
            .filter(|node| !node.selected(&s.skills))
            .map(|node| {
                let status = node.status(s);
                json!({"id":node.id(),"missing_after":amount(missing_after(status,have))})
            });
        Some(json!({"gold":reward.gold,"have_after":amount(have),"focus":focus,"members":members}))
    }
}

fn projection(s: &State, node: Research, plan: &Tracking) -> Result<Value, &'static str> {
    let roster = s.roster()?;
    let status = node.status(s);
    let mut balance = s.treasury;
    let mut groups = Vec::new();
    let mut proposed = Vec::with_capacity(2);
    for (i, g) in plan.groups.iter().enumerate() {
        let key = g.key();
        let v = atlas_data::get(key.route, key.difficulty).ok_or(CHANGED)?;
        let names = g
            .slots()
            .into_iter()
            .flatten()
            .map(|id| {
                roster
                    .hero(id)
                    .map(crate::company::identity::name)
                    .map_err(|_| CHANGED)
            })
            .collect::<Result<Vec<_>, _>>()?;
        let slots = g
            .slots()
            .map(|id| id.map(|h| h.get().to_string()).unwrap_or_default());
        let (group_key, reason) = if let Ok(offer) = available(s, g, status) {
            proposed.push(i + 1);
            balance = balance
                .after_victory(g.expected)
                .map_err(|_| "Проверьте вместимость казны.")?;
            let k = if plan.node(s) == Some(node) {
                token(s, node, i, g)
            } else {
                String::new()
            };
            (k, offer.repeat_reason)
        } else {
            (
                String::new(),
                if g.started() {
                    "Отправка уже учтена."
                } else {
                    "Проверьте цель и свободных героев."
                },
            )
        };
        groups.push(
            json!({"hero_id":slots[0],"name":names[0],"names":names,"slots":slots,
            "route_id":v.route,"difficulty":v.difficulty,"title":v.title,"gold":g.expected,
            "condition":(atlas_data::latest(v.route,v.difficulty)==Some(key)).then_some(v.condition),
            "danger":if group_key.is_empty(){""}else{v.danger},
            "repeat_reason":reason,"group_key":group_key}),
        );
    }
    let have = balance.balance();
    let left = missing_after(status, have);
    // Отправленные группы уже показываются в contribution. Здесь только
    // прибавка от ещё доступных назначений сверх фактической казны.
    let extra = have.gold - status.have.gold;
    let condition = match proposed.as_slice() {
        [_, _] => format!("Если оба отряда победят, в казну +{extra} золота."),
        [n] => format!("Если отряд №{n} победит, в казну +{extra} золота."),
        _ => "Учтена только текущая казна.".to_owned(),
    };
    let remaining = match (left.gold, left.metal) {
        (0, 0) => "Средств хватит. Оплата отдельно.".to_owned(),
        (0, 1) => "Останется добыть 1 металл.".to_owned(),
        (0, m) => format!("Останется добыть металл · {m}."),
        (g, 0) => format!("Останется добыть {g} золота."),
        (g, m) => format!("Останется добыть {g} золота и {m} металла."),
    };
    let text = format!("{condition} {remaining}");
    Ok(json!({"groups":groups,"missing_after":amount(left),"reason":"","text":text}))
}

pub(super) fn view(s: &State, node: Research) -> Value {
    estimate(s,node).and_then(|p|projection(s,node,&p)).unwrap_or_else(|reason|
        json!({"groups":[],"missing_after":amount(node.status(s).missing),"reason":reason,"text":""}))
}

impl Tracking {
    /// Вызвать после Dispatch и настройки серии до записи того же черновика.
    pub fn start(
        before: &State,
        after: &State,
        group_key: &str,
        prior: Option<&Self>,
    ) -> Result<Self, &'static str> {
        let node = before.trails.company.focus.ok_or(CHANGED)?;
        let mut plan = match prior {
            Some(saved) => {
                saved.validate(before)?;
                saved.clone()
            }
            None => estimate(before, node)?,
        };
        if plan.node(after) != Some(node)
            || before.sequence().checked_add(1) != Some(after.sequence())
            || before.revision.checked_add(1) != Some(after.revision)
            || after.active.ok_or(CHANGED)?.attempt != after.sequence()
        {
            return Err(CHANGED);
        }
        let (_, group) = plan
            .groups
            .iter_mut()
            .enumerate()
            .find(|(i, g)| token(before, node, *i, g) == group_key)
            .ok_or(CHANGED)?;
        available(before, group, node.status(before))?;
        group.bind(after, after.sequence())?;
        plan.validate(after)?;
        Ok(plan)
    }

    /// Отдельный снимок сохраняет второй состав, даже когда первый уже занят.
    pub fn attach(&self, s: &State, focus: &mut Value) {
        if !focus.is_object() {
            return;
        }
        focus["contribution"] = Value::Null;
        if let Some(node) = self.node(s)
            && focus["id"] == node.id()
            && self.validate(s).is_ok()
        {
            focus["contribution"] = self.contribution(s);
            if let Ok(rows) = projection(s, node, self) {
                focus["distribution"] = rows;
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use guild_systems::{
        campaign::{Command, FOUNDER},
        ids::HeroId,
        inventory::{ItemDef, ItemSpec, Quality},
        roster::company::Change,
        salvage::Review,
        skills::{Action, Plan, focus::Research},
        treasury::Treasury,
    };
    use std::num::NonZeroU128;

    fn team() -> State {
        let mut s = State::new(NonZeroU128::MIN, "test", "Г", "А").unwrap();
        for n in 2..=3 {
            let cmd = Command::Company(Change::Join(HeroId::new(n).unwrap()));
            s = s.apply(s.revision, cmd).unwrap().unwrap();
        }
        s
    }
    fn budget(s: &mut State) {
        s.skills.training = true;
        s.trails
            .history
            .wins
            .insert(atlas_data::latest(0, 0).unwrap(), 1);
        s.treasury = Treasury::from_validated(Amount { gold: 48, metal: 5 }, 1);
    }

    #[test]
    fn две_группы_должны_считать_золото_по_отрядам_а_металл_только_после_разбора() {
        let mut s = team();
        budget(&mut s);
        s.trails.company.focus = Some(Research::GuildDrill);
        let before = s.clone();
        let row = super::super::focus(&s, FOUNDER, "guild_drill", "").unwrap();
        let d = &row["distribution"];
        assert_eq!(row["missing"], json!({"gold":12,"metal":1}));
        assert_eq!(d["missing_after"], json!({"gold":0,"metal":1}));
        let groups = d["groups"].as_array().unwrap();
        assert_eq!(groups.len(), 2);
        assert_eq!(
            d["text"],
            "Если оба отряда победят, в казну +12 золота. Останется добыть 1 металл."
        );
        assert_eq!(groups[0]["slots"], json!(["1", "", "", "", ""]));
        assert_eq!(groups[1]["slots"], json!(["2", "3", "", "", ""]));
        assert_eq!(s, before);
        for (g, route) in groups.iter().zip([3, 6]) {
            assert_eq!(g["route_id"], route);
            assert_eq!(g["difficulty"], 0);
            assert_eq!(g["condition"], atlas_data::get(route, 0).unwrap().condition);
            assert_eq!(g["danger"], atlas_data::get(route, 0).unwrap().danger);
            assert_eq!(g["gold"], 6);
            s.treasury = s
                .treasury
                .after_victory(g["gold"].as_u64().unwrap())
                .unwrap();
        }
        let old = Plan::new(&s, &s.skills, FOUNDER, Action::GuildDrill).unwrap();
        assert_eq!(old.missing(), Amount { gold: 0, metal: 1 });
        let id = s
            .inventory
            .issue(ItemSpec {
                def: ItemDef::Gloves,
                quality: Quality::Gray,
                base: 1,
                property: None,
            })
            .unwrap()
            .id;
        let review = Review::new(&s, &[id]).unwrap();
        assert_eq!(s.treasury.balance(), Amount { gold: 60, metal: 5 });
        review.apply(&mut s).unwrap();
        let mut book = s.skills.clone();
        assert!(old.confirm(&mut s, &mut book).is_err());
        let fresh = Plan::new(&s, &book, FOUNDER, Action::GuildDrill).unwrap();
        assert!(fresh.funded());
        assert_eq!(s.treasury.balance(), Amount { gold: 60, metal: 6 });
        fresh.confirm(&mut s, &mut book).unwrap();
        assert!(book.guild_drill);
        assert_eq!(s.treasury.balance(), Amount::default());
    }

    // Только подтверждение заданных исходов, без моделирования боя.
    fn win(s: &mut State) {
        use guild_systems::room::{Impact, Summary, ThreatReport};
        for _ in 0..3 {
            let point = s.active.unwrap();
            let command = if let Some(run) = s.run() {
                let reports: Vec<_> = run
                    .formation
                    .participants()
                    .map(|hero| {
                        (
                            hero,
                            Summary {
                                hero_hp: 30,
                                damage_taken: 0,
                                blocked: 0,
                                brace_blocked: 0,
                                interrupted: 0,
                                useful: [1, 0, 0, 0],
                            },
                        )
                    })
                    .collect();
                Command::TeamReport {
                    point,
                    won: true,
                    steps: 30,
                    healing: vec![[0; 4]; reports.len()],
                    school_uses: vec![[0; 2]; reports.len()],
                    threats: vec![
                        ThreatReport {
                            pressure: Impact {
                                contacts: 1,
                                ..Default::default()
                            },
                            flank: Default::default(),
                            heavy: Default::default(),
                            fatal: None
                        };
                        reports.len()
                    ],
                    reports,
                }
            } else {
                Command::Finish {
                    point,
                    won: true,
                    steps: 30,
                }
            };
            *s = s.apply(s.revision, command).unwrap().unwrap();
        }
    }

    #[test]
    fn вторая_победа_по_плану_должна_оставить_только_ручной_разбор() {
        use crate::session::focus;
        use guild_systems::campaign::mission::Mission;
        let mut s = team();
        for _ in 0..10 {
            s = s.apply(s.revision, Command::Begin).unwrap().unwrap();
            win(&mut s);
        }
        s.skills.training = true;
        s.treasury = Treasury::from_validated(Amount { gold: 48, metal: 5 }, 10);
        let mut s = focus::pin(s, "guild_drill").unwrap().unwrap();
        let show = |s: &State| focus::current(s, FOUNDER, "").unwrap();
        for i in 0..2 {
            let view = show(&s);
            let row = &view["distribution"]["groups"][i];
            if i == 1 {
                assert_eq!(
                    view["distribution"]["missing_after"],
                    json!({"gold":6,"metal":1})
                );
                assert!(
                    view["distribution"]["text"]
                        .as_str()
                        .unwrap()
                        .contains("отряд №2")
                );
            }
            let key = atlas_data::latest([3, 6][i], 0).unwrap();
            let mission = Mission::new(atlas_data::Departure {
                key,
                completed: 0,
                goal: None,
            })
            .unwrap();
            let slots = if i == 0 {
                [Some(FOUNDER), None, None, None, None]
            } else {
                [HeroId::new(2), HeroId::new(3), None, None, None]
            };
            let mut next = s
                .apply(s.revision, Command::Dispatch(mission, slots))
                .unwrap()
                .unwrap();
            focus::bind(&s, &mut next, row["group_key"].as_str().unwrap()).unwrap();
            s = next;
        }
        let first = s.sequence() - 1;
        let paused = s.context(first).unwrap().point;
        win(&mut s);
        assert_eq!(s.context(first).unwrap().point, paused);
        let row = show(&s);
        assert_eq!(row["have"], json!({"gold":54,"metal":5}));
        assert_eq!(row["missing"], json!({"gold":6,"metal":1}));
        assert_eq!(row["distribution"]["missing_after"], row["missing"]);
        assert_eq!(row["contribution"]["gold"], "6");
        s.focus_run(first).unwrap();
        win(&mut s);
        let row = show(&s);
        assert_eq!(row["have"], json!({"gold":60,"metal":5}));
        assert_eq!(row["missing"], json!({"gold":0,"metal":1}));
        assert_eq!(row["contribution"]["gold"], "12");
        for group in row["distribution"]["groups"].as_array().unwrap() {
            assert_eq!(group["group_key"], "");
            assert_eq!(group["danger"], "");
        }
        assert_eq!(row["source"]["kind"], "salvage");
        let id = guild_systems::ids::ItemId::new(
            row["source"]["item_id"].as_str().unwrap().parse().unwrap(),
        )
        .unwrap();
        let review = Review::new(&s, &[id]).unwrap();
        assert_eq!(review.metal(), 1);
        assert_eq!(show(&s), row);
        assert!(!s.skills.guild_drill);
    }

    #[test]
    fn занятые_герои_не_должны_попадать_в_предложение() {
        for n in [None, HeroId::new(2)] {
            let s = team();
            let mut s = s
                .apply(
                    s.revision,
                    Command::SendParty(0, [Some(FOUNDER), n, None, None, None]),
                )
                .unwrap()
                .unwrap();
            budget(&mut s);
            let d = view(&s, Research::GuildDrill);
            if n.is_some() {
                assert_eq!(d["groups"], json!([]));
                assert_ne!(d["reason"], "");
            } else {
                assert_eq!(d["groups"][0]["hero_id"], "2");
                assert_eq!(d["groups"][1]["hero_id"], "3");
            }
        }
    }
    #[test]
    fn вторая_отправка_должна_получить_новый_ключ_для_исходных_героев() {
        use atlas_data::Departure;
        use guild_systems::campaign::mission::Mission;
        let mut s = team();
        s = s.apply(s.revision, Command::Begin).unwrap().unwrap();
        for _ in 0..3 {
            s = s
                .apply(
                    s.revision,
                    Command::Finish {
                        point: s.active.unwrap(),
                        won: true,
                        steps: 30,
                    },
                )
                .unwrap()
                .unwrap();
        }
        s.skills.training = true;
        let node = Research::GuildDrill;
        s.trails.company.focus = Some(node);
        let plan = estimate(&s, node).unwrap();
        let initial = view(&s, node);
        let dispatch = |s: &State, g: &Group, slots| {
            let key = g.key();
            let d = Departure {
                key,
                completed: s.trails.completed(key.route, key.difficulty).unwrap(),
                goal: None,
            };
            s.apply(
                s.revision,
                Command::Dispatch(Mission::new(d).unwrap(), slots),
            )
            .unwrap()
            .unwrap()
        };
        let one = dispatch(&s, &plan.groups[0], plan.groups[0].slots());
        let k0 = initial["groups"][0]["group_key"].as_str().unwrap();
        let k1 = initial["groups"][1]["group_key"].as_str().unwrap();
        assert!(Tracking::start(&s, &one, k1, None).is_err());
        let saved = Tracking::start(&s, &one, k0, None).unwrap();
        let mut focus = json!({"id":node.id()});
        saved.attach(&one, &mut focus);
        let groups = &focus["distribution"]["groups"];
        assert_eq!(groups[0]["group_key"], "");
        assert_eq!(groups[0]["danger"], "");
        assert_ne!(groups[1]["danger"], "");
        assert_eq!(focus["contribution"]["groups"][1]["status"], "unstarted");
        let key = groups[1]["group_key"].as_str().unwrap();
        assert_ne!(key, k1);
        let mut slots = plan.groups[1].slots();
        slots.swap(0, 4);
        let two = dispatch(&one, &plan.groups[1], slots);
        assert!(Tracking::start(&one, &two, k1, Some(&saved)).is_err());
        let both = Tracking::start(&one, &two, key, Some(&saved)).unwrap();
        assert_eq!(both.groups[1].slots(), slots);
        assert!(both.validate(&two).is_ok());
        let mut forged = both.clone();
        forged.groups[0] = both.groups[1].clone();
        assert!(forged.validate(&two).is_err());
        let mut changed = two.clone();
        changed.trails.company.focus = Some(Research::Watch);
        assert!(both.validate(&changed).is_err());
        both.attach(&changed, &mut focus);
        assert_eq!(focus["contribution"], Value::Null);
    }
}
