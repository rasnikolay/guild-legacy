//! Две обычные отправки. До подтверждения на карте живёт только предложение.
use super::{
    Command, GENERATION, Ordering, Page, Playback, STALE, Session, State, Value, atlas, json, room,
    runs,
};
use crate::company::{slots, teams::Review};
use guild_systems::drops::atlas_data;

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
) -> Result<Review, String> {
    let first = route(s, prefix, key)?;
    let teams = [slots(a)?, slots(b)?];
    match second_key {
        None => Review::new(s, &first, teams),
        Some(other) => Review::pair(s, [&first, &route(s, prefix, other)?], teams),
    }
}

fn stage(s: &State, commands: [Command; 2]) -> Result<State, String> {
    let mut next = s.clone();
    for (index, cmd) in commands.into_iter().enumerate() {
        next = next
            .apply(s.revision, cmd)
            .map_err(super::explain)?
            .ok_or(STALE)?;
        room::check_start(&next)?;
        next.trails.playback = Some(Playback::BACKGROUND);
        if index == 0 {
            // До смены активного назначения начинаем замер первого. Второй
            // добавит persist до записи. Обе отправки расходуют одну ревизию.
            runs::cycles::start(s, &mut next)?;
            next.revision = s.revision;
        }
    }
    Ok(next)
}

fn confirm(s: &State, offer: Option<(String, Review)>, key: &str) -> Result<State, String> {
    let (_, review) = offer.filter(|(token, _)| token == key).ok_or(STALE)?;
    stage(s, review.commands(s)?)
}

// Только последний совместный выход. Более старую похожую пару не ищем.
// Замеры и закрытые отчёты берём из одного состояния, без кэша между кампаниями.
fn last_split(s: &State, teams: &[Value]) -> Option<Value> {
    let samples = &s.trails.company.samples;
    let second = s.sequence();
    let first = second.checked_sub(1)?;
    let a = samples.get(&first)?;
    let b = samples.get(&second)?;
    if a.window != first || b.window != first || a.elapsed != b.elapsed {
        return None;
    }
    let mut result = Vec::new();
    for ((id, sample), team) in [(first, a), (second, b)].into_iter().zip(teams) {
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
    ) -> Result<Value, String> {
        self.teams_offer = None;
        self.outfit_offer = None;
        self.company_offer = None;
        if self.target.is_some() {
            return Err(STALE.into());
        }
        let review = preview(&self.state, &self.prefix, key, slots, second_key)?;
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
        )
        .unwrap()
    }

    #[test]
    fn две_дороги_должны_сохранить_свои_места_и_общее_начало() {
        use guild_systems::{
            campaign::FOUNDER,
            room::{Impact, Summary, ThreatReport},
        };
        let (mut s, _) = setup(1);
        let key = atlas::offer(&s, "map", atlas_data::get(3, 0).unwrap())
            .unwrap()
            .key;
        let cmd = atlas::depart(&s, "map", &key, None).unwrap();
        s = s.apply(s.revision, cmd).unwrap().unwrap();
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
}
