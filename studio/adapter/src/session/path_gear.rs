//! Карточка пути не даёт права надеть вещь. После сверки открываем обычное
//! снаряжение с новым поколением ключей, не меняя профиль.
use super::{ItemId, Location, STALE, State, Value};
use guild_systems::{ids::HeroId, skills::milestones::Milestone};

#[derive(Default)]
pub(super) struct Shown(Vec<(Milestone, ItemId)>);

fn items(root: &Value) -> impl Iterator<Item = (Milestone, ItemId)> + '_ {
    std::iter::once(root)
        .chain(root["alternatives"].as_array().into_iter().flatten())
        .filter_map(|path| {
            let next = &path["next"];
            if next["kind"] != "equip" || path["busy_reason"] != "" || next["reason"] != "" {
                return None;
            }
            Some((
                Milestone::parse(path["id"].as_str()?)?,
                ItemId::new(next["item_id"].as_str()?.parse().ok()?)?,
            ))
        })
}

impl Shown {
    pub(super) fn attach(view: &mut Value) -> Self {
        view["path_gear_enabled"] = view["path"].is_object().into();
        Self(items(&view["path"]).collect())
    }

    pub(super) fn resolve(&self, s: &State, hero: HeroId, id: &str) -> Result<ItemId, String> {
        let goal = Milestone::parse(id).ok_or(STALE)?;
        let &(_, item) = self.0.iter().find(|(m, _)| *m == goal).ok_or(STALE)?;
        s.locks()?.guard(&s.inventory, Some(hero), &[item])?;
        if s.inventory.location(item) != Some(Location::Storage)
            || !items(&crate::company::milestones::view(s, hero)?).any(|p| p == (goal, item))
        {
            return Err(STALE.into());
        }
        Ok(item)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{company::milestones, session::Request};
    use guild_systems::{
        campaign::{Checkpoint, FOUNDER},
        drops,
        skills::Selection,
    };
    use serde_json::json;
    use std::num::{NonZeroU64, NonZeroU128};

    fn shown(s: &State) -> (Shown, Value) {
        let mut v = json!({"path":milestones::view(s,FOUNDER).unwrap()});
        (Shown::attach(&mut v), v)
    }
    fn issue(s: &mut State, n: u64) -> ItemId {
        let id = s
            .inventory
            .issue(drops::for_win(NonZeroU64::new(n).unwrap()))
            .unwrap()
            .id;
        s.inventory.sharpen(id).unwrap();
        id
    }
    fn ready() -> (State, ItemId) {
        let mut s = State::new(NonZeroU128::MIN, "test", "А", "Б").unwrap();
        s.skills.training = true;
        s.skills.guild_drill = true;
        s.skills.schools.nodes = [true, true];
        s.skills.studies = [true, true, true];
        s.loadouts[0].set_selection(Selection::from_ids([4, 0, 0]).unwrap());
        s.progress.gain_experience(600).unwrap();
        s.skills.schools.uses_by_hero.insert(FOUNDER, [1, 24]);
        let item = issue(&mut s, 1);
        (s, item)
    }
    #[test]
    fn семь_путей_должны_сохранить_свои_идентификаторы_без_записи() {
        let s = State::new(NonZeroU128::MIN, "test", "А", "Б").unwrap();
        let before = crate::wire::encode(&s).unwrap();
        let old = crate::wire::decode(&before).unwrap();
        let (shown, v) = shown(&old);
        assert_eq!(v["path_gear_enabled"], true);
        let root = &v["path"];
        let paths = std::iter::once(root)
            .chain(root["alternatives"].as_array().unwrap())
            .collect::<Vec<_>>();
        assert_eq!(paths.len(), 7);
        for m in Milestone::ALL {
            assert_eq!(paths.iter().filter(|p| p["id"] == m.id()).count(), 1);
            let request = json!({"op":"path_gear","id":m.id()});
            assert!(
                matches!(serde_json::from_value(request),Ok(Request::PathGear{id}) if Milestone::parse(&id)==Some(m))
            );
            assert!(shown.resolve(&old, FOUNDER, m.id()).is_err());
        }
        assert_eq!(before, crate::wire::encode(&old).unwrap());
    }
    #[test]
    fn другой_путь_должен_открыть_именно_показанную_вещь_без_смены() {
        let (s, item) = ready();
        let before = s.clone();
        let (shown, _) = shown(&s);
        assert!(shown.resolve(&s, FOUNDER, "rally").is_err());
        let target = shown.resolve(&s, FOUNDER, "relay").unwrap();
        assert_eq!(target, item);
        let gear = crate::gear_page::view_for(&s, FOUNDER, "new", Some(target), None).unwrap();
        assert_eq!(gear["focus_id"], item.get().to_string());
        assert_eq!(s, before);
    }
    #[test]
    fn занятость_после_показа_должна_остановить_переход() {
        let (mut s, _) = ready();
        let (shown, _) = shown(&s);
        s.active = Some(Checkpoint {
            attempt: 6,
            encounter: 1,
            completed_steps: 0,
        });
        assert!(shown.resolve(&s, FOUNDER, "relay").is_err());
    }
    #[test]
    fn изменение_следующего_шага_не_должно_подменять_вещь() {
        let (mut s, item) = ready();
        let (old, _) = shown(&s);
        s.inventory.equip(FOUNDER, item).unwrap();
        let next = issue(&mut s, 4);
        assert!(old.resolve(&s, FOUNDER, "relay").is_err());
        assert_eq!(shown(&s).0.resolve(&s, FOUNDER, "relay").unwrap(), next);
    }
}
