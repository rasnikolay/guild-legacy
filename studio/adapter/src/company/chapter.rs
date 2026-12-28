//! Победы принадлежат гильдии. Состав и исход относятся к конкретной попытке.
use guild_systems::{
    campaign::{FOUNDER, State},
    drops::atlas_data,
    formation::Formation,
};
use serde_json::{Value, json};

struct ResultRow {
    won: bool,
    vaults: bool,
    founder: Option<bool>,
}

fn outcome(s: &State, attempt: u64) -> Option<ResultRow> {
    let company = &s.trails.company;
    let present = |team: &Formation| team.participants().any(|id| id == FOUNDER);
    let (end, key, founder) = if let Some(end) = s.last.filter(|end| end.attempt == attempt) {
        (
            end,
            s.trails.last_key()?,
            company.last_team.as_ref().map(|(team, _)| present(team)),
        )
    } else {
        let row = company
            .previous
            .iter()
            .find(|row| row.end.attempt == attempt)?;
        (row.end, row.key, Some(present(&row.team.0)))
    };
    Some(ResultRow {
        won: end.reward.is_some(),
        vaults: (key.route, key.difficulty) == (0, 0),
        founder,
    })
}

pub fn view(s: &State, attempt: Option<u64>) -> Value {
    let trails = &s.trails;
    let wins = trails.completed(0, 0);
    let result = attempt
        .or_else(|| s.last.map(|end| end.attempt))
        .and_then(|n| outcome(s, n));
    let founder_present = attempt.and_then(|_| result.as_ref()?.founder);
    let retreat = result.as_ref().is_some_and(|r| !r.won);
    let first = wins == Some(1)
        && result
            .as_ref()
            .is_some_and(|r| r.won && r.vaults && r.founder.is_some());
    let (stage, title, next) = if wins == Some(0) {
        ("vaults", "Первая черта", Some(0))
    } else if trails.unlocked(1, 0) && trails.completed(1, 0) == Some(0) {
        ("pass", "С той стороны ворот", Some(1))
    } else {
        ("complete", "Дорога гильдии", None)
    };
    let next = next.filter(|&route| trails.unlocked(route, 0));
    let mut text = match (next, retreat, first) {
        (Some(0), true, _) => "Отряд отступил. На воротах пока только черта порога. Во дворе снова собирают отряд.".to_owned(),
        (Some(0), false, _) => format!("«Проложу дорогу, по которой другие смогут вернуться домой», — обещает {} у ворот. На схеме пока только черта порога.",s.founder),
        (Some(1), true, _) => "Отряд отступил. У порога стрелку видно, издалека — ещё нет.".to_owned(),
        (Some(1), _, true) if attempt.is_none() => "На полях схемы знакомый почерк. «Я обещал дорогу домой. А как увидеть её с той стороны?» На внешней створке белая стрелка ведёт к порогу.".to_owned(),
        (Some(1), _, true) => "От черты порога на воротах протянулась дорога через три зала. Теперь по ней может выйти следующий отряд.".to_owned(),
        (_, true, _) => "Отряд отступил. На воротах осталась отметка пройденного пути.".to_owned(),
        _ => "На воротах отмечен пройденный путь.".to_owned(),
    };
    if let Some(route) = next.and_then(|r| atlas_data::get(r, 0)) {
        if next == Some(0) {
            text.push_str(&format!(" Пройдите три зала пути «{}».", route.title));
        } else {
            text.push_str(&format!(" Дальше открыт путь «{}».", route.title));
        }
    } else {
        text.push_str(" Выберите дальнейший маршрут.");
    }
    let role = super::identity::role(s, FOUNDER);
    json!({"founder_id":FOUNDER.get().to_string(),"name":s.founder,
        "level":s.progress.level().to_string(),"active_specialty":role["active_specialty"].as_str().unwrap_or_default(),
        "role":role,"founder_present":founder_present,"stage":stage,"title":title,"text":text,
        "next_route_id":next,"difficulty":0})
}

#[cfg(test)]
mod tests {
    use super::*;
    use guild_systems::{campaign::Command, ids::HeroId, room::Summary, roster::company::Change};

    fn new() -> State {
        State::new(std::num::NonZeroU128::MIN, "test", "Г", "Лада").unwrap()
    }

    fn step(s: &State, cmd: Command) -> State {
        s.apply(s.revision, cmd).unwrap().unwrap()
    }

    fn trip(s: &State, hero: HeroId, won: bool) -> State {
        use guild_systems::{
            campaign::mission::Mission,
            room::{Fatal, Impact, ThreatReport},
        };
        let mission = Mission::new(atlas_data::Departure {
            key: atlas_data::latest(0, 0).unwrap(),
            completed: s.trails.completed(0, 0).unwrap(),
            goal: None,
        })
        .unwrap();
        let mut s = step(
            s,
            Command::Dispatch(mission, [None, Some(hero), None, None, None]),
        );
        for _ in 0..if won { 3 } else { 1 } {
            s = step(
                &s,
                Command::TeamReport {
                    point: s.active.unwrap(),
                    won,
                    steps: 30,
                    reports: vec![(
                        hero,
                        Summary {
                            hero_hp: if won { 30 } else { 0 },
                            damage_taken: if won { 0 } else { 30 },
                            blocked: 0,
                            brace_blocked: 0,
                            interrupted: 0,
                            useful: [1, 0, 0, 0],
                        },
                    )],
                    threats: vec![ThreatReport {
                        pressure: Impact {
                            contacts: 1,
                            hp_loss: if won { 0 } else { 30 },
                            ..Default::default()
                        },
                        flank: Default::default(),
                        heavy: Default::default(),
                        fatal: (!won).then(|| Fatal {
                            actor_id: 1,
                            action_id: 1,
                            tick: 20,
                            threat: "pressure".into(),
                            phase: "opening".into(),
                        }),
                    }],
                    healing: vec![[0; 4]],
                    school_uses: vec![[0; 2]],
                },
            );
        }
        s
    }

    #[test]
    fn первая_черта_должна_назвать_основателя_и_только_доступный_путь() {
        let s = new();
        let v = view(&s, None);
        assert_eq!(v["stage"], "vaults");
        assert_eq!(v["next_route_id"], 0);
        assert_eq!(v["role"]["title"], "Мечник");
        assert_eq!(v["role"]["guild_role"], "Основатель");
        assert!(v["founder_present"].is_null());
        let text = v["text"].as_str().unwrap();
        assert!(text.contains(&s.founder));
        assert!(text.contains(atlas_data::get(0, 0).unwrap().title));
        assert!(!text.contains(atlas_data::get(1, 0).unwrap().title));
    }

    #[test]
    fn первая_черта_должна_оставить_цель_после_отступления() {
        let s = trip(&new(), FOUNDER, false);
        let v = view(&s, Some(s.last.unwrap().attempt));
        assert_eq!(v["founder_present"], true);
        assert_eq!(v["next_route_id"], 0);
        assert!(v["text"].as_str().unwrap().contains("отступил"));
    }

    #[test]
    fn первая_черта_должна_помнить_отступление_после_победы_соседей() {
        let ally = HeroId::new(2).unwrap();
        let s = step(&new(), Command::Company(Change::Join(ally)));
        let lost = trip(&s, FOUNDER, false);
        let prior = lost.last.unwrap().attempt;
        let s = trip(&lost, ally, true);
        let saved = s.clone();
        let v = view(&s, Some(s.last.unwrap().attempt));
        assert_eq!(v["founder_present"], false);
        let home = view(&s, None);
        assert!(home["text"].as_str().unwrap().contains("белая стрелка"));
        assert!(home["founder_present"].is_null());
        assert_eq!(v["next_route_id"], 1);
        assert!(v["text"].as_str().unwrap().contains("следующий отряд"));
        assert!(!v["text"].as_str().unwrap().contains(&s.founder));
        let old = view(&s, Some(prior));
        assert_eq!(old["founder_present"], true);
        assert_eq!(old["next_route_id"], 1);
        assert!(old["text"].as_str().unwrap().contains("отступил"));
        assert!(view(&s, Some(999))["founder_present"].is_null());
        assert_eq!(saved, s);
    }

    #[test]
    fn первая_черта_не_должна_приписывать_старую_победу_основателю() {
        let mut s = new();
        s.trails.history =
            guild_systems::grants::History::legacy([1, 0, 0], 0, 0, None, false, 1).unwrap();
        let v = view(&s, None);
        assert!(v["founder_present"].is_null());
        assert_eq!(v["stage"], "pass");
        assert!(
            v["text"]
                .as_str()
                .unwrap()
                .starts_with("На воротах отмечен")
        );
        s.trails.history =
            guild_systems::grants::History::legacy([2, 1, 0], 0, 0, None, false, 3).unwrap();
        let v = view(&s, None);
        assert_eq!(v["stage"], "complete");
        assert!(v["next_route_id"].is_null());
    }
}
