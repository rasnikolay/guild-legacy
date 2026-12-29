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

#[derive(Clone, Copy, Debug, Eq, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum Reaction {
    Assault,
    Defense,
}

pub(super) fn valid_reserve(
    primary: Option<Secondary>,
    belt: Option<[u8; 5]>,
    reserve: Secondary,
) -> bool {
    use Secondary::{BraceHit, Sweep};
    matches!(
        (primary, reserve),
        (Some(Sweep), BraceHit) | (Some(BraceHit), Sweep)
    ) && belt.is_none_or(|slots| slots.contains(&0) && !slots.contains(&reserve.code()))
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
        // Отдельно назначенный резерв занимает одно из свободных мест.
        self.reserve_by_hero = self.choices(input, |b, r| valid_reserve(b.secondary, b.belt, r))?;
        Ok(self)
    }

    pub fn with_reactions(mut self, input: Vec<(HeroId, Reaction)>) -> Result<Self, String> {
        if input.is_empty() {
            return Ok(self);
        }
        if !self.reaction_by_hero.is_empty() {
            return Err("Реакция уже закреплена.".into());
        }
        self.reaction_by_hero = self.choices(input, |b, r| match r {
            Reaction::Assault => {
                b.branch == Some(Branch::Assault) && b.has_secondary(Secondary::Sweep)
            }
            Reaction::Defense => {
                b.branch == Some(Branch::Defense) && b.has_secondary(Secondary::BraceHit)
            }
        })?;
        Ok(self)
    }

    pub(super) fn assign_options(&self, h: &mut Member) {
        h.options.reaction = self
            .reaction_by_hero
            .iter()
            .find(|row| row.hero_id == h.id())
            .map(|row| row.choice);
        h.options.reserve = self.reserve_for(h.id());
    }

    pub(super) fn reserve_for(&self, id: HeroId) -> Option<Secondary> {
        self.reserve_by_hero
            .iter()
            .find(|row| row.hero_id == id)
            .map(|row| row.choice)
    }
}

#[derive(Clone, Default)]
pub(super) struct Options {
    reserve: Option<Secondary>,
    reserve_spent: bool,
    reaction: Option<Reaction>,
    reaction_spent: bool,
}

impl Options {
    pub fn describe(&self, view: &mut Value) {
        if let Some(reaction) = self.reaction {
            view["reaction"] = json!(reaction);
            view["reaction_spent"] = self.reaction_spent.into();
        }
        if let Some(reserve) = self.reserve {
            view["reserve"] = json!(reserve);
            view["reserve_spent"] = self.reserve_spent.into();
        }
    }
}

#[derive(Default, Clone, Copy)]
pub(super) struct Mark {
    pub reserve: bool,
    pub assault: bool,
}

impl Member {
    pub(super) fn choose(
        &mut self,
        targets: &[Foe],
        tick: u64,
        mark: &mut Mark,
    ) -> (Move, Vec<u32>) {
        let mut ordinary = self.prepare(targets, tick);
        if ordinary.0 == Move::Sweep
            && self.options.reaction == Some(Reaction::Assault)
            && !self.options.reaction_spent
        {
            let primary = ordinary.1[0];
            let candidates = targets
                .iter()
                .filter(|f| f.health.hp > 0 && f.base.id != primary);
            if candidates.clone().nth(1).is_some() {
                let next = candidates
                    .min_by_key(|f| (f.health.hp, f.base.id))
                    .expect("есть выбор");
                ordinary.1[1] = next.base.id;
                self.options.reaction_spent = true;
                mark.assault = true;
            }
        }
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

impl Snapshot {
    // Конкретный контакт расходует настоящий заряд. При совпадении следующий
    // контакт читает его новое состояние в установленном порядке действий.
    pub(super) fn defenders(
        &mut self,
        index: usize,
        flank: bool,
    ) -> (&mut Member, Option<&mut Member>) {
        if flank
            && let Some((other, _)) = self.heroes.iter().enumerate().find(|(i, h)| {
                *i != index
                    && h.hero.hp > 0
                    && h.options.reaction == Some(Reaction::Defense)
                    && !h.options.reaction_spent
                    && h.brace.remaining > 0
            })
        {
            let [victim, owner] = self
                .heroes
                .get_disjoint_mut([index, other])
                .expect("разные участники");
            return (victim, Some(owner));
        }
        (&mut self.heroes[index], None)
    }
}

impl Member {
    pub(super) fn share_brace(&mut self, incoming: u32, event: &mut Value) -> u32 {
        let saved = self.brace.absorb(incoming, &mut self.useful, event);
        if saved > 0 {
            self.options.reaction_spent = true;
            if !event.is_null() {
                event["reaction"] = "defense".into();
                event["brace_actor_id"] = self.actor.into();
            }
        }
        saved
    }
}
