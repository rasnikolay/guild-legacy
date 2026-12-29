//! Ключ развития живёт до перехода на карту. При отправке используется
//! обычный ключ добычи новой страницы. При замене нужен отдельный ключ итога.
mod chance;
use guild_systems::{
    campaign::{Command, State},
    drops::atlas_data::{self, Offer, Variant},
    forge::{self, Action, Change},
    ids::{HeroId, ItemId},
    inventory::{Item, Location, Quality},
    loadouts::{
        Preset,
        skills::{Mode, Secondary, Selection},
        target::Target,
    },
    stats::Stats,
    treasury::Amount,
};
use serde_json::{Value, json};

const STALE: &str = "Обновите выбор цели набора.";
pub(super) fn offer(s: &State, prefix: &str, v: Variant) -> Result<Offer, &'static str> {
    Offer::with_training(
        prefix,
        &s.trails.history.wins,
        v,
        s.skills.guild_drill,
        s.training_busy(),
        s.skills.training,
    )
}
/// Исходная защита до залпа. Не зависит от состава свободных отрядов.
pub(crate) fn risk(offer: &Offer) -> Option<Value> {
    if !offer.unlocked {
        return None;
    }
    let (shield, bonus) = super::comparison::manual_scenario(atlas_data::Departure {
        key: offer.grant,
        completed: offer.wins,
        goal: None,
    })
    .and_then(|scenario| scenario.risk())
    .ok()?;
    Some(json!({"final_shield":shield,"hp_bonus_percent":bonus}))
}

fn number(id: Option<ItemId>) -> String {
    id.map(|id| id.get().to_string()).unwrap_or_default()
}
fn token(hero: HeroId, preset: Preset, key: &str) -> String {
    format!("{key}:set:{}:{}", hero.get(), preset as usize)
}

fn contribution(stats: &Stats, selection: Selection, mode: Option<Mode>) -> String {
    let (main, second) = selection.sweep_damage(stats);
    let skill = match selection.secondary {
        Some(Secondary::Mend) => "Лечение до 5 здоровья вместо удара".into(),
        Some(Secondary::Sweep) => format!("Размах по паре {main} + {second}"),
        Some(Secondary::Cover) => format!("Прикрытие по группе {main}"),
        Some(Secondary::BraceHit) => format!(
            "Защитный удар по одной цели {}",
            selection.single_damage(stats.basic(1, false))
        ),
        Some(Secondary::Sunder) => {
            let (shield, hp) = selection.sunder_with_mode(stats.basic(1, true), 12, mode);
            let (_, plain) = selection.sunder_with_mode(stats.basic(1, false), 0, mode);
            format!("Пробой по щиту 12 · щит −{shield}, здоровье −{hp} · без щита {plain}")
        }
        None => format!("Мощный удар {}", stats.attack().saturating_mul(2)),
    };
    format!(
        "Атака {} · здоровье {} · {skill} · обычный удар по группе {main} · по одиночной цели со щитом {}",
        stats.attack(),
        stats.start_hp(30).saturating_add(selection.health_bonus()),
        selection.single_damage(stats.basic(1, true))
    )
}

fn owner(s: &State, id: Option<ItemId>) -> Option<HeroId> {
    match s.inventory.location(id?) {
        Some(Location::Equipped(hero, _)) => Some(hero),
        _ => None,
    }
}

// Альтернатива поиску замены — заточка прежней вещи. Показываем её
// отдельно, чтобы нехватка металла не блокировала бесплатную смену ссылки.
fn sharpen(s: &State, id: Option<ItemId>) -> Option<Value> {
    let id = id?;
    let preview =
        forge::preview(&s.inventory, &s.treasury, s.revision, id, Action::Sharpen).ok()?;
    let Change::Sharpen { cost, .. } = preview.change() else {
        return None;
    };
    let balance = preview.balance_before();
    let missing = Amount {
        gold: cost.gold.saturating_sub(balance.gold),
        metal: cost.metal.saturating_sub(balance.metal),
    };
    let source = atlas_data::source_with_training(
        &s.trails.history.wins,
        missing,
        s.training_busy(),
        atlas_data::variants(),
        s.skills.training,
    );
    Some(
        json!({"id":id.get().to_string(),"gold":cost.gold,"metal":cost.metal,
        "missing_gold":missing.gold,"missing_metal":missing.metal,
        "source_condition":source.and_then(|(r,d)|atlas_data::get(r,d)).map(|v|v.condition),
        "source_route":source.map(|p|p.0),"source_difficulty":source.map(|p|p.1)}),
    )
}

fn pair_sharpen(balance: Amount) -> Value {
    let cost = forge::first_pair_cost();
    json!({"gold":cost.gold,"metal":cost.metal,
        "missing_gold":cost.gold.saturating_sub(balance.gold),
        "missing_metal":cost.metal.saturating_sub(balance.metal)})
}

fn details(s: &State, t: &Target, source: Option<&Offer>) -> Value {
    let set = s
        .loadouts
        .iter()
        .find(|pair| pair.owner() == t.hero)
        .map(|pair| pair.get(t.preset));
    let roster = s.roster().ok();
    let name = |id: Option<HeroId>| {
        id.and_then(|id| roster.as_ref()?.hero(id).ok())
            .map(super::identity::name)
            .unwrap_or("")
    };
    let worn = owner(s, t.found.or(t.previous));
    let conflict = t
        .found
        .into_iter()
        .chain(
            set.into_iter()
                .flat_map(|set| set.slots.into_iter().flatten()),
        )
        .filter_map(|id| owner(s, Some(id)))
        .find(|&hero| hero != t.hero);
    let (before, after, reason) = match t.compare(s) {
        Ok(diff) => {
            let selection = set.map(|v| v.selection).unwrap_or_default();
            let mode = s
                .loadouts
                .iter()
                .find(|pair| pair.owner() == t.hero)
                .and_then(|pair| pair.mode(t.preset));
            let effective = |stats: &Stats, replacing: bool| {
                mode.filter(|m| {
                    let blade_saved = set.is_some_and(|v| {
                        v.slots[guild_systems::inventory::Slot::Blade as usize].is_some()
                    }) || replacing
                        && t.spec.def.slot() == guild_systems::inventory::Slot::Blade;
                    (!matches!(m, Mode::Finish | Mode::Relay) || blade_saved)
                        && m.fits(stats.equipment(), selection)
                })
            };
            (
                contribution(&diff.before, selection, effective(&diff.before, false)),
                contribution(&diff.after, selection, effective(&diff.after, true)),
                String::new(),
            )
        }
        Err(err) => (
            String::new(),
            String::new(),
            match conflict {
                Some(h) => format!("{} · {err}", name(Some(h))),
                None => err.to_owned(),
            },
        ),
    };
    let label = |item: &Item| {
        format!(
            "{} +{} №{}",
            crate::gear::item_title(item),
            item.level(),
            item.id().get()
        )
    };
    let quality = match t.spec.quality {
        Quality::Gray => "Обычная",
        Quality::Green => "Необычная",
        Quality::Blue => "Редкая",
    };
    let alternative = if reason.is_empty() {
        sharpen(s, t.previous)
    } else {
        None
    };
    let condition = source
        .filter(|o| o.unlocked && o.grant == t.key)
        .map(|o| o.variant.condition);
    let pair =
        (t.key.route == atlas_data::CROSSFIRE.route).then(|| pair_sharpen(s.treasury.balance()));
    json!({"hero_id":t.hero.get().to_string(),"hero":name(Some(t.hero)),"preset":t.preset as usize,
        "pair_sharpen":pair,
        "quality":quality,"sharpen":alternative,"value":t.spec.base,
        "set_name":set.map_or("",|set|&set.name),"slot":t.spec.def.slot() as usize,"id":number(t.found),
        "previous_id":number(t.previous),"previous":t.previous.and_then(|id|s.inventory.item(id)).map(label).unwrap_or_default(),
        "owner_id":worn.map(|id|id.get().to_string()).unwrap_or_default(),"owner":name(worn),
        "route_id":t.key.route,"difficulty":t.key.difficulty,"condition":condition,"stop":t.stop,
        "before":before,"after":after,"reason":reason})
}

/// Вероятность для трёх независимых побед только при неизменной таблице.
fn miss_three(o: &Offer, percent: u8) -> Option<f64> {
    let table = atlas_data::table(o.grant, o.wins)?;
    for step in [1, 2] {
        if atlas_data::table(o.grant, o.wins.checked_add(step)?)?.entries() != table.entries() {
            return None;
        }
    }
    Some(f64::from(100 - percent).powi(3) / 10000.)
}

pub fn choices(s: &State, prefix: &str, hero: HeroId, preset: Preset) -> Vec<Value> {
    let Some(pair) = s.loadouts.iter().find(|v| v.owner() == hero) else {
        return vec![];
    };
    let mut rows = Vec::new();
    let mut forecasts = Vec::new();
    for variant in atlas_data::variants() {
        let Ok(o) = offer(s, prefix, variant) else {
            continue;
        };
        let risk = risk(&o);
        for (index, loot) in o.loot.iter().enumerate() {
            let spec = loot.spec;
            let previous = pair.get(preset).slots[spec.def.slot() as usize];
            let t = Target {
                hero,
                preset,
                previous,
                key: o.grant,
                spec,
                stop: false,
                found: None,
            };
            let mut row = details(s, &t, Some(&o));
            if !o.locked_reason.is_empty() {
                row["reason"] = json!(o.locked_reason);
            }
            let key = if row["reason"] == "" && !loot.goal_key.is_empty() {
                token(hero, preset, &loot.goal_key)
            } else {
                String::new()
            };
            let mut forecast = chance::forecast(&o, loot.percent, &key);
            forecast["index"] = index.into();
            forecast["gold"] = o.reward.gold.into();
            forecast["xp"] = o.reward.experience.into();
            forecast["danger"] = o.variant.danger.into();
            if let Some(value) = &risk {
                forecast["risk"] = value.clone();
            }
            row["index"] = index.into();
            row["guaranteed"] = forecast["guaranteed"].clone();
            row["success_tenths"] = forecast["success_tenths"].clone();
            row["version"] = json!(o.grant.version);
            forecasts.push((spec, forecast));
            row["key"] = json!(key);
            row["percent"] = json!(loot.percent);
            row["miss_three_percent"] = json!(miss_three(&o, loot.percent));
            row["title"] = json!(variant.title);
            row["repeat_reason"] = json!(o.repeat_reason);
            // Это образец. Отделка фактической выдачи зависит от её номера.
            if let Ok(item) = s.reward_preview(spec) {
                row["name"] = crate::gear::item_title(&item).into();
                row["shape"] = crate::names::shape(&item).into();
                row["color"] = crate::gear::color(spec.quality).into();
                row["wide"] = crate::gear::wide(&item).into();
            } else {
                row["name"] = json!("");
            }
            rows.push(row);
        }
    }
    for (row, (spec, _)) in rows.iter_mut().zip(&forecasts) {
        let mut sources = forecasts
            .iter()
            .filter(|(candidate, f)| candidate == spec && f["key"] != "")
            .map(|(_, f)| f.clone())
            .collect::<Vec<_>>();
        sources.sort_by_key(|r| std::cmp::Reverse(r["percent"].as_u64()));
        row["sources"] = Value::Array(sources);
    }
    rows
}

pub fn select(
    s: &State,
    prefix: &str,
    hero: HeroId,
    key: &str,
    stop: bool,
) -> Result<Target, String> {
    for v in atlas_data::variants() {
        let o = offer(s, prefix, v)?;
        for row in &o.loot {
            if row.goal_key.is_empty() {
                continue;
            }
            for preset in [Preset::First, Preset::Second] {
                if key == token(hero, preset, &row.goal_key) {
                    let d = o.select(&row.goal_key).ok_or(STALE)?;
                    return Ok(Target::new(s, hero, preset, d, stop)?);
                }
            }
        }
    }
    Err(STALE.into())
}

pub fn map(s: &State, prefix: &str, t: &Target) -> Value {
    let source =
        atlas_data::get(t.key.route, t.key.difficulty).and_then(|v| offer(s, prefix, v).ok());
    let mut view = details(s, t, source.as_ref());
    let key = source
        .and_then(|o| {
            let row = o.loot.iter().find(|row| row.spec == t.spec)?;
            let d = o.select(&row.goal_key)?;
            t.check(s, d).ok()?;
            Some(row.goal_key.clone())
        })
        .unwrap_or_default();
    if key.is_empty() && view["reason"] == "" {
        view["reason"] = json!(STALE);
    }
    view["goal_key"] = json!(key);
    view
}

fn confirmation(
    s: &State,
    prefix: &str,
    t: &Target,
) -> Result<(String, guild_systems::loadouts::Plan), &'static str> {
    if prefix.is_empty() {
        return Err(STALE);
    }
    let plan = t.plan(s)?;
    Ok((
        format!(
            "{prefix}:replace:{}:{}:{}:{}:{}",
            s.revision,
            t.hero.get(),
            t.preset as usize,
            number(t.previous),
            number(t.found)
        ),
        plan,
    ))
}

pub fn receipt(s: &State, prefix: &str, t: &Target) -> Value {
    let source =
        atlas_data::get(t.key.route, t.key.difficulty).and_then(|v| offer(s, "receipt", v).ok());
    let mut view = details(s, t, source.as_ref());
    view["name"] = json!(
        t.found
            .and_then(|id| s.inventory.item(id))
            .map(|item| super::label(*item))
            .unwrap_or_default()
    );
    match confirmation(s, prefix, t) {
        Ok((key, plan)) => {
            view["key"] = json!(key);
            view["impact"] = super::impact::loadout(s, &plan).unwrap_or(Value::Null);
        }
        Err(reason) => {
            view["key"] = json!("");
            if view["reason"] == "" {
                view["reason"] = json!(reason);
            }
        }
    }
    view
}

pub fn receipt_for(s: &State, prefix: &str, t: &Target, attempt: u64) -> Value {
    let mut view = receipt(s, prefix, t);
    view["actual"] = chance::actual(s, t, attempt).unwrap_or(Value::Null);
    view
}

mod continuation;
pub use continuation::{continuation, resume};

pub fn replace(s: &State, prefix: &str, t: &Target, key: &str) -> Result<Command, String> {
    let (expected, plan) = confirmation(s, prefix, t)?;
    if key != expected {
        return Err(STALE.into());
    }
    Ok(Command::Loadout(Box::new(plan)))
}

#[cfg(test)]
mod tests {
    use super::*;
    use guild_systems::campaign::FOUNDER;
    #[test]
    fn две_первые_заточки_должны_показать_нехватку_двух_единиц_металла() {
        assert_eq!(
            pair_sharpen(Amount { gold: 16, metal: 2 }),
            json!({"gold":6,"metal":4,"missing_gold":0,"missing_metal":2})
        );
    }

    fn state() -> State {
        State::new(std::num::NonZeroU128::MIN, "test", "Г", "А").unwrap()
    }

    #[test]
    fn источники_одной_вещи_должны_сохранить_свои_индексы_и_условия() {
        let mut s = state();
        for (r, d) in [(0, 0), (4, 0), (4, 1)] {
            s.trails
                .history
                .wins
                .insert(atlas_data::latest(r, d).unwrap(), 1);
        }
        let rows = choices(&s, "page", FOUNDER, Preset::First);
        let row = rows
            .iter()
            .find(|r| r["route_id"] == 10 && r["index"] == 1)
            .unwrap();
        let sources = row["sources"].as_array().unwrap();
        assert_eq!(sources.len(), 3);
        for (r, d, gold, xp, shield, bonus, chance) in [
            (4, 0, 7, 40, 32, 0, 35),
            (4, 1, 9, 50, 40, 25, 50),
            (10, 0, 6, 30, 32, 0, 50),
        ] {
            let source = sources
                .iter()
                .find(|v| v["route_id"] == r && v["difficulty"] == d)
                .unwrap();
            assert_eq!(source["gold"], gold);
            assert_eq!(source["xp"], xp);
            assert_eq!(
                source["risk"],
                json!({"final_shield":shield,"hp_bonus_percent":bonus})
            );
            assert_eq!(source["percent"], chance);
            assert_eq!(source["index"], 1);
            let key = source["key"].as_str().unwrap();
            let selected = select(&s, "page", FOUNDER, key, false).unwrap();
            assert_eq!(selected.key, atlas_data::latest(r, d).unwrap());
            assert!(select(&s, "other", FOUNDER, key, false).is_err());
            let fresh = map(&s, "new", &selected);
            let o = offer(&s, "new", atlas_data::get(r, d).unwrap()).unwrap();
            assert_eq!(fresh["goal_key"], o.loot[1].goal_key);
            assert_eq!(selected.spec, o.loot[1].spec);
            let sample = s.reward_preview(selected.spec).unwrap();
            assert_eq!(row["shape"], crate::names::shape(&sample));
            assert_eq!(row["color"], crate::gear::color(selected.spec.quality));
            assert_eq!(row["wide"], crate::gear::wide(&sample));
        }
    }

    #[test]
    fn замена_по_источнику_должна_дать_прогноз_только_после_примерки() {
        let mut s = state();
        for (r, d) in [(0, 0), (4, 0), (4, 1)] {
            s.trails
                .history
                .wins
                .insert(atlas_data::latest(r, d).unwrap(), 1);
        }
        let o = offer(&s, "page", atlas_data::get(10, 0).unwrap()).unwrap();
        let item = s.inventory.issue(o.loot[0].spec).unwrap();
        s.inventory.equip(FOUNDER, item.id).unwrap();
        let set = s.loadouts[0].capture_current("А", s.inventory.equipped(FOUNDER).unwrap());
        s.loadouts[0]
            .save(Preset::First, set, &s.inventory)
            .unwrap();
        let before = s.clone();
        let t = Target::new(
            &s,
            FOUNDER,
            Preset::First,
            o.select(&o.loot[1].goal_key).unwrap(),
            false,
        )
        .unwrap();
        let diff = t.compare(&s).unwrap();
        assert_eq!(diff.after.attack(), diff.before.attack() + 1);
        assert!(t.plan(&s).is_err());
        assert_eq!(s, before);
    }

    #[test]
    fn нехватка_для_заточки_не_должна_блокировать_поиск_замены() {
        let mut s = state();
        s.treasury =
            guild_systems::treasury::Treasury::from_validated(Amount { gold: 3, metal: 1 }, 1);
        let row = choices(&s, "progress", FOUNDER, Preset::First).remove(0);
        assert_eq!(row["sharpen"]["missing_metal"], 1);
        assert_eq!(row["sharpen"]["missing_gold"], 0);
        assert_eq!(row["sharpen"]["source_route"], 0);
        assert_ne!(row["key"], "");
    }

    #[test]
    fn выбор_должен_обновить_ключ_карты_без_смены_набора() {
        let s = state();
        let rows = choices(&s, "progress", FOUNDER, Preset::Second);
        assert_eq!(rows.len(), 1);
        assert_eq!(rows[0]["percent"], 100);
        assert!(rows[0]["miss_three_percent"].is_null());
        let key = rows[0]["key"].as_str().unwrap();
        assert!(select(&s, "next", FOUNDER, key, false).is_err());
        let t = select(&s, "progress", FOUNDER, key, true).unwrap();
        let view = map(&s, "map", &t);
        let d = offer(&s, "map", atlas_data::VARIANTS[0])
            .unwrap()
            .select(view["goal_key"].as_str().unwrap())
            .unwrap();
        assert_eq!(d.goal, Some(t.spec));
        assert_eq!(view["preset"], 1);
        assert_eq!(view["stop"], true);
        assert_ne!(view["before"], view["after"]);
    }

    #[test]
    fn цель_испытания_должна_требовать_тренировку_и_подключённый_маршрут() {
        let mut s = state();
        let v = atlas_data::PRACTICE[0];
        let locked = offer(&s, "page", v).unwrap();
        assert!(locked.loot.is_empty());
        s.skills.training = true;
        let visible = offer(&s, "page", v).unwrap();
        let key = token(FOUNDER, Preset::Second, &visible.loot[0].goal_key);
        assert_eq!(visible.loot[0].percent, 70);
        assert_eq!(miss_three(&visible, 70), Some(2.7));
        let selected = select(&s, "page", FOUNDER, &key, true);
        assert_eq!(selected.is_ok(), atlas_data::PRACTICE_ENABLED);
        if let Ok(target) = selected {
            assert_eq!(target.spec, visible.loot[0].spec);
            assert_eq!(
                map(&s, "page", &target)["goal_key"],
                visible.loot[0].goal_key
            );
            s.skills.training = false;
            assert_eq!(map(&s, "page", &target)["goal_key"], "");
        }
    }

    #[test]
    fn половинный_шанс_должен_дать_одну_восьмую_риска_за_три_победы() {
        let mut s = state();
        s.trails
            .history
            .wins
            .insert(atlas_data::latest(4, 0).unwrap(), 1);
        let rows = choices(&s, "progress", FOUNDER, Preset::First);
        let row = rows
            .iter()
            .find(|r| r["route_id"] == 4 && r["difficulty"] == 1)
            .unwrap();
        assert_eq!(row["percent"], 50);
        assert_eq!(row["miss_three_percent"], 12.5);
    }

    #[test]
    fn итог_должен_разрешать_только_свой_экземпляр_и_свой_ключ() {
        let mut s = state();
        let row = choices(&s, "p", FOUNDER, Preset::First).remove(0);
        let mut t = select(&s, "p", FOUNDER, row["key"].as_str().unwrap(), false).unwrap();
        assert_eq!(receipt(&s, "report", &t)["key"], "");
        t.found = Some(s.inventory.issue(t.spec).unwrap().id);
        let mut other = t;
        other.found = Some(s.inventory.issue(t.spec).unwrap().id);
        let before = s.clone();
        let view = receipt(&s, "report", &t);
        let key = view["key"].as_str().unwrap();
        assert!(replace(&s, "report", &other, key).is_err());
        assert!(replace(&s, "next", &t, key).is_err());
        assert_eq!(receipt(&s, "report", &t), view);
        assert_eq!(s, before);
        let Command::Loadout(plan) = replace(&s, "report", &t, key).unwrap() else {
            panic!()
        };
        assert!(plan.apply(&mut s).unwrap());
        assert_eq!(s.loadouts[0].get(Preset::First).slots[0], t.found);
        assert_eq!(s.inventory, before.inventory);
        assert!(replace(&s, "report", &t, key).is_err());
    }
}
