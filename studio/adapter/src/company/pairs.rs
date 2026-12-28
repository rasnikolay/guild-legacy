//! Только новый старт. При продолжении связку берут из боевой точки.
mod preparation;
pub(crate) use preparation::{prepare, steps};

use crate::arena;
use guild_systems::{
    campaign::State,
    forge,
    formation::Formation,
    ids::HeroId,
    loadouts::Preset,
    skills::{Action, Pair, Plan, study_open},
};
use serde_json::{Value, json};
pub const ENABLED: bool = true;
const STALE: &str = "Откройте настройки связки заново.";
const OPTIONS: [Option<Pair>; 3] = [None, Some(Pair::Guard), Some(Pair::Tempo)];
const PRESETS: [Preset; 2] = [Preset::First, Preset::Second];

pub fn choices(s: &State, formation: &Formation) -> Result<Vec<(HeroId, arena::Pair)>, String> {
    let mut out = Vec::new();
    for hero in formation.participants() {
        let sets = s.loadouts.iter().find(|p| p.owner() == hero).ok_or(STALE)?;
        if let Some(pair) = sets.effective_pair(s)? {
            out.push((
                hero,
                match pair {
                    Pair::Guard => arena::Pair::Guard,
                    Pair::Tempo => arena::Pair::Tempo,
                },
            ));
        }
    }
    Ok(out)
}

pub fn id(pair: Option<Pair>) -> &'static str {
    match pair {
        None => "none",
        Some(Pair::Guard) => "guard",
        Some(Pair::Tempo) => "tempo",
    }
}
pub fn title(pair: Option<Pair>) -> &'static str {
    match pair {
        None => "Без связки",
        Some(Pair::Guard) => "Защита",
        Some(Pair::Tempo) => "Темп",
    }
}

/// Выбор в наборе сам по себе не доказывает, что обе части надеты.
pub(crate) fn attach_change(
    before: &State,
    after: &State,
    hero: HeroId,
    row: &mut Value,
) -> Result<(), String> {
    let active = |s: &State| -> Result<Value, String> {
        let sets = s.loadouts.iter().find(|p| p.owner() == hero).ok_or(STALE)?;
        let pair = sets.effective_pair(s)?;
        Ok(json!({"id":id(pair),"title":title(pair),"effect":effect(pair)}))
    };
    let previous = active(before)?;
    let next = active(after)?;
    row["pair_before"] = previous;
    row["pair_after"] = next;
    Ok(())
}

fn effect(pair: Option<Pair>) -> &'static str {
    match pair {
        None => "Без дополнительного эффекта.",
        Some(Pair::Guard) => {
            "Первый дошедший обход за зал наносит до 3 урона меньше после обычной защиты."
        }
        Some(Pair::Tempo) => {
            "Если этот герой первым за зал сорвёт тяжёлый удар, восстановление его второго приёма сократится максимум на 30 шагов. Не складывается с воодушевлением."
        }
    }
}
fn key(prefix: &str, hero: HeroId, p: Preset, c: Option<Pair>) -> String {
    format!("{prefix}:pair:{}:{}:{}", hero.get(), p as usize, id(c))
}
pub fn view(s: &State, hero: HeroId, prefix: &str) -> Result<Value, String> {
    if !ENABLED {
        return Ok(json!([]));
    }
    rows(s, hero, prefix)
}
fn rows(s: &State, hero: HeroId, prefix: &str) -> Result<Value, String> {
    let sets = s.loadouts.iter().find(|p| p.owner() == hero).ok_or(STALE)?;
    let mut rows = Vec::new();
    for p in PRESETS {
        let old = sets.pair(p);
        let mut choices = Vec::new();
        let mut reason = "";
        for c in OPTIONS {
            let plan = Plan::new(s, &s.skills, hero, Action::ChoosePair(p, c))?;
            let parts = c
                .map(|x| x.parts(sets, p, &s.inventory))
                .unwrap_or_default();
            let unsharpened: Vec<_> = parts
                .iter()
                .flatten()
                .filter(|item| item.level() == 0)
                .map(|item| item.id().get().to_string())
                .collect();
            let needed = unsharpened.len() as u64;
            let base = forge::first_pair_cost();
            let gold = base.gold / 2 * needed;
            let metal = base.metal / 2 * needed;
            let have = s.treasury.balance();
            let condition = match c {
                None => "Снимает связку без изменения вещей.",
                Some(Pair::Guard) => "Нагрудник и обувь от +1.",
                Some(Pair::Tempo) => "Клинок и перчатки от +1.",
            };
            let invalid = c.and_then(|x| x.check(sets, p, &s.inventory, &s.skills).err());
            if plan.selected() {
                reason = invalid.unwrap_or("");
            }
            let token = if plan.reason().is_none() && !prefix.is_empty() {
                key(prefix, hero, p, c)
            } else {
                String::new()
            };
            choices.push(json!({
                "id":id(c),"title":title(c),"key":token,"condition":condition,
                "reason":invalid.or(plan.reason()).unwrap_or(""),"selected":plan.selected(),
                "slots":c.map(|pair|pair.slots().map(|slot|slot as usize)),
                "items":parts.map(|v|v.map(super::label)), "item_ids":parts.map(|v|v.map(|item|item.id().get().to_string())),
                "sharpen":{"item_ids":unsharpened,"gold":gold,"metal":metal,"missing_gold":gold.saturating_sub(have.gold),"missing_metal":metal.saturating_sub(have.metal)},
                "before":effect(old),"after":effect(c)
            }));
        }
        let active = sets.pair_ids()[0] == p as u8 + 1 && sets.effective_pair(s)?.is_some();
        // Настройка уже выбрана. Доступность надевания проверяем по всему набору.
        let can_try = old.is_some()
            && !active
            && reason.is_empty()
            && study_open(s)
            && guild_systems::loadouts::Plan::new(s, hero, p, None).is_ok();
        rows.push(json!({"name":sets.get(p).name,"preset":p as usize,"selected":id(old),"choices":choices,"reason":reason,
            "active":active,"can_try":can_try
        }));
    }
    Ok(Value::Array(rows))
}

/// Только на странице развития, после подготовки целей для обоих наборов.
/// Здесь нет ключа команды: выбор источника остаётся за игроком.
pub(crate) fn attach_search(s: &State, hero: HeroId, view: &mut Value) {
    if !study_open(s) {
        return;
    }
    if !s.skills.pair_study {
        if let Some(plan) = prepare(s, hero, None) {
            view["pair_plan"] = plan;
        }
        return;
    }
    if let Some(steps) = steps(s, hero, None) {
        view["pair_steps"] = steps;
    }
    let Some(sets) = s.loadouts.iter().find(|sets| sets.owner() == hero) else {
        return;
    };
    let owner = hero.get().to_string();
    for preset in PRESETS {
        let index = preset as usize;
        for pair in OPTIONS.into_iter().flatten() {
            let slot = match pair.parts(sets, preset, &s.inventory) {
                [None, Some(_)] => pair.slots()[0],
                [Some(_), None] => pair.slots()[1],
                _ => continue,
            } as usize;
            // Утраченная ссылка тоже даёт None в parts, но место занято.
            if sets.get(preset).slots[slot].is_some() {
                continue;
            }
            let available = view["loadouts"][index]["targets"]
                .as_array()
                .is_some_and(|targets| {
                    targets.iter().any(|t| {
                        t["hero_id"] == owner
                            && t["preset"] == index
                            && t["slot"] == slot
                            && t["previous_id"] == ""
                            && t["reason"] == ""
                            && t["percent"]
                                .as_u64()
                                .is_some_and(|n| (1..=100).contains(&n))
                            && t["key"].as_str().is_some_and(|key| !key.is_empty())
                    })
                });
            if available
                && view["pairs"][index]["preset"] == index
                && let Some(choice) = view["pairs"][index]["choices"]
                    .as_array_mut()
                    .and_then(|rows| rows.iter_mut().find(|r| r["id"] == id(Some(pair))))
            {
                choice["missing_slot"] = slot.into();
            }
        }
    }
}

pub fn preview(
    s: &State,
    hero: HeroId,
    prefix: &str,
    token: &str,
) -> Result<(Plan, String, String), String> {
    if !ENABLED || prefix.is_empty() {
        return Err(STALE.into());
    }
    review(s, hero, prefix, token)
}
fn review(
    s: &State,
    hero: HeroId,
    prefix: &str,
    token: &str,
) -> Result<(Plan, String, String), String> {
    let sets = s.loadouts.iter().find(|p| p.owner() == hero).ok_or(STALE)?;
    for p in PRESETS {
        for c in OPTIONS {
            if key(prefix, hero, p, c) != token {
                continue;
            }
            let plan = Plan::new(s, &s.skills, hero, Action::ChoosePair(p, c))?;
            if let Some(reason) = plan.reason() {
                return Err(reason.into());
            }
            let parts = c
                .map(|pair| {
                    pair.parts(sets, p, &s.inventory)
                        .into_iter()
                        .flatten()
                        .map(super::label)
                        .collect::<Vec<_>>()
                        .join(" · ")
                })
                .unwrap_or_default();
            return Ok((
                plan,
                format!("{} · {}", sets.get(p).name, title(c)),
                format!(
                    "Было · {}\nСтанет · {}\n{parts}\nПримените набор для нового похода.",
                    effect(sets.pair(p)),
                    effect(c)
                ),
            ));
        }
    }
    Err(STALE.into())
}

#[cfg(test)]
mod tests {
    use super::*;
    use guild_systems::{
        campaign::FOUNDER,
        formation::Roster,
        grants::Key,
        inventory::{ItemDef, ItemSpec, Quality},
        loadouts::Loadout,
    };
    fn sample() -> State {
        State::new(std::num::NonZeroU128::MIN, "test", "Г", "А").unwrap()
    }
    fn formation() -> Formation {
        Formation::restore(
            [Some(FOUNDER), None, None, None, None],
            Roster {
                available: &[FOUNDER],
                limit: 1,
            },
        )
        .unwrap()
    }
    #[test]
    fn прежняя_запись_не_должна_включать_эффект() {
        let s = sample();
        assert!(choices(&s, &formation()).unwrap().is_empty());
        assert!(
            rows(&s, FOUNDER, "x").unwrap()[0]["choices"]
                .as_array()
                .unwrap()
                .iter()
                .all(|c| c["key"] == "")
        );
    }
    #[test]
    fn подтверждение_должно_требовать_свежий_ключ_и_обе_заточки() {
        let mut s = sample();
        s.skills.pair_study = true;
        s.trails.history.wins.insert(
            Key {
                route: 9,
                difficulty: 0,
                version: 5,
            },
            1,
        );
        for def in [ItemDef::Chest, ItemDef::Boots] {
            let id = s
                .inventory
                .issue(ItemSpec {
                    def,
                    quality: Quality::Blue,
                    base: 5,
                    property: None,
                })
                .unwrap()
                .id;
            s.inventory.equip(FOUNDER, id).unwrap();
        }
        let set = Loadout::capture("Щит", s.inventory.equipped(FOUNDER).unwrap());
        s.loadouts[0]
            .save(Preset::First, set, &s.inventory)
            .unwrap();
        let row = &rows(&s, FOUNDER, "old").unwrap()[0]["choices"][1];
        assert_eq!(row["key"], "");
        assert_eq!(row["sharpen"]["missing_metal"], 4);
        assert_eq!(row["sharpen"]["missing_gold"], 6);
        for item in Pair::Guard
            .parts(&s.loadouts[0], Preset::First, &s.inventory)
            .into_iter()
            .flatten()
        {
            s.inventory.sharpen(item.id()).unwrap();
        }
        let row = &rows(&s, FOUNDER, "new").unwrap()[0]["choices"][1];
        let token = row["key"].as_str().unwrap();
        assert!(review(&s, FOUNDER, "old", token).is_err());
        let before = s.clone();
        let (p, _, _) = review(&s, FOUNDER, "new", token).unwrap();
        assert_eq!(s, before);
        p.apply(&mut s).unwrap();
        assert!(p.apply(&mut s).is_err());
        assert!(choices(&s, &formation()).unwrap().is_empty());
        s.loadouts[0].activate(Preset::First);
        assert_eq!(
            choices(&s, &formation()).unwrap(),
            vec![(FOUNDER, arena::Pair::Guard)]
        );
    }

    use crate::company::targets;
    use guild_systems::{
        campaign::{Command, mission::Mission},
        drops::atlas_data::{self, Departure},
        inventory::Slot,
        loadouts::target::Target,
        room::{Summary, ThreatReport},
    };

    fn page(s: &State) -> Value {
        let loadouts = PRESETS.map(|p| json!({"targets":targets::choices(s,"page",FOUNDER,p)}));
        let mut v = json!({"pairs":view(s,FOUNDER,"page").unwrap(),"loadouts":loadouts});
        attach_search(s, FOUNDER, &mut v);
        v
    }

    fn set_up() -> State {
        let mut s = sample();
        for r in [0, 1, 4, 7, 8] {
            s.trails
                .history
                .wins
                .insert(atlas_data::latest(r, 0).unwrap(), 1);
        }
        s.skills.pair_study = true;
        s
    }

    #[test]
    fn поиск_связки_должен_различать_героя_набор_и_место() {
        let mut s = set_up();
        let id = s
            .inventory
            .issue(ItemSpec {
                def: ItemDef::Chest,
                quality: Quality::Blue,
                base: 5,
                property: None,
            })
            .unwrap()
            .id;
        let mut second = s.loadouts[0].get(Preset::Second).clone();
        second.slots[Slot::Chest as usize] = Some(id);
        s.loadouts[0]
            .save(Preset::Second, second, &s.inventory)
            .unwrap();
        let before = s.clone();
        let v = page(&s);
        let a = &v["pairs"][0]["choices"];
        let b = &v["pairs"][1]["choices"];
        assert_eq!(a[2]["missing_slot"], Slot::Gloves as usize);
        assert_eq!(b[1]["missing_slot"], Slot::Boots as usize);
        assert!(a[1].get("missing_slot").is_none());
        assert!(b[2].get("missing_slot").is_none());
        let target = v["loadouts"][1]["targets"]
            .as_array()
            .unwrap()
            .iter()
            .find(|t| t["slot"] == b[1]["missing_slot"] && t["key"] != "")
            .unwrap();
        let key = target["key"].as_str().unwrap();
        assert_eq!(
            targets::select(&s, "page", FOUNDER, key, false)
                .unwrap()
                .preset,
            Preset::Second
        );
        assert!(targets::select(&s, "page", HeroId::new(2).unwrap(), key, false).is_err());
        assert!(targets::select(&s, "fresh", FOUNDER, key, false).is_err());
        assert_eq!(s, before);
    }

    #[test]
    fn поиск_связки_не_должен_предлагать_закрытый_источник() {
        let mut s = set_up();
        let mut v = page(&s);
        v["pairs"] = view(&s, FOUNDER, "page").unwrap();
        for row in v["loadouts"][0]["targets"].as_array_mut().unwrap() {
            row["key"] = json!("");
        }
        attach_search(&s, FOUNDER, &mut v);
        assert!(v["pairs"][0]["choices"][2].get("missing_slot").is_none());
        s.skills.pair_study = false;
        assert!(
            page(&s)["pairs"][0]["choices"][2]
                .get("missing_slot")
                .is_none()
        );
    }

    #[test]
    fn поиск_связки_не_должен_подменять_утраченную_ссылку_пустым_местом() {
        let mut s = set_up();
        let id = s
            .inventory
            .issue(ItemSpec {
                def: ItemDef::Gloves,
                quality: Quality::Blue,
                base: 4,
                property: None,
            })
            .unwrap()
            .id;
        let mut set = s.loadouts[0].get(Preset::First).clone();
        set.slots[Slot::Gloves as usize] = Some(id);
        s.loadouts[0]
            .save(Preset::First, set, &s.inventory)
            .unwrap();
        s.inventory.remove_from_storage(id).unwrap();
        assert!(
            page(&s)["pairs"][0]["choices"][2]
                .get("missing_slot")
                .is_none()
        );
    }

    // Готовые отчёты залов, без арены. Выдачу и защиту выполняет обычная кампания.
    fn complete(s: &mut State, route: u8, target: Option<Target>) {
        let d = Departure {
            key: atlas_data::latest(route, 0).unwrap(),
            completed: s.trails.completed(route, 0).unwrap(),
            goal: target.map(|t| t.spec),
        };
        let cmd = Command::Dispatch(Mission::new(d).unwrap(), formation().slots());
        *s = s.apply(s.revision, cmd).unwrap().unwrap();
        if let Some(t) = target {
            let n = s.sequence();
            s.trails.company.serial = n;
            s.trails.company.targets.insert(n, t);
        }
        for _ in 0..3 {
            let cmd = Command::TeamReport {
                point: s.active.unwrap(),
                won: true,
                steps: 30,
                healing: vec![[0; 4]],
                school_uses: vec![[0; 2]],
                reports: vec![(
                    FOUNDER,
                    Summary {
                        hero_hp: 30,
                        damage_taken: 0,
                        blocked: 0,
                        brace_blocked: 0,
                        interrupted: 0,
                        useful: [1, 0, 0, 0],
                    },
                )],
                threats: vec![ThreatReport {
                    pressure: Default::default(),
                    flank: Default::default(),
                    heavy: Default::default(),
                    fatal: None,
                }],
            };
            *s = s.apply(s.revision, cmd).unwrap().unwrap();
        }
    }

    fn found_part() -> (State, Target) {
        let mut s = sample();
        for r in [0, 1, 4, 7, 8, 0, 0] {
            complete(&mut s, r, None);
        }
        s.treasury = s.treasury.after_salvage(1).unwrap();
        let study = Plan::new(&s, &s.skills, FOUNDER, Action::PairStudy).unwrap();
        s = s
            .apply(s.revision, Command::Skill(Box::new(study)))
            .unwrap()
            .unwrap();
        let v = page(&s);
        let slot = &v["pairs"][0]["choices"][2]["missing_slot"];
        assert_eq!(*slot, Slot::Gloves as usize);
        let row = v["loadouts"][0]["targets"]
            .as_array()
            .unwrap()
            .iter()
            .find(|t| t["route_id"] == 0 && t["difficulty"] == 0 && t["slot"] == *slot)
            .unwrap();
        let target =
            targets::select(&s, "page", FOUNDER, row["key"].as_str().unwrap(), true).unwrap();
        complete(&mut s, 0, Some(target));
        let found = s.trails.company.targets[&s.sequence()];
        (s, found)
    }

    #[test]
    fn возврат_к_связке_не_должен_засчитать_такую_же_вещь_с_другим_номером() {
        let (mut s, found) = found_part();
        let attempt = s.sequence();
        let receipt = targets::receipt_for(&s, "result", &found, attempt);
        assert_eq!(receipt["actual"]["current_find"], true);
        let mut other = found;
        other.found = Some(s.inventory.issue(found.spec).unwrap().id);
        s.trails.company.targets.insert(attempt, other);
        let before = s.clone();
        let mismatch = targets::receipt_for(&s, "result", &other, attempt);
        assert_eq!(mismatch["actual"]["current_find"], false);
        assert!(targets::replace(&s, "result", &other, receipt["key"].as_str().unwrap()).is_err());
        assert_eq!(s, before);
    }

    #[test]
    fn возврат_к_связке_должен_сверять_архив_по_его_собственной_выдаче() {
        let (mut s, found) = found_part();
        let attempt = s.sequence();
        complete(&mut s, 0, None);
        assert_ne!(s.last.unwrap().attempt, attempt);
        let archived = targets::receipt_for(&s, "archive", &found, attempt);
        assert_eq!(archived["actual"]["current_find"], true);
        let other = targets::receipt_for(&s, "archive", &found, s.sequence());
        assert!(other["actual"].is_null());
        let row = s
            .trails
            .company
            .previous
            .iter_mut()
            .find(|r| r.end.attempt == attempt)
            .unwrap();
        row.grant = None;
        let old = targets::receipt_for(&s, "archive", &found, attempt);
        assert_eq!(old["actual"]["current_find"], false);
        assert_eq!(old["actual"]["wins"], archived["actual"]["wins"]);
    }

    #[test]
    fn возврат_к_связке_должен_учесть_только_оставшуюся_заточку() {
        let (mut s, found) = found_part();
        let blade = s.loadouts[0].get(found.preset).slots[Slot::Blade as usize].unwrap();
        s.inventory.sharpen(blade).unwrap();
        let receipt = targets::receipt_for(&s, "result", &found, s.sequence());
        let cmd = targets::replace(&s, "result", &found, receipt["key"].as_str().unwrap()).unwrap();
        let next = s.apply(s.revision, cmd).unwrap().unwrap();
        let offer = &page(&next)["pairs"][0]["choices"][2]["sharpen"];
        let have = s.treasury.balance();
        assert_eq!(
            offer,
            &json!({
                "item_ids":[receipt["id"]], "gold":3,"metal":2,
                "missing_gold":3u64.saturating_sub(have.gold),
                "missing_metal":2u64.saturating_sub(have.metal)
            })
        );
        assert_eq!(next.inventory, s.inventory);
        assert_eq!(next.treasury, s.treasury);
    }

    #[test]
    fn поиск_связки_должен_исчезнуть_только_после_подтверждения_найденной_вещи() {
        let (s, found) = found_part();
        let slot = Slot::Gloves as usize;
        let id = found.found.unwrap();
        assert!(s.inventory.item(id).unwrap().pinned());
        let before = s.clone();
        let receipt = targets::receipt_for(&s, "result", &found, s.sequence());
        assert_eq!(receipt["actual"]["current_find"], true);
        assert_eq!(receipt["previous_id"], "");
        let cmd = targets::replace(&s, "result", &found, receipt["key"].as_str().unwrap()).unwrap();
        assert_eq!(page(&s)["pairs"][0]["choices"][2]["missing_slot"], slot);
        assert_eq!(s, before);
        let mut other = s.clone();
        other.campaign = std::num::NonZeroU128::new(2).unwrap();
        let Command::Loadout(plan) = &cmd else {
            panic!("Ожидался выбор набора")
        };
        let untouched = other.clone();
        assert!(plan.apply(&mut other).is_err());
        assert_eq!(other, untouched);
        let next = s.apply(s.revision, cmd).unwrap().unwrap();
        let fresh = page(&next);
        let choice = &fresh["pairs"][0]["choices"][2];
        assert!(choice.get("missing_slot").is_none());
        assert_eq!(choice["slots"], json!([Slot::Blade as usize, slot]));
        assert_eq!(choice["item_ids"][1], receipt["id"]);
        assert_eq!(choice["item_ids"][1], id.get().to_string());
        assert_eq!(choice["sharpen"]["item_ids"], choice["item_ids"]);
        assert_eq!(choice["sharpen"]["metal"], 4);
        assert_eq!(
            choice["sharpen"]["missing_metal"],
            4u64.saturating_sub(next.treasury.balance().metal)
        );
        assert_eq!(choice["key"], "");
        assert_eq!(choice["sharpen"]["gold"], 6);
        assert_eq!(
            next.loadouts[0].get(Preset::Second),
            s.loadouts[0].get(Preset::Second)
        );
        assert_eq!(next.treasury, s.treasury);
    }
}
