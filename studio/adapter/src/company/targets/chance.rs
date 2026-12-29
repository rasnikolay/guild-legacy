//! Сравниваем только одинаковые полные описания из доступных предложений.
//! Каждая победа даёт одну попытку независимо от числа участников.
use super::{Offer, State, Target, Value, atlas_data, json};

pub(super) fn forecast(o: &Offer, percent: u8, key: &str) -> Value {
    let guaranteed = percent == 100;
    let stable = !guaranteed
        && (1..=3).all(|step| {
            let Some(n) = o.wins.checked_add(step) else {
                return false;
            };
            atlas_data::table(o.grant, n).is_some_and(|table| {
                table
                    .entries()
                    .iter()
                    .copied()
                    .eq(o.loot.iter().map(|l| (l.spec, l.percent)))
            })
        });
    let success = stable.then(|| {
        // Округление до десятых процента только после возведения в степень.
        [1, 2, 3, 4].map(|n| {
            let total = 100u64.pow(n);
            let miss = u64::from(100 - percent).pow(n);
            ((total - miss) * 1000 + total / 2) / total
        })
    });
    let position = guaranteed
        .then(|| o.wins.checked_add(1).map(|n| n.to_string()))
        .flatten();
    json!({"key":key,"route_id":o.grant.route,"difficulty":o.grant.difficulty,"title":o.variant.title,"condition":o.variant.condition,
        "version":o.grant.version,"percent":percent,"guaranteed":guaranteed,
        "guarantee_number":position,"success_tenths":success,"repeat_reason":o.repeat_reason})
}

pub(super) fn actual(s: &State, t: &Target, attempt: u64) -> Option<Value> {
    let company = &s.trails.company;
    if company.targets.get(&attempt) != Some(t) {
        return None;
    }
    let d = s.target_departure(attempt)?;
    if d.key != t.key || d.goal != Some(t.spec) {
        return None;
    }
    let (end, grant) = if let Some(end) = s.last.filter(|end| end.attempt == attempt) {
        (end, s.trails.history.last_grant)
    } else {
        let row = company.previous.iter().find(|r| r.end.attempt == attempt)?;
        (row.end, row.grant.filter(|g| g.key == row.key))
    };
    // В серии первая защищённая находка может отличаться от последней выдачи.
    let current_find = end.encounter == guild_systems::campaign::ENCOUNTERS
        && !end.salvaged
        && end.reward.is_some_and(|item| {
            t.found == Some(item.id)
                && item.spec == t.spec
                && item.source == guild_systems::inventory::Source::Route
                && grant.is_some_and(|g| g.key == t.key && g.item_id == item.id)
                && s.inventory
                    .item(item.id)
                    .is_some_and(|v| v.issued() == item)
        });
    let (wins, targets) = if let Some(series) = company.series.orders.get(&attempt) {
        let snapshot = series.income.snapshot();
        (snapshot.wins, snapshot.targets)
    } else {
        (
            u64::from(end.reward.is_some()),
            u64::from(end.reward.is_some_and(|i| i.spec == t.spec)),
        )
    };
    Some(
        json!({"wins":wins.to_string(),"targets":targets.to_string(),"version":d.key.version,"current_find":current_find}),
    )
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::company::targets::{choices, receipt_for, select};
    use guild_systems::{
        campaign::{ENCOUNTERS, FOUNDER, Outcome},
        loadouts::Preset,
    };
    #[test]
    fn сложность_должна_менять_шанс_одной_и_той_же_цели() {
        let wins = [1, 2]
            .map(|id| (atlas_data::latest(id, 0).unwrap(), 1))
            .into_iter()
            .collect();
        let offer = |v| Offer::new("page", &wins, v, false, false).unwrap();
        let base = offer(atlas_data::get(2, 0).unwrap());
        let next = offer(atlas_data::RETINUE);
        let target = base.loot[0].spec;
        assert_ne!(target, next.loot[0].spec);
        for (o, expected) in [(&base, 271), (&next, 657)] {
            let item = o.loot.iter().find(|row| row.spec == target).unwrap();
            assert_eq!(o.select(&item.goal_key).unwrap().goal, Some(target));
            assert_eq!(
                forecast(o, item.percent, &item.goal_key)["success_tenths"][2],
                expected
            );
        }
    }
    fn state() -> State {
        let mut s = State::new(std::num::NonZeroU128::MIN, "test", "Г", "А").unwrap();
        for route in [0, 4] {
            s.trails
                .history
                .wins
                .insert(atlas_data::latest(route, 0).unwrap(), 1);
        }
        s
    }
    #[test]
    fn один_предмет_должен_сравниваться_по_числу_полных_побед() {
        let s = state();
        let rows = choices(&s, "page", FOUNDER, Preset::First);
        let row = rows
            .iter()
            .find(|r| r["route_id"] == 4 && r["percent"] == 35)
            .unwrap();
        let sources = row["sources"].as_array().unwrap();
        let source = |d| {
            sources
                .iter()
                .find(|r| r["route_id"] == 4 && r["difficulty"] == d)
                .unwrap()
        };
        assert_eq!(row["condition"], source(0)["condition"]);
        for d in [0, 1] {
            assert_eq!(
                source(d)["condition"],
                atlas_data::get(4, d).unwrap().condition
            );
        }
        assert_eq!(source(0)["success_tenths"], json!([350, 578, 725, 821]));
        assert_eq!(source(1)["success_tenths"], json!([500, 750, 875, 938]));
        for r in sources {
            let t = select(&s, "page", FOUNDER, r["key"].as_str().unwrap(), false).unwrap();
            assert_eq!(t.spec.base, 4);
            assert_eq!(
                t.spec,
                select(&s, "page", FOUNDER, row["key"].as_str().unwrap(), false)
                    .unwrap()
                    .spec
            );
            assert_eq!(r["version"], t.key.version);
        }
    }
    #[test]
    fn гарантия_не_должна_превращаться_в_независимые_попытки() {
        let mut s = state();
        s.trails
            .history
            .wins
            .insert(atlas_data::latest(0, 0).unwrap(), 5);
        let rows = choices(&s, "page", FOUNDER, Preset::First);
        let row = rows.iter().find(|r| r["route_id"] == 0).unwrap();
        let guarantee = row["sources"]
            .as_array()
            .unwrap()
            .iter()
            .find(|r| r["route_id"] == 0)
            .unwrap();
        assert_eq!(guarantee["guarantee_number"], "6");
        assert!(guarantee["success_tenths"].is_null());
        assert!(row["miss_three_percent"].is_null());
    }
    #[test]
    fn итог_должен_читать_только_свою_выдачу_даже_при_повторном_просмотре() {
        let mut s = state();
        let row = choices(&s, "page", FOUNDER, Preset::First).remove(0);
        let mut t = select(&s, "page", FOUNDER, row["key"].as_str().unwrap(), false).unwrap();
        let item = s.inventory.issue(t.spec).unwrap();
        t.found = Some(item.id);
        s.last = Some(Outcome {
            attempt: 9,
            encounter: ENCOUNTERS,
            steps: 90,
            reward: Some(item),
            salvaged: false,
        });
        s.trails.last_selection = Some(atlas_data::Departure {
            key: t.key,
            completed: 1,
            goal: Some(t.spec),
        });
        s.trails.company.targets.insert(9, t);
        let before = s.clone();
        let r = receipt_for(&s, "r", &t, 9);
        assert_eq!(r["actual"]["wins"], "1");
        assert_eq!(r["actual"]["targets"], "1");
        assert_eq!(r, receipt_for(&s, "r", &t, 9));
        assert!(actual(&s, &t, 8).is_none());
        assert_eq!(s, before);
    }
}
