//! Два завершённых приёма одной репетиции. Кадры листает сама сцена.
use guild_systems::{
    campaign::{FOUNDER, State},
    danger::{Action, Danger, Event, Outcome, Pattern, Ready, Rejection, Response},
    formation::{Actor, Selection},
    ids::HeroId,
    party_state::{PartyState, Snapshot},
    roster::JoinFact,
};
use serde_json::{Value, json};
use std::num::{NonZeroU32, NonZeroU128};

const SETUP: &str = "Не удалось подготовить учебный отряд.";
const INVALID: &str = "Не удалось подтвердить результат приёма.";

pub struct Demo {
    examples: [Value; 2],
    shown: Option<String>,
}

impl Demo {
    pub fn new() -> Result<Self, String> {
        let state = State::new(NonZeroU128::MIN, "demo", "Отряд", "А").map_err(|_| SETUP)?;
        let mut party = PartyState::migrate(&state, 1).map_err(|_| SETUP)?;
        let second = HeroId::new(2).ok_or(SETUP)?;
        party
            .join(
                party.snapshot().version,
                JoinFact::Confirmed {
                    id: second,
                    name: "Б".into(),
                },
            )
            .map_err(|_| SETUP)?;
        party
            .select(
                party.snapshot().version,
                Selection {
                    actor: Actor::Player,
                    expected: party.snapshot().formation.slots(),
                    proposed: [Some(FOUNDER), None, None, Some(second), None],
                },
            )
            .map_err(|_| SETUP)?;

        let party = party.snapshot();
        let max_hp = NonZeroU32::new(100).ok_or(SETUP)?;
        let mut danger = Danger::new(&party.formation, max_hp);
        let mut record =
            |hp, pattern, action| play(&state, party, &mut danger, hp, pattern, action);
        Ok(Self {
            examples: [
                record(max_hp.get(), Pattern::Group, Action::Interrupt)?,
                record(40, Pattern::Directed, Action::Guard)?,
            ],
            shown: None,
        })
    }

    pub fn view(&mut self, prefix: &str) -> Result<Value, String> {
        self.shown = Some(prefix.to_owned());
        Ok(self.examples[0].clone())
    }

    pub fn apply(&mut self, prefix: &str, action: &Value) -> Result<(), String> {
        if self.shown.as_deref() != Some(prefix) || action != &json!({"key": "next"}) {
            return Err("Команда недоступна для этого разбора.".into());
        }
        self.shown = None;
        self.examples.swap(0, 1);
        Ok(())
    }
}

fn play(
    state: &State,
    party: &Snapshot,
    danger: &mut Danger,
    hp: u32,
    pattern: Pattern,
    action: Action,
) -> Result<Value, String> {
    let start = match danger.last() {
        Some(report) => report.resolved_at.checked_add(1).ok_or(INVALID)?,
        None => 0,
    };
    let ready = |_| {
        Some(Ready {
            guard: true,
            interrupt: true,
        })
    };
    let signal = danger
        .step(start, hp, Some(pattern), &[], ready)
        .map_err(|_| INVALID)?;
    let Some(Event::Started(warning)) = signal.event else {
        return Err(INVALID.into());
    };

    // Последний шаг окна ещё принимает команду. Срок задаёт сам сигнал.
    for tick in start + 1..warning.contact_at {
        danger
            .step(tick, hp, None, &[], ready)
            .map_err(|_| INVALID)?;
    }
    let response = Response {
        started_at: warning.started_at,
        actor: FOUNDER,
        action,
    };
    let frame = danger
        .step(warning.contact_at, hp, None, &[response], ready)
        .map_err(|_| INVALID)?;
    let Some(Event::Resolved(report)) = frame.event else {
        return Err(INVALID.into());
    };
    let answer = match (action, frame.replies.as_slice(), report.outcome) {
        (Action::Interrupt, [Err(Rejection::Unavailable)], Outcome::Contact { hit, .. })
            if hit.contains(&Some(FOUNDER)) =>
        {
            "прерывание недоступно"
        }
        (Action::Guard, [Ok(())], Outcome::Contact { blocked, .. })
            if blocked.contains(&Some(FOUNDER)) =>
        {
            "стойка сработала"
        }
        _ => return Err(INVALID.into()),
    };
    let mut screen = crate::signals::view(state, party, &report, false)?;
    let phase = screen["phase"].as_str().ok_or(INVALID)?;
    screen["_status"] = Value::String(format!("{phase} · {answer}"));
    Ok(screen)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn должен_показать_подсказку_после_неверного_ответа() {
        let screen = Demo::new().unwrap().view("a").unwrap();
        assert_eq!(screen["frames"][0]["shape"], "area");
        assert_eq!(screen["frames"][2]["response"], "Удар прошёл без блока.");
        assert_eq!(screen["hint"], "Включите стойку у героя под ударом.");
        assert_eq!(screen["_status"], "Первая фаза · прерывание недоступно");
    }

    #[test]
    fn должен_показать_успешный_блок_в_другой_фазе() {
        let mut demo = Demo::new().unwrap();
        demo.view("a").unwrap();
        demo.apply("a", &json!({"key": "next"})).unwrap();
        let screen = demo.view("b").unwrap();
        assert_eq!(screen["frames"][0]["shape"], "lane");
        assert_eq!(screen["frames"][2]["response"], "Блок в стойке — №1.");
        assert_eq!(screen["hint"], "");
        assert_eq!(screen["_status"], "Вторая фаза · стойка сработала");
    }

    #[test]
    fn не_должен_принимать_повторную_команду_одного_экрана() {
        let mut demo = Demo::new().unwrap();
        let next = json!({"key": "next"});
        let first = demo.view("a").unwrap();
        demo.apply("a", &next).unwrap();
        assert!(demo.apply("a", &next).is_err());
        demo.view("b").unwrap();
        demo.apply("b", &next).unwrap();
        assert_eq!(demo.view("c").unwrap(), first);
    }

    #[test]
    fn не_должен_принимать_подмену_результата_в_команде() {
        let mut demo = Demo::new().unwrap();
        let first = demo.view("a").unwrap();
        let action = json!({"key": "next", "hint": ""});
        assert!(demo.apply("a", &action).is_err());
        assert_eq!(demo.view("b").unwrap(), first);
    }

    #[test]
    fn не_должен_менять_пример_по_команде_старого_экрана() {
        let mut demo = Demo::new().unwrap();
        let first = demo.view("a").unwrap();
        demo.view("b").unwrap();
        assert!(demo.apply("a", &json!({"key": "next"})).is_err());
        assert_eq!(demo.view("c").unwrap(), first);
    }
}
