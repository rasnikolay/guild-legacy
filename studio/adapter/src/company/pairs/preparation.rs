//! Условный расчёт до отправки и повторная проверка в развитии после победы.
use super::*;
use guild_systems::{
    drops::atlas_data::APPROACHES,
    forge::workshop::{Action as Work, Review, Workshop},
    ids::ItemId,
    inventory::{Item, Slot},
    skills::focus::Research,
};

fn stock(s: &State, w: Workshop) -> Value {
    let have = s.treasury.balance();
    json!({"gold":have.gold.to_string(),"metal":have.metal.to_string(),"alloy":w.alloy.to_string()})
}

fn worn_guard(s: &State, hero: HeroId) -> Option<(Preset, &str, [Item; 2])> {
    let sets = s.loadouts.iter().find(|p| p.owner() == hero)?;
    let mut matching = PRESETS
        .into_iter()
        .filter(|&p| super::super::comparison::set_row(s, sets, p)["matches_current"] == true);
    let preset = matching.next()?;
    if matching.next().is_some() {
        return None;
    }
    let pair = Pair::Guard;
    let [Some(a), Some(b)] = pair.parts(sets, preset, &s.inventory) else {
        return None;
    };
    Some((preset, &sets.get(preset).name, [a, b]))
}

fn focus_gap(s: &State) -> Option<Value> {
    s.trails.company.focus.map(|node| {
        let missing = node.status(s).missing;
        json!({"id":node.id(),"missing_gold":missing.gold,"missing_metal":missing.metal})
    })
}

// Обе цены относятся к одной и той же исходной казне. Только после
// подтверждения одной из них следующий просмотр получит новый остаток.
pub(crate) fn steps(s: &State, hero: HeroId, shown: Option<ItemId>) -> Option<Value> {
    if !ENABLED || !s.skills.pair_study || !study_open(s) {
        return None;
    }
    let blade = s.inventory.equipped(hero)?.get(Slot::Blade)?.id();
    let (preset, name, parts) = worn_guard(s, hero)?;
    let ids = parts.map(|item| item.id());
    if ids[0] == ids[1] || shown.is_some_and(|id| !ids.contains(&id)) {
        return None;
    }
    s.locks().ok()?.guard(&s.inventory, Some(hero), &ids).ok()?;
    let wallet = s.trails.company.workshop;
    let mut choices = Vec::new();
    let mut projection = None;
    for item in parts.into_iter().filter(|part| part.level() == 0) {
        let review = Review::new(s, wallet, item.id(), Work::Alloy).ok()?;
        let Ok((funds, left)) = review.payment() else {
            continue;
        };
        let draft = projection.get_or_insert_with(|| s.clone());
        draft.treasury = funds;
        let cost = review.cost();
        choices.push(
            json!({"item_id":item.id().get().to_string(),"gold":cost.gold,"metal":cost.metal,
            "alloy":review.alloy_cost(),"remaining":stock(draft,left),"focus":focus_gap(draft)}),
        );
    }
    Some(
        json!({"campaign_id":s.campaign.to_string(),"revision":s.revision.to_string(),
        "hero_id":hero.get().to_string(),"item_id":blade.get().to_string(),
        "preset":preset as usize,"name":name,"pair":id(Some(Pair::Guard)),
        "parts":parts.map(|p|json!({"item_id":p.id().get().to_string(),"level":p.level()})),
        "choices":choices,"alloy":wallet.alloy.to_string(),"focus":focus_gap(s)}),
    )
}

pub(crate) fn prepare(s: &State, hero: HeroId, departure: Option<(ItemId, &str)>) -> Option<Value> {
    let mut wallet = s.trails.company.workshop;
    if !ENABLED || s.skills.pair_study || !wallet.unlocked() || s.sort_rules.automatic {
        return None;
    }
    let blade = s.inventory.equipped(hero)?.get(Slot::Blade)?;
    let reforge = Review::new(s, wallet, blade.id(), Work::Reforge).ok()?;
    if wallet.alloy.checked_add(1)? != reforge.alloy_cost() {
        return None;
    }
    let (preset, name, [a, b]) = worn_guard(s, hero)?;
    let pair = Pair::Guard;
    if a.level() != 0 || b.level() != 0 || a.id() == b.id() {
        return None;
    }

    let mut routes = Vec::new();
    let mut draft = s.clone();
    if let Some((id, prefix)) = departure {
        if blade.id() != id || !s.can_dispatch() || study_open(s) {
            return None;
        }
        let mut payout = None;
        let active = s.run_ids();
        for v in APPROACHES {
            let o = crate::smith::workshop::route(s, prefix, v.route)?;
            if active
                .iter()
                .any(|&n| s.context(n).is_some_and(|run| run.key == o.grant))
                || !Action::PairStudy
                    .requires()
                    .wins_any
                    .contains(&(v.route, v.difficulty))
                || o.variant != v
                || !o.unlocked
                || !o.locked_reason.is_empty()
                || o.key.is_empty()
                || payout.is_some_and(|gold| gold != o.reward.gold)
            {
                return None;
            }
            // Оба варианта должны давать один остаток и открывать одну проверку.
            if payout.is_none() {
                draft.trails.history.wins.insert(o.grant, 1);
                payout = Some(o.reward.gold);
            }
            routes.push(
                json!({"route_id":o.grant.route,"difficulty":o.grant.difficulty,
                "grant_version":o.grant.version,"gold":o.reward.gold,"xp":o.reward.experience}),
            );
        }
        draft.treasury = s.treasury.after_victory(payout?).ok()?;
    }
    let after_win = stock(&draft, wallet);
    let study = Plan::new(&draft, &draft.skills, hero, Action::PairStudy).ok()?;
    study.apply(&mut draft).ok()?;
    let after_study = stock(&draft, wallet);
    let mut parts = Vec::new();
    for item in [a, b] {
        let review = Review::new(&draft, wallet, item.id(), Work::Alloy).ok()?;
        review.confirm(&mut draft, &mut wallet).ok()?;
        parts.push(
            json!({"item_id":item.id().get().to_string(),"level":item.level(),
            "gold":review.cost().gold,"metal":review.cost().metal,"alloy":review.alloy_cost()}),
        );
    }
    // Возможность выбора ещё не означает применение набора.
    let choice = Plan::new(
        &draft,
        &draft.skills,
        hero,
        Action::ChoosePair(preset, Some(pair)),
    )
    .ok()?;
    if choice.reason().is_some() {
        return None;
    }
    let focus = focus_gap(&draft);
    Some(
        json!({"campaign_id":s.campaign.to_string(),"revision":s.revision.to_string(),
        "hero_id":hero.get().to_string(),"item_id":blade.id().get().to_string(),
        "preset":preset as usize,"name":name,"pair":id(Some(pair)),
        "parts":parts,"study":{"id":Research::PairStudy.id(),"gold":study.cost().gold,"metal":study.cost().metal},
        "routes":routes,"after_win":after_win,"after_study":after_study,
        "remaining":stock(&draft,wallet),"focus":focus}),
    )
}

#[cfg(test)]
mod tests {
    use super::*;
    use guild_systems::{
        campaign::FOUNDER,
        drops::{self, atlas_data},
        loadouts::Preset,
        treasury::Amount,
    };
    use std::num::{NonZeroU64, NonZeroU128};

    fn credit(s: &mut State, route: u8) {
        let key = atlas_data::latest(route, 0).unwrap();
        s.treasury = s
            .treasury
            .after_victory(atlas_data::reward(key).unwrap().gold)
            .unwrap();
        *s.trails.history.wins.entry(key).or_default() += 1;
    }

    fn equipped() -> (State, ItemId) {
        let mut s = State::new(NonZeroU128::MIN, "test", "Г", "А").unwrap();
        // Только экономика примера. Бои и вероятностные выдачи не воспроизводим.
        for _ in 0..17 {
            credit(&mut s, 0);
        }
        credit(&mut s, 1);
        assert_eq!(s.treasury.balance(), Amount { gold: 92, metal: 2 });
        for _ in 0..13 {
            s.treasury = s.treasury.after_salvage(1).unwrap();
        }
        for action in [Action::Training, Action::GuildDrill, Action::Breach] {
            Plan::new(&s, &s.skills, FOUNDER, action)
                .unwrap()
                .apply(&mut s)
                .unwrap();
        }
        assert_eq!(s.treasury.balance(), Amount { gold: 3, metal: 5 });
        credit(&mut s, 7);
        credit(&mut s, 4);
        s.trails.company.workshop = Workshop {
            alloy: 2,
            plan_escort: true,
            plan_mining: true,
        };
        s.trails.company.focus = Some(Research::Watch);
        assert!(Research::Watch.status(&s).funded);
        for n in [2, 3, 5] {
            let item = s
                .inventory
                .issue(drops::for_win(NonZeroU64::new(n).unwrap()))
                .unwrap();
            s.inventory.equip(FOUNDER, item.id).unwrap();
        }
        let gear = s.inventory.equipped(FOUNDER).unwrap();
        let id = gear.get(Slot::Blade).unwrap().id();
        let saved = s.loadouts[0].capture_current("Первый", gear);
        s.loadouts[0]
            .save(Preset::First, saved, &s.inventory)
            .unwrap();
        (s, id)
    }

    fn shown(s: &State, id: ItemId, prefix: &str) -> Value {
        let mut v = json!({});
        crate::smith::workshop::attach_search(&mut v, s, FOUNDER, id, prefix, true);
        v["pair_plan"].clone()
    }

    #[test]
    fn подготовка_связки_должна_различать_доступ_и_три_отдельные_цены() {
        let (s, id) = equipped();
        let before = s.clone();
        let mut forecast = shown(&s, id, "forge");
        assert_eq!(forecast, shown(&s, id, "map"));
        assert_eq!(forecast["routes"].as_array().unwrap().len(), 2);
        assert_eq!(
            forecast["study"],
            json!({"id":"pair_study","gold":24,"metal":3})
        );
        assert_eq!(
            forecast["after_win"],
            json!({"gold":"30","metal":"5","alloy":"2"})
        );
        assert_eq!(
            forecast["after_study"],
            json!({"gold":"6","metal":"2","alloy":"2"})
        );
        assert_eq!(
            forecast["remaining"],
            json!({"gold":"0","metal":"0","alloy":"0"})
        );
        assert_eq!(
            forecast["focus"],
            json!({"id":"watch","missing_gold":18,"missing_metal":3})
        );
        let gear = s.inventory.equipped(FOUNDER).unwrap();
        for (i, slot) in Pair::Guard.slots().into_iter().enumerate() {
            assert_eq!(
                forecast["parts"][i],
                json!({"item_id":gear.get(slot).unwrap().id().get().to_string(),"level":0,"gold":3,"metal":1,"alloy":1})
            );
        }
        assert_eq!(s, before);
        for (i, r) in [8, 9].into_iter().enumerate() {
            assert_eq!(forecast["routes"][i]["route_id"], r);
            assert_eq!(forecast["routes"][i]["gold"], 12);
            assert_eq!(forecast["routes"][i]["xp"], 65);
        }
        forecast["routes"] = json!([]);
        for r in [8, 9] {
            let mut next = s.clone();
            credit(&mut next, r);
            let mut progress = json!({});
            super::super::attach_search(&next, FOUNDER, &mut progress);
            assert_eq!(progress["pair_plan"], forecast);
            assert!(!next.skills.pair_study);
            assert!(next.loadouts[0].effective_pair(&next).unwrap().is_none());
        }
    }

    #[test]
    fn подготовка_связки_не_должна_выбирать_из_двух_совпадающих_наборов() {
        let (mut s, id) = equipped();
        let second =
            s.loadouts[0].capture_current("Второй", s.inventory.equipped(FOUNDER).unwrap());
        s.loadouts[0]
            .save(Preset::Second, second, &s.inventory)
            .unwrap();
        assert!(shown(&s, id, "forge").is_null());
    }

    #[test]
    fn подготовка_связки_не_должна_принимать_такую_же_обувь_без_ссылки() {
        let (mut s, id) = equipped();
        let twin = s
            .inventory
            .issue(drops::for_win(NonZeroU64::new(5).unwrap()))
            .unwrap();
        s.inventory.equip(FOUNDER, twin.id).unwrap();
        assert!(shown(&s, id, "map").is_null());
    }

    #[test]
    fn подготовка_связки_не_должна_обещать_заточки_после_траты_на_цель() {
        let (mut s, id) = equipped();
        Plan::new(&s, &s.skills, FOUNDER, Action::Watch)
            .unwrap()
            .apply(&mut s)
            .unwrap();
        credit(&mut s, 8);
        assert!(prepare(&s, FOUNDER, None).is_none());
        assert!(shown(&s, id, "forge").is_null());
    }

    mod after_study {
        use super::*;
        use crate::smith::workshop;

        fn ready() -> (State, [ItemId; 2]) {
            let (mut s, _) = equipped();
            credit(&mut s, 8);
            Plan::new(&s, &s.skills, FOUNDER, Action::PairStudy)
                .unwrap()
                .apply(&mut s)
                .unwrap();
            let ids = Pair::Guard.slots().map(|slot| {
                s.inventory
                    .equipped(FOUNDER)
                    .unwrap()
                    .get(slot)
                    .unwrap()
                    .id()
            });
            (s, ids)
        }

        fn progress(s: &State) -> Value {
            let mut view =
                json!({"pairs":crate::company::pairs::view(s,FOUNDER,"progress").unwrap()});
            crate::company::pairs::attach_search(s, FOUNDER, &mut view);
            view
        }
        fn forge_view(s: &State, id: ItemId) -> Value {
            let mut v = crate::smith::view_for(s, FOUNDER, id, "forge").unwrap();
            workshop::attach(&mut v, s, s.trails.company.workshop, FOUNDER, id, "forge");
            workshop::attach_search(&mut v, s, FOUNDER, id, "forge", true);
            v
        }
        fn review(s: &State, id: ItemId) -> Review {
            let v = forge_view(s, id);
            let row = &v["alloy_sharpen"];
            let (review, quote) = workshop::preview(
                s,
                s.trails.company.workshop,
                FOUNDER,
                id,
                "forge",
                row["key"].as_str().unwrap(),
            )
            .unwrap();
            assert_eq!(quote, *row);
            review
        }
        fn paid(s: &mut State, id: ItemId) {
            let mut wallet = s.trails.company.workshop;
            review(s, id).confirm(s, &mut wallet).unwrap();
            s.trails.company.workshop = wallet;
            s.revision += 1;
        }

        #[test]
        fn две_заточки_должны_сохранять_цель_при_обоих_порядках() {
            for first in [0, 1] {
                let (mut s, ids) = ready();
                let before = s.clone();
                let page = progress(&s);
                let regular = &page["pairs"][0]["choices"][1]["sharpen"];
                assert_eq!(
                    (regular["gold"].as_u64(), regular["metal"].as_u64()),
                    (Some(6), Some(4))
                );
                let initial = &page["pair_steps"];
                assert_eq!(initial["choices"].as_array().unwrap().len(), 2);
                for (i, id) in ids.into_iter().enumerate() {
                    let v = forge_view(&s, id);
                    assert_eq!(v["pair_steps"], *initial);
                    let choice = &initial["choices"][i];
                    assert_eq!(choice["item_id"], id.get().to_string());
                    assert_eq!(choice["remaining"], v["alloy_sharpen"]["remaining"]);
                    assert_eq!(
                        choice["remaining"],
                        json!({"gold":"3","metal":"1","alloy":"1"})
                    );
                    assert_eq!(
                        choice["focus"],
                        json!({"id":"watch","missing_gold":15,"missing_metal":2})
                    );
                }
                assert_eq!(s, before);
                paid(&mut s, ids[first]);
                let next = &forge_view(&s, ids[first])["pair_steps"];
                assert_eq!(next["parts"][first]["level"], 1);
                assert_eq!(next["focus"], initial["choices"][first]["focus"]);
                assert_eq!(next["alloy"], "1");
                assert_eq!(next["choices"].as_array().unwrap().len(), 1);
                let second = ids[1 - first];
                assert_eq!(next["choices"][0]["item_id"], second.get().to_string());
                assert_eq!(*next, progress(&s)["pair_steps"]);
                paid(&mut s, second);
                let done = &forge_view(&s, second)["pair_steps"];
                assert_eq!(*done, progress(&s)["pair_steps"]);
                assert_eq!(done["choices"], json!([]));
                for (i, id) in ids.into_iter().enumerate() {
                    assert_eq!(
                        done["parts"][i],
                        json!({"item_id":id.get().to_string(),"level":1})
                    );
                }
                assert_eq!(
                    done["focus"],
                    json!({"id":"watch","missing_gold":18,"missing_metal":3})
                );
                assert_eq!(done["alloy"], "0");
                assert_eq!(s.treasury.balance(), Amount::default());
                assert_eq!(s.trails.company.focus, Some(Research::Watch));
                assert!(s.loadouts[0].effective_pair(&s).unwrap().is_none());
            }
        }

        #[test]
        fn ключ_заточки_не_должен_подходить_другой_части() {
            let (s, [a, b]) = ready();
            let v = forge_view(&s, a);
            let key = v["alloy_sharpen"]["key"].as_str().unwrap();
            assert!(!key.is_empty());
            assert!(
                workshop::preview(&s, s.trails.company.workshop, FOUNDER, b, "forge", key).is_err()
            );
        }

        #[test]
        fn расход_на_другую_вещь_должен_снять_вторую_цену_и_подтверждение() {
            let (mut s, [a, b]) = ready();
            paid(&mut s, a);
            let old = review(&s, b);
            let blade = s
                .inventory
                .equipped(FOUNDER)
                .unwrap()
                .get(Slot::Blade)
                .unwrap()
                .id();
            paid(&mut s, blade);
            let before = s.clone();
            let mut wallet = s.trails.company.workshop;
            assert!(old.confirm(&mut s, &mut wallet).is_err());
            assert_eq!(wallet, s.trails.company.workshop);
            let fresh = &progress(&s)["pair_steps"];
            assert_eq!(fresh["choices"], json!([]));
            assert_eq!(fresh["parts"][1]["level"], 0);
            assert_eq!(s, before);
        }
    }
}
