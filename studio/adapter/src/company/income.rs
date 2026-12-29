//! Снимок хранит только завершённые циклы. Ни чтение, ни показ сводки не
//! вызывают выдачу, сортировку или зачёт владения.
mod tracking;
use guild_systems::{
    campaign::State,
    drops::atlas_data::{self, Departure, Offer},
    ids::{HeroId, ItemId},
    roster::company::payout::income::{Income, Mastery, Snapshot},
};
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};
use std::num::NonZeroU128;
pub use tracking::Tracking;
pub(crate) use tracking::{CHANGED, Group};

const BAD: &str = "Некорректная запись дохода отряда.";

#[derive(Clone, Debug, Eq, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct SavedIncome {
    campaign: Option<String>,
    slots: [Option<u64>; 5],
    wins: u64,
    losses: u64,
    xp: u64,
    gold: u64,
    metal: u64,
    auto_metal: u64,
    salvaged: u64,
    targets: u64,
    recent_ids: Vec<String>,
    mastery: Option<Vec<[[u64; 6]; 2]>>,
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    extra: Vec<[u64; 2]>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    healing: Option<Vec<[[u64; 4]; 2]>>,
}

pub fn capture(income: &Income) -> SavedIncome {
    let s = income.snapshot();
    SavedIncome {
        campaign: s.campaign.map(|id| id.to_string()),
        slots: s.slots.map(|slot| slot.map(HeroId::get)),
        wins: s.wins,
        losses: s.losses,
        xp: s.xp,
        gold: s.gold,
        metal: s.metal,
        auto_metal: s.auto_metal,
        salvaged: s.salvaged,
        targets: s.targets,
        healing: s
            .healing
            .as_ref()
            .map(|rows| rows.iter().map(|pair| pair.map(|h| h.counts())).collect()),
        recent_ids: s.recent_ids.iter().map(|id| id.get().to_string()).collect(),
        extra: s
            .mastery
            .as_ref()
            .filter(|rows| rows.iter().any(|row| row.extra != [0, 0]))
            .map(|rows| rows.iter().map(|row| row.extra).collect())
            .unwrap_or_default(),
        mastery: s
            .mastery
            .as_ref()
            .map(|rows| rows.iter().map(|m| [m.before, m.gained]).collect()),
    }
}

fn number(raw: String) -> Result<NonZeroU128, &'static str> {
    raw.parse::<NonZeroU128>()
        .ok()
        .filter(|n| n.to_string() == raw)
        .ok_or(BAD)
}

pub fn restore(saved: SavedIncome) -> Result<Income, &'static str> {
    let mut slots = [None; 5];
    for (slot, id) in slots.iter_mut().zip(saved.slots) {
        *slot = id.map(|n| HeroId::new(n).ok_or(BAD)).transpose()?;
    }
    let recent_ids = saved
        .recent_ids
        .into_iter()
        .map(|s| ItemId::new(number(s)?.get()).ok_or(BAD))
        .collect::<Result<_, _>>()?;
    if !saved.extra.is_empty()
        && (saved.extra.len() != saved.mastery.as_ref().map_or(0, Vec::len)
            || saved.extra.iter().all(|&row| row == [0, 0]))
    {
        return Err(BAD);
    }
    Income::restore(Snapshot {
        campaign: saved.campaign.map(number).transpose()?,
        slots,
        wins: saved.wins,
        losses: saved.losses,
        xp: saved.xp,
        gold: saved.gold,
        metal: saved.metal,
        auto_metal: saved.auto_metal,
        salvaged: saved.salvaged,
        targets: saved.targets,
        healing: saved.healing.map(|rows| {
            rows.into_iter()
                .map(|pair| pair.map(guild_systems::skills::Healing::from_counts))
                .collect()
        }),
        recent_ids,
        mastery: saved.mastery.map(|rows| {
            rows.into_iter()
                .enumerate()
                .map(|(i, [before, gained])| Mastery {
                    before,
                    gained,
                    extra: saved.extra.get(i).copied().unwrap_or_default(),
                })
                .collect()
        }),
    })
}

pub fn view(income: &Income, state: &State) -> Value {
    let s = income.snapshot();
    if s.campaign.is_some_and(|id| id != state.campaign) {
        return Value::Null;
    }
    let Ok(roster) = state.roster() else {
        return Value::Null;
    };
    let mut members = Vec::new();
    for (index, &id) in s.slots.iter().flatten().enumerate() {
        let Ok(person) = roster.hero(id) else {
            return Value::Null;
        };
        let healing = s.healing.as_ref().map(|rows| rows[index][1]);
        let mastery = s.mastery.as_ref().map(|rows| {
            let [basic, power, sweep, brace, cover, sunder] =
                rows[index].gained.map(|n| n.to_string());
            json!({"basic":basic,"power_strike":power,"sweep":sweep,"brace_hit":brace,
                   "cover":cover,"sunder":sunder,"mend":healing.map(|h|h.mastery.to_string())})
        });
        members.push(json!({"hero_id":id.get().to_string(),"name":super::identity::name(person),
            "xp":s.xp.to_string(),"mastery":mastery,"healing":healing.map(|h|json!({
                "given":h.given.to_string(),"received":h.received.to_string(),"uses":h.uses.to_string(),"mastery":h.mastery.to_string()}))}));
    }
    let recent_ids = s
        .recent_ids
        .iter()
        .map(|id| id.get().to_string())
        .collect::<Vec<_>>();
    json!({"cycles":income.cycles().to_string(),"wins":s.wins.to_string(),
        "losses":s.losses.to_string(),"gold":s.gold.to_string(),"metal":s.metal.to_string(),
        "auto_metal":s.auto_metal.to_string(),"loot":s.wins.to_string(),
        "salvaged":s.salvaged.to_string(),"kept":(s.wins-s.salvaged).to_string(),
        "targets":s.targets.to_string(),"recent_ids":recent_ids,"members":members})
}

/// Проверять между завершением и новой отправкой, когда прежняя точка уже снята.
pub fn gate(state: &State, departure: Departure) -> Result<(), String> {
    departure.pool()?;
    let key = departure.key;
    let variant = atlas_data::get(key.route, key.difficulty).ok_or(BAD)?;
    let offer = Offer::with_training(
        "repeat",
        &state.trails.history.wins,
        variant,
        state.skills.guild_drill,
        state.training_busy(),
        state.skills.training,
    )?;
    if !offer.repeat_reason.is_empty() {
        return Err(offer.repeat_reason.into());
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    use guild_systems::{
        campaign::FOUNDER,
        formation::{Formation, Roster},
        grants::CURRENT,
        roster::company::payout::Cycle,
        skills::Selection,
    };

    fn sample() -> (State, Formation) {
        let s = State::new(NonZeroU128::MAX, "test", "Г", "А").unwrap();
        let f = Formation::restore(
            [None, None, Some(FOUNDER), None, None],
            Roster {
                available: &[FOUNDER],
                limit: 1,
            },
        )
        .unwrap();
        (s, f)
    }

    fn departure(route: u8, difficulty: u8) -> Departure {
        Departure {
            key: CURRENT.latest(route, difficulty).unwrap(),
            completed: 0,
            goal: None,
        }
    }

    #[test]
    fn сводка_должна_сохранить_только_прирост_лечения_за_серию() {
        let (mut s, f) = sample();
        s.skills.training = true;
        s.skills.support.infirmary = true;
        let mend = Selection::from_ids([5, 0, 0]).unwrap();
        s.skills
            .credit_with_healing(FOUNDER, 1, 1, [0; 4], [0; 2], [5, 5, 1, 1], mend)
            .unwrap();
        let mut income = Income::start(&f, &s).unwrap();
        s.skills
            .credit_with_healing(FOUNDER, 2, 1, [0; 4], [0; 2], [3, 3, 1, 1], mend)
            .unwrap();
        income.record(1, &Cycle::Lost, &f, &s).unwrap();
        let saved = serde_json::to_value(capture(&income)).unwrap();
        let mut loaded = restore(serde_json::from_value(saved).unwrap()).unwrap();
        assert!(!loaded.record(1, &Cycle::Lost, &f, &s).unwrap());
        assert_eq!(loaded, income);
        let row = &view(&loaded, &s)["members"][0];
        assert_eq!(row["mastery"]["mend"], "1");
        assert_eq!(
            row["healing"],
            json!({"given":"3","received":"3","uses":"1","mastery":"1"})
        );
    }

    #[test]
    fn прежняя_сводка_не_должна_начислить_лечение_задним_числом() {
        let (mut s, f) = sample();
        let saved = serde_json::to_value(capture(&Income::start(&f, &s).unwrap())).unwrap();
        assert!(saved.get("healing").is_none());
        s.skills.training = true;
        s.skills.support.infirmary = true;
        let mut old = restore(serde_json::from_value(saved).unwrap()).unwrap();
        old.record(1, &Cycle::Lost, &f, &s).unwrap();
        assert!(view(&old, &s)["members"][0]["healing"].is_null());
    }

    #[test]
    fn просмотр_дохода_должен_сохранить_снимок_без_повторного_зачёта() {
        let (mut s, f) = sample();
        s.skills
            .credit(FOUNDER, 1, 1, [3, 0, 0, 0], Selection::default())
            .unwrap();
        let mut income = Income::start(&f, &s).unwrap();
        s.skills
            .credit(FOUNDER, 2, 1, [1, 0, 0, 0], Selection::default())
            .unwrap();
        income.record(1, &Cycle::Lost, &f, &s).unwrap();
        let bytes = serde_json::to_vec(&capture(&income)).unwrap();
        let loaded = restore(serde_json::from_slice(&bytes).unwrap()).unwrap();
        assert_eq!(loaded, income);
        loaded.validate(&f, &s).unwrap();
        s.skills
            .credit(FOUNDER, 3, 1, [2, 0, 0, 0], Selection::default())
            .unwrap();
        let before = s.clone();
        let first = view(&loaded, &s);
        assert_eq!(first["members"][0]["mastery"]["basic"], "1");
        assert_eq!(first["losses"], "1");
        assert_eq!(first["gold"], "0");
        assert_eq!(view(&loaded, &s), first);
        assert_eq!(s, before);
    }

    #[test]
    fn сводка_при_переносе_должна_отвергать_повтор_номера_вещи() {
        let (s, f) = sample();
        let mut data = capture(&Income::start(&f, &s).unwrap());
        data.wins = 2;
        data.gold = 10;
        data.xp = 50;
        data.recent_ids = vec!["2".into(), "2".into()];
        assert!(restore(data).is_err());
    }

    #[test]
    fn допуск_повтора_должен_учитывать_именно_выбранную_сложность() {
        let (mut s, _) = sample();
        let basic = departure(3, 0);
        let higher = departure(3, 1);
        s.trails.history.wins.insert(departure(0, 0).key, 1);
        s.trails.history.wins.insert(basic.key, 1);
        assert!(gate(&s, basic).is_ok());
        assert_eq!(
            gate(&s, higher).unwrap_err(),
            "Нужна победа на выбранной сложности."
        );
        s.trails.history.wins.insert(higher.key, 1);
        assert!(gate(&s, higher).is_ok());
    }

    #[test]
    fn допуск_повтора_должен_сохранить_условие_учений() {
        let (mut s, _) = sample();
        let d = departure(5, 0);
        s.trails.history.wins.insert(departure(4, 1).key, 1);
        s.trails.history.wins.insert(d.key, 1);
        assert_eq!(gate(&s, d).unwrap_err(), "Нужны учения гильдии.");
        s.skills.training = true;
        s.skills.guild_drill = true;
        assert!(gate(&s, d).is_ok());
    }

    #[test]
    fn вклад_серии_должен_различать_тёзок_по_местам_и_номерам() {
        use guild_systems::{campaign::Command, roster::company::Change};
        let (s, _) = sample();
        let other = HeroId::new(2).unwrap();
        let mut s = s
            .apply(s.revision, Command::Company(Change::Join(other)))
            .unwrap()
            .unwrap();
        s.founder = crate::company::identity::name(&s.trails.company.companions[0]).to_owned();
        let f = Formation::restore(
            [Some(other), None, Some(FOUNDER), None, None],
            Roster {
                available: &[FOUNDER, other],
                limit: 2,
            },
        )
        .unwrap();
        s.skills.schools.uses_by_hero.insert(FOUNDER, [23, 0]);
        let mut data = capture(&Income::start(&f, &s).unwrap());
        // Сохранённая серия из четырёх побед. После неё счётчик героя уже изменился.
        let reward = CURRENT.reward(departure(2, 0).key).unwrap();
        data.wins = 4;
        data.xp = reward.experience * data.wins;
        data.gold = reward.gold * data.wins;
        data.recent_ids = (3..=6).map(|id| id.to_string()).collect();
        data.mastery.as_mut().unwrap()[1][1][4] = 1;
        s.skills.schools.uses_by_hero.insert(FOUNDER, [26, 0]);
        let rows = view(&restore(data).unwrap(), &s);
        assert_eq!(rows["wins"], "4");
        assert_eq!(rows["gold"], "40");
        let members = &rows["members"];
        assert_eq!(members[0]["name"], members[1]["name"]);
        for (index, id, count) in [(0usize, "2", "0"), (1, "1", "1")] {
            assert_eq!(members[index]["hero_id"], id);
            assert_eq!(members[index]["mastery"]["cover"], count);
            assert_eq!(members[index]["xp"], "240");
        }
    }

    #[test]
    fn вклад_серии_не_должен_восстанавливать_зачёт_без_начального_снимка() {
        let (mut s, f) = sample();
        let mut data = capture(&Income::start(&f, &s).unwrap());
        data.mastery = None;
        data.wins = 1;
        let reward = CURRENT.reward(departure(7, 0).key).unwrap();
        data.xp = reward.experience;
        data.gold = reward.gold;
        data.recent_ids = vec!["2".into()];
        s.skills.schools.uses_by_hero.insert(FOUNDER, [24, 0]);
        let rows = view(&restore(data).unwrap(), &s);
        let member = &rows["members"][0];
        assert_eq!(member["xp"], "45");
        assert!(member["mastery"].is_null());
    }
}
