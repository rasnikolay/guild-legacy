//! Одна контрольная встреча на подтверждение нового строя. Всё состояние в памяти.
use crate::lineup;
use guild_systems::{
    campaign::State,
    formation::Position,
    ids::HeroId,
    party_encounter::{Encounter, Enemy, Outcome},
    party_state::PartyState,
    roster::JoinFact,
    stats::Target,
};
use serde::Deserialize;
use serde_json::Value;
use std::num::NonZeroU128;

const STEP_LIMIT: u64 = 16;
const INVALID_ACTION: &str = "Передайте пять мест выбранного строя.";

pub struct Demo {
    party: PartyState,
    prefix: Option<String>,
    turns: u64,
}

impl Demo {
    pub fn new() -> Result<Self, String> {
        let source = State::new(NonZeroU128::MIN, "demo", "Отряд", "Участник 1")
            .map_err(|_| "Не удалось создать отряд.")?;
        let mut party =
            PartyState::migrate(&source, 1).map_err(|_| "Не удалось подготовить строй.")?;
        let fact = JoinFact::Confirmed {
            id: HeroId::new(2).ok_or("Неверный номер участника.")?,
            name: "Участник 2".into(),
        };
        party
            .join(party.snapshot().version, fact)
            .map_err(|_| "Не удалось добавить участника.")?;
        Ok(Self {
            party,
            prefix: None,
            turns: 0,
        })
    }

    pub fn view(&mut self, prefix: &str) -> Result<Value, String> {
        let mut screen = lineup::view(&self.party, prefix);
        let count = self.party.snapshot().formation.participants().count();
        let status = if self.turns == 0 {
            format!("В строю — {count}. Измените строй и подтвердите выбор для встречи.")
        } else {
            format!(
                "Встреча завершена. Ходов — {}, участников — {count}.",
                self.turns
            )
        };
        screen["_status"] = Value::String(status);
        self.prefix = (screen["locked"] == false).then(|| prefix.to_owned());
        Ok(screen)
    }

    pub fn apply(&mut self, prefix: &str, action: &Value) -> Result<(), String> {
        if self.prefix.as_deref() != Some(prefix) {
            return Err("Откройте строй заново.".into());
        }
        let input = action
            .as_object()
            .filter(|fields| fields.len() == 1)
            .and_then(|fields| fields.get("keys"))
            .ok_or(INVALID_ACTION)?;
        let keys: [Option<String>; Position::ALL.len()] =
            Deserialize::deserialize(input).map_err(|_| INVALID_ACTION)?;

        let mut draft = self.party.clone();
        lineup::apply(&mut draft, prefix, &keys)?;
        let turns = run_encounter(&mut draft)?;
        let saved = draft.snapshot();
        let generation = saved
            .version
            .generation
            .checked_add(1)
            .ok_or("Невозможно обновить версию отряда.")?;
        self.party = PartyState::restore(saved.clone(), generation)
            .map_err(|_| "Не удалось восстановить отряд после встречи.")?;
        self.turns = turns;
        self.prefix = None;
        Ok(())
    }
}

fn run_encounter(party: &mut PartyState) -> Result<u64, String> {
    let battle = party
        .begin(party.snapshot().version)
        .map_err(|_| "Не удалось начать встречу.")?;
    let enemy = Enemy {
        target: Target { hp: 18, shield: 0 },
        damage: 3,
    };
    let mut encounter = Encounter::new(battle, enemy, 20, STEP_LIMIT)
        .map_err(|_| "Не удалось подготовить встречу.")?;
    for turn in 1..=STEP_LIMIT {
        let frame = encounter
            .step()
            .ok_or("Встреча прервалась без результата.")?;
        let Some(result) = frame.finished else {
            continue;
        };
        let won = match result.outcome {
            Outcome::Victory => true,
            Outcome::Defeat => false,
            Outcome::StepLimit => break,
        };
        party
            .finish(result.ticket, won)
            .map_err(|_| "Не удалось подтвердить результат встречи.")?;
        return Ok(turn);
    }
    Err("Встреча не завершилась за отведённое число ходов.".into())
}

#[cfg(test)]
mod tests;
