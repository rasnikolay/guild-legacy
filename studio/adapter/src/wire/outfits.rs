//! Снимок хранит только имена и ссылки. При совпадении с результатом
//! переноса оставляем прежнее представление, включая контрольную сумму.
use super::{FOUNDER, Inventory, State, item_id};
use guild_systems::{
    ids::HeroId,
    inventory::Slot,
    loadouts::{Loadout, Loadouts, Preset},
};
use serde::{Deserialize, Serialize};

const BAD: &str = "Некорректные наборы снаряжения.";
pub(super) const LEGACY_COUNT: usize = 4;

#[derive(Serialize, Deserialize)]
pub(super) struct SavedOwner(u64, [SavedSet; 2]);

#[derive(Serialize, Deserialize)]
struct SavedSet(String, Vec<Option<String>>);

pub(super) fn extended(state: &State) -> bool {
    state.inventory.extended()
        || state.loadouts.iter().any(|pair| {
            [Preset::First, Preset::Second].into_iter().any(|p| {
                pair.get(p).slots[LEGACY_COUNT..]
                    .iter()
                    .any(Option::is_some)
            })
        })
}

pub(super) fn check_width(rows: &[SavedOwner], extended: bool) -> Result<(), &'static str> {
    let width = if extended { Slot::COUNT } else { LEGACY_COUNT };
    if (extended && rows.is_empty())
        || rows
            .iter()
            .any(|owner| owner.1.iter().any(|set| set.1.len() != width))
    {
        return Err(BAD);
    }
    Ok(())
}

impl SavedSet {
    fn restore(self) -> Result<Loadout, &'static str> {
        if !matches!(self.1.len(), LEGACY_COUNT | Slot::COUNT) {
            return Err(BAD);
        }
        let mut set = Loadout::empty(self.0);
        for (slot, value) in set.slots.iter_mut().zip(self.1) {
            *slot = value.as_deref().map(item_id).transpose()?;
        }
        Ok(set)
    }
}

pub(crate) fn implicit(state: &State) -> bool {
    matches!(&state.loadouts[..], [sets] if Loadouts::migrate(FOUNDER, &state.inventory).as_ref() == Ok(sets))
}

#[cfg(any(test, feature = "prototypes"))]
pub(super) fn capture(sets: &[Loadouts]) -> Vec<SavedOwner> {
    capture_for(sets, LEGACY_COUNT)
}

pub(super) fn capture_for(sets: &[Loadouts], width: usize) -> Vec<SavedOwner> {
    sets.iter()
        .map(|owner| {
            let pair = [Preset::First, Preset::Second].map(|preset| {
                let set = owner.get(preset);
                SavedSet(
                    set.name.clone(),
                    set.slots[..width]
                        .iter()
                        .map(|id| id.map(|id| id.get().to_string()))
                        .collect(),
                )
            });
            SavedOwner(owner.owner().get(), pair)
        })
        .collect()
}

pub(super) fn present<'de, D: serde::Deserializer<'de>>(d: D) -> Result<Vec<SavedOwner>, D::Error> {
    let rows = Vec::<SavedOwner>::deserialize(d)?;
    if rows.is_empty() {
        return Err(serde::de::Error::custom(BAD));
    }
    Ok(rows)
}

pub(super) fn restore(
    rows: Vec<SavedOwner>,
    inventory: &Inventory,
) -> Result<Vec<Loadouts>, &'static str> {
    if rows.is_empty() {
        return Ok(vec![
            Loadouts::migrate(FOUNDER, inventory).map_err(|_| BAD)?,
        ]);
    }
    rows.into_iter()
        .map(|SavedOwner(owner, [first, second])| {
            Loadouts::restore(
                HeroId::new(owner).ok_or(BAD)?,
                [first.restore()?, second.restore()?],
                inventory,
            )
            .map_err(|_| BAD)
        })
        .collect()
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::wire::{Body, decode, encode};
    use guild_systems::{campaign::Command, ids::ItemId, loadouts::Plan};
    use std::num::NonZeroU128;

    fn start() -> State {
        let mut s = State::new(NonZeroU128::MIN, "test", "А", "Б").unwrap();
        s.inventory = Inventory::migrate(FOUNDER, (1, 3), [(u64::MAX, 7)]).unwrap();
        s
    }

    fn step(state: &State, cmd: Command) -> State {
        state.apply(state.revision, cmd).unwrap().unwrap()
    }

    fn reopen(state: &State) -> State {
        decode(&encode(state).unwrap()).unwrap()
    }

    fn plan(state: &State, preset: Preset, name: Option<&str>) -> Command {
        Command::Loadout(Box::new(Plan::new(state, FOUNDER, preset, name).unwrap()))
    }

    #[test]
    fn старый_снимок_должен_восстановить_первый_набор_из_надетого() {
        let mut s = start();
        s.inventory
            .equip(FOUNDER, ItemId::new(u64::MAX.into()).unwrap())
            .unwrap();
        let mut body = Body::capture(&s).unwrap();
        body.loadouts.clear();
        let restored = body.restore().unwrap();
        let sets = &restored.loadouts[0];
        assert_eq!(
            sets.get(Preset::First).slots[0],
            ItemId::new(u64::MAX.into())
        );
        assert_eq!(sets.get(Preset::Second).slots, [None; Slot::COUNT]);
        assert!(Body::capture(&restored).unwrap().loadouts.is_empty());
    }

    #[test]
    fn смена_после_переноса_должна_сохранить_состав_и_счётчик() {
        let start = start();
        let id = ItemId::new(u64::MAX.into()).unwrap();
        let changed = step(&start, Command::Equip(id));
        let saved = reopen(&step(
            &changed,
            plan(&changed, Preset::Second, Some("Запас")),
        ));
        let first = reopen(&step(&saved, plan(&saved, Preset::First, None)));
        let second = reopen(&step(&first, plan(&first, Preset::Second, None)));
        assert_eq!(second.inventory, changed.inventory);
        assert_eq!(second.inventory.last_item_id(), id);
        assert_eq!(second.loadouts[0].get(Preset::Second).name, "Запас");
        assert_eq!(first.inventory, start.inventory);
    }

    #[test]
    fn набор_не_должен_принимать_неизвестного_владельца() {
        let mut body = Body::capture(&start()).unwrap();
        body.loadouts = capture(&start().loadouts);
        body.loadouts[0].0 = 2;
        assert!(body.restore().is_err());
    }

    #[test]
    fn утраченная_ссылка_должна_сохраниться_без_выдачи_вещи() {
        let mut body = Body::capture(&start()).unwrap();
        body.loadouts = capture(&start().loadouts);
        body.loadouts[0].1[1].1[0] = Some("42".into());
        let saved = reopen(&body.restore().unwrap());
        let missing = ItemId::new(42).unwrap();
        assert_eq!(
            saved.loadouts[0].get(Preset::Second).slots[0],
            Some(missing)
        );
        assert!(saved.inventory.item(missing).is_none());
        assert!(Plan::new(&saved, FOUNDER, Preset::Second, None).is_err());
    }

    #[test]
    fn старое_подтверждение_не_должно_сработать_после_отправления() {
        let s = start();
        let save = plan(&s, Preset::Second, Some("Запас"));
        let away = step(&s, Command::Begin);
        assert!(away.apply(away.revision, save).is_err());
    }
}
