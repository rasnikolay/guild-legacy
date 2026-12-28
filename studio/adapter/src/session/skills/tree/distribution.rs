//! Условные две полные победы. Строй и маршрут игрок проверяет на карте.
//! Не переносим ключи экрана и не приписываем будущей вещи цену разбора.
use super::{Amount, Offer, State, Value, amount, atlas_data, json};
use guild_systems::{formation::Slots, roster::company::LIMIT, skills::focus::Status};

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

fn estimate(s: &State, status: Status) -> Result<Value, &'static str> {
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
        || company.runs.len() + company.bonuses.len() + 2 > LIMIT
    {
        return Err("Для двух отрядов нужны два свободных героя и два места для отправки.");
    }
    let offers = routes(s, status.missing.gold).ok_or("Нужны два доступных маршрута.")?;
    let mut groups = Vec::new();
    let mut balance = s.treasury;
    let mut used = Vec::new();
    for (offer, heroes) in offers.into_iter().zip([&available[..1], &available[1..]]) {
        let slots: Slots = std::array::from_fn(|i| heroes.get(i).copied());
        let (_, items) = locks.prepare(&roster, &s.inventory, slots)?;
        if items.iter().any(|id| used.contains(id)) {
            return Err("У отрядов общая вещь.");
        }
        used.extend(items);
        let names = heroes
            .iter()
            .map(|&id| {
                roster
                    .hero(id)
                    .map(|h| h.name.as_str())
                    .map_err(|_| "Герой недоступен.")
            })
            .collect::<Result<Vec<_>, _>>()?;
        let slots = slots.map(|id| id.map(|h| h.get().to_string()).unwrap_or_default());
        let v = offer.variant;
        balance = balance
            .after_victory(offer.reward.gold)
            .map_err(|_| "Проверьте вместимость казны.")?;
        groups.push(
            json!({"hero_id":slots[0],"name":names[0],"names":names,"slots":slots,
            "route_id":v.route,"difficulty":v.difficulty,"title":v.title,"gold":offer.reward.gold,
            "repeat_reason":offer.repeat_reason}),
        );
    }
    let have = balance.balance();
    let left = Amount {
        gold: status.cost.gold.saturating_sub(have.gold),
        metal: status.cost.metal.saturating_sub(have.metal),
    };
    let text = format!(
        "Если оба отряда победят, в казне будет {} золота и {} металла. Разбор вещей не учтён.",
        have.gold, have.metal
    );
    Ok(json!({"groups":groups,"missing_after":amount(left),"reason":"","text":text}))
}

pub(super) fn view(s: &State, status: Status) -> Value {
    estimate(s,status).unwrap_or_else(|reason|json!({"groups":[],"missing_after":amount(status.missing),"reason":reason,"text":""}))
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
        let before = s.clone();
        let row = super::super::focus(&s, FOUNDER, "guild_drill", "").unwrap();
        let d = &row["distribution"];
        assert_eq!(row["missing"], json!({"gold":12,"metal":1}));
        assert_eq!(d["missing_after"], json!({"gold":0,"metal":1}));
        let groups = d["groups"].as_array().unwrap();
        assert_eq!(groups.len(), 2);
        assert_eq!(groups[0]["slots"], json!(["1", "", "", "", ""]));
        assert_eq!(groups[1]["slots"], json!(["2", "3", "", "", ""]));
        assert_eq!(s, before);
        for (g, route) in groups.iter().zip([3, 6]) {
            assert_eq!(g["route_id"], route);
            assert_eq!(g["difficulty"], 0);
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
            let d = view(&s, Research::GuildDrill.status(&s));
            if n.is_some() {
                assert_eq!(d["groups"], json!([]));
                assert_ne!(d["reason"], "");
            } else {
                assert_eq!(d["groups"][0]["hero_id"], "2");
                assert_eq!(d["groups"][1]["hero_id"], "3");
            }
        }
    }
}
