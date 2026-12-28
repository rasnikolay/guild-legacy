//! Положение гильдии читаем по общим победам. Состав берём только из запрошенного итога.
use guild_systems::{
    campaign::{FOUNDER, State},
    formation::Formation,
};
use serde_json::{Value, json};

fn outcome(s: &State, attempt: u64) -> Option<(bool, Option<bool>)> {
    let company = &s.trails.company;
    let present = |team: &Formation| team.participants().any(|id| id == FOUNDER);
    if let Some(end) = s.last.filter(|end| end.attempt == attempt) {
        return Some((
            end.reward.is_some(),
            company.last_team.as_ref().map(|(team, _)| present(team)),
        ));
    }
    let row = company
        .previous
        .iter()
        .find(|row| row.end.attempt == attempt)?;
    Some((row.end.reward.is_some(), Some(present(&row.team.0))))
}

pub fn view(s: &State, attempt: Option<u64>) -> Value {
    let trails = &s.trails;
    let (stage, title, text, next) = if trails.completed(1, 0).is_some_and(|n| n > 0) {
        (
            "complete",
            "Дорога через горы",
            "Гильдия прошла Каменные своды и Высокий перевал. Теперь можно выбрать новый путь на карте.",
            None,
        )
    } else if trails.completed(0, 0).is_some_and(|n| n > 0) && trails.unlocked(1, 0) {
        (
            "pass",
            "За сводами",
            "Дорога к Высокому перевалу открыта. Проведите отряд через перевал, чтобы выйти к Затопленной роще.",
            Some(1),
        )
    } else {
        (
            "vaults",
            "Первый путь гильдии",
            "Дорогу в горы преграждают Каменные своды. Пройдите три зала, чтобы открыть путь к Высокому перевалу.",
            Some(0),
        )
    };
    let result = attempt.and_then(|n| outcome(s, n));
    let founder_present = result.and_then(|(_, present)| present);
    let role = super::identity::role(s, FOUNDER);
    let text = match result {
        Some((false, _)) => format!("Отряд отступил. {text}"),
        Some((true, Some(true))) => format!("{} в составе победившего отряда. {text}", s.founder),
        Some((true, Some(false))) => format!("Отряд победил без основателя. {text}"),
        _ => text.to_owned(),
    };
    json!({"founder_id":FOUNDER.get().to_string(),"name":s.founder,
        "level":s.progress.level().to_string(),"active_specialty":role["active_specialty"],
        "role":role,"founder_present":founder_present,"stage":stage,"title":title,"text":text,
        "next_route_id":next.filter(|&route|trails.unlocked(route,0)),"difficulty":0})
}
