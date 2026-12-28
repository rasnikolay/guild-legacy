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
        ("pass", "Дорога от ворот", Some(1))
    } else {
        ("complete", "Дорога гильдии", None)
    };
    let next = next.filter(|&route| trails.unlocked(route, 0));
    let mut text = match (next, retreat, first) {
        (Some(0), true, _) => "Отряд отступил. На воротах пока только черта порога. Во дворе снова собирают отряд.".to_owned(),
        (Some(0), false, _) => format!("«Проложу дорогу, по которой другие смогут вернуться домой», — обещает {} у ворот. На схеме пока только черта порога.",s.founder),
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
