//! Назначение уже проверило исследования, заточку и владение. Здесь сохраняется
//! только действующий выбор в порядке строя, без ссылок на изменяемый набор.
use super::*;
use guild_systems::ids::HeroId;
use serde::{Deserialize, Serialize};

const RALLY_TICKS: u64 = 30;

pub const SPECIALIZATION_RULES: u8 = 7;

#[derive(Clone, Copy, Debug, Eq, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum Specialization {
    Rescue,
    Finish,
    Rally,
    Relay,
}

pub(super) type Choices = [Option<Specialization>; 3];

impl Plan {
    pub fn with_specializations(
        mut self,
        choices: Vec<(HeroId, Specialization)>,
    ) -> Result<Self, String> {
        if choices.is_empty() {
            return Ok(self);
        }
        if !matches!(self.rules_version, TACTICS_RULES | SUPPORT_RULES)
            || self.specializations.is_some()
        {
            return Err("Для специализаций нужен новый тактический план.".into());
        }
        let mut slots = [None; 3];
        for (id, choice) in choices {
            let (index, build) = self
                .build
                .into_iter()
                .chain(self.allies.iter().map(|a| a.build))
                .enumerate()
                .find(|(_, b)| b.hero_id == id)
                .ok_or("Специализация вне строя.")?;
            let skill = match choice {
                Specialization::Rescue | Specialization::Rally => Secondary::Cover,
                Specialization::Finish | Specialization::Relay => Secondary::Sunder,
            };
            if build.secondary != Some(skill) || slots[index].replace(choice).is_some() {
                return Err("Повторный или несовместимый выбор специализации.".into());
            }
        }
        self.specializations = Some(slots);
        if self.rules_version != SUPPORT_RULES {
            self.rules_version = SPECIALIZATION_RULES;
        }
        Ok(self)
    }

    pub(super) fn tactical(&self) -> bool {
        matches!(
            self.rules_version,
            TACTICS_RULES | SPECIALIZATION_RULES | SUPPORT_RULES
        )
    }
}

#[derive(Default, Clone, Copy)]
pub(super) struct Effects {
    pub choice: Option<Specialization>,
    spent: bool,
    rally_pending: bool,
    discounted: bool,
    missed: bool,
    relay: Option<u64>,
}

impl Effects {
    pub fn describe(&self, view: &mut Value) {
        if let Some(choice) = self.choice {
            view["specialization"] = json!(choice);
            if matches!(choice, Specialization::Rally | Specialization::Relay) {
                view["specialization_spent"] = self.spent.into();
            }
        }
        if self.rally_pending {
            view["rally_pending"] = true.into();
        }
        if let Some(action) = self.relay {
            view["relay_action_id"] = action.into();
        }
    }

    // Контакты этого шага обрабатываются перед выбором приёма. После выбора
    // уже нельзя заменить начатый замах ускоренным вторичным приёмом.
    pub fn note_decision(&mut self, tick: u64, until: u64) {
        self.missed = tick < until && until - tick <= RALLY_TICKS;
    }

    // Общая отметка скидки не даёт применить два ускорения к одному откату.
    pub(super) fn reduce_current(&mut self, tick: u64, until: &mut u64) -> u64 {
        if self.discounted || self.rally_pending || *until <= tick {
            return 0;
        }
        let saved = (*until - tick).min(RALLY_TICKS);
        *until -= saved;
        self.discounted = true;
        saved
    }

    pub fn cooldown(&mut self) -> u64 {
        self.missed = false;
        self.discounted = std::mem::take(&mut self.rally_pending);
        SECONDARY_TICKS - if self.discounted { RALLY_TICKS } else { 0 }
    }

    pub fn basic_bonus(&mut self, hp: u32, damage: u32) -> Option<(u64, u32)> {
        if hp == 0 {
            return None;
        }
        self.relay
            .take()
            .map(|action| (action, hp.saturating_sub(damage).min(3)))
    }
}

impl Snapshot {
    pub(super) fn rally(&mut self, source: u32, index: usize, tick: u64, event: &mut Value) {
        let Some(owner) = self.heroes.iter().position(|h| h.actor == source) else {
            return;
        };
        let effect = self.heroes[owner].effects;
        let h = &mut self.heroes[index];
        if effect.choice != Some(Specialization::Rally)
            || effect.spent
            || h.hero.hp == 0
            || h.build.and_then(|b| b.secondary).is_none()
            || h.effects.rally_pending
            || (h.secondary_until >= tick && h.effects.discounted)
        {
            return;
        }
        if h.secondary_until > tick && !h.effects.missed {
            let saved = h.effects.reduce_current(tick, &mut h.secondary_until);
            if !event.is_null() {
                event["rally_ticks"] = saved.into();
            }
        } else {
            h.effects.rally_pending = true;
            if !event.is_null() {
                event["rally_pending"] = true.into();
            }
        }
        self.heroes[owner].effects.spent = true;
    }

    pub(super) fn relay(&mut self, index: usize, action: u64, event: Option<&mut Value>) {
        let owner = &self.heroes[index];
        if owner.effects.choice != Some(Specialization::Relay) || owner.effects.spent {
            return;
        }
        let Some((recipient, _)) = self
            .heroes
            .iter()
            .enumerate()
            .filter(|(i, h)| *i != index && h.hero.hp > 0)
            .min_by_key(|(_, h)| (owner.slot.abs_diff(h.slot), h.slot))
        else {
            return;
        };
        let h = &mut self.heroes[recipient];
        if h.effects.relay.is_some() {
            return;
        }
        h.effects.relay = Some(action);
        if let Some(event) = event {
            event["relay_actor_id"] = h.actor.into();
        }
        self.heroes[index].effects.spent = true;
    }
}
