//! Разбор одного завершённого приёма. Сеанс передаёт снимок строя этой встречи
//! и подтверждённый Event::Resolved или Danger::last. У Report нет ключа встречи,
//! поэтому сверка мест не заменяет проверку происхождения отчёта в сеансе.

use guild_systems::{
    campaign::{FOUNDER, State},
    danger::{Counters, Hint, Motion, Outcome, Pattern, Phase, Report, Shape},
    formation::{Position, Slots},
    party_state::Snapshot,
};
use serde_json::{Value, json};

const INVALID: &str = "Запись приёма не соответствует встрече.";

/// Для области target — первая отмеченная позиция для подписи на поле.
/// Полный список целей остаётся в пояснении, в slots — исходные места без сдвига.
pub fn view(
    state: &State,
    party: &Snapshot,
    report: &Report,
    reduced_motion: bool,
) -> Result<Value, String> {
    let slots = names(state, party)?;
    let target = validate(report, &party.formation.slots())?;
    let warning = report.warning;
    let phase = match warning.phase {
        Phase::First => "Первая фаза",
        Phase::Second => "Вторая фаза",
    };
    let (motion, shape) = warning.pattern.signal();
    let signal = match motion {
        Motion::LowerHead => "Противник опускает голову.",
        Motion::RiseFromGround => "Земля вздымается под ногами.",
    };
    let (shape, explanation) = match shape {
        Shape::Lane => ("lane", format!("{signal} Дорожка указывает на цель.")),
        Shape::Area => (
            "area",
            format!("{signal} В области — {}.", places(&warning.targets)),
        ),
    };
    let frame = |label: &str, explanation: &str, response: &str| {
        json!({
            "label": label, "explanation": explanation, "response": response,
            "shape": shape, "target": target, "slots": slots,
        })
    };
    let window = "Отмечены все ответы, доступные хотя бы на миг после сигнала.";
    let (result, response) = outcome(report)?;
    let hint = match report.hint() {
        Hint::GuardTarget => "Включите стойку у героя под ударом.",
        Hint::InterruptDuringWindup => "Прервите подготовку до удара.",
        Hint::KeepActionReady => "Сохраните действие для ответа на сигнал.",
        Hint::NoHit => "",
    };
    Ok(json!({
        "phase": phase,
        "frames": [
            frame("Сигнал", &explanation, ""),
            frame("Окно решения", window, &available(&report.available)),
            frame("Итог", &result, &response),
        ],
        "hint": hint,
        "reduced_motion": reduced_motion,
    }))
}

fn names<'a>(
    state: &State,
    party: &'a Snapshot,
) -> Result<[&'a str; Position::ALL.len()], &'static str> {
    if state.campaign != party.campaign
        || party.roster.founder() != FOUNDER
        || party.roster.hero(FOUNDER).map_err(|_| INVALID)?.name != state.founder
    {
        return Err(INVALID);
    }
    let mut names = [""; Position::ALL.len()];
    for (name, id) in names.iter_mut().zip(party.formation.slots()) {
        if let Some(id) = id {
            let value = party.roster.hero(id).map_err(|_| INVALID)?.name.as_str();
            if value.trim().is_empty() || value.contains(char::is_control) {
                return Err(INVALID);
            }
            *name = value;
        }
    }
    Ok(names)
}

fn subset(actual: &Slots, expected: &Slots) -> bool {
    actual
        .iter()
        .zip(expected)
        .all(|(a, b)| a.is_none() || a == b)
}

fn validate(report: &Report, formation: &Slots) -> Result<usize, &'static str> {
    let warning = report.warning;
    let targets = &warning.targets;
    let ready = &report.available;
    let first = targets.iter().position(Option::is_some).ok_or(INVALID)?;
    if report.resolved_at <= warning.started_at
        || report.resolved_at > warning.contact_at
        || !subset(targets, formation)
        || !subset(&ready.guard, targets)
        || !subset(&ready.interrupt, formation)
        || (warning.pattern == Pattern::Directed && targets.iter().flatten().count() != 1)
        || (warning.pattern == Pattern::Group && ready.interrupt.iter().any(Option::is_some))
    {
        return Err(INVALID);
    }
    if let Outcome::Contact { hit, blocked } = &report.outcome
        && (report.resolved_at != warning.contact_at
            || !subset(hit, targets)
            || !subset(blocked, &ready.guard)
            || hit
                .iter()
                .zip(blocked)
                .any(|(a, b)| a.is_some() && b.is_some()))
    {
        return Err(INVALID);
    }
    Ok(first + 1)
}

fn places(slots: &Slots) -> String {
    slots
        .iter()
        .enumerate()
        .filter(|(_, slot)| slot.is_some())
        .map(|(index, _)| format!("№{}", index + 1))
        .collect::<Vec<_>>()
        .join(", ")
}

fn available(ready: &Counters) -> String {
    let mut answers = Vec::new();
    for (label, slots) in [("Стойка", &ready.guard), ("Прерывание", &ready.interrupt)]
    {
        if slots.iter().any(Option::is_some) {
            answers.push(format!("{label} — {}", places(slots)));
        }
    }
    if answers.is_empty() {
        "Ни один ответ не был доступен.".into()
    } else {
        answers.join("\n")
    }
}

fn outcome(report: &Report) -> Result<(String, String), &'static str> {
    match report.outcome {
        Outcome::Interrupted { by } => {
            let actor = report
                .available
                .interrupt
                .iter()
                .position(|id| *id == Some(by))
                .ok_or(INVALID)?;
            Ok((
                "Удар отменён.".into(),
                format!("Прерывание — №{}.", actor + 1),
            ))
        }
        Outcome::Contact { hit, blocked } => {
            let hits = places(&hit);
            let blocks = places(&blocked);
            // Выбывшая цель не попадает ни в один список. По отчёту нельзя
            // установить, отдавала ли она приказ до выбытия.
            if hits.is_empty() && blocks.is_empty() {
                return Ok(("К моменту удара целей не осталось.".into(), String::new()));
            }
            let result = if hits.is_empty() {
                "Попаданий нет.".into()
            } else {
                format!("Попадание — {hits}.")
            };
            let response = if blocks.is_empty() {
                "Удар прошёл без блока.".into()
            } else {
                format!("Блок в стойке — {blocks}.")
            };
            Ok((result, response))
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use guild_systems::{
        danger::{Action, Danger, Ready, Response},
        formation::{Formation, Roster},
        ids::HeroId,
        party_state::PartyState,
        roster::JoinFact,
    };
    use std::num::{NonZeroU32, NonZeroU128};

    fn party(slots: Slots) -> (State, Snapshot) {
        let state = State::new(NonZeroU128::MIN, "test", "Г", "А").unwrap();
        let mut party = PartyState::migrate(&state, 1).unwrap();
        let heroes = [FOUNDER, HeroId::new(2).unwrap(), HeroId::new(3).unwrap()];
        for (id, name) in [(heroes[1], "Б"), (heroes[2], "В")] {
            party
                .join(
                    party.snapshot().version,
                    JoinFact::Confirmed {
                        id,
                        name: name.into(),
                    },
                )
                .unwrap();
        }
        let mut data = party.snapshot().clone();
        data.formation = Formation::restore(
            slots,
            Roster {
                available: &heroes,
                limit: 3,
            },
        )
        .unwrap();
        (state, data)
    }

    fn trio() -> (State, Snapshot) {
        party([None, Some(FOUNDER), HeroId::new(2), None, HeroId::new(3)])
    }

    fn report(
        party: &Snapshot,
        pattern: Pattern,
        hp: u32,
        actions: &[(HeroId, Action)],
        status: impl Fn(u64, HeroId) -> Option<Ready>,
    ) -> Report {
        let mut danger = Danger::new(&party.formation, NonZeroU32::new(100).unwrap());
        danger
            .step(0, hp, Some(pattern), &[], |id| status(0, id))
            .unwrap();
        let warning = danger.pending().unwrap().warning;
        let commands: Vec<_> = actions
            .iter()
            .map(|&(actor, action)| Response {
                started_at: warning.started_at,
                actor,
                action,
            })
            .collect();
        for tick in 1..=warning.contact_at {
            let input = if tick == 1 { commands.as_slice() } else { &[] };
            danger
                .step(tick, hp, None, input, |id| status(tick, id))
                .unwrap();
            if let Some(report) = danger.last() {
                return *report;
            }
        }
        panic!("Отчёт не получен")
    }

    fn ready(_: u64, _: HeroId) -> Option<Ready> {
        Some(Ready {
            guard: true,
            interrupt: true,
        })
    }

    #[test]
    fn должен_сохранить_места_и_фазу_предупреждения_во_всех_кадрах() {
        let (state, data) = party([None, None, None, None, Some(FOUNDER)]);
        let result = report(&data, Pattern::Directed, 40, &[], ready);
        let screen = view(&state, &data, &result, true).unwrap();
        assert_eq!(screen["phase"], "Вторая фаза");
        assert_eq!(screen["reduced_motion"], true);
        let frames = screen["frames"].as_array().unwrap();
        assert_eq!(frames.len(), 3);
        for frame in frames {
            assert_eq!(frame["shape"], "lane");
            assert_eq!(frame["target"], 5);
            assert_eq!(frame["slots"], json!(["", "", "", "", "А"]));
        }
    }

    #[test]
    fn должен_предложить_только_одну_подсказку_при_двух_вариантах_ответа() {
        let (state, data) = party([None, None, None, None, Some(FOUNDER)]);
        let result = report(&data, Pattern::Directed, 100, &[], ready);
        let screen = view(&state, &data, &result, false).unwrap();
        assert_eq!(screen["frames"][0]["response"], "");
        assert_eq!(
            screen["frames"][1]["response"],
            "Стойка — №5\nПрерывание — №5"
        );
        assert_eq!(screen["hint"], "Включите стойку у героя под ударом.");
    }

    #[test]
    fn должен_различать_попадание_и_блок_в_одной_области() {
        let (state, data) = trio();
        let actions = [
            (FOUNDER, Action::Interrupt),
            (HeroId::new(2).unwrap(), Action::Guard),
        ];
        let result = report(&data, Pattern::Group, 100, &actions, ready);
        let screen = view(&state, &data, &result, false).unwrap();
        let frames = &screen["frames"];
        assert_eq!(screen["phase"], "Первая фаза");
        assert_eq!(frames[0]["shape"], "area");
        assert_eq!(frames[0]["target"], 2);
        assert_eq!(frames[0]["slots"], json!(["", "А", "Б", "", "В"]));
        assert!(
            frames[0]["explanation"]
                .as_str()
                .unwrap()
                .contains("№2, №3, №5")
        );
        assert_eq!(frames[1]["response"], "Стойка — №2, №3, №5");
        assert_eq!(frames[2]["explanation"], "Попадание — №2, №5.");
        assert_eq!(frames[2]["response"], "Блок в стойке — №3.");
    }

    #[test]
    fn должен_показать_отмену_и_исполнителя_без_смены_цели() {
        let (state, data) = trio();
        let action = (HeroId::new(3).unwrap(), Action::Interrupt);
        let result = report(&data, Pattern::Directed, 100, &[action], ready);
        let screen = view(&state, &data, &result, false).unwrap();
        let last = &screen["frames"][2];
        assert_eq!(last["target"], 2);
        assert_eq!(last["explanation"], "Удар отменён.");
        assert_eq!(last["response"], "Прерывание — №5.");
        assert_eq!(screen["hint"], "");
    }

    #[test]
    fn должен_учесть_краткую_готовность_без_выдуманного_действия() {
        let (state, data) = trio();
        let result = report(&data, Pattern::Directed, 100, &[], |tick, id| {
            Some(Ready {
                guard: false,
                interrupt: tick == 4 && id == FOUNDER,
            })
        });
        let screen = view(&state, &data, &result, false).unwrap();
        assert_eq!(screen["frames"][1]["response"], "Прерывание — №2");
        assert_eq!(screen["frames"][2]["response"], "Удар прошёл без блока.");
        assert_eq!(screen["hint"], "Прервите подготовку до удара.");
    }

    #[test]
    fn не_должен_считать_отклонённую_команду_ответом() {
        let (state, data) = trio();
        let result = report(
            &data,
            Pattern::Directed,
            100,
            &[(FOUNDER, Action::Guard)],
            |_, _| Some(Ready::default()),
        );
        let screen = view(&state, &data, &result, false).unwrap();
        assert_eq!(
            screen["frames"][1]["response"],
            "Ни один ответ не был доступен."
        );
        assert_eq!(screen["frames"][2]["response"], "Удар прошёл без блока.");
        assert_eq!(screen["hint"], "Сохраните действие для ответа на сигнал.");
    }

    #[test]
    fn не_должен_считать_выбытие_цели_блоком_или_прерыванием() {
        let (state, data) = trio();
        let result = report(
            &data,
            Pattern::Directed,
            100,
            &[(FOUNDER, Action::Guard)],
            |tick, id| {
                if tick > 1 && id == FOUNDER {
                    None
                } else {
                    ready(tick, id)
                }
            },
        );
        let screen = view(&state, &data, &result, false).unwrap();
        let last = &screen["frames"][2];
        assert_eq!(last["target"], 2);
        assert_eq!(last["explanation"], "К моменту удара целей не осталось.");
        assert_eq!(last["response"], "");
        assert_eq!(screen["hint"], "");
    }

    #[test]
    fn не_должен_совмещать_сведения_разных_кампаний() {
        let (state, mut data) = trio();
        let result = report(&data, Pattern::Directed, 100, &[], ready);
        data.campaign = NonZeroU128::new(2).unwrap();
        assert!(view(&state, &data, &result, false).is_err());
    }

    #[test]
    fn не_должен_показывать_контакт_раньше_срока() {
        let (state, data) = trio();
        let mut result = report(&data, Pattern::Directed, 100, &[], ready);
        result.resolved_at -= 1;
        assert!(view(&state, &data, &result, false).is_err());
    }

    #[test]
    fn не_должен_показывать_отчёт_для_другого_строя() {
        let (state, data) = trio();
        let result = report(&data, Pattern::Directed, 100, &[], ready);
        let (_, other) = party([None, HeroId::new(2), Some(FOUNDER), None, HeroId::new(3)]);
        assert!(view(&state, &other, &result, false).is_err());
    }

    #[test]
    fn не_должен_приписывать_прерывание_недоступному_участнику() {
        let (state, data) = trio();
        let mut result = report(&data, Pattern::Directed, 100, &[], |_, _| {
            Some(Ready::default())
        });
        result.outcome = Outcome::Interrupted { by: FOUNDER };
        assert!(view(&state, &data, &result, false).is_err());
    }

    #[test]
    fn не_должен_показывать_противоречивый_итог() {
        let (state, data) = trio();
        let mut result = report(&data, Pattern::Directed, 100, &[], ready);
        result.outcome = Outcome::Contact {
            hit: result.warning.targets,
            blocked: result.warning.targets,
        };
        assert!(view(&state, &data, &result, false).is_err());
    }
}
