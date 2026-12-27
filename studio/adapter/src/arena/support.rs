//! Тактическая поддержка. Решение принимается при замахе, вклад — только
//! после всех атак этого шага и до единственного итога зала.
use super::*;

pub const SUPPORT_RULES: u8 = 8;
const MEND: u32 = 5;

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
            .any(|b| b.secondary == Some(Secondary::Mend) || b.branch == Some(Branch::Medic))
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
        if h.build?.secondary != Some(Secondary::Mend)
            || tick >= h.cooldown_until
            || tick < h.secondary_until
        {
            return None;
        }
        let target = self.heroes[self.patient(3, None)?].actor;
        let h = &mut self.heroes[index];
        h.secondary_until = tick + h.effects.cooldown();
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
        let mut total = restored;
        if restored < MEND
            && self.heroes[owner]
                .build
                .is_some_and(|b| b.branch == Some(Branch::Medic))
            && let Some(other) = self.patient(1, Some(action.victims[0]))
        {
            total += self.restore_hp(action, other, MEND - restored, events, None);
        }
        let healing = &mut self.heroes[owner].healing;
        healing.given += total;
        healing.uses += 1;
        healing.mastery = healing.uses.min(MASTERY_LIMIT);
    }
}
