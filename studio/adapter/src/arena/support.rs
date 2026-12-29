//! Тактическая поддержка. Решение принимается при замахе, вклад — только
//! после всех атак этого шага и до единственного итога зала.
use super::*;
use guild_systems::ids::HeroId;
use serde::{Deserialize, Serialize};

pub const SUPPORT_RULES: u8 = 8;
const MEND: u32 = 5;

#[derive(Clone, Copy, Debug, Eq, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct HealTarget {
    #[serde(serialize_with = "hero_string", deserialize_with = "read_hero")]
    pub hero_id: HeroId,
    pub restored: u32,
}

pub(super) fn read_hero<'de, D: serde::Deserializer<'de>>(d: D) -> Result<HeroId, D::Error> {
    let value = String::deserialize(d)?;
    value
        .parse()
        .ok()
        .and_then(HeroId::new)
        .filter(|id| id.get().to_string() == value)
        .ok_or_else(|| serde::de::Error::custom("Нет получателя"))
}

/// Одно действие автора личной строки, даже если получателей двое.
#[derive(Clone, Copy, Debug, Eq, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct BestHeal {
    pub tick: u64,
    pub action_id: u64,
    pub primary: HealTarget,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub extra: Option<HealTarget>,
}

impl BestHeal {
    pub fn total(&self) -> u32 {
        self.primary
            .restored
            .saturating_add(self.extra.map_or(0, |h| h.restored))
    }

    pub fn valid(&self) -> bool {
        self.tick >= WINDUP_TICKS * 2 + RECOVERY_TICKS
            && self.action_id > 0
            && self.primary.restored > 0
            && self.total() <= MEND
            && self
                .extra
                .is_none_or(|h| h.restored > 0 && h.hero_id != self.primary.hero_id)
    }
}

#[derive(Clone, Copy, Default, Debug, Eq, PartialEq, serde::Serialize)]
pub struct Healing {
    pub given: u32,
    pub received: u32,
    pub uses: u32,
    pub mastery: u32,
}

impl Healing {
    pub(super) fn empty(&self) -> bool {
        *self == Self::default()
    }
}

impl Plan {
    pub(super) fn needs_support(&self) -> bool {
        self.build
            .into_iter()
            .chain(self.allies.iter().map(|a| a.build))
            .any(|b| b.has_secondary(Secondary::Mend) || b.branch == Some(Branch::Medic))
    }
}

impl Snapshot {
    fn patient(&self, minimum: u32, except: Option<u32>) -> Option<usize> {
        self.heroes
            .iter()
            .enumerate()
            .filter(|(_, h)| {
                h.hero.hp != 0 && Some(h.actor) != except && h.hero_max - h.hero.hp >= minimum
            })
            .min_by(|(_, a), (_, b)| {
                let left = u64::from(a.hero.hp) * u64::from(b.hero_max);
                let right = u64::from(b.hero.hp) * u64::from(a.hero_max);
                left.cmp(&right).then(a.slot.cmp(&b.slot))
            })
            .map(|(i, _)| i)
    }

    pub(super) fn prepare_mend(&mut self, index: usize, tick: u64) -> Option<(Move, Vec<u32>)> {
        let h = &self.heroes[index];
        if !h.build?.has_secondary(Secondary::Mend)
            || h.next_active(&self.targets, tick, true)
                != Some(skills::Active::Skill(Secondary::Mend))
        {
            return None;
        }
        let target = self.heroes[self.patient(3, None)?].actor;
        self.heroes[index].start_secondary(Secondary::Mend, tick);
        Some((Move::Mend, vec![target]))
    }

    fn restore_hp(
        &mut self,
        action: &Action,
        target: usize,
        amount: u32,
        events: &mut Option<Vec<Value>>,
        reason: Option<&str>,
    ) -> u32 {
        let h = &mut self.heroes[target];
        let restored = if reason.is_none() {
            amount.min(h.hero_max - h.hero.hp)
        } else {
            0
        };
        h.hero.hp += restored;
        h.healing.received += restored;
        if let Some(out) = events {
            let mut event = action.event("heal", h.actor);
            event["restored"] = restored.into();
            event["hp"] = h.hero.hp.into();
            if let Some(reason) = reason {
                event["reason"] = reason.into();
            }
            out.push(event);
        }
        restored
    }

    pub(super) fn mend(
        &mut self,
        action: &Action,
        finished: bool,
        events: &mut Option<Vec<Value>>,
    ) {
        let owner = self.hero_index(action.actor).expect("лекарь в строю");
        let primary = self.hero_index(action.victims[0]).expect("цель в строю");
        let h = &self.heroes[primary];
        let reason = if self.heroes[owner].hero.hp == 0 {
            Some("death")
        } else if h.hero.hp == 0 {
            Some("target_unavailable")
        } else if finished {
            Some("finished")
        } else if h.hero.hp == h.hero_max {
            Some("full_hp")
        } else {
            None
        };
        let restored = self.restore_hp(action, primary, MEND, events, reason);
        if restored == 0 {
            return;
        }
        // Если основная цель уже получила помощь от другого лекаря, переносить
        // замах целиком нельзя. Распределяем лишь остаток полезного контакта.
        let mut hit = BestHeal {
            tick: action.contact,
            action_id: action.id,
            primary: HealTarget {
                hero_id: self.heroes[primary].id(),
                restored,
            },
            extra: None,
        };
        if restored < MEND
            && self.heroes[owner]
                .build
                .is_some_and(|b| b.branch == Some(Branch::Medic))
            && let Some(other) = self.patient(1, Some(action.victims[0]))
        {
            hit.extra = Some(HealTarget {
                hero_id: self.heroes[other].id(),
                restored: self.restore_hp(action, other, MEND - restored, events, None),
            });
        }
        let author = &mut self.heroes[owner];
        if author
            .facts
            .best_heal
            .is_none_or(|best| hit.total() > best.total())
        {
            author.facts.best_heal = Some(hit);
        }
        let healing = &mut author.healing;
        healing.given += hit.total();
        healing.uses += 1;
        healing.mastery = healing.uses.min(MASTERY_LIMIT);
    }
}
