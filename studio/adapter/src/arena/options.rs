//! Необязательные решения закрепляются при отправке. Порядок ввода не
//! влияет на точку, при загрузке она целиком сравнивается с планом.
use super::*;
use guild_systems::ids::HeroId;
use serde::{Deserialize, Serialize};

#[derive(Clone, Copy, Debug, Eq, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub(super) struct Choice<T> {
    version: u8,
    #[serde(with = "skills::hero_id")]
    hero_id: HeroId,
    choice: T,
}

impl Plan {
    fn choices<T: Copy>(
        &self,
        mut input: Vec<(HeroId, T)>,
        allowed: impl Fn(Build, T) -> bool,
    ) -> Result<Vec<Choice<T>>, String> {
        if !self.tactical() || input.len() > 1 + self.allies.len() {
            return Err("Для выбора нужен тактический план с подходящим составом.".into());
        }
        let mut result = Vec::with_capacity(input.len());
        for b in self
            .build
            .into_iter()
            .chain(self.allies.iter().map(|a| a.build))
        {
            let Some(i) = input.iter().position(|(id, _)| *id == b.hero_id) else {
                continue;
            };
            let choice = input.swap_remove(i).1;
            if !allowed(b, choice) {
                return Err("Выбор несовместим с набором героя.".into());
            }
            result.push(Choice {
                version: 1,
                hero_id: b.hero_id,
                choice,
            });
        }
        if !input.is_empty() {
            return Err("Участник повторён или отсутствует в строю.".into());
        }
        Ok(result)
    }

    pub fn with_reserves(mut self, input: Vec<(HeroId, Secondary)>) -> Result<Self, String> {
        if input.is_empty() {
            return Ok(self);
        }
        if !self.reserve_by_hero.is_empty() {
            return Err("Резерв уже закреплён.".into());
        }
        use Secondary::{BraceHit, Sweep};
        self.reserve_by_hero = self.choices(input, |b, r| {
            matches!(
                (b.secondary, r),
                (Some(Sweep), BraceHit) | (Some(BraceHit), Sweep)
            )
        })?;
        Ok(self)
    }

    pub(super) fn assign_options(&self, h: &mut Member) {
        h.options.reserve = self
            .reserve_by_hero
            .iter()
            .find(|row| row.hero_id == h.id())
            .map(|row| row.choice);
    }
}

#[derive(Clone, Default)]
pub(super) struct Options {
    reserve: Option<Secondary>,
    reserve_spent: bool,
}

impl Options {
    pub fn describe(&self, view: &mut Value) {
        if let Some(reserve) = self.reserve {
            view["reserve"] = json!(reserve);
            view["reserve_spent"] = self.reserve_spent.into();
        }
    }
}

#[derive(Default, Clone, Copy)]
pub(super) struct Mark {
    pub reserve: bool,
}

impl Member {
    pub(super) fn choose(
        &mut self,
        targets: &[Foe],
        tick: u64,
        mark: &mut Mark,
    ) -> (Move, Vec<u32>) {
        let ordinary = self.prepare(targets, tick);
        if ordinary.0 == Move::Basic
            && !self.options.reserve_spent
            && let Some(attack) = self.secondary_attack(self.options.reserve, targets)
        {
            self.options.reserve_spent = true;
            mark.reserve = true;
            return attack;
        }
        ordinary
    }
}
