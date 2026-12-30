//! Просмотр кузницы для обеих вкладок. Подтверждение и срок жизни ключа ведёт сеанс.
pub mod workshop;
use crate::gear::item_title;
use guild_systems::{
    campaign::{FOUNDER, State},
    forge::{self, Action, Change, ForgeError, Preview},
    ids::{HeroId, ItemId},
    inventory::{InventoryError, Item, Location, Property, Slot},
    loadouts::Preset,
    skills::{Action as Skill, Plan},
    stats,
    treasury::TreasuryError,
};
use serde_json::{Value, json};

/// Для примерки выбираем только фактически надетую вещь указанного героя.
pub(crate) fn equipped_sharpen(s: &State, hero: HeroId, slot: Slot) -> Option<Preview> {
    let id = s.inventory.equipped(hero)?.get(slot)?.id();
    s.locks()
        .ok()?
        .guard(&s.inventory, Some(hero), &[id])
        .ok()?;
    let preview =
        forge::preview(&s.inventory, &s.treasury, s.revision, id, Action::Sharpen).ok()?;
    (preview.location() == Location::Equipped(hero, slot)).then_some(preview)
}

pub fn view(s: &State, id: ItemId, prefix: &str) -> Option<Value> {
    view_for(s, FOUNDER, id, prefix)
}

pub fn view_for(s: &State, hero: HeroId, id: ItemId, prefix: &str) -> Option<Value> {
    Some(prepare_forge(s, hero, id, prefix, None)?.view)
}

#[derive(Default)]
pub(crate) struct ForgeOffers(Vec<(String, Preview)>);

impl ForgeOffers {
    pub(crate) fn find(&self, key: &str) -> Option<&Preview> {
        self.0
            .iter()
            .find(|(token, _)| token == key)
            .map(|(_, p)| p)
    }

    pub(crate) fn take(&mut self, key: &str) -> Option<Preview> {
        let shown = *self.find(key)?;
        self.clear();
        Some(shown)
    }

    pub(crate) fn clear(&mut self) {
        self.0.clear();
    }
}

pub(crate) struct PreparedForge {
    pub view: Value,
    pub offers: ForgeOffers,
}

pub(crate) fn prepare_forge(
    s: &State,
    hero: HeroId,
    id: ItemId,
    prefix: &str,
    place: Option<Slot>,
) -> Option<PreparedForge> {
    let roster = s.roster().ok()?;
    roster.hero(hero).ok()?;
    let item = s.inventory.item(id)?;
    let name = item_title(item);
    let location = s.inventory.location(id)?;
    let slot = place.unwrap_or_else(|| item.slot());
    if !item.fits(slot) || (location != Location::Storage && slot != item.slot()) {
        return None;
    }
    let owner = match location {
        Location::Storage => hero,
        Location::Equipped(owner, _) => owner,
    };
    let pinned = if item.pinned() {
        " · Закреплено"
    } else {
        ""
    };
    let issued = item.issued();
    let source = crate::gear::source(issued.source);
    let quality = crate::gear::quality(item);
    let mut property = format!("{} +{}", parameter(item), item.value());
    match item.effective_property() {
        Some(Property::Group(n)) => property.push_str(&format!(
            "\n+{n} к урону, пока в бою хотя бы два противника."
        )),
        Some(Property::Shield(n)) => {
            property.push_str(&format!("\n+{n} к урону, пока у цели есть щит."))
        }
        None => {}
    }

    let person = roster.hero(owner).ok()?;
    let place = if location == Location::Storage {
        match slot {
            Slot::Ring1 => "На складе · Кольцо 1",
            Slot::Ring2 => "На складе · Кольцо 2",
            _ => "На складе · примерка",
        }
    } else {
        "Надето"
    };
    let locked = crate::gear::reserved(&s.locks().ok()?, item);
    let reason_busy = if locked {
        "Вещь используется в походе."
    } else {
        ""
    };
    let mut offers = ForgeOffers::default();
    let mut offer = |action| {
        if locked {
            return json!({"allowed":false,"reason":reason_busy});
        }
        if action == Action::Salvage
            && let Some(set) = guild_systems::loadouts::protected_by(&s.loadouts, id)
        {
            return json!({"allowed":false,"reason":format!("Нужна набору «{set}».")});
        }
        match forge::preview(&s.inventory, &s.treasury, s.revision, id, action) {
            Ok(preview) => {
                let mut row = forecast(s, person, &preview, &name, prefix, slot);
                if let Some(token) = row["token"].as_str() {
                    offers.0.push((token.to_owned(), preview));
                    if let Some((_, mut choice)) = training(s, hero, &preview) {
                        choice["key"] = format!("{token}:training").into();
                        row["training"] = choice;
                    }
                }
                row
            }
            Err(error) => json!({"allowed": false, "reason": reason(error, item)}),
        }
    };
    let protected = crate::company::impact::protection(&roster, &s.loadouts, id);
    let current = if protected.is_empty() {
        None
    } else {
        s.loadouts
            .iter()
            .find(|sets| sets.owner() == owner)
            .map(|sets| {
                let names: Vec<_> = [Preset::First, Preset::Second]
                    .into_iter()
                    .filter(|&p| {
                        crate::company::comparison::set_row(s, sets, p)["matches_current"] == true
                    })
                    .map(|p| format!("{} · {}", p as usize + 1, sets.get(p).name))
                    .collect();
                let matches = if names.is_empty() {
                    "нет совпадений с наборами".into()
                } else {
                    names.join(" / ")
                };
                format!("Сейчас у №{} · {matches}", owner.get())
            })
    };
    let mut result = json!({
        "id": id.get().to_string(),
        "reason": reason_busy,
        "slot": slot as usize,
        "shape": crate::names::shape(item),
        "wide": crate::gear::wide(item),
        "rank": format!("+{}", item.level()),
        "pinned": item.pinned(),
        "protected_by": protected,
        "current_sets": current,
        "owner_id": if location == Location::Storage { String::new() } else { owner.get().to_string() },
        "name": name,
        "details": format!("{place} · №{} {}{pinned}\n{source}",owner.get(),crate::company::identity::name(person)),
        "quality": quality,
        "color": crate::gear::color(issued.spec.quality),
        "property": property,
        "effective_trait": workshop::trait_key(item),
        "sharpen": offer(Action::Sharpen),
        "pairs_enabled":crate::company::pairs::ENABLED,"pairs":crate::company::pairs::view(s,hero,prefix).ok()?,
        "specializations":crate::company::specialties::view(s,hero,prefix).unwrap_or_else(||json!([])),
        "salvage": offer(Action::Salvage),
    });
    if let Some(part) = item.part() {
        result["part"] = crate::gear::part_view(part);
    }
    Some(PreparedForge {
        view: result,
        offers,
    })
}

/// Сравниваем только две доступные по отдельности траты из одной казны.
/// Для подтверждения берём ту же заточку, которую сеанс показал игроку.
pub(crate) fn training(s: &State, hero: HeroId, shown: &Preview) -> Option<(Plan, Value)> {
    let Change::Sharpen { cost, .. } = shown.change() else {
        return None;
    };
    if s.skills.training
        || matches!(shown.location(), Location::Equipped(owner, _) if owner != hero)
    {
        return None;
    }
    let id = shown.item().id();
    s.locks()
        .ok()?
        .guard(&s.inventory, Some(hero), &[id])
        .ok()?;
    let current =
        forge::preview(&s.inventory, &s.treasury, s.revision, id, Action::Sharpen).ok()?;
    if current != *shown {
        return None;
    }
    current.balance_after().ok()?;
    let plan = Plan::new(s, &s.skills, hero, Skill::Training).ok()?;
    if plan.reason().is_some() {
        return None;
    }
    let fee = plan.cost();
    let left = s.treasury.pay(fee).ok()?.balance();
    if left.gold >= cost.gold && left.metal >= cost.metal {
        return None;
    }
    let have = current.balance_before();
    Some((
        plan,
        json!({
            "resources":[
                ["Золото",have.gold.to_string(),fee.gold.to_string(),left.gold.to_string()],
                ["Металл",have.metal.to_string(),fee.metal.to_string(),left.metal.to_string()]
            ],
            "title":crate::progress::TRAINING_TITLE,
            "effect":crate::progress::TRAINING_EFFECT,
            "summary":format!("{} · {} золота и {} металла. Останется {} золота и {} металла.",crate::progress::TRAINING_TITLE,fee.gold,fee.metal,left.gold,left.metal)
        }),
    ))
}

fn parameter(item: &Item) -> &'static str {
    crate::gear::stat(item.slot())
}

fn forecast(
    s: &State,
    person: &guild_systems::roster::Hero,
    preview: &Preview,
    name: &str,
    prefix: &str,
    slot: Slot,
) -> Value {
    let item = preview.item();
    let level = item.level();
    let before = preview.balance_before();
    let balance = preview.balance_after();
    let (action, mut offer) = match preview.change() {
        Change::Sharpen { after, cost, limit } => {
            let next = after.level();
            // Цена ещё одного шага — справочно, без ключа и резервирования.
            let progression = if let Ok(later) = after.sharpened() {
                let price = forge::PRICES[usize::from(next)];
                format!(
                    "Цена зависит от ступени вещи. Затем +{next} → +{} · {} золота и {} металла.",
                    later.level(),
                    price.gold,
                    price.metal
                )
            } else if next == limit {
                format!("+{limit} — последняя ступень этой вещи.")
            } else {
                "Дальнейшая заточка этой вещи недоступна.".to_owned()
            };
            let (gold, metal, note) = match balance {
                Ok(left) => (
                    left.gold.to_string(),
                    left.metal.to_string(),
                    "Заточка гарантирована.",
                ),
                Err(TreasuryError::InsufficientFunds { missing }) => (
                    remainder(before.gold, cost.gold, missing.gold),
                    remainder(before.metal, cost.metal, missing.metal),
                    match (missing.gold, missing.metal) {
                        (0, _) => "Металл можно получить за отдельный разбор свободной вещи.",
                        (_, 0) => "Победите в вылазке, чтобы получить золото.",
                        _ => "Золото — за победу, металл — за разбор вещей.",
                    },
                ),
                Err(_) => ("—".to_owned(), "—".to_owned(), ""),
            };
            let stored = preview.location() == Location::Storage;
            let (rows, worn) = comparison(s, person, &item, &after, slot);
            let result = if stored {
                "Останется на складе"
            } else {
                "Останется на герое"
            };
            let mut summary = format!(
                "№{} · {name} +{level} → +{next} · золото −{}, металл −{}",
                item.id().get(),
                cost.gold,
                cost.metal
            );
            if balance.is_ok() {
                summary.push_str(&format!(
                    "\n{result} · остаток · {gold} золота, {metal} металла"
                ));
            }
            (
                "sharpen",
                json!({
                    "progression":progression,
                    "limit": format!("Предел +{limit}"),
                    "heading": format!("Заточка до +{next}"),
                    "context": if stored { "Если надеть" } else { "На герое" },
                    "stats": rows, "worn":worn,
                    "resources": [
                        ["Золото", before.gold.to_string(), cost.gold.to_string(), gold],
                        ["Металл", before.metal.to_string(), cost.metal.to_string(), metal],
                    ],
                    "consequence": if stored { "После заточки вещь останется на складе." } else { "После заточки вещь останется на герое." },
                    "summary": summary,
                    "confirm": format!("Заточить до +{next}"),
                    "note": note,
                }),
            )
        }
        Change::Salvage { metal_yield } => {
            let metal = balance
                .map(|left| left.metal.to_string())
                .unwrap_or_else(|_| "—".to_owned());
            (
                "salvage",
                json!({
                    "resources": [["Металл", before.metal.to_string(), metal_yield.to_string(), metal]],
                    "consequence": format!("Вы потеряете «{name}» +{level}. Отменить разбор нельзя."),
                    "summary": format!("Разобрать №{} «{name}» +{level} и получить {metal_yield} ед. металла", item.id().get()),
                    "confirm": "Разобрать вещь",
                }),
            )
        }
    };
    offer["allowed"] = json!(balance.is_ok());
    match balance {
        Ok(_) => offer["token"] = json!(format!("{prefix}:{}:{action}", item.id().get())),
        Err(TreasuryError::InsufficientFunds { missing }) if action == "sharpen" => {
            offer["shortages"] = json!([missing.gold > 0, missing.metal > 0]);
            offer["reason"] = json!(format!("Для +{} не хватает ресурсов.", level + 1));
        }
        Err(error) => offer["reason"] = json!(reason(ForgeError::Treasury(error), &item)),
    }
    offer
}

// При общем отказе казна возвращает только дефициты. Для строки без дефицита
// показываем условный остаток по цене из просмотра.
fn remainder(have: u64, price: u64, missing: u64) -> String {
    if missing > 0 {
        format!("Не хватает {missing}")
    } else {
        have.saturating_sub(price).to_string()
    }
}

fn comparison(
    s: &State,
    person: &guild_systems::roster::Hero,
    item: &Item,
    after: &Item,
    slot: Slot,
) -> (Vec<[String; 3]>, Option<String>) {
    let mut rows = vec![
        [
            "Ступень".into(),
            format!("+{}", item.level()),
            format!("+{}", after.level()),
        ],
        [
            format!("{} от вещи", parameter(item)),
            item.value().to_string(),
            after.value().to_string(),
        ],
    ];
    let Some(equipped) = s.inventory.equipped(person.id) else {
        return (rows, None);
    };
    let Some(sets) = s.loadouts.iter().find(|pair| pair.owner() == person.id) else {
        return (rows, None);
    };
    let selection = sets.selection();
    let guild = s.circle.bonuses(person.id);
    let current = stats::stats(equipped, &person.progress).with_guild(guild);
    let Ok(diff) = current.preview_sharpen_at(item, slot) else {
        return (rows, None);
    };
    let worn = equipped
        .get(slot)
        .map(|i| format!("Надето №{}", i.id().get()))
        .unwrap_or_else(|| "Место свободно".to_string());
    let worn = format!(
        "{worn} · удар {} · здоровье {}",
        selection.single_damage(current.basic(1, false)),
        current
            .start_hp(30)
            .saturating_add(selection.health_bonus())
    );
    let mut add = |title: &str, before: u32, after: u32| {
        rows.push([title.into(), before.to_string(), after.to_string()]);
    };
    match slot.is_attack() {
        false => {
            let hp = diff.start_hp(30);
            add(
                "Здоровье на старте",
                hp.before.saturating_add(selection.health_bonus()),
                hp.after.saturating_add(selection.health_bonus()),
            );
        }
        true => {
            let mut single = |title: &str, shielded: bool| {
                let hit = diff.basic(1, shielded);
                add(
                    title,
                    selection.single_damage(hit.before),
                    selection.single_damage(hit.after),
                );
            };
            single("Обычный удар", false);
            if guild.shield > 0
                || diff
                    .before
                    .properties()
                    .any(|(_, p)| matches!(p, Property::Shield(_)))
            {
                single("До поглощения щитом", true);
            }
            if guild.single > 0
                || guild.group > 0
                || diff
                    .before
                    .properties()
                    .any(|(_, p)| matches!(p, Property::Group(_)))
            {
                let build = crate::arena::Build::from_selection(person.id, selection);
                add(
                    "Против группы",
                    crate::arena::strike_preview(&diff.before, build).group,
                    crate::arena::strike_preview(&diff.after, build).group,
                );
            }
        }
    }
    (rows, Some(worn))
}

fn reason(error: ForgeError, item: &Item) -> String {
    match error {
        ForgeError::Inventory(InventoryError::LevelLimit) => {
            return format!("Достигнут предел +{}.", item.level());
        }
        ForgeError::Inventory(InventoryError::ValueOverflow) => "Параметр вещи уже достиг предела.",
        ForgeError::Inventory(InventoryError::NotInStorage) if item.pinned() => {
            "Вещь надета и закреплена. Снимите её и открепите в снаряжении."
        }
        ForgeError::Inventory(InventoryError::NotInStorage) => "Сначала снимите вещь в снаряжении.",
        ForgeError::Inventory(InventoryError::Pinned) => "Сначала открепите вещь в снаряжении.",
        ForgeError::LastUsableBlade => "Нельзя разобрать последний пригодный клинок.",
        ForgeError::Treasury(TreasuryError::ForgeLocked) => {
            "Кузница откроется после первой победы."
        }
        ForgeError::Treasury(TreasuryError::InsufficientFunds { .. }) => {
            "Для заточки не хватает ресурсов."
        }
        ForgeError::Treasury(TreasuryError::MetalOverflow) => "В казне нет места для металла.",
        _ => "Условия изменились. Выберите вещь заново.",
    }
    .to_owned()
}

#[cfg(test)]
mod tests {
    use super::*;
    use guild_systems::{
        inventory::Inventory,
        treasury::{Amount, Treasury},
    };
    use std::num::NonZeroU128;

    use guild_systems::campaign::Command;

    fn first_return() -> (State, ItemId, Preview) {
        let mut s = State::new(NonZeroU128::MIN, "test", "Г", "А").unwrap();
        s = s.apply(s.revision, Command::Begin).unwrap().unwrap();
        for _ in 0..3 {
            s = s
                .apply(
                    s.revision,
                    Command::Finish {
                        point: s.active.unwrap(),
                        won: true,
                        steps: 30,
                    },
                )
                .unwrap()
                .unwrap();
        }
        let id = s.last.unwrap().reward.unwrap().id;
        let shown =
            forge::preview(&s.inventory, &s.treasury, s.revision, id, Action::Sharpen).unwrap();
        (s, id, shown)
    }

    #[test]
    fn выбор_кузницы_должен_дать_обе_цены_на_первой_выдаче_без_расхода() {
        let (s, id, shown) = first_return();
        let before = s.clone();
        let row = view(&s, id, "one").unwrap();
        assert_eq!(row["owner_id"], "");
        assert_eq!(
            row["sharpen"]["resources"],
            json!([["Золото", "5", "3", "2"], ["Металл", "2", "2", "0"]])
        );
        let alt = &row["sharpen"]["training"];
        assert_eq!(
            alt["resources"],
            json!([["Золото", "5", "5", "0"], ["Металл", "2", "2", "0"]])
        );
        assert_eq!(alt["key"], format!("one:{}:sharpen:training", id.get()));
        assert!(training(&s, FOUNDER, &shown).is_some());
        let again = view(&s, id, "two").unwrap();
        assert_ne!(again["sharpen"]["training"]["key"], alt["key"]);
        assert_eq!(again["id"], row["id"]);
        assert_eq!(s, before);
    }

    #[test]
    fn выбор_кузницы_должен_сохранить_вещь_при_обучении_и_отклонить_повтор() {
        let (s, id, shown) = first_return();
        let (plan, _) = training(&s, FOUNDER, &shown).unwrap();
        let buy = Command::Skill(Box::new(plan));
        let next = s.apply(s.revision, buy.clone()).unwrap().unwrap();
        assert_eq!(next.inventory, s.inventory);
        assert!(next.skills.training);
        assert_eq!(next.treasury.balance(), Amount::default());
        let fresh = view(&next, id, "new").unwrap();
        assert_eq!(fresh["sharpen"]["allowed"], false);
        assert!(fresh["sharpen"].get("training").is_none());
        assert!(next.apply(next.revision, buy).is_err());
        assert!(
            next.apply(next.revision, Command::Forge(Box::new(shown)))
                .is_err()
        );
    }

    #[test]
    fn выбор_кузницы_должен_снять_обучение_после_заточки() {
        let (s, id, shown) = first_return();
        let (plan, _) = training(&s, FOUNDER, &shown).unwrap();
        let next = s
            .apply(s.revision, Command::Forge(Box::new(shown)))
            .unwrap()
            .unwrap();
        assert_eq!(next.treasury.balance(), Amount { gold: 2, metal: 0 });
        assert_eq!(next.inventory.item(id).unwrap().level(), 1);
        assert!(!next.skills.training);
        assert!(
            next.apply(next.revision, Command::Skill(Box::new(plan)))
                .is_err()
        );
        assert!(
            view(&next, id, "new").unwrap()["sharpen"]
                .get("training")
                .is_none()
        );
    }

    #[test]
    fn выбор_кузницы_не_должен_переносить_примерку_на_сменившегося_владельца() {
        let (mut s, id, shown) = first_return();
        s.inventory.equip(FOUNDER, id).unwrap();
        assert!(training(&s, FOUNDER, &shown).is_none());
        let fresh =
            forge::preview(&s.inventory, &s.treasury, s.revision, id, Action::Sharpen).unwrap();
        assert!(training(&s, FOUNDER, &fresh).is_some());
        assert!(training(&s, HeroId::new(2).unwrap(), &fresh).is_none());
    }

    fn sample(gold: u64, metal: u64) -> (State, ItemId) {
        let inventory = Inventory::migrate(FOUNDER, (1, 3), [(u64::MAX, 5)]).unwrap();
        let id = inventory.last_item_id();
        let state = State {
            campaign: NonZeroU128::MIN,
            story: String::new(),
            guild: String::new(),
            founder: "А".into(),
            revision: 41,
            treasury: Treasury::from_validated(Amount { gold, metal }, 1),
            progress: Default::default(),
            skills: Default::default(),
            circle: Default::default(),
            sort_rules: Default::default(),
            sort_history: Default::default(),
            loadouts: vec![
                guild_systems::loadouts::Loadouts::migrate(FOUNDER, &inventory).unwrap(),
            ],
            inventory,
            active: None,
            last: None,
            journal: None,
            trails: Default::default(),
        };
        (state, id)
    }

    #[test]
    fn обе_карточки_должны_сохранить_номер_и_защиту_после_заточки_на_складе() {
        use guild_systems::loadouts::Preset;
        let (mut s, id) = sample(3, 2);
        for preset in [Preset::First, Preset::Second] {
            let mut set = s.loadouts[0].get(preset).clone();
            set.slots[Slot::Blade as usize] = Some(id);
            s.loadouts[0].save(preset, set, &s.inventory).unwrap();
        }
        let before = view(&s, id, "old").unwrap();
        let summary = before["sharpen"]["summary"].as_str().unwrap();
        assert!(summary.contains(&format!("№{}", id.get())));
        assert!(summary.contains("золото −3, металл −2"));
        let offer =
            forge::preview(&s.inventory, &s.treasury, s.revision, id, Action::Sharpen).unwrap();
        forge::confirm(&mut s.inventory, &mut s.treasury, s.revision, &offer).unwrap();
        let after = view(&s, id, "fresh").unwrap();
        let gear = crate::gear_page::view(&s, "gear", Some(id), None).unwrap();
        let card = &gear["slots"][0]["items"][0];
        assert_eq!(before["protected_by"].as_array().unwrap().len(), 2);
        assert_eq!(before["protected_by"], after["protected_by"]);
        assert_eq!(card["protected_by"], after["protected_by"]);
        assert_eq!(card["id"], id.get().to_string());
        assert_eq!(card["rank"], "+1");
        assert_eq!(after["owner_id"], "");
        assert_eq!(after["salvage"]["allowed"], false);
        assert!(after["salvage"].get("token").is_none());
        assert!(gear["slots"][0]["worn"].get("protected_by").is_none());
    }

    #[test]
    fn карточка_кузницы_должна_различать_склад_и_владельца() {
        let (s, id) = sample(10, 6);
        let stored = view(&s, id, "p").unwrap();
        assert_eq!(stored["owner_id"], "");
        let equipped = view(&s, ItemId::new(1).unwrap(), "p").unwrap();
        assert_eq!(equipped["owner_id"], FOUNDER.get().to_string());
        assert_eq!(equipped["slot"], Slot::Blade as usize);
        assert!(equipped["shape"].is_string() && equipped["rank"].is_string());
        assert!(equipped["wide"].is_boolean() && equipped["pinned"].is_boolean());
    }

    #[test]
    fn просмотр_не_должен_возвращать_данные_отсутствующей_вещи() {
        let (s, _) = sample(10, 6);
        assert!(view(&s, ItemId::new(2).unwrap(), "7:41").is_none());
    }

    #[test]
    fn оплата_должна_использовать_показанный_прогноз_только_один_раз() {
        let (s, id) = sample(10, 6);
        let PreparedForge { view, mut offers } =
            prepare_forge(&s, FOUNDER, id, "7:41", None).unwrap();
        let key = view["sharpen"]["token"].as_str().unwrap();
        let other = view["salvage"]["token"].as_str().unwrap();
        assert!(offers.take("stale").is_none());
        assert_eq!(offers.find(other).unwrap().item().id(), id);
        let shown = offers.take(key).unwrap();
        assert_eq!(
            shown,
            forge::preview(&s.inventory, &s.treasury, s.revision, id, Action::Sharpen).unwrap()
        );
        assert!(offers.take(key).is_none());
        assert!(offers.take(other).is_none());
    }

    #[test]
    fn просмотр_должен_различать_ключи_действий_без_потери_номера() {
        let (s, id) = sample(10, 6);
        let data = view(&s, id, "7:41").unwrap();
        assert_eq!(data["id"], u64::MAX.to_string());
        for action in ["sharpen", "salvage"] {
            assert_eq!(data[action]["allowed"], true);
            assert_eq!(data[action]["token"], format!("7:41:{}:{action}", id.get()));
        }
    }

    #[test]
    fn заточка_должна_показывать_обе_ступени_выбранной_вещи_со_склада() {
        let (s, id) = sample(10, 6);
        let data = view(&s, id, "7:41").unwrap();
        let rows = &data["sharpen"]["stats"];
        assert_eq!(rows[0], json!(["Ступень", "+0", "+1"]));
        assert_eq!(rows[2], json!(["Обычный удар", "5", "6"]));
    }

    #[test]
    fn заточка_должна_показать_прибавку_круга_по_щиту_даже_без_свойства_вещи() {
        let (mut s, id) = sample(10, 6);
        s.circle = guild_systems::circle::Circle::restore(&[(75, 2)], 2, 0, 1).unwrap();
        let data = view(&s, id, "7:41").unwrap();
        let rows = data["sharpen"]["stats"].as_array().unwrap();
        assert!(rows.contains(&json!(["До поглощения щитом", "7", "8"])));
    }

    #[test]
    fn заточка_должна_показать_цену_и_дефицит_без_ключа_подтверждения() {
        let (s, id) = sample(10, 0);
        let data = view(&s, id, "7:41").unwrap();
        let offer = &data["sharpen"];
        assert_eq!(offer["allowed"], false);
        assert_eq!(offer["shortages"], json!([false, true]));
        assert_eq!(offer["heading"], "Заточка до +1");
        assert!(offer.get("token").is_none());
        assert_eq!(
            offer["resources"],
            json!([
                ["Золото", "10", "3", "7"],
                ["Металл", "0", "2", "Не хватает 2"],
            ])
        );
    }

    #[test]
    fn цена_следующей_ступени_должна_совпасть_с_новым_просмотром_до_предела() {
        let (mut s, id) = sample(12, 6);
        for rank in 0..3 {
            let shown = view(&s, id, "forge").unwrap();
            let text = shown["sharpen"]["progression"].as_str().unwrap();
            assert!(
                shown["details"]
                    .as_str()
                    .unwrap()
                    .contains("примерка · №1 А")
            );
            let step =
                forge::preview(&s.inventory, &s.treasury, s.revision, id, Action::Sharpen).unwrap();
            forge::confirm(&mut s.inventory, &mut s.treasury, s.revision, &step).unwrap();
            s.revision += 1;
            let fresh = view(&s, id, "next").unwrap();
            let next = &fresh["sharpen"];
            if rank < 2 {
                let price = &next["resources"];
                assert!(text.contains(&format!(
                    "{} золота и {} металла",
                    price[0][2].as_str().unwrap(),
                    price[1][2].as_str().unwrap()
                )));
                assert_eq!(price[0][2], (rank + 4).to_string());
            } else {
                assert_eq!(text, "+3 — последняя ступень этой вещи.");
                assert!(next.get("progression").is_none());
                assert!(next.get("token").is_none());
            }
        }
        assert_eq!(s.treasury.balance(), Amount::default());
        assert_eq!(s.inventory.location(id), Some(Location::Storage));
    }

    #[test]
    fn разбор_не_должен_выдавать_ключ_при_переполнении() {
        let (s, id) = sample(10, u64::MAX);
        let data = view(&s, id, "7:41").unwrap();
        let offer = &data["salvage"];
        assert_eq!(offer["allowed"], false);
        assert!(offer.get("token").is_none());
        assert_eq!(offer["resources"][0][1], u64::MAX.to_string());
    }

    #[test]
    fn запрет_разбора_не_должен_блокировать_заточку() {
        let (mut s, id) = sample(10, 6);
        s.inventory.set_pinned(id, true).unwrap();
        let data = view(&s, id, "7:41").unwrap();
        assert_eq!(data["salvage"]["allowed"], false);
        assert!(data["salvage"].get("token").is_none());
        assert_eq!(data["sharpen"]["allowed"], true);
    }
}
