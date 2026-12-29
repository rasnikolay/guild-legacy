//! Карта получает стабильные ID и одноразовые ключи конкретного показа.
//! Команды принимаются владельцем карты только с текущим префиксом.
pub mod chapter;
pub mod comparison;
pub mod identity;
pub(crate) mod impact;
pub mod income;
pub mod milestones;
pub mod options;
pub mod pairs;
pub mod preset;
pub mod specialties;
pub mod support;
pub mod targets;
pub mod teams;

use crate::{arena::Build, names::title};
use guild_systems::{
    campaign::State,
    formation::{Formation, Slots},
    ids::{HeroId, ItemId},
    inventory::{Inventory, Item, Slot},
    loadouts::{Loadout, Loadouts, Preset},
    roster::{
        Roster,
        company::{self, Change, Exchange, Locks, RECRUITS},
    },
    stats::{Stats, stats},
};
use serde_json::{Value, json};

const STALE: &str = "Карта изменилась. Проверьте состав ещё раз.";

fn hero(value: &str) -> Result<HeroId, String> {
    value
        .parse()
        .ok()
        .and_then(HeroId::new)
        .filter(|id| id.get().to_string() == value)
        .ok_or_else(|| STALE.into())
}

pub fn slots(input: [String; 5]) -> Result<Slots, String> {
    let mut result = [None; 5];
    for (slot, value) in result.iter_mut().zip(input) {
        if !value.is_empty() {
            *slot = Some(hero(&value)?);
        }
    }
    Ok(result)
}

fn label(item: Item) -> String {
    let effect = match item.effective_property() {
        Some(guild_systems::inventory::Property::Group(n)) => format!(" · группа +{n}"),
        Some(guild_systems::inventory::Property::Shield(n)) => format!(" · щит +{n}"),
        None => String::new(),
    };
    format!(
        "{} +{} №{}{effect}",
        title(&item),
        item.level(),
        item.id().get()
    )
}

/// Номера соответствуют местам в Selection::slots и протоколу боевого набора.
pub(crate) fn skill_name(id: u8) -> &'static str {
    match id {
        0 => "Свободно",
        1 => "Мощный удар",
        2 => "Размах",
        3 => "Защитный удар",
        4 => "Прикрытие",
        5 => "Пробой",
        6 => "Лечение",
        7 => "Напор",
        8 => "Стойкость",
        9 => "Защита строя",
        10 => "Сосредоточение",
        _ => unreachable!("неизвестное умение"),
    }
}

pub(crate) fn set_skills(set: &Loadout) -> String {
    use guild_systems::loadouts::skills::{Branch, Secondary};
    let mut names: Vec<_> = set
        .selection
        .slots()
        .into_iter()
        .filter(|&id| id != 0)
        .map(skill_name)
        .collect();
    if names.is_empty() {
        names.push("Только обычный удар");
    }
    if let Some(value) = set.selection.branch {
        names.push(match value {
            Branch::Assault => "Натиск",
            Branch::Defense => "Оборона",
            Branch::Warden => "Страж",
            Branch::Breaker => "Пробойник",
            Branch::Medic => "Медик",
        });
    }
    match set.reaction {
        Some(Branch::Assault) => names.push("Реакция — Натиск"),
        Some(Branch::Defense) => names.push("Реакция — Оборона"),
        _ => {}
    }
    match set.reserve {
        Some(Secondary::Sweep) => names.push("Резерв — Размах"),
        Some(Secondary::BraceHit) => names.push("Резерв — Защитный удар"),
        _ => {}
    }
    if set.slots == [None; Slot::COUNT] {
        String::new()
    } else {
        names.join(" · ")
    }
}

pub(crate) fn set_items(inventory: &Inventory, set: &Loadout) -> [String; Slot::COUNT] {
    set.slots.map(|slot| match slot {
        None => "—".into(),
        Some(id) => match inventory.item(id) {
            Some(item) => label(*item),
            None => format!("Утрачено №{}", id.get()),
        },
    })
}

fn prefix_key<'a>(prefix: &str, key: &'a str) -> Result<&'a str, String> {
    if prefix.is_empty() {
        return Err(STALE.into());
    }
    key.strip_prefix(prefix)
        .and_then(|suffix| suffix.strip_prefix(":company:"))
        .ok_or_else(|| STALE.into())
}

pub fn command(prefix: &str, key: &str) -> Result<Change, String> {
    let suffix = prefix_key(prefix, key)?;
    let (kind, id) = suffix.split_once(':').ok_or(STALE)?;
    let id = hero(id)?;
    match kind {
        "join" if RECRUITS.iter().any(|(n, _)| *n == id.get()) => Ok(Change::Join(id)),
        "save_first" => Ok(Change::Capture(id, Preset::First)),
        "save_second" => Ok(Change::Capture(id, Preset::Second)),
        "first" => Ok(Change::Apply(id, Preset::First)),
        "second" => Ok(Change::Apply(id, Preset::Second)),
        _ => Err(STALE.into()),
    }
}

pub fn exchange(
    prefix: &str,
    key: &str,
    revision: u64,
    roster: &Roster,
    inventory: &Inventory,
    locks: &Locks,
) -> Result<Exchange, String> {
    let suffix = prefix_key(prefix, key)?;
    let (to, item) = suffix
        .strip_prefix("exchange:")
        .and_then(|pair| pair.split_once(':'))
        .ok_or(STALE)?;
    let (item, target) = match item.split_once(':') {
        Some((item, "12")) => (item, Some(Slot::Ring1)),
        Some((item, "13")) => (item, Some(Slot::Ring2)),
        Some(_) => return Err(STALE.into()),
        None => (item, None),
    };
    let id = item
        .parse()
        .ok()
        .and_then(ItemId::new)
        .filter(|id| id.get().to_string() == item)
        .ok_or(STALE)?;
    let slot = inventory.item(id).ok_or(STALE)?.slot();
    if slot.is_ring() != target.is_some() {
        return Err(STALE.into());
    }
    Exchange::new_at(
        roster,
        inventory,
        locks,
        revision,
        hero(to)?,
        id,
        target.unwrap_or(slot),
    )
    .map_err(str::to_owned)
}

pub fn offer(exchange: &Exchange, key: &str) -> Value {
    let preview = exchange.preview();
    let from = preview
        .previous_owner()
        .map(|(id, name)| identity::name_for(id, name))
        .unwrap_or("Склад");
    let (id, name) = preview.recipient();
    let mut to = identity::name_for(id, name).to_owned();
    if preview.slot().is_ring() {
        to.push_str(&format!(" · {}", crate::names::slot_name(preview.slot())));
    }
    let incoming = label(preview.incoming());
    let outgoing = preview
        .replaced()
        .map(label)
        .unwrap_or_else(|| "Свободно".into());
    json!({"key":key,
        "before":[format!("{from} — {incoming}"),format!("{to} — {outgoing}")],
        "after":[format!("{from} — {outgoing}"),format!("{to} — {incoming}")]})
}

pub fn view(
    roster: &Roster,
    inventory: &Inventory,
    sets: &[Loadouts],
    locks: &Locks,
    prefix: &str,
) -> Result<Value, String> {
    company::validate(roster, inventory, sets)?;
    if prefix.is_empty() {
        return Err(STALE.into());
    }
    let mut heroes = Vec::new();
    for member in roster.heroes() {
        let id = member.id;
        let number = id.get();
        let reason = locks.guard(inventory, Some(id), &[]).err().unwrap_or("");
        let gear = inventory.equipped(id).ok_or(STALE)?;
        let items: Vec<_> = gear.items().copied().map(label).collect();
        let pair = sets.iter().find(|pair| pair.owner() == id).ok_or(STALE)?;
        let mut active_set_name = "";
        let options = [("first", Preset::First), ("second", Preset::Second)].map(|(op, preset)| {
            let saved = pair.get(preset);
            let current = pair.capture_current(&saved.name, gear);
            if active_set_name.is_empty() && &current == saved && !pair.mode_change(preset) {
                active_set_name=&saved.name;
            }
            let save_reason = if reason.is_empty() && &current == saved {
                "Состав набора не изменился."
            } else {
                reason
            };
            let save_key = if save_reason.is_empty() {
                format!("{prefix}:company:save_{op}:{number}")
            } else {
                String::new()
            };
            let reason = locks.check_set(pair, inventory, preset).err().unwrap_or("");
            let key = if reason.is_empty() {
                format!("{prefix}:company:{op}:{number}")
            } else {
                String::new()
            };
            json!({"name":saved.name,"key":key,"reason":reason,
                "specialization":specialties::title(pair,preset),"pair":pairs::id(pair.pair(preset)),"reserve":options::reserve_id(saved.reserve),"reaction":options::reaction_id(saved.reaction),
                "items":set_items(inventory,saved),"skills":set_skills(saved),
                "save_key":save_key,"save_reason":save_reason})
        });
        let mut exchanges = Vec::new();
        for (owner, other) in inventory.heroes().filter(|(owner, _)| *owner != id) {
            let from = roster.hero(owner).map_err(|_| STALE)?;
            for item in other.items() {
                let item_id = item.id().get().to_string();
                for &slot in crate::gear::destinations(item) {
                    let reason = Exchange::new_at(roster, inventory, locks, 0, id, item.id(), slot)
                        .err()
                        .unwrap_or("");
                    let mut title = label(*item);
                    let mut key = format!("{prefix}:company:exchange:{number}:{item_id}");
                    if slot.is_ring() {
                        title.push_str(&format!(" → {}", crate::names::slot_name(slot)));
                        key.push_str(&format!(":{}", slot as usize));
                    }
                    if !reason.is_empty() {
                        key.clear();
                    }
                    exchanges.push(json!({"key":key,"preview":true,"item_id":item_id,"title":title,"slot":slot as usize,
                        "owner":identity::name(from),"owner_id":owner.get().to_string(),"reason":reason}));
                }
            }
        }
        let guard = locks.guard_site(id);
        heroes.push(json!({"id":number.to_string(),"name":identity::name(member),"level":member.progress.level().to_string(),
            "experience":member.progress.total_experience().to_string(),"reason":reason,
            "on_guard":guard.is_some(),"guard_land":guard.map_or("", |site| site.name),
            "active_set_name":active_set_name,"items":items,"sets":options,"exchanges":exchanges}));
    }
    let mut recruits = Vec::new();
    for (number, _) in RECRUITS {
        let id = HeroId::new(number).ok_or(STALE)?;
        if roster.hero(id).is_ok() {
            continue;
        }
        let reason = if heroes.len() >= guild_systems::roster::MAX_MEMBERS {
            "Все герои уже приняты."
        } else if inventory.last_item_id().get() == u128::MAX {
            "Не удалось выделить номер снаряжения."
        } else {
            ""
        };
        let key = if reason.is_empty() {
            format!("{prefix}:company:join:{number}")
        } else {
            String::new()
        };
        let guest = company::guest(number).ok_or(STALE)?;
        recruits.push(json!({"id":number.to_string(),"name":guest.name,"bio":guest.bio,"key":key,"reason":reason}));
    }
    Ok(
        json!({"set_preview_enabled":true,"limit":guild_systems::roster::MAX_MEMBERS,"heroes":heroes,"recruits":recruits}),
    )
}

pub fn members(
    roster: &Roster,
    inventory: &Inventory,
    sets: &[Loadouts],
    formation: &Formation,
) -> Result<Vec<(Stats, Build)>, String> {
    company::validate(roster, inventory, sets)?;
    formation
        .participants()
        .map(|id| {
            let person = roster.hero(id).map_err(|_| STALE)?;
            let gear = inventory.equipped(id).ok_or(STALE)?;
            let pair = sets.iter().find(|pair| pair.owner() == id).ok_or(STALE)?;
            Ok((
                stats(gear, &person.progress),
                Build::from_selection(id, pair.selection()),
            ))
        })
        .collect()
}

/// Берём прибавки по владельцу набора независимо от места героя в строю.
pub fn guild_members(s: &State, formation: &Formation) -> Result<Vec<(Stats, Build)>, String> {
    let team = members(&s.roster()?, &s.inventory, &s.loadouts, formation)?;
    Ok(team
        .into_iter()
        .map(|(stats, build)| (stats.with_guild(s.circle.bonuses(build.hero_id)), build))
        .collect())
}

#[cfg(test)]
mod tests {
    use super::*;
    use guild_systems::{campaign::FOUNDER, roster::Hero};

    fn pair() -> (Roster, Inventory, Vec<Loadouts>) {
        let mut inventory = Inventory::new(FOUNDER);
        let founder = Hero {
            id: FOUNDER,
            name: "А".into(),
            progress: Default::default(),
        };
        let (mut roster, _) = Roster::migrate(founder, &inventory).unwrap();
        let mut pairs = vec![Loadouts::migrate(FOUNDER, &inventory).unwrap()];
        let locks = Locks::default();
        let data = view(&roster, &inventory, &pairs, &locks, "1:1").unwrap();
        let key = data["recruits"][0]["key"].as_str().unwrap();
        command("1:1", key)
            .unwrap()
            .apply(&mut roster, &mut inventory, &mut pairs, &locks)
            .unwrap();
        (roster, inventory, pairs)
    }

    #[test]
    fn карта_должна_показать_сохранённые_вещи_и_умения_до_смены() {
        use guild_systems::loadouts::skills::Passive;
        let (roster, inventory, mut pairs) = pair();
        let mut saved = pairs[1].get(Preset::First).clone();
        saved.selection.passive = Some(Passive::Vigor);
        pairs[1].save(Preset::First, saved, &inventory).unwrap();
        let data = view(&roster, &inventory, &pairs, &Locks::default(), "1:1").unwrap();
        assert_eq!(data["heroes"][1]["active_set_name"], "");
        assert_eq!(
            data["heroes"][0]["active_set_name"],
            pairs[0].get(Preset::First).name
        );
        let set = &data["heroes"][1]["sets"][0];
        let blade = inventory
            .equipped(pairs[1].owner())
            .unwrap()
            .items()
            .next()
            .unwrap();
        assert_eq!(set["items"][0], label(*blade));
        assert_eq!(set["skills"], "Мощный удар · Стойкость");
    }

    #[test]
    fn подпись_набора_должна_сохранить_очерёдность_без_добавления_мощного_удара() {
        let (_, _, pairs) = pair();
        let mut saved = pairs[1].get(Preset::First).clone();
        saved.selection = saved.selection.with_slots([3, 8, 2, 0, 7]).unwrap();
        assert_eq!(
            set_skills(&saved),
            "Защитный удар · Стойкость · Размах · Напор"
        );
    }

    #[test]
    fn кольцо_спутника_должно_требовать_выбор_места_для_обмена() {
        let (roster, mut inventory, pairs) = pair();
        let locks = Locks::default();
        let spec = guild_systems::chapters::Stage::new(90)
            .unwrap()
            .drops()
            .next()
            .unwrap()
            .spec;
        let id = inventory.issue(spec).unwrap().id;
        inventory
            .equip_at(pairs[1].owner(), id, Slot::Ring1)
            .unwrap();
        let data = view(&roster, &inventory, &pairs, &locks, "2:2").unwrap();
        let rows = data["heroes"][0]["exchanges"].as_array().unwrap();
        let choices: Vec<_> = rows
            .iter()
            .filter(|row| row["item_id"] == id.get().to_string())
            .collect();
        assert_eq!(choices.len(), 2);
        assert_ne!(choices[0]["title"], choices[1]["title"]);
        for (row, slot) in choices.iter().zip([Slot::Ring1, Slot::Ring2]) {
            let key = row["key"].as_str().unwrap();
            let missing = key.rsplit_once(':').unwrap().0;
            assert!(exchange("2:2", missing, 2, &roster, &inventory, &locks).is_err());
            let plan = exchange("2:2", key, 2, &roster, &inventory, &locks).unwrap();
            assert_eq!(plan.preview().slot(), slot);
            assert!(
                offer(&plan, "confirm")["after"][1]
                    .as_str()
                    .unwrap()
                    .contains(crate::names::slot_name(slot))
            );
        }
    }

    #[test]
    fn старый_ключ_не_должен_открыть_обмен_на_новой_карте() {
        let (roster, inventory, pairs) = pair();
        let locks = Locks::default();
        let data = view(&roster, &inventory, &pairs, &locks, "2:2").unwrap();
        let key = data["heroes"][0]["exchanges"][0]["key"].as_str().unwrap();
        assert!(exchange("3:2", key, 2, &roster, &inventory, &locks).is_err());
    }

    #[test]
    fn просмотр_должен_показать_обе_стороны_обмена() {
        let (roster, inventory, pairs) = pair();
        let locks = Locks::default();
        let data = view(&roster, &inventory, &pairs, &locks, "2:2").unwrap();
        let key = data["heroes"][0]["exchanges"][0]["key"].as_str().unwrap();
        let plan = exchange("2:2", key, 2, &roster, &inventory, &locks).unwrap();
        let dialog = offer(&plan, "3:2:exchange");
        let before = &dialog["before"];
        let after = &dialog["after"];
        assert!(before[0].as_str().unwrap().ends_with("№2"));
        assert!(before[1].as_str().unwrap().ends_with("№1"));
        assert!(after[0].as_str().unwrap().ends_with("№1"));
        assert!(after[1].as_str().unwrap().ends_with("№2"));
    }

    #[test]
    fn пустой_круг_должен_сохранить_состав_и_прежние_характеристики() {
        use guild_systems::campaign::Command;

        let s = State::new(1.try_into().unwrap(), "test", "Г", "А").unwrap();
        let join = Command::Company(Change::Join(HeroId::new(2).unwrap()));
        let s = s.apply(s.revision, join).unwrap().unwrap();
        let roster = s.roster().unwrap();
        let positions = slots(["", "2", "", "", "1"].map(String::from)).unwrap();
        let (formation, _) = s
            .locks()
            .unwrap()
            .prepare(&roster, &s.inventory, positions)
            .unwrap();
        let original = members(&roster, &s.inventory, &s.loadouts, &formation).unwrap();
        assert_eq!(guild_members(&s, &formation).unwrap(), original);
    }

    #[test]
    fn передача_в_бой_должна_сохранить_порядок_непустых_позиций() {
        let (roster, inventory, pairs) = pair();
        let positions = slots(["", "2", "", "", "1"].map(String::from)).unwrap();
        let (formation, _) = Locks::default()
            .prepare(&roster, &inventory, positions)
            .unwrap();
        let party = members(&roster, &inventory, &pairs, &formation).unwrap();
        assert_eq!(
            party
                .iter()
                .map(|(_, build)| build.hero_id.get())
                .collect::<Vec<_>>(),
            [2, 1]
        );
    }
}

pub(crate) mod saved;
