//! Исследование и доступность набора проверяет кампания. Входом в бой служат
//! явный выбор и уже надетые вещи, а не содержимое склада на момент загрузки.
use super::*;
use guild_systems::{ids::HeroId, inventory::Slot};
use serde::{Deserialize, Serialize};

#[derive(Clone, Copy, Debug, Eq, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum Pair {
    Guard,
    Tempo,
}

#[derive(Clone, Debug, Eq, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub(super) struct Stamp {
    version: u8,
    hero_id: String,
    pair: Pair,
    item_ids: [String; 2],
}

impl Pair {
    fn stamp(self, hero: HeroId, stats: &Stats) -> Result<Stamp, String> {
        let slots = match self {
            Self::Guard => [Slot::Chest, Slot::Boots],
            Self::Tempo => [Slot::Blade, Slot::Gloves],
        };
        let [a, b] = slots.map(|slot| {
            stats
                .equipment()
                .get(slot)
                .filter(|item| item.level() >= 1)
                .map(|item| item.id())
        });
        let (Some(a), Some(b)) = (a, b) else {
            return Err("Для связки нужны две надетые заточенные вещи.".into());
        };
        if a == b {
            return Err("Для связки нужны разные вещи.".into());
        }
        Ok(Stamp {
            version: 1,
            hero_id: hero.get().to_string(),
            pair: self,
            item_ids: [a, b].map(|id| id.get().to_string()),
        })
    }
}

impl Plan {
    /// После выбора сценария и специализаций. Пустая настройка оставляет
    /// прежнюю точку без нового поля. Строки упорядочены по местам строя.
    pub fn with_pairs(mut self, mut choices: Vec<(HeroId, Pair)>) -> Result<Self, String> {
        if choices.is_empty() {
            return Ok(self);
        }
        if !self.tactical()
            || !self.pair_by_hero.is_empty()
            || choices.len() > 1 + self.allies.len()
        {
            return Err("Связки требуют нового тактического плана.".into());
        }
        let members = self
            .build
            .iter()
            .map(|b| (b.hero_id, &self.stats))
            .chain(self.allies.iter().map(|a| (a.build.hero_id, &a.stats)));
        for (hero, stats) in members {
            let Some(i) = choices.iter().position(|(id, _)| *id == hero) else {
                continue;
            };
            let stamp = choices.swap_remove(i).1.stamp(hero, stats)?;
            if self
                .pair_by_hero
                .iter()
                .any(|other| other.item_ids.iter().any(|id| stamp.item_ids.contains(id)))
            {
                return Err("Вещь уже участвует в связке.".into());
            }
            self.pair_by_hero.push(stamp);
        }
        if !choices.is_empty() {
            return Err("Участник связки повторён или отсутствует в строю.".into());
        }
        Ok(self)
    }

    pub(super) fn assign_pairs(&self, heroes: &mut [Member]) {
        for stamp in &self.pair_by_hero {
            let h = heroes
                .iter_mut()
                .find(|h| h.id().get().to_string() == stamp.hero_id)
                .expect("владелец проверен в плане");
            h.pair.choice = Some(stamp.pair);
        }
    }
}

#[derive(Clone, Copy, Default)]
pub(super) struct Effect {
    choice: Option<Pair>,
    spent: bool,
    blocked: u32,
    ticks: u64,
}

impl Effect {
    pub fn describe(&self, view: &mut Value) {
        if let Some(pair) = self.choice {
            view["pair"] = json!(pair);
            view["pair_spent"] = self.spent.into();
            if self.blocked > 0 {
                view["pair_blocked"] = self.blocked.into();
            }
            if self.ticks > 0 {
                view["pair_ticks"] = self.ticks.into();
            }
        }
    }

    pub fn absorb(&mut self, remaining: u32, event: &mut Value) -> u32 {
        if self.choice != Some(Pair::Guard) || self.spent {
            return 0;
        }
        self.spent = true;
        self.blocked = remaining.min(3);
        if self.blocked > 0 && !event.is_null() {
            event["pair_blocked"] = self.blocked.into();
        }
        self.blocked
    }
}

impl Member {
    pub(super) fn accelerate(&mut self, tick: u64) -> u64 {
        if self.pair.choice != Some(Pair::Tempo) || self.hero.hp == 0 {
            return 0;
        }
        self.pair.spent = true;
        self.pair.ticks = self.effects.reduce_current(tick, &mut self.secondary_until);
        self.pair.ticks
    }
}
