//! Только подтверждённые данные одного сеанса. Владелец передаёт свежий префикс
//! на каждый показ, отзывает его при закрытии. После ошибки записи нужен новый
//! present перед show_error. Сеанс сверяет ревизию при исполнении команды.

use guild_systems::{
    assignments::{Assignments, AttemptId, Group},
    background::Background,
    campaign::{FOUNDER, State},
    elapsed::LIMIT_SECS,
    roster::Roster,
    settlement::{Report, Snapshot, StopReason},
};
use serde_json::{Value, json};

const STALE: &str = "Данные отрядов изменились. Откройте журнал заново.";

/// До первого задания достаточно назначений. Наличие состава само по себе
/// не означает, что фоновый учёт включён.
pub struct Confirmed<'a> {
    groups: &'a Assignments,
    progress: Option<Snapshot>,
    report: Value,
}

impl<'a> Confirmed<'a> {
    pub fn assignments(groups: &'a Assignments) -> Self {
        Self {
            groups,
            progress: None,
            report: json!({}),
        }
    }

    /// Формат начислений принадлежит владельцу T. Он передаёт только подпись
    /// уже подтверждённого итога, без обращения к текущему балансу.
    pub fn background<D: Clone, T: Clone>(
        job: &'a Background<D, T>,
        earned: impl FnOnce(&T) -> String,
    ) -> Self {
        let saved = job.snapshot();
        Self {
            groups: job.groups(),
            progress: Some(saved.progress),
            report: match saved.last {
                Some(report) => summary(&report, earned(&report.earned)),
                None => json!({}),
            },
        }
    }
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Action {
    /// Сначала подтвердить Stop. Вмешаться только если та же попытка
    /// осталась открыта после обработки последнего интервала.
    StopThenIntervene(AttemptId),
    ReturnControl {
        background: AttemptId,
        active: Option<AttemptId>,
    },
    /// После возврата или загрузки с паузой нужен отдельный Enable.
    Enable(AttemptId),
}

fn duration(seconds: u64) -> String {
    let hours = seconds / 3600;
    let minutes = seconds / 60 % 60;
    let seconds = seconds % 60;
    match (hours, minutes, seconds) {
        (0, 0, s) => format!("{s} с"),
        (0, m, 0) => format!("{m} мин"),
        (0, m, s) => format!("{m} мин {s} с"),
        (h, 0, 0) => format!("{h} ч"),
        (h, m, 0) => format!("{h} ч {m} мин"),
        (h, m, s) => format!("{h} ч {m} мин {s} с"),
    }
}

fn summary<T>(report: &Report<T>, earned: String) -> Value {
    let mut reason = vec![format!(
        "Лимит за перерыв — {}.",
        duration(report.limit_secs)
    )];
    match report.stop {
        Some(StopReason::Requested) => reason.push("Учёт остановлен по команде.".into()),
        Some(StopReason::Defeat) => reason.push("Задание остановлено после поражения.".into()),
        None => {}
    }
    if report.after_defeat_secs != 0 {
        reason.push(format!(
            "После поражения — {}.",
            duration(report.after_defeat_secs)
        ));
    }
    if report.excess_secs != 0 {
        reason.push(format!("Сверх лимита — {}.", duration(report.excess_secs)));
    }
    if report.clock_went_back {
        reason.push("Часы переведены назад. Повторное время не зачтено.".into());
    }
    json!({
        "elapsed": duration(report.elapsed_secs),
        "credited": duration(report.worked_secs),
        "discarded": duration(report.elapsed_secs.saturating_sub(report.worked_secs)),
        "completed": report.completed.to_string(),
        "earned": earned,
        "reason": reason.join(" "),
    })
}

struct Card {
    status: &'static str,
    label: &'static str,
    reason: &'static str,
    action: Option<Action>,
}

fn card(source: &Confirmed<'_>, group: Group) -> Card {
    let groups = source.groups.snapshot();
    let active = groups.active.as_ref().map(|a| a.attempt);
    let manual = groups.intervening;
    let mut card = Card {
        status: "Нет назначения",
        label: if group == Group::Active {
            "Вернуться к отряду"
        } else {
            "Вмешаться"
        },
        reason: "Отряд свободен.",
        action: None,
    };
    if source.groups.group(group).is_none() {
        if group == Group::Background && source.progress.is_some_and(|p| p.defeated) {
            card.status = "Задание завершено";
            card.reason = "После поражения отряд освобождён.";
        }
        return card;
    }
    if group == Group::Active && !manual {
        card.status = "Под вашим управлением";
        card.reason = "Пауза и скорость боя не меняют ход фонового задания.";
        return card;
    }
    let Some(point) = source.progress else {
        card.status = if group == Group::Active {
            "На паузе"
        } else {
            "Отряд назначен"
        };
        card.reason = "Состояние задания ещё не подтверждено.";
        return card;
    };
    if manual {
        if group == Group::Background && active.is_some() {
            card.status = "Под вашим управлением";
            card.reason = "Учёт времени приостановлен. Вернитесь к активному отряду.";
            return card;
        }
        if group == Group::Active {
            card.status = "Бой на паузе";
        } else {
            card.status = "Под вашим управлением";
            card.label = "Завершить вмешательство";
        }
        card.reason = "Учёт задания останется на паузе.";
        card.action = Some(Action::ReturnControl {
            background: point.attempt,
            active,
        });
    } else if let Some(start) = point.elapsed.interval_start() {
        card.status = if point.elapsed.confirmed_through() - start >= LIMIT_SECS {
            "Лимит перерыва исчерпан"
        } else {
            "Задание выполняется"
        };
        card.label = "Остановить учёт и вмешаться";
        card.reason = if active.is_some() {
            "Активный бой встанет на паузу."
        } else {
            "Учёт прервётся до ручного возобновления."
        };
        card.action = Some(Action::StopThenIntervene(point.attempt));
    } else {
        card.status = "Учёт на паузе";
        card.label = "Возобновить задание";
        card.reason = "Время паузы не засчитывается.";
        card.action = Some(Action::Enable(point.attempt));
    }
    card
}

fn members<'a>(
    state: &'a State,
    roster: &'a Roster,
    source: &Confirmed<'_>,
    group: Group,
) -> Result<Vec<&'a str>, &'static str> {
    source
        .groups
        .group(group)
        .into_iter()
        .flat_map(|a| &a.members)
        .map(|member| {
            if member.hero == FOUNDER {
                Ok(state.founder.as_str())
            } else {
                roster
                    .hero(member.hero)
                    .map(|h| h.name.as_str())
                    .map_err(|_| STALE)
            }
        })
        .collect()
}

fn check_prefix(prefix: &str) -> Result<(), &'static str> {
    if prefix.trim().is_empty() || prefix.contains(char::is_control) {
        return Err(STALE);
    }
    Ok(())
}

// В пределах одной попытки граница учёта может измениться до обновления
// экрана. От клиента принимаем только полное совпадение с текущим ключом.
fn key(
    state: &State,
    source: &Confirmed<'_>,
    prefix: &str,
    group: Group,
    action: Action,
) -> String {
    let target = match group {
        Group::Active => "active",
        Group::Background => "reserve",
    };
    let kind = match action {
        Action::StopThenIntervene(_) => "stop",
        Action::ReturnControl { .. } => "return",
        Action::Enable(_) => "enable",
    };
    let attempt = |group| source.groups.group(group).map_or(0, |a| a.attempt.get());
    let elapsed = source
        .progress
        .map(|point| point.elapsed)
        .unwrap_or_default();
    format!(
        "groups:{}:{}:{target}:{}:{}:{kind}:{}:{}:{prefix}",
        state.campaign,
        state.revision,
        attempt(Group::Active),
        attempt(Group::Background),
        elapsed.interval_start().unwrap_or_default(),
        elapsed.confirmed_through(),
    )
}

pub fn view(
    state: &State,
    roster: &Roster,
    source: &Confirmed<'_>,
    prefix: &str,
) -> Result<Value, &'static str> {
    check_prefix(prefix)?;
    let section = |group, title: &str| -> Result<Value, &'static str> {
        let card = card(source, group);
        let token = card
            .action
            .map(|a| key(state, source, prefix, group, a))
            .unwrap_or_default();
        let names = members(state, roster, source, group)?;
        Ok(json!({
            "title": title, "status": card.status, "members": names,
            "action": card.label, "key": token, "reason": card.reason,
        }))
    };
    let active = section(Group::Active, "Активный отряд")?;
    let reserve = section(Group::Background, "Фоновый отряд")?;
    Ok(json!({"active": active, "reserve": reserve, "report": source.report}))
}

/// Передать текущий префикс сеанса, а не его копию из представления.
/// Погашаем его до передачи команды даже при последующем отказе записи.
pub fn take_action(
    state: &State,
    source: &Confirmed<'_>,
    prefix: &mut Option<String>,
    token: &str,
) -> Result<Action, &'static str> {
    let current = prefix.as_deref().ok_or(STALE)?;
    check_prefix(current)?;
    for group in [Group::Active, Group::Background] {
        if let Some(action) = card(source, group).action
            && key(state, source, current, group, action) == token
        {
            *prefix = None;
            return Ok(action);
        }
    }
    Err(STALE)
}

#[cfg(test)]
mod tests {
    use super::*;
    use guild_systems::{
        assignments::Member,
        elapsed::Event,
        ids::HeroId,
        party_state::PartyState,
        roster::JoinFact,
        settlement::{Encounter, EncounterId, Evaluator, OnLoad, Outcome},
    };
    use std::{
        convert::Infallible,
        num::{NonZeroU64, NonZeroU128},
    };

    type Job = Background<(), u64>;

    fn member(hero: HeroId) -> Member {
        Member {
            hero,
            equipped: vec![],
        }
    }

    fn setup() -> (State, Roster, Job) {
        let state = State::new(NonZeroU128::MIN, "test", "Гильдия", "А").unwrap();
        let mut party = PartyState::migrate(&state, 1).unwrap();
        let id = HeroId::new(17).unwrap();
        party
            .join(
                party.snapshot().version,
                JoinFact::Confirmed {
                    id,
                    name: "Б".into(),
                },
            )
            .unwrap();
        let mut groups = Assignments::default();
        groups.start(Group::Active, vec![member(FOUNDER)]).unwrap();
        let job = Job::start(&groups, vec![member(id)], 0, ()).unwrap();
        (state, party.snapshot().roster.clone(), job)
    }

    struct Sample {
        defeat: Option<u64>,
    }

    impl Evaluator for Sample {
        type Reward = u64;
        type Earnings = u64;
        type Error = Infallible;

        fn encounter(&self, id: EncounterId) -> Result<Encounter<u64>, Infallible> {
            Ok(Encounter {
                id,
                duration_secs: NonZeroU64::new(60).unwrap(),
                elite: false,
                outcome: if self.defeat == Some(id.number) {
                    Outcome::Defeat
                } else {
                    Outcome::Victory(7)
                },
            })
        }

        fn accumulate(
            &self,
            total: &mut u64,
            _: EncounterId,
            reward: u64,
        ) -> Result<(), Infallible> {
            *total += reward;
            Ok(())
        }
    }

    fn advance(job: &mut Job, now: u64, event: Event, defeat: Option<u64>) {
        let pending = job.propose(now, event, &Sample { defeat }).unwrap();
        job.confirm(pending, |_, _, _| Ok::<_, Infallible>(()))
            .unwrap();
    }

    fn confirmed(job: &Job) -> Confirmed<'_> {
        Confirmed::background(job, u64::to_string)
    }

    #[test]
    fn журнал_должен_показать_составы_по_назначениям() {
        let (state, roster, job) = setup();
        let page = view(&state, &roster, &confirmed(&job), "a").unwrap();
        assert_eq!(page["active"]["members"], json!(["А"]));
        assert_eq!(page["reserve"]["members"], json!(["Б"]));
    }

    #[test]
    fn журнал_не_должен_создавать_отчёт_до_подтверждения() {
        let (state, roster, job) = setup();
        let _pending = job
            .propose(120, Event::Continue, &Sample { defeat: None })
            .unwrap();
        let source = Confirmed::background(&job, |_| panic!("нет начислений"));
        assert_eq!(
            view(&state, &roster, &source, "a").unwrap()["report"],
            json!({})
        );
    }

    #[test]
    fn отчёт_должен_показывать_только_последний_подтверждённый_интервал() {
        let (state, roster, mut job) = setup();
        advance(&mut job, 60, Event::Continue, None);
        advance(&mut job, 185, Event::Stop, None);
        let source = Confirmed::background(&job, |v| format!("{v} ед."));
        let page = view(&state, &roster, &source, "a").unwrap();
        assert_eq!(
            page["report"],
            json!({
                "elapsed": "2 мин 5 с", "credited": "2 мин 5 с", "discarded": "0 с",
                "completed": "2", "earned": "14 ед.",
                "reason": format!("Лимит за перерыв — {}. Учёт остановлен по команде.", duration(LIMIT_SECS)),
            })
        );
    }

    #[test]
    fn отчёт_должен_отделять_превышение_лимита_от_времени_после_поражения() {
        let (state, roster, mut job) = setup();
        advance(&mut job, LIMIT_SECS + 11, Event::Continue, Some(2));
        let page = view(&state, &roster, &confirmed(&job), "a").unwrap();
        let report = &page["report"];
        assert_eq!(report["credited"], "2 мин");
        assert_eq!(report["discarded"], duration(LIMIT_SECS + 11 - 120));
        let reason = report["reason"].as_str().unwrap();
        assert!(reason.contains(&format!("После поражения — {}", duration(LIMIT_SECS - 120))));
        assert!(reason.contains("Сверх лимита — 11 с"));
        assert_eq!(report["completed"], "2");
        assert_eq!(report["earned"], "7");
    }

    #[test]
    fn лимит_должен_относиться_к_текущему_перерыву_даже_при_прошлом_превышении() {
        let (state, roster, mut job) = setup();
        advance(&mut job, LIMIT_SECS, Event::Continue, None);
        let page = view(&state, &roster, &confirmed(&job), "a").unwrap();
        assert_eq!(page["reserve"]["status"], "Лимит перерыва исчерпан");
        advance(&mut job, LIMIT_SECS + 1, Event::NextInterval, None);
        let page = view(&state, &roster, &confirmed(&job), "b").unwrap();
        assert_eq!(page["reserve"]["status"], "Задание выполняется");
        assert_eq!(page["report"]["discarded"], "1 с");
    }

    #[test]
    fn журнал_не_должен_предлагать_действия_без_назначений() {
        let (state, roster, _) = setup();
        let groups = Assignments::default();
        let source = Confirmed::assignments(&groups);
        let page = view(&state, &roster, &source, "a").unwrap();
        for section in ["active", "reserve"] {
            assert_eq!(page[section]["key"], "");
            assert!(!page[section]["reason"].as_str().unwrap().is_empty());
        }
        assert_eq!(
            take_action(&state, &source, &mut Some("a".into()), ""),
            Err(STALE)
        );
    }

    #[test]
    fn поражение_должно_отозвать_ключ_и_сохранить_отчёт() {
        let (state, roster, mut job) = setup();
        let page = view(&state, &roster, &confirmed(&job), "a").unwrap();
        let old = page["reserve"]["key"].as_str().unwrap();
        advance(&mut job, 60, Event::Continue, Some(1));
        let source = confirmed(&job);
        let after = view(&state, &roster, &source, "a").unwrap();
        assert_eq!(after["reserve"]["key"], "");
        assert_eq!(after["report"]["completed"], "1");
        assert_eq!(
            take_action(&state, &source, &mut Some("a".into()), old),
            Err(STALE)
        );
    }

    #[test]
    fn вмешательство_должно_требовать_остановку_и_гасить_ключ_до_записи() {
        let (state, roster, job) = setup();
        let source = confirmed(&job);
        let page = view(&state, &roster, &source, "a").unwrap();
        let token = page["reserve"]["key"].as_str().unwrap();
        let mut prefix = Some("a".into());
        let background = job.groups().group(Group::Background).unwrap().attempt;
        assert_eq!(
            take_action(&state, &source, &mut prefix, token),
            Ok(Action::StopThenIntervene(background))
        );
        assert_eq!(take_action(&state, &source, &mut prefix, token), Err(STALE));
    }

    #[test]
    fn возврат_должен_относиться_к_приостановленному_отряду() {
        let (state, roster, mut job) = setup();
        advance(&mut job, 35, Event::Stop, None);
        job.intervene().unwrap();
        let source = confirmed(&job);
        let page = view(&state, &roster, &source, "a").unwrap();
        assert_eq!(page["active"]["status"], "Бой на паузе");
        assert_eq!(page["reserve"]["key"], "");
        let token = page["active"]["key"].as_str().unwrap();
        let background = job.groups().group(Group::Background).unwrap().attempt;
        let active = job.groups().group(Group::Active).unwrap().attempt;
        assert_eq!(
            take_action(&state, &source, &mut Some("a".into()), token),
            Ok(Action::ReturnControl {
                background,
                active: Some(active)
            })
        );
    }

    #[test]
    fn завершение_вмешательства_должно_быть_доступно_без_активного_отряда() {
        let (state, roster, _) = setup();
        let mut job = Job::start(&Assignments::default(), vec![member(FOUNDER)], 0, ()).unwrap();
        advance(&mut job, 0, Event::Stop, None);
        job.intervene().unwrap();
        let source = confirmed(&job);
        let page = view(&state, &roster, &source, "a").unwrap();
        assert_eq!(page["active"]["key"], "");
        let token = page["reserve"]["key"].as_str().unwrap();
        let background = job.groups().group(Group::Background).unwrap().attempt;
        assert_eq!(
            take_action(&state, &source, &mut Some("a".into()), token),
            Ok(Action::ReturnControl {
                background,
                active: None
            })
        );
    }

    #[test]
    fn пауза_после_загрузки_должна_требовать_явного_включения() {
        let (state, roster, job) = setup();
        let paused = Job::restore(job.snapshot(), OnLoad::Pause).unwrap();
        let source = confirmed(&paused);
        let page = view(&state, &roster, &source, "a").unwrap();
        let token = page["reserve"]["key"].as_str().unwrap();
        let attempt = job.groups().group(Group::Background).unwrap().attempt;
        assert_eq!(
            take_action(&state, &source, &mut Some("a".into()), token),
            Ok(Action::Enable(attempt))
        );
    }

    #[test]
    fn ключ_не_должен_пережить_смену_показа() {
        let (state, roster, job) = setup();
        let source = confirmed(&job);
        let page = view(&state, &roster, &source, "a").unwrap();
        let token = page["reserve"]["key"].as_str().unwrap();
        let mut prefix = Some("b".into());
        assert_eq!(take_action(&state, &source, &mut prefix, token), Err(STALE));
        assert_eq!(prefix.as_deref(), Some("b"));
    }

    #[test]
    fn ключ_не_должен_принимать_подмену_отряда() {
        let (state, roster, job) = setup();
        let source = confirmed(&job);
        let page = view(&state, &roster, &source, "a").unwrap();
        let token = page["reserve"]["key"]
            .as_str()
            .unwrap()
            .replace(":reserve:", ":active:");
        assert_eq!(
            take_action(&state, &source, &mut Some("a".into()), &token),
            Err(STALE)
        );
    }

    #[test]
    fn ключ_не_должен_пережить_новую_границу_учёта_в_той_же_попытке() {
        let (state, roster, mut job) = setup();
        let page = view(&state, &roster, &confirmed(&job), "a").unwrap();
        let token = page["reserve"]["key"].as_str().unwrap();
        advance(&mut job, 1, Event::Continue, None);
        assert_eq!(
            take_action(&state, &confirmed(&job), &mut Some("a".into()), token),
            Err(STALE)
        );
    }

    #[test]
    fn ключ_не_должен_переходить_на_другую_попытку_того_же_состава() {
        let (state, roster, job) = setup();
        let page = view(&state, &roster, &confirmed(&job), "a").unwrap();
        let token = page["reserve"]["key"].as_str().unwrap();
        let mut groups = Assignments::restore(job.groups().snapshot().clone()).unwrap();
        let old = groups.group(Group::Background).unwrap().clone();
        groups.finish(Group::Background, old.attempt).unwrap();
        let next = Job::start(&groups, old.members, 0, ()).unwrap();
        assert_eq!(
            take_action(&state, &confirmed(&next), &mut Some("a".into()), token),
            Err(STALE)
        );
    }
}
