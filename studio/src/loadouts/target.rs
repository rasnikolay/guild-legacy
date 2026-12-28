//! Цель привязана к одному назначению. Описание известно при отправке,
//! номер экземпляра появляется только при выдаче в этом же черновике.
use super::{Loadouts, Plan, Preset, SLOTS, message};
use crate::{
    campaign::State,
    drops::atlas_data::Departure,
    grants::Key,
    ids::{HeroId, ItemId},
    inventory::{Equipment, Item, ItemSpec, Location, Slot, Source},
    roster::company::payout::Cycle,
    stats::{Comparison, stats},
};

const STALE: &str = "Цель или состав набора изменились. Выберите замену заново.";
const MISSING: &str = "Нужной находки пока нет.";
const OCCUPIED: &str = "Вещь надета на другого героя. Сначала передайте её.";

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct Target {
    pub hero: HeroId,
    pub preset: Preset,
    pub previous: Option<ItemId>,
    pub key: Key,
    pub spec: ItemSpec,
    pub stop: bool,
    pub found: Option<ItemId>,
}

fn sets(state: &State, hero: HeroId) -> Result<&Loadouts, &'static str> {
    state
        .loadouts
        .iter()
        .find(|s| s.owner() == hero)
        .ok_or(STALE)
}

impl Target {
    pub fn new(
        state: &State,
        hero: HeroId,
        preset: Preset,
        d: Departure,
        stop: bool,
    ) -> Result<Self, &'static str> {
        let spec = d.goal.ok_or(STALE)?;
        let previous = sets(state, hero)?.get(preset).slots[spec.def.slot() as usize];
        let target = Self {
            hero,
            preset,
            previous,
            key: d.key,
            spec,
            stop,
            found: None,
        };
        target.check(state, d)?;
        Ok(target)
    }

    /// Проверка до отправления. После отправления владелец может оказаться занят.
    pub fn check(&self, state: &State, d: Departure) -> Result<(), &'static str> {
        if self.found.is_some()
            || self.key != d.key
            || (d.key.route == 6 && !state.skills.training)
            || d.goal != Some(self.spec)
            || state.trails.completed(d.key.route, d.key.difficulty) != Some(d.completed)
            || !state.trails.unlocked(d.key.route, d.key.difficulty)
        {
            return Err(STALE);
        }
        d.pool()?;
        self.compare(state)?;
        Ok(())
    }

    /// Работаем до сортировки. Другие экземпляры защищает штатная цель Departure.
    pub fn record(&mut self, state: &mut State, outcome: &Cycle) -> Result<bool, &'static str> {
        let Cycle::Won(p) = outcome else {
            return Ok(false);
        };
        if !p.matches_draft(state)
            || p.departure().key != self.key
            || p.departure().goal != Some(self.spec)
        {
            return Err(STALE);
        }
        if self.found.is_some() || p.issued.spec != self.spec {
            return Ok(false);
        }
        let id = p.issued.id;
        let item = state.inventory.item(id).ok_or(MISSING)?;
        if !p.evidence(item).is_some_and(|e| e.target)
            || state.inventory.location(id) != Some(Location::Storage)
        {
            return Err(STALE);
        }
        if !item.pinned() {
            state.inventory.set_pinned(id, true).map_err(|_| STALE)?;
        }
        self.found = Some(id);
        Ok(self.stop)
    }

    fn candidate(&self, state: &State) -> Result<Item, &'static str> {
        let Some(id) = self.found else {
            return state.reward_preview(self.spec).map_err(|_| STALE);
        };
        let item = *state
            .inventory
            .item(id)
            .ok_or("Находка больше недоступна.")?;
        if item.issued().spec != self.spec || item.issued().source != Source::Route {
            return Err(STALE);
        }
        Ok(item)
    }

    /// Сравниваем с сохранёнными ссылками. Пустое место оружия при применении
    /// оставляет текущий клинок, пустая броня снимается.
    pub fn compare(&self, state: &State) -> Result<Comparison, &'static str> {
        let set = sets(state, self.hero)?.get(self.preset);
        let slot = self.spec.def.slot();
        if set.slots[slot as usize] != self.previous {
            return Err(STALE);
        }
        let inv = &state.inventory;
        let locks = state.locks()?;
        locks.guard(inv, Some(self.hero), &[])?;
        let mut entries = Vec::new();
        for part in SLOTS {
            let item = match set.slots[part as usize] {
                Some(id) => inv.item(id).ok_or("В наборе утрачена вещь.")?,
                None if part == Slot::Blade => inv
                    .equipped(self.hero)
                    .and_then(|gear| gear.get(part))
                    .ok_or(STALE)?,
                None => continue,
            };
            entries.push((part, *item));
        }
        let candidate = self.candidate(state)?;
        for id in entries.iter().map(|(_, i)| i.id()).chain(self.found) {
            locks.guard(inv, None, &[id])?;
            if matches!(inv.location(id),Some(Location::Equipped(owner,_)) if owner!=self.hero) {
                return Err(OCCUPIED);
            }
        }
        let gear = Equipment::restore(entries).map_err(|_| STALE)?;
        let progress = state.roster()?.hero(self.hero).map_err(|_| STALE)?.progress;
        stats(&gear, &progress)
            .compare_item(&candidate)
            .map_err(|_| STALE)
    }

    pub fn plan(&self, state: &State) -> Result<Plan, &'static str> {
        let id = self.found.ok_or(MISSING)?;
        self.compare(state)?;
        Plan::replacement(state, self.hero, self.preset, id)
    }
}

impl Plan {
    pub(super) fn replacement(
        state: &State,
        hero: HeroId,
        preset: Preset,
        id: ItemId,
    ) -> Result<Self, &'static str> {
        let inv = &state.inventory;
        let sets = sets(state, hero)?;
        let before = sets.get(preset).clone();
        let slot = inv.item(id).ok_or(MISSING)?.slot() as usize;
        if before.slots[slot] == Some(id) {
            return Err("Вещь уже в наборе.");
        }
        let locks = state.locks()?;
        locks.guard(inv, Some(hero), &[id])?;
        for old in before.slots.into_iter().flatten() {
            locks.guard(inv, None, &[old])?;
            if matches!(inv.location(old),Some(Location::Equipped(owner,_)) if owner!=hero) {
                return Err(OCCUPIED);
            }
        }
        let mut after = before.clone();
        after.slots[slot] = Some(id);
        sets.clone()
            .save(preset, after.clone(), inv)
            .map_err(message)?;
        Ok(Self {
            campaign: state.campaign,
            revision: state.revision,
            owner: hero,
            preset,
            save: true,
            replacement: Some(id),
            values: after
                .slots
                .map(|id| id.and_then(|id| inv.item(id)).map(Into::into)),
            before,
            after,
        })
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{
        campaign::{Command, FOUNDER},
        grants::CURRENT,
        roster::company::Change,
    };
    fn fixture() -> (State, Target) {
        let mut s = State::new(std::num::NonZeroU128::MIN, "test", "Г", "А").unwrap();
        let mut d = Departure {
            key: CURRENT.latest(0, 0).unwrap(),
            completed: 0,
            goal: None,
        };
        let spec = d.draw(s.campaign, 1).unwrap();
        d.goal = Some(spec);
        let mut t = Target::new(&s, FOUNDER, Preset::Second, d, false).unwrap();
        s.inventory.issue(spec).unwrap();
        t.found = Some(s.inventory.issue(spec).unwrap().id);
        (s, t)
    }

    #[test]
    fn замена_должна_сохранить_снаряжение_и_другой_набор() {
        let (mut s, t) = fixture();
        let before = s.clone();
        let plan = t.plan(&s).unwrap();
        assert!(plan.apply(&mut s).unwrap());
        assert_eq!(s.inventory, before.inventory);
        assert_eq!(
            s.loadouts[0].get(Preset::First),
            before.loadouts[0].get(Preset::First)
        );
        assert_eq!(
            s.loadouts[0].get(Preset::Second).slots,
            Slot::ALL.map(|slot| if slot == Slot::Blade { t.found } else { None })
        );
        let saved = s.clone();
        assert!(plan.apply(&mut s).is_err());
        assert_eq!(s, saved);
    }

    #[test]
    fn передача_находки_другому_герою_должна_отменить_замену() {
        let (mut s, t) = fixture();
        let other = HeroId::new(2).unwrap();
        let mut base = State::new(s.campaign, "test", "Г", "А").unwrap();
        base = base
            .apply(base.revision, Command::Company(Change::Join(other)))
            .unwrap()
            .unwrap();
        s = base;
        let mut t = t;
        t.found = Some(s.inventory.issue(t.spec).unwrap().id);
        let plan = t.plan(&s).unwrap();
        s.inventory.equip(other, t.found.unwrap()).unwrap();
        let before = s.clone();
        assert!(plan.apply(&mut s).is_err());
        assert_eq!(s, before);
    }
}
