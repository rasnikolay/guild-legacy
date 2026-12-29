//! Сохранённая связка хранит ссылки. Номер попытки, режим времени и первая
//! подходящая выдача принадлежат только новой отправке.
use super::{Formation, HeroId, Preset, Slots, formation, loadouts};
use crate::{
    campaign::{Command, State, mission::Mission},
    drops::atlas_data::{self, Departure, Offer},
    inventory::{IssuedItem, Item, ItemSpec, Source},
    loadouts::target::Target,
};
use std::collections::{BTreeMap, BTreeSet};

pub const MISSING: &str = "Цели больше нет в таблице. Выберите другую вещь или снимите цель.";
const BAD: &str = "Проверьте состав и выбор наборов.";

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct TargetRef {
    pub hero: HeroId,
    pub preset: Preset,
    pub stop: bool,
}

#[derive(Clone, Debug, Eq, PartialEq)]
pub struct Plan {
    pub route: u8,
    pub difficulty: u8,
    pub slots: Slots,
    pub choices: BTreeMap<HeroId, Option<Preset>>,
    pub goal: Option<ItemSpec>,
    pub target: Option<TargetRef>,
}

pub struct Prepared {
    draft: State,
    departure: Departure,
    target: Option<Target>,
    formation: Formation,
}

impl Plan {
    /// Занятость и текущая таблица могут измениться. Это причины временного
    /// отказа при повторении, а не повод отвергать весь профиль при загрузке.
    pub fn validate(&self, s: &State) -> Result<(), &'static str> {
        let roster = s.roster()?;
        let heroes: Vec<_> = roster.heroes().iter().map(|h| h.id).collect();
        let f = Formation::restore(
            self.slots,
            formation::Roster {
                available: &heroes,
                limit: formation::MAX_PARTICIPANTS,
            },
        )
        .map_err(|_| BAD)?;
        if self.choices.len() != f.participants().count()
            || f.participants().any(|id| !self.choices.contains_key(&id))
        {
            return Err(BAD);
        }
        if let Some(t) = self.target
            && (self.goal.is_none() || !heroes.contains(&t.hero))
        {
            return Err("Проверьте героя и цель набора.");
        }
        if let Some(spec) = self.goal {
            Item::restore(
                IssuedItem {
                    id: s.inventory.last_item_id(),
                    spec,
                    source: Source::Route,
                },
                0,
                false,
            )
            .map_err(|_| BAD)?;
        }
        Ok(())
    }

    pub fn offer(&self, s: &State, prefix: &str) -> Result<Offer, &'static str> {
        let v = atlas_data::get(self.route, self.difficulty)
            .ok_or("Маршрут недоступен. Выберите другой.")?;
        Offer::with_training(
            prefix,
            &s.trails.history.wins,
            v,
            s.skills.guild_drill,
            s.training_busy(),
            s.skills.training,
        )
    }

    pub fn resolve(
        &self,
        s: &State,
        prefix: &str,
    ) -> Result<(Departure, String, Option<u8>, &'static str), &'static str> {
        let o = self.offer(s, prefix)?;
        if !o.locked_reason.is_empty() {
            return Err(o.locked_reason);
        }
        let (key, chance) = if let Some(spec) = self.goal {
            let row = o.loot.iter().find(|r| r.spec == spec).ok_or(MISSING)?;
            (&row.goal_key, Some(row.percent))
        } else {
            (&o.key, None)
        };
        Ok((
            o.select(key).ok_or(BAD)?,
            key.clone(),
            chance,
            o.repeat_reason,
        ))
    }

    /// Проверяем все ссылки на исходном имуществе. Нельзя получить чужой
    /// экземпляр даже если владелец снимет его первым в том же подтверждении.
    pub fn prepare(&self, s: &State, current: bool) -> Result<Prepared, String> {
        self.validate(s)?;
        let (departure, ..) = self.resolve(s, "check")?;
        let locks = s.locks()?;
        let roster = s.roster()?;
        s.skills.validate_roster(&s.loadouts, &roster)?;
        for hero in self.slots.iter().flatten() {
            let person = roster.hero(*hero).map_err(|_| BAD)?;
            locks
                .guard(&s.inventory, Some(*hero), &[])
                .map_err(|e| format!("{} · {e}", super::display_name(person.id, &person.name)))?;
        }
        if !s.can_dispatch() {
            return Err("Нет места для новой отправки.".into());
        }
        let (formation, _) = locks.prepare(&roster, &s.inventory, self.slots)?;
        let mut draft = s.clone();
        let mut ids = BTreeSet::new();
        if !current {
            for hero in formation.participants() {
                let Some(preset) = self.choices[&hero] else {
                    continue;
                };
                let person = roster.hero(hero).map_err(|_| BAD)?;
                let pair = draft
                    .loadouts
                    .iter_mut()
                    .find(|p| p.owner() == hero)
                    .ok_or(BAD)?;
                let context = locks.context(hero);
                let preview = pair.preview(preset, &s.inventory, context).map_err(|e| {
                    format!(
                        "{} · {}",
                        super::display_name(person.id, &person.name),
                        loadouts::message(e)
                    )
                })?;
                if let Some(mode) = pair.mode(preset) {
                    pair.allowed(
                        &s.skills,
                        person.progress.level(),
                        &s.inventory,
                        preset,
                        mode,
                    )
                    .map_err(|e| {
                        format!("{} · {e}", super::display_name(person.id, &person.name))
                    })?;
                }
                for id in pair.get(preset).slots.into_iter().flatten() {
                    if !ids.insert(id) {
                        return Err("Двум героям нужна одна и та же вещь.".into());
                    }
                }
                pair.confirm(preview, &mut draft.inventory, context)
                    .map_err(loadouts::message)?;
                pair.activate(preset);
            }
        }
        for hero in formation.participants() {
            let pair = draft
                .loadouts
                .iter()
                .find(|p| p.owner() == hero)
                .ok_or(BAD)?;
            pair.effective(&draft)?;
            pair.effective_pair(&draft)?;
        }
        locks.prepare(&roster, &draft.inventory, self.slots)?;
        let target = self
            .target
            .map(|t| Target::new(&draft, t.hero, t.preset, departure, t.stop))
            .transpose()?;
        Ok(Prepared {
            draft,
            departure,
            target,
            formation,
        })
    }
}

impl Prepared {
    pub fn state(&self) -> &State {
        &self.draft
    }
    pub fn formation(&self) -> &Formation {
        &self.formation
    }
    /// Единственное повышение ревизии выполняет штатный Dispatch.
    pub fn dispatch(self, background: bool) -> Result<(State, Option<Target>), String> {
        let cmd = Command::Dispatch(Mission::new(self.departure)?, self.formation.slots());
        let mut next = self
            .draft
            .apply(self.draft.revision, cmd)
            .map_err(|e| match e {
                crate::campaign::Error::Invalid(reason) => reason,
                _ => "Не удалось начать поход. Проверьте карту.",
            })?
            .ok_or(BAD)?;
        if background {
            next.trails.playback = Some(crate::tempo::Playback::BACKGROUND);
        }
        Ok((next, self.target))
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{
        campaign::FOUNDER,
        inventory::{ItemDef, Quality},
        loadouts::Loadout,
        roster::company::Change,
    };
    fn team() -> (State, Plan) {
        let mut s = State::new(std::num::NonZeroU128::MIN, "test", "Г", "А").unwrap();
        for n in [2, 3] {
            s = s
                .apply(
                    s.revision,
                    Command::Company(Change::Join(HeroId::new(n).unwrap())),
                )
                .unwrap()
                .unwrap();
        }
        let slots = [1, 0, 2, 0, 3].map(HeroId::new);
        let plan = Plan {
            route: 0,
            difficulty: 0,
            slots,
            choices: slots
                .into_iter()
                .flatten()
                .map(|h| (h, Some(Preset::First)))
                .collect(),
            goal: None,
            target: None,
        };
        (s, plan)
    }

    #[test]
    fn отказ_должен_показывать_текущую_подпись_участника() {
        let (s, mut plan) = available();
        let id = HeroId::new(2).unwrap();
        plan.slots = [0, 0, 2, 0, 0].map(HeroId::new);
        plan.choices.retain(|&hero, _| hero == id);
        let (busy, _) = plan.prepare(&s, false).unwrap().dispatch(false).unwrap();
        let name = super::super::guest(id.get()).unwrap().name;
        for current in [false, true] {
            let error = plan.prepare(&busy, current).err().unwrap();
            assert!(error.starts_with(name));
            assert!(plan.prepare(&s, current).is_ok());
        }
    }

    fn available() -> (State, Plan) {
        let (mut s, mut p) = team();
        let reward = s
            .inventory
            .issue(crate::drops::for_win(std::num::NonZeroU64::MIN))
            .unwrap();
        s.last = Some(crate::campaign::Outcome {
            attempt: 1,
            encounter: 3,
            steps: 90,
            reward: Some(reward),
            salvaged: false,
        });
        s.treasury = s.treasury.after_victory(5).unwrap();
        s.progress.gain_experience(25).unwrap();
        s.trails.history = s.legacy_history().unwrap();
        s.sort_history = crate::sorting::History::new(1);
        p.route = 3;
        (s, p)
    }

    #[test]
    fn занятый_герой_должен_блокировать_связку_но_не_другую_группу() {
        let (s, p) = available();
        let mut one = p.clone();
        one.slots = [1, 0, 0, 0, 0].map(HeroId::new);
        one.choices.retain(|&id, _| id == FOUNDER);
        let (s, _) = one.prepare(&s, false).unwrap().dispatch(true).unwrap();
        let mut other = p.clone();
        other.slots[0] = None;
        other.choices.remove(&FOUNDER);
        assert!(p.prepare(&s, false).is_err());
        assert!(p.prepare(&s, true).is_err());
        let (next, _) = other.prepare(&s, false).unwrap().dispatch(false).unwrap();
        assert_eq!(next.run_ids().len(), 2);
        assert_eq!(next.revision, s.revision + 1);
        assert_eq!(next.context(2).unwrap().playback, s.playback().unwrap());
        assert_eq!(s.playback(), Some(crate::tempo::Playback::BACKGROUND));
    }

    #[test]
    fn передача_между_участниками_не_должна_происходить_по_порядку_обхода() {
        let (mut s, p) = team();
        let item = s
            .inventory
            .issue(ItemSpec {
                def: ItemDef::Chest,
                base: 2,
                quality: Quality::Gray,
                property: None,
            })
            .unwrap();
        s.inventory.equip(FOUNDER, item.id).unwrap();
        let mut set = s.loadouts[2].get(Preset::First).clone();
        set.slots[1] = Some(item.id);
        let owner = s.loadouts[2].owner();
        s.loadouts[2] =
            loadouts::Loadouts::restore(owner, [set, Loadout::empty("Другой")], &s.inventory)
                .unwrap();
        let before = s.clone();
        let error = p.prepare(&s, false).err().unwrap();
        assert!(error.starts_with(super::super::guest(owner.get()).unwrap().name));
        assert_eq!(s, before);
        assert_eq!(p.prepare(&s, true).unwrap().state().inventory, s.inventory);
        s.inventory.unequip(FOUNDER, item.id).unwrap();
        assert!(p.prepare(&s, false).is_ok());
    }

    #[test]
    fn два_набора_не_должны_получить_один_складской_экземпляр() {
        let (mut s, p) = team();
        let item = s
            .inventory
            .issue(ItemSpec {
                def: ItemDef::Chest,
                base: 2,
                quality: Quality::Gray,
                property: None,
            })
            .unwrap();
        for pair in &mut s.loadouts[..2] {
            let mut set = pair.get(Preset::First).clone();
            set.slots[1] = Some(item.id);
            pair.save(Preset::First, set, &s.inventory).unwrap();
        }
        assert!(p.prepare(&s, false).is_err());
        assert!(s.inventory.item(item.id).is_some());
    }

    #[test]
    fn изменение_таблицы_должно_требовать_снять_либо_заменить_цель() {
        let (mut s, mut p) = team();
        let offer = p.offer(&s, "map").unwrap();
        p.goal = Some(offer.loot[0].spec);
        assert_eq!(p.resolve(&s, "map").unwrap().2, Some(100));
        s.trails.history.wins.insert(offer.grant, 1);
        assert_eq!(p.resolve(&s, "map").unwrap_err(), MISSING);
        assert!(p.prepare(&s, true).is_err());
        p.goal = None;
        assert_eq!(p.resolve(&s, "map").unwrap().2, None);
    }
}
