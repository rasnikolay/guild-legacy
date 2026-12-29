//! Выбор действует только в сеансе. Переход на страницу меняет поколение
//! ключей и удаляет предложения, выданные для предыдущего героя.
use super::{Command, Page, STALE, Session};
use guild_systems::{
    campaign::State, growth::EXPERIENCE_PER_LEVEL, ids::HeroId, inventory::Slot, stats::stats,
};
use serde_json::{Value, json};

// Итоги идут по времени завершения. Номер отправки параллельной группы
// не определяет, какая из групп вернулась позже.
fn contributions(s: &State) -> std::collections::BTreeMap<HeroId, Value> {
    let c = &s.trails.company;
    let last = s
        .last
        .as_ref()
        .filter(|_| !c.series.continuing)
        .zip(c.last_team.as_ref());
    let mut result = std::collections::BTreeMap::new();
    for (end, (team, reports)) in last
        .into_iter()
        .chain(c.previous.iter().map(|r| (&r.end, &r.team)))
    {
        let n = end.attempt;
        let facts = crate::wire::decisions::read(s, n).ok();
        for (i, (id, r)) in team.participants().zip(reports).enumerate() {
            let std::collections::btree_map::Entry::Vacant(entry) = result.entry(id) else {
                continue;
            };
            let mut row = json!({"attempt_id":n.to_string(),"assignment_id":s.assignment(n).to_string(),
                "room":end.encounter,"damage_taken":r.damage_taken,"blocked":r.blocked});
            if let Some(f) = facts.as_ref().and_then(|v| v.get(i)) {
                row["damage_dealt"] = f.hp_dealt.into();
            }
            // Лечение копится за всю попытку. Пропущенная строка не доказывает нулевое значение.
            if let Some(h) = c.healing.get(&n).and_then(|v| v.get(i)) {
                row["healing_given"] = h[0].into();
            }
            entry.insert(row);
        }
    }
    result
}

fn heroes(state: &State) -> Result<Vec<Value>, String> {
    let roster = state.roster()?;
    let locks = state.locks()?;
    let mut last = contributions(state);
    roster
        .heroes()
        .iter()
        .map(|hero| {
            let equipment = state.inventory.equipped(hero.id).ok_or(STALE)?;
            let current = stats(equipment, &hero.progress).with_guild(state.circle.bonuses(hero.id));
            let selection = state
                .loadouts
                .iter()
                .find(|pair| pair.owner() == hero.id)
                .ok_or(STALE)?
                .selection();
            let health = current
                .start_hp(30)
                .saturating_add(selection.health_bonus());
            let guard = locks.guard_site(hero.id);
            let reason = locks
                .guard(&state.inventory, Some(hero.id), &[])
                .err()
                .unwrap_or("");
            let xp = hero.progress.total_experience();
            let level = hero.progress.level();
            // Опыт накопительный. В последнем неполном интервале нового уровня нет.
            let to_next = level
                .checked_mul(EXPERIENCE_PER_LEVEL)
                .map(|bound| bound - xp);
            let mut row = json!({
                "id":hero.id.get().to_string(),"name":crate::company::identity::name(hero),
                "level":level.to_string(),"xp_to_next":to_next,
                "attack":current.attack().to_string(),"health":health.to_string(),
                "role":crate::company::identity::role(state,hero.id),
                "weapon":equipment.get(Slot::Blade).map(crate::gear::item_title).unwrap_or_default(),
                "busy_reason":reason, "on_guard":guard.is_some(),
                "guard_land":guard.map_or("", |site| site.name)
            });
            // Ограничиваем подсказку у предела счётчика. Сам u64 в JSON-число не переводим.
            if let Ok(room) = u32::try_from(u64::MAX - xp) {
                row["xp_capacity"] = room.into();
            }
            if let Some(value) = last.remove(&hero.id) {
                row["last_contribution"] = value;
            }
            Ok(row)
        })
        .collect()
}

impl Session {
    pub(super) fn founder_name(&mut self) -> Result<Value, String> {
        self.open_page(Page::Home)?;
        self.prefix.insert_str(0, "founder_name:");
        let mut reply = self.reply("home", Value::Null);
        reply["home"]["rename_key"] = self.prefix.clone().into();
        Ok(reply)
    }

    pub(super) fn rename_founder(
        &mut self,
        key: String,
        campaign_id: String,
        revision: String,
        name: String,
    ) -> Result<Value, String> {
        // Фоновый итог меняет ревизию без перехода на другую страницу.
        // Сверяем и выданный ключ, и ревизию в нём с текущим состоянием.
        if !key.starts_with("founder_name:")
            || key != self.prefix
            || !key.ends_with(&format!(":{revision}"))
            || revision != self.state.revision.to_string()
            || campaign_id != self.state.campaign.to_string()
            || !self.check_selection()
        {
            return Err(STALE.into());
        }
        let result = self.commit(Command::RenameFounder(name));
        self.open_page(Page::Home)?;
        result?;
        Ok(self.reply("home", Value::Null))
    }

    pub(super) fn select_hero(&mut self, id: String, page: String) -> Result<Value, String> {
        if !matches!(
            self.page,
            Page::Home | Page::Gear | Page::Bag | Page::Progress | Page::Chapters
        ) || !matches!(page.as_str(), "home" | "gear" | "bag" | "progress")
        {
            return Err(STALE.into());
        }
        let hero = id
            .parse()
            .ok()
            .and_then(HeroId::new)
            .filter(|h| h.get().to_string() == id)
            .ok_or(STALE)?;
        self.state.roster()?.hero(hero).map_err(|_| STALE)?;
        let previous = self.selected_hero;
        if hero != previous {
            self.find_retry = None;
        }
        self.selected_hero = hero;
        let result = match page.as_str() {
            "gear" => self.stock(None, ""),
            "progress" => self.development(""),
            "bag" => self.bag(),
            _ => self
                .open_page(Page::Home)
                .map(|_| self.reply("home", Value::Null)),
        };
        if result.is_err() {
            self.selected_hero = previous;
        }
        result
    }

    pub(super) fn add_personal(&self, reply: &mut Value) {
        if self.profiles.unavailable || !reply["home"].is_object() {
            return;
        }
        attach(&self.state, self.selected_hero, self.page, reply);
    }
}

fn attach(state: &State, selected: HeroId, page: Page, reply: &mut Value) {
    let Ok(rows) = heroes(state) else {
        return;
    };
    let id = selected.get().to_string();
    let Some(row) = rows.iter().find(|r| r["id"] == id) else {
        return;
    };
    reply["home"]["hero_id"] = row["id"].clone();
    reply["home"]["hero_name"] = row["name"].clone();
    if page == Page::Home {
        reply["home"]["practice"] = row["busy_reason"]
            .as_str()
            .filter(|_| row["role"].is_object())
            .and_then(|busy| crate::company::milestones::practice(state, selected, busy))
            .unwrap_or(Value::Null);
    }
    if matches!(
        page,
        Page::Gear | Page::Progress | Page::Bag | Page::Forge | Page::Trial
    ) && reply["view"].is_object()
    {
        reply["view"]["hero_id"] = row["id"].clone();
        reply["view"]["hero_name"] = row["name"].clone();
        reply["view"]["busy_reason"] = row["busy_reason"].clone();
    }
    reply["home"]["xp_per_level"] = EXPERIENCE_PER_LEVEL.into();
    reply["home"]["heroes"] = Value::Array(rows);
}

#[cfg(test)]
mod guests;

#[cfg(test)]
mod rename;

#[cfg(test)]
mod tests {
    use super::*;
    use guild_systems::{
        campaign::{Command, FOUNDER},
        drops,
        growth::{PersonalChoice, PersonalProgress},
        roster::company::Change,
    };
    use std::num::{NonZeroU64, NonZeroU128};

    fn first_return() -> (State, State) {
        let s = State::new(NonZeroU128::MIN, "test", "Г", "А").unwrap();
        let cmd = super::super::atlas::begin(&s, "map").unwrap();
        complete(s.apply(s.revision, cmd).unwrap().unwrap(), FOUNDER)
    }

    fn complete(mut s: State, hero: HeroId) -> (State, State) {
        use guild_systems::room::{Impact, Summary, ThreatReport};
        for room in 1..=3 {
            let report = Command::TeamReport {
                point: s.active.unwrap(),
                won: true,
                steps: 100,
                reports: vec![(
                    hero,
                    Summary {
                        hero_hp: 25,
                        damage_taken: 5,
                        blocked: 2,
                        brace_blocked: 0,
                        interrupted: 0,
                        useful: [1, 0, 0, 0],
                    },
                )],
                school_uses: vec![[0; 2]],
                healing: vec![[0; 4]],
                threats: vec![ThreatReport {
                    pressure: Impact {
                        contacts: 1,
                        hp_loss: 5,
                        blocked: 2,
                        ..Default::default()
                    },
                    flank: Impact::default(),
                    heavy: Impact::default(),
                    fatal: None,
                }],
            };
            let mut next = s.apply(s.revision, report).unwrap().unwrap();
            if room == 3 {
                let n = next.last.unwrap().attempt;
                crate::wire::decisions::record(
                    &mut next,
                    n,
                    &[crate::arena::DecisionFacts {
                        hp_dealt: 17,
                        ..Default::default()
                    }],
                )
                .unwrap();
                return (s, next);
            }
            s = next;
        }
        unreachable!()
    }

    #[test]
    fn поручение_и_вклад_должны_смениться_только_после_подтверждения_итога() {
        use super::super::{recover_write, views};
        use crate::wire::{decode, encode};
        let (before, next) = first_return();
        let n = next.last.unwrap().attempt;
        let mut current = before.clone();
        let copy = |s: &State| decode(&encode(s).unwrap()).unwrap();
        recover_write(&mut current, &next, copy(&before));
        assert_eq!(views::home(&current)["briefing"]["stage"], "vaults");
        assert!(
            heroes(&current).unwrap()[0]
                .get("last_contribution")
                .is_none()
        );
        recover_write(&mut current, &next, copy(&next));
        let receipt = views::archived(&current, n).unwrap();
        assert_eq!(receipt["briefing"]["founder_present"], true);
        assert_eq!(receipt["briefing"]["stage"], "pass");
        assert_eq!(views::home(&current)["briefing"]["stage"], "pass");
        let row = &heroes(&current).unwrap()[0]["last_contribution"];
        assert_eq!(row["attempt_id"], receipt["attempt_id"]);
        assert_eq!(row["damage_taken"], 5);
        assert_eq!(row["blocked"], 2);
        assert_eq!(row["damage_dealt"], 17);
        assert!(row.get("healing_given").is_none());
        assert_eq!(current, next);
    }

    #[test]
    fn вклад_не_должен_переходить_новому_спутнику_или_восстанавливать_старый_урон() {
        let (_, mut s) = first_return();
        s.trails.company.decisions.clear();
        let s = s
            .apply(
                s.revision,
                Command::Company(Change::Join(HeroId::new(2).unwrap())),
            )
            .unwrap()
            .unwrap();
        let rows = heroes(&s).unwrap();
        assert!(rows[0]["last_contribution"].get("damage_dealt").is_none());
        assert_eq!(rows[0]["last_contribution"]["room"], 3);
        assert!(rows[1].get("last_contribution").is_none());
    }

    #[test]
    fn старый_состав_должен_остаться_в_своём_итоге_после_победы_спутника() {
        use super::super::{atlas, views};
        let (_, s) = first_return();
        let n = s.last.unwrap().attempt;
        let other = HeroId::new(2).unwrap();
        let s = s
            .apply(s.revision, Command::Company(Change::Join(other)))
            .unwrap()
            .unwrap();
        let variant = guild_systems::drops::atlas_data::get(1, 0).unwrap();
        let key = atlas::offer(&s, "map", variant).unwrap().key;
        let cmd = atlas::depart(
            &s,
            "map",
            &key,
            Some(["", "2", "", "", ""].map(String::from)),
        )
        .unwrap();
        let (_, s) = complete(s.apply(s.revision, cmd).unwrap().unwrap(), other);
        let s = crate::wire::decode(&crate::wire::encode(&s).unwrap()).unwrap();
        let last = s.last.unwrap().attempt;
        let old = views::archived(&s, n).unwrap();
        let current = views::archived(&s, last).unwrap();
        assert_eq!(old["briefing"]["founder_present"], true);
        assert_eq!(current["briefing"]["founder_present"], false);
        let today = views::home(&s);
        for key in ["stage", "next_route_id", "difficulty", "routes"] {
            assert_eq!(old["briefing"][key], today["briefing"][key]);
        }
        let rows = heroes(&s).unwrap();
        assert_eq!(rows[0]["last_contribution"]["attempt_id"], n.to_string());
        assert_eq!(rows[1]["last_contribution"]["attempt_id"], last.to_string());
    }

    fn pair() -> (State, HeroId) {
        let s = State::new(NonZeroU128::MIN, "test", "Г", "А").unwrap();
        let other = HeroId::new(2).unwrap();
        let mut s = s
            .apply(s.revision, Command::Company(Change::Join(other)))
            .unwrap()
            .unwrap();
        s.progress = PersonalProgress::restore(400, Some(PersonalChoice::Attack)).unwrap();
        (s, other)
    }

    #[test]
    fn старый_опыт_должен_остаться_накопительным_после_переноса() {
        use guild_core::{Campaign, expedition::Expedition};
        use guild_profiles::Snapshot;
        let old = Campaign::new(NonZeroU128::MIN, "test", "Г").unwrap();
        let mut founder = old.founder().clone();
        founder.gain_experience(285);
        let old = Campaign::restore(
            old.id(),
            old.story(),
            old.guild_name(),
            "А",
            founder,
            Expedition::default(),
        )
        .unwrap();
        let bytes = Snapshot::first(old).encode();
        let saved = Snapshot::decode(&bytes).unwrap();
        let s = crate::wire::migrate(&saved).unwrap();
        let mut reply = json!({"home":{}});
        attach(&s, FOUNDER, Page::Home, &mut reply);
        assert_eq!(reply["home"]["xp_per_level"], 100);
        let row = &reply["home"]["heroes"][0];
        assert_eq!(row["level"], "3");
        assert_eq!(row["xp_to_next"], 15);
        assert!(!s.progress.choice_unlocked());
        assert_eq!(saved.encode(), bytes);
    }

    #[test]
    fn остаток_должен_следовать_за_номером_героя_на_границе_уровня() {
        let (mut s, other) = pair();
        s.founder = crate::company::identity::name(&s.trails.company.companions[0]).to_owned();
        s.progress = PersonalProgress::restore(125, None).unwrap();
        s.trails.company.companions[0].progress = PersonalProgress::restore(85, None).unwrap();
        let before = s.clone();
        for selected in [FOUNDER, other, FOUNDER] {
            let mut reply = json!({"home":{}});
            attach(&s, selected, Page::Home, &mut reply);
            for (id, level, left) in [(FOUNDER, "2", 75), (other, "1", 15)] {
                let row = reply["home"]["heroes"]
                    .as_array()
                    .unwrap()
                    .iter()
                    .find(|r| r["id"] == id.get().to_string())
                    .unwrap();
                assert_eq!(row["level"], level);
                assert_eq!(row["xp_to_next"], left);
                assert!(row.get("xp_capacity").is_none());
            }
        }
        assert_eq!(s, before);
        s.trails.company.companions[0]
            .progress
            .gain_experience(15)
            .unwrap();
        let rows = heroes(&s).unwrap();
        assert_eq!(rows[1]["level"], "2");
        assert_eq!(rows[1]["xp_to_next"], 100);
        assert_eq!(rows[1]["attack"], "3");
    }

    #[test]
    fn предел_опыта_не_должен_обещать_недостижимый_уровень() {
        let (mut s, _) = pair();
        for (xp, left, capacity) in [
            (u64::MAX - 16, json!(1), 16),
            (u64::MAX - 15, Value::Null, 15),
            (u64::MAX, Value::Null, 0),
        ] {
            s.progress = PersonalProgress::restore(xp, None).unwrap();
            let rows = heroes(&s).unwrap();
            assert_eq!(rows[0]["xp_to_next"], left);
            assert_eq!(rows[0]["xp_capacity"], capacity);
            assert_eq!(rows[0]["level"], s.progress.level().to_string());
        }
    }

    #[test]
    fn смена_показа_должна_оставить_основателя_и_кампанию_без_изменений() {
        let (mut s, other) = pair();
        s.founder = crate::company::identity::name(&s.trails.company.companions[0]).to_owned();
        let before = s.clone();
        let mut reply = json!({"home":super::super::views::home(&s)});
        for hero in [FOUNDER, other, FOUNDER] {
            attach(&s, hero, Page::Home, &mut reply);
            let home = &reply["home"];
            assert_eq!(home["founder_id"], FOUNDER.get().to_string());
            assert_eq!(home["hero_id"], hero.get().to_string());
            let row = home["heroes"]
                .as_array()
                .unwrap()
                .iter()
                .find(|r| r["id"] == home["hero_id"])
                .unwrap();
            assert_eq!(home["hero_name"], row["name"]);
            assert_eq!(home["briefing"]["role"], home["heroes"][0]["role"]);
            assert_eq!(
                row["role"]["guild_role"] == home["briefing"]["role"]["guild_role"],
                hero == FOUNDER
            );
            assert!(row["role"]["effect"].is_string());
            assert!(row["weapon"].is_string());
            assert_eq!(
                row["level"],
                s.roster()
                    .unwrap()
                    .hero(hero)
                    .unwrap()
                    .progress
                    .level()
                    .to_string()
            );
        }
        assert_eq!(s, before);
    }

    #[test]
    fn занятая_вещь_должна_показать_причину_до_действия() {
        let s = State::new(NonZeroU128::MIN, "test", "Г", "А").unwrap();
        let s = s
            .apply(
                s.revision,
                Command::SendParty(0, [Some(FOUNDER), None, None, None, None]),
            )
            .unwrap()
            .unwrap();
        let item = s
            .inventory
            .equipped(FOUNDER)
            .unwrap()
            .items()
            .next()
            .unwrap();
        let page = crate::gear_page::view_for(&s, FOUNDER, "p", None, None).unwrap();
        let card = &page["slots"][0]["worn"];
        assert_eq!(card["can_pin"], false);
        assert_eq!(card["can_forge"], false);
        let smith = crate::smith::view_for(&s, FOUNDER, item.id(), "p").unwrap();
        assert_eq!(smith["reason"], "Вещь используется в походе.");
        assert_eq!(card["busy_reason"], smith["reason"]);
        assert_eq!(smith["sharpen"]["allowed"], false);
    }

    #[test]
    fn стойкость_должна_изменить_здоровье_только_своего_героя() {
        use guild_systems::loadouts::skills::{Passive, Selection};
        let (mut s, _) = pair();
        let before = heroes(&s).unwrap();
        s.loadouts[1].set_selection(Selection {
            passive: Some(Passive::Vigor),
            ..Selection::default()
        });
        let after = heroes(&s).unwrap();
        assert_eq!(after[0], before[0]);
        assert_eq!(after[1]["health"], "35");
    }

    #[test]
    fn развитие_должно_показывать_личный_уровень_спутника() {
        let (s, other) = pair();
        let view = crate::progress::view_for(&s, other, "p").unwrap();
        assert_eq!(view["hero_level"], "1");
        assert_eq!(view["options"], json!([]));
        assert_eq!(view["hero_name"], heroes(&s).unwrap()[1]["name"]);
    }

    #[test]
    fn сравнение_должно_учитывать_вещи_и_бонус_выбранного_героя() {
        let (mut s, other) = pair();
        let item = s.inventory.issue(drops::for_win(NonZeroU64::MIN)).unwrap();
        let rows = heroes(&s).unwrap();
        assert_ne!(rows[0]["attack"], rows[1]["attack"]);
        for (index, hero) in [FOUNDER, other].into_iter().enumerate() {
            let view = crate::gear_page::view_for(&s, hero, "p", Some(item.id), None).unwrap();
            let slot = &view["slots"][0];
            assert_eq!(
                slot["items"][0]["comparison"][0]["before"],
                rows[index]["attack"]
            );
            let worn = s.inventory.equipped(hero).unwrap().items().next().unwrap();
            assert_eq!(slot["worn"]["id"], worn.id().get().to_string());
        }
    }
}
