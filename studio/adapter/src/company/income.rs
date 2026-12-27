//! Снимок хранит только завершённые циклы. Ни чтение, ни показ сводки не
//! вызывают выдачу, сортировку или зачёт владения.
use guild_systems::{
    campaign::State,
    drops::atlas_data::{self, Departure, Offer},
    ids::{HeroId, ItemId},
    roster::company::payout::income::{Income, Mastery, Snapshot},
};
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};
use std::num::NonZeroU128;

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
        recent_ids: s.recent_ids.iter().map(|id| id.get().to_string()).collect(),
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
        recent_ids,
        mastery: saved.mastery.map(|rows| {
            rows.into_iter()
                .map(|[before, gained]| Mastery { before, gained })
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
        let mastery = s.mastery.as_ref().map(|rows| {
            let [basic, power, sweep, brace, cover, sunder] =
                rows[index].gained.map(|n| n.to_string());
            json!({"basic":basic,"power_strike":power,"sweep":sweep,"brace_hit":brace,
                   "cover":cover,"sunder":sunder})
        });
        members.push(json!({"hero_id":id.get().to_string(),"name":person.name,
            "xp":s.xp.to_string(),"mastery":mastery}));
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
}
