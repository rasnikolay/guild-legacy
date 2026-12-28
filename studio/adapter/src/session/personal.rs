//! Выбор действует только в сеансе. Переход на страницу меняет поколение
//! ключей и удаляет предложения, выданные для предыдущего героя.
use super::{Page, STALE, Session};
use guild_systems::{campaign::State, ids::HeroId, inventory::Slot, stats::stats};
use serde_json::{Value, json};

fn heroes(state: &State) -> Result<Vec<Value>, String> {
    let roster = state.roster()?;
    let locks = state.locks()?;
    roster
        .heroes()
        .iter()
        .map(|hero| {
            let equipment = state.inventory.equipped(hero.id).ok_or(STALE)?;
            let current = stats(equipment, &hero.progress);
            let selection = state
                .loadouts
                .iter()
                .find(|pair| pair.owner() == hero.id)
                .ok_or(STALE)?
                .selection();
            let health = current
                .start_hp(30)
                .saturating_add(selection.health_bonus());
            let reason = locks
                .guard(&state.inventory, Some(hero.id), &[])
                .err()
                .unwrap_or("");
            Ok(json!({
                "id":hero.id.get().to_string(),"name":hero.name,
                "level":hero.progress.level().to_string(),
                "attack":current.attack().to_string(),"health":health.to_string(),
                "role":crate::company::identity::role(state,hero.id),
                "weapon":equipment.get(Slot::Blade).map(crate::gear::item_title),
                "busy_reason":reason
            }))
        })
        .collect()
}

impl Session {
    pub(super) fn select_hero(&mut self, id: String, page: String) -> Result<Value, String> {
        if !matches!(
            self.page,
            Page::Home | Page::Gear | Page::Bag | Page::Progress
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
    if matches!(
        page,
        Page::Gear | Page::Progress | Page::Bag | Page::Forge | Page::Trial
    ) && reply["view"].is_object()
    {
        reply["view"]["hero_id"] = row["id"].clone();
        reply["view"]["hero_name"] = row["name"].clone();
        reply["view"]["busy_reason"] = row["busy_reason"].clone();
    }
    reply["home"]["heroes"] = Value::Array(rows);
}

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
    fn смена_показа_должна_оставить_основателя_и_кампанию_без_изменений() {
        let (mut s, other) = pair();
        s.founder = s.trails.company.companions[0].name.clone();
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
