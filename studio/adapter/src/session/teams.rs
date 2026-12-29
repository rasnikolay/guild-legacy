//! Две обычные отправки. До подтверждения на карте живёт только предложение.
use super::{
    Command, GENERATION, Ordering, Page, Playback, STALE, Session, State, Value, atlas, json, room,
    runs,
};
use crate::company::{slots, teams::Review};
use guild_systems::{campaign::measure::Sample, drops::atlas_data};

fn route(s: &State, prefix: &str, key: &str) -> Result<atlas_data::Offer, String> {
    let Command::Dispatch(m, _) = atlas::depart(s, prefix, key, None)? else {
        return Err(STALE.into());
    };
    let k = m.departure.key;
    let offer = atlas::offer(
        s,
        prefix,
        atlas_data::get(k.route, k.difficulty).ok_or(STALE)?,
    )?;
    if key != offer.key || m.departure.goal.is_some() {
        return Err(STALE.into());
    }
    Ok(offer)
}

fn preview(
    s: &State,
    prefix: &str,
    key: &str,
    [a, b]: [[String; 5]; 2],
    second_key: Option<&str>,
    goals: [Option<&str>; 2],
) -> Result<Review, String> {
    let first = route(s, prefix, key)?;
    let teams = [slots(a)?, slots(b)?];
    let second = second_key.map(|key| route(s, prefix, key)).transpose()?;
    let offers = [&first, second.as_ref().unwrap_or(&first)];
    if goals == [None; 2] {
        return Review::pair(s, offers, teams);
    }
    // Ключи карты содержат ревизию показа, но новый зал может завершиться
    // без смены страницы. Не переносим цель в другое предложение.
    if prefix
        .rsplit_once(':')
        .and_then(|(_, n)| n.parse::<u64>().ok())
        != Some(s.revision)
    {
        return Err(STALE.into());
    }
    let mut indices = [None; 2];
    for (i, key) in goals.into_iter().enumerate() {
        if let Some(key) = key {
            let index = offers[i]
                .loot
                .iter()
                .position(|row| !key.is_empty() && row.goal_key == key)
                .ok_or(STALE)?;
            indices[i] = Some(index);
        }
    }
    Review::with_goals(s, offers, teams, indices)
}

fn stage(s: &State, commands: [Command; 2]) -> Result<State, String> {
    let mut next = s.clone();
    for (index, cmd) in commands.into_iter().enumerate() {
        next = next
            .stage_room(cmd, |_, _| Ok(()))
            .map_err(super::explain)?
            .ok_or(STALE)?;
        room::check_start(&next)?;
        next.trails.playback = Some(Playback::BACKGROUND);
        if index == 0 {
            // До смены активного назначения начинаем замер первого. Второй
            // добавит persist до записи. Обе отправки расходуют одну ревизию.
            runs::cycles::start(s, &mut next)?;
        }
    }
    next.finish_batch().map_err(super::explain)?;
    Ok(next)
}

fn confirm(s: &State, offer: Option<(String, Review)>, key: &str) -> Result<State, String> {
    let (_, review) = offer.filter(|(token, _)| token == key).ok_or(STALE)?;
    stage(s, review.commands(s)?)
}

// Только последний совместный выход. Более старую похожую пару не ищем.
// Замеры и закрытые отчёты берём из одного состояния, без кэша между кампаниями.
fn last_window(s: &State) -> Option<[(u64, &Sample); 2]> {
    let samples = &s.trails.company.samples;
    let second = s.sequence();
    let first = second.checked_sub(1)?;
    let a = samples.get(&first)?;
    let b = samples.get(&second)?;
    if a.window != first || b.window != first || a.elapsed != b.elapsed {
        return None;
    }
    Some([(first, a), (second, b)])
}

// Одно окно доказывает совместное время, но не способ отправки.
// Состав и выдачу сверяем с квитанцией, а не с нынешней экипировкой.
pub(super) fn peer_find(s: &State, id: u64) -> Option<Value> {
    let [(first, a), (second, b)] = last_window(s)?;
    let other = if id == first {
        second
    } else if id == second {
        first
    } else {
        return None;
    };
    if a.slots.iter().any(|h| *h != 0 && b.slots.contains(h)) {
        return None;
    }
    find_link(s, id, Some(other))
}

pub(super) fn attach_bag_find(s: &State, id: u64, view: &mut Value) {
    if view.get("peer_find").is_none()
        && view.get("salvage_find").is_none()
        && view["goal_met"] == false
        && view["goal_selected"] == true
        && view["attempt_id"] == id.to_string()
        && view["run_id"] == id.to_string()
        && let Some(link) = find_link(s, id, None)
    {
        view["bag_find"] = link;
    }
}

fn find_link(s: &State, id: u64, peer: Option<u64>) -> Option<Value> {
    use guild_systems::inventory::Source;
    let c = &s.trails.company;
    let confirmed = |n| {
        let end = super::views::report_for(s, n)?;
        let d = s.target_departure(n)?;
        let issue = end.reward?;
        if end.attempt != n
            || (n != id && end.salvaged)
            || (peer.is_some() && d.completed == 0)
            || c.series.orders.contains_key(&n)
            || c.targets.contains_key(&n)
            || c.contracts.contains_key(&n)
            || issue.source != Source::Route
            || d.draw(s.campaign, n).ok()? != issue.spec
        {
            return None;
        }
        // timing сверяет пять мест, версию, номер выдачи и завершённость.
        // Для свободной вещи в сумке не требуется общее время походов.
        let timing = runs::cycles::timing(s, n)?;
        (timing["cycles"] == "1" && (peer.is_none() || timing["activity"].is_object()))
            .then_some((d, issue))
    };
    let (own, mine) = confirmed(id)?;
    let goal = own.goal?;
    if mine.spec == goal {
        return None;
    }
    // Проверяем только ограниченный архив итогов. Не ищем похожую вещь на складе.
    let mut candidates = s
        .last
        .iter()
        .chain(c.previous.iter().map(|r| &r.end))
        .map(|end| end.attempt)
        .filter(|&n| n != id && peer.is_none_or(|other| other == n))
        .filter_map(|n| {
            let (_, found) = confirmed(n)?;
            (found.id != mine.id && found.spec == goal && free_find(s, found))
                .then_some((n, found.id))
        });
    let (other, item) = candidates.next()?;
    if candidates.next().is_some() {
        return None;
    }
    Some(
        json!({"run_id":other.to_string(),"attempt_id":other.to_string(),"find_id":item.get().to_string()}),
    )
}

fn free_find(s: &State, found: guild_systems::inventory::IssuedItem) -> bool {
    use guild_systems::{inventory::Location, loadouts};
    let Some(item) = s.inventory.item(found.id) else {
        return false;
    };
    if item.issued() != found
        || item.pinned()
        || item.reforged()
        || s.inventory.location(found.id) != Some(Location::Storage)
        || loadouts::protected_by(&s.loadouts, found.id).is_some()
        || s.trails
            .company
            .targets
            .values()
            .any(|t| t.found == Some(found.id))
    {
        return false;
    }
    s.locks()
        .is_ok_and(|locks| locks.guard(&s.inventory, None, &[found.id]).is_ok())
}

fn last_split(s: &State, teams: &[Value]) -> Option<Value> {
    let mut result = Vec::new();
    for ((id, sample), team) in last_window(s)?.into_iter().zip(teams) {
        let end = super::views::report_for(s, id)?;
        let (route, difficulty, version) = sample.grant;
        let places = sample.slots.map(guild_systems::ids::HeroId::new);
        let ids = sample
            .slots
            .map(|n| if n == 0 { String::new() } else { n.to_string() });
        if end.attempt != id
            || team["route_id"] != route
            || team["difficulty"] != difficulty
            || team["slots"] != json!(ids)
        {
            return None;
        }
        let timing = runs::cycles::timing(s, id)?;
        if timing["cycles"] != "1" || !timing["activity"].is_object() {
            return None;
        }
        let offer = atlas::offer(s, "teams", atlas_data::get(route, difficulty)?).ok()?;
        let departure = offer.select(&offer.key)?;
        if departure.key.version != version || departure.completed == 0 {
            return None;
        }
        let scenario = crate::company::comparison::manual_scenario(departure).ok()?;
        let (formation, _) = s
            .locks()
            .ok()?
            .prepare(&s.roster().ok()?, &s.inventory, places)
            .ok()?;
        if runs::cycles::current(s, scenario, &formation).ok()? != sample.key {
            return None;
        }
        result.push(
            json!({"route_id":route,"difficulty":difficulty,"grant_version":version,
            "slots":ids,"won":end.reward.is_some(),"room":end.encounter,
            "xp":sample.xp.to_string(),"active_units":timing["active_units"]}),
        );
    }
    (result.len() == 2).then(|| Value::Array(result))
}

pub(super) fn presentation(s: &State, review: &Review) -> Value {
    let mut view = review.view();
    if view["allowed"] == true
        && let Some(split) = view["teams"]
            .as_array()
            .and_then(|rows| last_split(s, rows))
    {
        view["last_split"] = split;
    }
    view
}

impl Session {
    pub(super) fn preview_teams(
        &mut self,
        key: &str,
        slots: [[String; 5]; 2],
        second_key: Option<&str>,
        goals: [Option<&str>; 2],
    ) -> Result<Value, String> {
        self.teams_offer = None;
        self.outfit_offer = None;
        self.company_offer = None;
        if self.target.is_some() || (self.retry.is_some() && goals.iter().any(Option::is_some)) {
            return Err(STALE.into());
        }
        let review = preview(&self.state, &self.prefix, key, slots, second_key, goals)?;
        let mut view = presentation(&self.state, &review);
        if view["allowed"] == true {
            let generation = GENERATION
                .try_update(Ordering::Relaxed, Ordering::Relaxed, |n| n.checked_add(1))
                .map_err(|_| STALE)?;
            let token = format!("{}:teams:{generation}", self.prefix);
            view["key"] = json!(token);
            self.teams_offer = Some((token, review));
        }
        Ok(json!({"ok":true,"page":"teams_preview","view":view}))
    }

    pub(super) fn confirm_teams(&mut self, key: &str) -> Result<Value, String> {
        let offer = self.teams_offer.take();
        let draft = self.live.snapshot(&self.state)?;
        let next = confirm(&draft, offer, key)?;
        self.persist(next)?;
        self.open_page(Page::Home)?;
        Ok(self.reply("home", Value::Null))
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::wire::{decode, encode};
    use guild_systems::{ids::HeroId, roster::company::Change};
    use std::num::NonZeroU128;
    fn setup(wins: usize) -> (State, Review) {
        let mut s = State::new(NonZeroU128::MIN, "test", "А", "Б").unwrap();
        for _ in 0..wins {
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
        }
        s = s
            .apply(
                s.revision,
                Command::Company(Change::Join(HeroId::new(2).unwrap())),
            )
            .unwrap()
            .unwrap();
        let k = atlas::offer(&s, "map", atlas_data::get(0, 0).unwrap())
            .unwrap()
            .key;
        let review = preview(
            &s,
            "map",
            &k,
            [["", "1", "", "", ""], ["", "", "", "", "2"]].map(|r| r.map(String::from)),
            None,
            [None; 2],
        )
        .unwrap();
        (s, review)
    }
    #[test]
    fn подтверждение_должно_начать_два_замера_до_первого_такта_одной_записью() {
        let (s, r) = setup(6);
        let mut token = Some(("a".into(), r));
        let mut next = confirm(&s, token.take(), "a").unwrap();
        runs::cycles::start(&s, &mut next).unwrap();
        let next = decode(&encode(&next).unwrap()).unwrap();
        assert_eq!(next.sequence(), s.sequence() + 2);
        assert_eq!(next.revision, s.revision + 1);
        assert_eq!(next.run_ids().len(), 2);
        let samples = &next.trails.company.samples;
        assert_eq!(samples.len(), 2);
        for (i, slots) in [[0, 1, 0, 0, 0], [0, 0, 0, 0, 2]].into_iter().enumerate() {
            let id = s.sequence() + 1 + i as u64;
            let row = &samples[&id];
            assert_eq!(row.slots, slots);
            assert_eq!(row.window, s.sequence() + 1);
            assert_eq!((row.elapsed, row.ticks), (0, 0));
            assert_eq!(next.context(id).unwrap().playback, Playback::BACKGROUND);
        }
        assert!(confirm(&next, token.take(), "a").is_err());
    }
    #[test]
    fn отказ_второго_должен_оставить_ноль_назначений() {
        let (s, r) = setup(6);
        let before = encode(&s).unwrap();
        let [a, _] = r.commands(&s).unwrap();
        assert!(stage(&s, [a.clone(), a]).is_err());
        assert_eq!(before, encode(&s).unwrap());
        assert!(s.run_ids().is_empty());
    }
    #[test]
    fn отмена_или_смена_ревизии_не_должна_разрешать_отправку() {
        let (mut s, r) = setup(6);
        assert!(confirm(&s, None, "a").is_err());
        s.revision += 1;
        assert!(confirm(&s, Some(("a".into(), r)), "a").is_err());
        assert!(s.run_ids().is_empty());
    }
    #[test]
    fn гарантия_не_должна_разрешать_два_назначения() {
        let (s, r) = setup(1);
        assert_eq!(r.view()["allowed"], false);
        assert!(confirm(&s, Some(("a".into(), r)), "a").is_err());
    }

    fn two_roads(s: &State) -> Review {
        let [a, b] = [0, 3].map(|id| {
            atlas::offer(s, "map", atlas_data::get(id, 0).unwrap())
                .unwrap()
                .key
        });
        preview(
            s,
            "map",
            &a,
            [["", "1", "", "", ""], ["", "", "", "", "2"]].map(|r| r.map(String::from)),
            Some(&b),
            [None; 2],
        )
        .unwrap()
    }

    fn cleared_pair() -> State {
        use guild_systems::{
            campaign::FOUNDER,
            room::{Impact, Summary, ThreatReport},
        };
        let (mut s, _) = setup(1);
        let key = atlas::offer(&s, "map", atlas_data::get(3, 0).unwrap())
            .unwrap()
            .key;
        let cmd = atlas::depart(&s, "map", &key, None).unwrap();
        s = s.stage_room(cmd, |_, _| Ok(())).unwrap().unwrap();
        for _ in 0..3 {
            s = s
                .apply(
                    s.revision,
                    Command::TeamReport {
                        point: s.active.unwrap(),
                        won: true,
                        steps: 100,
                        healing: vec![[0; 4]],
                        school_uses: vec![[0; 2]],
                        threats: vec![ThreatReport {
                            pressure: Impact {
                                contacts: 5,
                                hp_loss: 20,
                                ..Default::default()
                            },
                            flank: Impact::default(),
                            heavy: Impact::default(),
                            fatal: None,
                        }],
                        reports: vec![(
                            FOUNDER,
                            Summary {
                                hero_hp: 10,
                                damage_taken: 20,
                                blocked: 0,
                                brace_blocked: 0,
                                interrupted: 0,
                                useful: [1, 0, 0, 0],
                            },
                        )],
                    },
                )
                .unwrap()
                .unwrap();
        }
        s
    }

    #[test]
    fn две_дороги_должны_сохранить_свои_места_и_общее_начало() {
        let s = cleared_pair();
        let review = two_roads(&s);
        let view = review.view();
        assert_eq!(view["allowed"], true, "{view}");
        let mut next = confirm(&s, Some(("two".into(), review)), "two").unwrap();
        runs::cycles::start(&s, &mut next).unwrap();
        let next = decode(&encode(&next).unwrap()).unwrap();
        assert_eq!(next.revision, s.revision + 1);
        assert_eq!(next.treasury, s.treasury);
        assert_eq!(next.inventory, s.inventory);
        assert_eq!(next.trails.history.wins, s.trails.history.wins);
        assert_eq!(next.trails.history.last_grant, s.trails.history.last_grant);
        assert_eq!(next.trails.history.started.unwrap().route, 3);
        for (i, (road, slots)) in [(0, [0, 1, 0, 0, 0]), (3, [0, 0, 0, 0, 2])]
            .into_iter()
            .enumerate()
        {
            let id = s.sequence() + 1 + i as u64;
            let ctx = next.context(id).unwrap();
            assert_eq!(view["teams"][i]["route_id"], road);
            assert_eq!(ctx.key.route, road);
            assert_eq!(ctx.playback, Playback::BACKGROUND);
            let sample = &next.trails.company.samples[&id];
            assert_eq!(sample.slots, slots);
            assert_eq!(sample.window, s.sequence() + 1);
        }
    }

    #[test]
    fn непройденная_дорога_б_должна_отменить_обе_отправки() {
        let (s, _) = setup(1);
        let before = encode(&s).unwrap();
        let review = two_roads(&s);
        assert_eq!(review.view()["allowed"], false);
        assert!(confirm(&s, Some(("two".into(), review)), "two").is_err());
        assert_eq!(encode(&s).unwrap(), before);
    }

    fn places() -> [[String; 5]; 2] {
        [["", "1", "", "", ""], ["", "", "", "", "2"]].map(|r| r.map(String::from))
    }

    fn offers(s: &State, prefix: &str) -> [atlas_data::Offer; 2] {
        [0, 3].map(|r| atlas::offer(s, prefix, atlas_data::get(r, 0).unwrap()).unwrap())
    }

    #[test]
    fn цели_примерки_должны_сохраниться_раздельно_только_после_подтверждения() {
        let s = cleared_pair();
        let prefix = format!("7:{}", s.revision);
        let [a, b] = offers(&s, &prefix);
        let before = encode(&s).unwrap();
        for flags in [[false, false], [true, false], [false, true], [true, true]] {
            let goals = [
                flags[0].then_some(a.loot[0].goal_key.as_str()),
                flags[1].then_some(b.loot[1].goal_key.as_str()),
            ];
            let review = preview(&s, &prefix, &a.key, places(), Some(&b.key), goals).unwrap();
            let shown = review.view();
            assert_eq!(shown["allowed"], true);
            assert_eq!(encode(&s).unwrap(), before);
            let mut token = Some(("check".into(), review));
            let mut draft = confirm(&s, token.take(), "check").unwrap();
            runs::cycles::start(&s, &mut draft).unwrap();
            let next = decode(&encode(&draft).unwrap()).unwrap();
            assert!(confirm(&next, token.take(), "check").is_err());
            assert_eq!(next.revision, s.revision + 1);
            assert!(next.trails.company.series.orders.is_empty());
            assert!(next.trails.company.targets.is_empty());
            for (i, offer) in [&a, &b].into_iter().enumerate() {
                let n = s.sequence() + i as u64 + 1;
                let d = next.target_departure(n).unwrap();
                assert_eq!(next.context(n).unwrap().playback, Playback::BACKGROUND);
                assert_eq!(d.key, offer.grant);
                assert_eq!(d.goal, flags[i].then_some(offer.loot[i].spec));
                let row = &shown["teams"][i];
                assert_eq!(row["grant_version"], d.key.version);
                assert_eq!(row["goal_index"], json!(flags[i].then_some(i)));
            }
        }
    }

    #[test]
    fn цели_примерки_должны_отклонить_чужую_пустую_или_устаревшую_ссылку() {
        let mut s = cleared_pair();
        let prefix = format!("7:{}", s.revision);
        let [a, b] = offers(&s, &prefix);
        let check = |s: &State, key: &str| {
            preview(
                s,
                &prefix,
                &a.key,
                places(),
                Some(&b.key),
                [None, Some(key)],
            )
        };
        assert!(check(&s, "").is_err());
        assert!(check(&s, &a.loot[0].goal_key).is_err());
        assert!(check(&s, &b.key).is_err());
        s.revision += 1;
        assert!(check(&s, &b.loot[1].goal_key).is_err());
        assert!(s.run_ids().is_empty());
    }

    #[test]
    fn цели_примерки_не_должны_запустить_первый_отряд_после_смены_вещи_второго() {
        let mut s = cleared_pair();
        let prefix = format!("7:{}", s.revision);
        let [a, b] = offers(&s, &prefix);
        let review = preview(
            &s,
            &prefix,
            &a.key,
            places(),
            Some(&b.key),
            [Some(&a.loot[0].goal_key), Some(&b.loot[1].goal_key)],
        )
        .unwrap();
        assert_eq!(review.view()["allowed"], true);
        let id = s.inventory.storage()[0].id();
        s.inventory.equip(HeroId::new(2).unwrap(), id).unwrap();
        let before = s.clone();
        assert!(confirm(&s, Some(("old".into(), review)), "old").is_err());
        assert_eq!(s, before);
        assert!(s.run_ids().is_empty());
    }

    #[test]
    fn цели_примерки_должны_сбросить_общее_подтверждение_после_смены_цели_б() {
        let (s, _) = setup(6);
        let prefix = format!("7:{}", s.revision);
        let [a, _] = offers(&s, &prefix);
        let select = |index: usize| {
            preview(
                &s,
                &prefix,
                &a.key,
                places(),
                None,
                [Some(&a.loot[0].goal_key), Some(&a.loot[index].goal_key)],
            )
            .unwrap()
        };
        let old = select(1);
        let next = select(2);
        assert_ne!(old, next);
        assert!(confirm(&s, Some(("new".into(), next.clone())), "old").is_err());
        assert!(s.run_ids().is_empty());
        let draft = confirm(&s, Some(("new".into(), next)), "new").unwrap();
        for (i, index) in [0, 2].into_iter().enumerate() {
            assert_eq!(
                draft
                    .target_departure(s.sequence() + 1 + i as u64)
                    .unwrap()
                    .goal,
                Some(a.loot[index].spec)
            );
        }
    }
}
