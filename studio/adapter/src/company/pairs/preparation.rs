//! Условный расчёт до отправки и повторная проверка в развитии после победы.
use super::*;
use guild_systems::{
    drops::atlas_data::APPROACHES,
    forge::workshop::{Action as Work, Review, Workshop},
    ids::ItemId,
    inventory::Slot,
    skills::focus::Research,
};

fn stock(s: &State, w: Workshop) -> Value {
    let have = s.treasury.balance();
    json!({"gold":have.gold.to_string(),"metal":have.metal.to_string(),"alloy":w.alloy.to_string()})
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
    let focus = s.trails.company.focus.map(|node| {
        let missing = node.status(&draft).missing;
        json!({"id":node.id(),"missing_gold":missing.gold,"missing_metal":missing.metal})
    });
    Some(
        json!({"campaign_id":s.campaign.to_string(),"revision":s.revision.to_string(),
        "hero_id":hero.get().to_string(),"item_id":blade.id().get().to_string(),
        "preset":preset as usize,"name":sets.get(preset).name,"pair":id(Some(pair)),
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
}
