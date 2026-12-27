//! Условное время меняют только команды. Между показами хранится целиком
//! подтверждённый снимок назначения, включая общий итог и последний отчёт.

use crate::groups::{self, Action, Confirmed};
use guild_systems::{
    assignments::{Assignments, Group, Member},
    background::{Background, Snapshot},
    campaign::State,
    elapsed::{Event, LIMIT_SECS},
    ids::HeroId,
    inventory::Item,
    party_state::PartyState,
    roster::{JoinFact, Roster},
    settlement::{Encounter, EncounterId, Evaluator, OnLoad, Outcome},
};
use serde_json::Value;
use std::num::{NonZeroU64, NonZeroU128};

const SETUP: &str = "Не удалось подготовить отряды.";
const STALE: &str = "Команда устарела. Откройте журнал заново.";
const FAILED: &str = "Не удалось подтвердить задание.";
const ENCOUNTER_SECS: u64 = 15 * 60;
const PAUSE_SECS: u64 = 60 * 60;

type Job = Background<u64, u64>;

pub struct Demo {
    state: State,
    roster: Roster,
    saved: Snapshot<u64, u64>,
    prefix: Option<String>,
    status: &'static str,
}

impl Demo {
    pub fn new() -> Result<Self, String> {
        let mut state = State::new(NonZeroU128::MIN, "groups", "Гильдия", "Первый участник")
            .map_err(|_| SETUP)?;
        let mut party = PartyState::migrate(&state, 1).map_err(|_| SETUP)?;
        let hero = HeroId::new(2).ok_or(SETUP)?;
        party
            .join(
                party.snapshot().version,
                JoinFact::Confirmed {
                    id: hero,
                    name: "Второй участник".into(),
                },
            )
            .map_err(|_| SETUP)?;
        party.begin(party.snapshot().version).map_err(|_| SETUP)?;
        let party = party.snapshot();
        state.revision = party.version.revision;
        let active = Assignments::restore(party.assignments.clone()).map_err(|_| SETUP)?;
        let reserve = Member {
            hero,
            equipped: party
                .inventory
                .equipped(hero)
                .ok_or(SETUP)?
                .items()
                .map(Item::id)
                .collect(),
        };
        let mut job = Job::start(&active, vec![reserve], 0, 0).map_err(|_| SETUP)?;
        // Закрываем разрешённый перерыв и начинаем следующий с той же границы.
        settle(&mut job, LIMIT_SECS + ENCOUNTER_SECS, Event::NextInterval)?;
        Ok(Self {
            state,
            roster: party.roster.clone(),
            saved: job.snapshot(),
            prefix: None,
            status: "Перерыв учтён. Задание продолжается.",
        })
    }

    fn restore(&self) -> Result<Job, String> {
        // Continue сохраняет и действующий учёт, и уже установленную паузу.
        Job::restore(self.saved.clone(), OnLoad::Continue).map_err(|_| FAILED.into())
    }

    pub fn view(&mut self, prefix: &str) -> Result<Value, String> {
        self.prefix = None;
        let job = self.restore()?;
        let source = Confirmed::background(&job, |earned| format!("{earned} ед."));
        let mut page = groups::view(&self.state, &self.roster, &source, prefix)?;
        page["_status"] = format!("{} Всего получено {} ед.", self.status, self.saved.data).into();
        self.prefix = Some(prefix.to_owned());
        Ok(page)
    }

    pub fn apply(&mut self, prefix: &str, action: &Value) -> Result<(), String> {
        if self.prefix.as_deref() != Some(prefix) {
            return Err(STALE.into());
        }
        let key = action
            .as_object()
            .filter(|fields| fields.len() == 1)
            .and_then(|fields| fields.get("key"))
            .and_then(Value::as_str)
            .ok_or(STALE)?;
        let mut job = self.restore()?;
        let source = Confirmed::background(&job, u64::to_string);
        let command = groups::take_action(&self.state, &source, &mut self.prefix, key)?;
        let revision = self.state.revision.checked_add(1).ok_or(FAILED)?;
        let through = self.saved.progress.elapsed.confirmed_through();
        let status = match command {
            Action::StopThenIntervene(attempt) => {
                let now = through.checked_add(ENCOUNTER_SECS).ok_or(FAILED)?;
                settle(&mut job, now, Event::Stop)?;
                if job
                    .groups()
                    .group(Group::Background)
                    .is_some_and(|a| a.attempt == attempt)
                {
                    job.intervene().map_err(|_| FAILED)?;
                    "Вы управляете фоновым отрядом. Учёт на паузе."
                } else {
                    "Задание завершено до вмешательства."
                }
            }
            Action::ReturnControl { .. } => {
                job.return_control().map_err(|_| FAILED)?;
                "Вы вернулись к активному отряду. Учёт на паузе."
            }
            Action::Enable(_) => {
                let now = through.checked_add(PAUSE_SECS).ok_or(FAILED)?;
                settle(&mut job, now, Event::Enable)?;
                "Учёт возобновлён. Время паузы исключено."
            }
        };
        self.saved = job.snapshot();
        self.state.revision = revision;
        self.status = status;
        Ok(())
    }
}

fn settle(job: &mut Job, now: u64, event: Event) -> Result<(), String> {
    let pending = job.propose(now, event, &Exercise).map_err(|_| FAILED)?;
    job.confirm(pending, |balance, _, report| {
        balance.checked_add(report.earned).ok_or(FAILED)
    })
    .map_err(|_| FAILED)?;
    Ok(())
}

// Время, лимит и нумерацию встреч ведёт Settlement внутри Background.
// Условны только длительность и результат каждой встречи.
struct Exercise;

impl Evaluator for Exercise {
    type Reward = u64;
    type Earnings = u64;
    type Error = &'static str;

    fn encounter(&self, id: EncounterId) -> Result<Encounter<u64>, Self::Error> {
        Ok(Encounter {
            id,
            duration_secs: NonZeroU64::new(ENCOUNTER_SECS).ok_or(FAILED)?,
            elite: false,
            outcome: Outcome::Victory(3),
        })
    }

    fn accumulate(&self, total: &mut u64, _: EncounterId, reward: u64) -> Result<(), Self::Error> {
        *total = total.checked_add(reward).ok_or(FAILED)?;
        Ok(())
    }
}

#[cfg(test)]
#[path = "groups/tests.rs"]
mod tests;
