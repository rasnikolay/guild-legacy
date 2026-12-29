//! Подбираем из свободных экземпляров. Отмена хранит только размещение вещей.
use super::{Command, STALE, Session, State};
use crate::arena::{Build, strike_preview};
use guild_systems::{
    chapters::{LENGTH, Stage},
    ids::{HeroId, ItemId},
    inventory::{Item, Outfit, Slot},
    stats::{Stats, stats},
};
use serde::Deserialize;
use serde_json::{Value, json};
use std::collections::BTreeSet;

#[derive(Clone, Copy, Deserialize, Eq, PartialEq)]
#[serde(rename_all = "snake_case")]
pub(super) enum Goal {
    Single,
    Group,
    Guard,
}

#[derive(Eq, PartialEq)]
struct Change {
    hero: HeroId,
    before: Outfit,
    after: Outfit,
}

#[derive(Eq, PartialEq)]
pub(super) struct Plan {
    revision: u64,
    selected: HeroId,
    goal: Goal,
    others: bool,
    changes: Vec<Change>,
}

impl Plan {
    fn new(s: &State, selected: HeroId, goal: Goal, others: bool) -> Result<Self, String> {
        let roster = s.roster()?;
        let locks = s.locks()?;
        let mut plan = Self {
            revision: s.revision,
            selected,
            goal,
            others,
            changes: vec![],
        };
        let mut taken = BTreeSet::new();
        let recipients = if others {
            let road = &s.trails.chapters;
            let end = Stage::new(road.entered.saturating_mul(LENGTH))?;
            road.line_at(end)
                .into_iter()
                .filter(|id| *id != selected)
                .collect()
        } else {
            vec![selected]
        };
        // Предмет подходит одному месту, кольцо двум. Снятое в этом плане
        // остаётся у прежнего владельца до подтверждения и в кандидаты не попадает.
        let mut stock: [Vec<&Item>; Slot::COUNT] = Default::default();
        for item in s.inventory.storage() {
            if item.pinned() || locks.busy().items.contains(&item.id()) {
                continue;
            }
            for &slot in crate::gear::destinations(item) {
                stock[slot as usize].push(item);
            }
        }
        for hero in recipients {
            if others && locks.busy().heroes.contains(&hero) {
                continue;
            }
            locks.guard(&s.inventory, Some(hero), &[])?;
            let person = roster.hero(hero).map_err(|_| STALE)?;
            let equipped = s.inventory.equipped(hero).ok_or(STALE)?;
            let selection = s
                .loadouts
                .iter()
                .find(|p| p.owner() == hero)
                .ok_or(STALE)?
                .selection();
            let score = |value: &Stats| match goal {
                Goal::Single => selection.single_damage(value.basic(1, false)),
                Goal::Group => strike_preview(value, Build::from_selection(hero, selection)).group,
                Goal::Guard => value.start_hp(30).saturating_add(selection.health_bonus()),
            };
            let mut current = stats(equipped, &person.progress).with_guild(s.circle.bonuses(hero));
            let before = equipped.ids();
            let mut after = before;
            let mut order = Slot::ALL;
            // Первое улучшение кольца идёт в пустое или более слабое место.
            let power = |slot| equipped.get(slot).map_or(0, Item::value);
            if power(Slot::Ring2) < power(Slot::Ring1) {
                order.swap(Slot::Ring1 as usize, Slot::Ring2 as usize);
            }
            for slot in order {
                if equipped.get(slot).is_some_and(Item::pinned) {
                    continue;
                }
                let mut best = score(&current);
                let mut replacement = None;
                for &item in &stock[slot as usize] {
                    if taken.contains(&item.id()) {
                        continue;
                    }
                    let next = current
                        .compare_item_at(item, slot)
                        .map_err(|_| STALE)?
                        .after;
                    let value = score(&next);
                    if value > best {
                        replacement = Some((item.id(), next));
                        best = value;
                    }
                }
                if let Some((id, next)) = replacement {
                    after[slot as usize] = Some(id);
                    taken.insert(id);
                    current = next;
                }
            }
            if before != after {
                plan.changes.push(Change {
                    hero,
                    before,
                    after,
                });
            }
        }
        Ok(plan)
    }

    fn rows(&self, s: &State) -> Result<Vec<Value>, String> {
        let roster = s.roster()?;
        let mut rows = vec![];
        let describe = |id: Option<ItemId>| -> Result<_, String> {
            let Some(id) = id else {
                return Ok((String::new(), "Свободно".to_owned()));
            };
            let item = s.inventory.item(id).ok_or(STALE)?;
            Ok((
                id.get().to_string(),
                format!(
                    "{} +{} №{}",
                    crate::gear::item_title(item),
                    item.level(),
                    id.get()
                ),
            ))
        };
        for change in &self.changes {
            let hero = roster.hero(change.hero).map_err(|_| STALE)?;
            for (slot, (old, new)) in change.before.iter().zip(change.after).enumerate() {
                if *old == new {
                    continue;
                }
                let (before_id, before) = describe(*old)?;
                let (after_id, after) = describe(new)?;
                rows.push(json!({"hero_id":change.hero.get().to_string(),"hero_name":crate::company::identity::name(hero),
                    "slot":slot,"before":before,"after":after,"before_id":before_id,"after_id":after_id}));
            }
        }
        Ok(rows)
    }

    fn command(&self, undo: bool) -> Command {
        Command::Outfit(
            self.changes
                .iter()
                .map(|row| {
                    (
                        row.hero,
                        Box::new(if undo { row.before } else { row.after }),
                    )
                })
                .collect(),
        )
    }
}

impl Session {
    pub(super) fn fit_preview(
        &mut self,
        key: &str,
        goal: Goal,
        others: bool,
    ) -> Result<Value, String> {
        if self.suffix(key)? != "fit" {
            return Err(STALE.into());
        }
        let plan = Plan::new(&self.state, self.selected_hero, goal, others)?;
        let rows = plan.rows(&self.state)?;
        let mut reply = self.stock(None, "")?;
        let (key, reason) = if rows.is_empty() {
            (
                String::new(),
                if others {
                    "Для остальных свободных участников строя нет улучшений."
                } else {
                    "Свободных вещей для улучшения нет."
                },
            )
        } else {
            self.fit_offer = Some(plan);
            (format!("{}:confirm_fit", self.prefix), "")
        };
        reply["view"]["fit_offer"] = json!({"key":key,"rows":rows,"reason":reason});
        Ok(reply)
    }

    pub(super) fn apply_fit(&mut self, key: &str, undo: bool) -> Result<Value, String> {
        let tag = if undo { "undo_fit" } else { "confirm_fit" };
        if self.suffix(key)? != tag {
            return Err(STALE.into());
        }
        let mut plan = if undo {
            self.undo_fit.take()
        } else {
            self.fit_offer.take()
        }
        .ok_or(STALE)?;
        if self.selected_hero != plan.selected || self.state.revision != plan.revision {
            return Err(STALE.into());
        }
        if undo {
            for change in &plan.changes {
                if self
                    .state
                    .inventory
                    .equipped(change.hero)
                    .ok_or(STALE)?
                    .ids()
                    != change.after
                {
                    return Err(STALE.into());
                }
            }
        } else if Plan::new(&self.state, self.selected_hero, plan.goal, plan.others)? != plan {
            return Err(STALE.into());
        }
        // Одна команда повторно проверяет владельцев и занятость всех участников.
        if !self.commit(plan.command(undo))? {
            return Err(STALE.into());
        }
        let mut reply = self.stock(
            None,
            if undo {
                "Прежнее снаряжение возвращено."
            } else {
                "Снаряжение подобрано."
            },
        )?;
        if !undo {
            plan.revision = self.state.revision;
            self.undo_fit = Some(plan);
            reply["view"]["undo_fit_key"] = format!("{}:undo_fit", self.prefix).into();
        }
        Ok(reply)
    }
}

#[cfg(test)]
mod tests;
