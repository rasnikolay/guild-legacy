//! Единственная точка записи глав. Клиент указывает намерение и номер
//! показанного этапа. Число побед, время и добыча вычисляются здесь.
use super::{Command, Page, STALE, Session, State, explain};
use crate::arena::chapters::{self, fight};
use guild_systems::{
    campaign::FOUNDER,
    chapters::{COUNT, Drop, END, INVALID, Road, Stage, capacity},
    ids::HeroId,
    inventory::{IssuedItem, Item, Location, Property, Quality, Slot},
    roster::company::{Change, RECRUITS, guest},
};
use serde::Deserialize;
use serde_json::{Value, json};

mod collections;
#[cfg(test)]
mod tests;

#[derive(Deserialize)]
#[serde(deny_unknown_fields, tag = "kind", rename_all = "snake_case")]
pub(super) enum Order {
    Fight { stage: u8 },
    March { stage: u8 },
    Repeat { stage: u8, count: u8 },
    Advance,
    Train { index: usize },
    Guard { on: bool },
    Choose { ids: Vec<u64> },
    Recruit { id: u64 },
    Continue,
}

// Номер места выбирают только в снаряжении. До этого и строка прогноза,
// и карточка описывают один вид кольца.
fn drop_kind(slot: Slot) -> &'static str {
    if slot.is_ring() {
        "Кольцо"
    } else {
        crate::names::slot_name(slot)
    }
}

#[derive(serde::Serialize)]
struct DropItem {
    slot: usize,
    kind: &'static str,
    power: u32,
    stat: String,
    quality: &'static str,
    color: &'static str,
    shape: &'static str,
    property: String,
    effective_trait: &'static str,
}

fn drop_item(
    slot: Slot,
    power: u32,
    quality: Quality,
    property: Option<Property>,
    shape: &'static str,
) -> DropItem {
    let (effect, condition) = crate::gear::effect(property);
    DropItem {
        slot: slot as usize,
        kind: drop_kind(slot),
        power,
        stat: format!("{} +{power}", crate::gear::stat(slot)),
        quality: match quality {
            Quality::Gray => "Обычная",
            Quality::Green => "Необычная",
            Quality::Blue => "Редкая",
        },
        color: crate::gear::color(quality),
        shape,
        effective_trait: crate::smith::workshop::property_key(property),
        property: if effect.is_empty() {
            String::new()
        } else {
            format!("{effect} · {condition}")
        },
    }
}

fn forecast(row: Drop) -> Value {
    let spec = row.spec;
    let slot = spec.def.slot();
    let (name, _, shape) = match (slot, spec.property) {
        (Slot::Blade, Some(property)) => crate::names::property_blade(property),
        _ => (drop_kind(slot), "", ""),
    };
    let item = drop_item(slot, spec.base, spec.quality, spec.property, shape);
    let mut title = format!("{name} · {}", item.stat);
    if !item.property.is_empty() {
        title.push('\n');
        title.push_str(&item.property);
    }
    json!({
        "title": title, "name": name, "item": item,
        "first_pct": row.first_pct, "repeat_pct": row.repeat_pct,
    })
}

fn loot_row(item: &Item, stage: Stage, win: u32) -> Value {
    json!({
        "item_id": item.id().get().to_string(), "title": crate::names::title(item),
        "stage": stage.number(), "win": win,
        "item": drop_item(item.slot(), item.value(), item.issued().spec.quality,
            item.effective_property(), crate::names::shape(item)),
    })
}

fn battle(
    next: &mut State,
    stage: Stage,
    march: bool,
    repeats: u8,
) -> Result<(Value, Vec<IssuedItem>), String> {
    let road = &next.trails.chapters;
    let first = road.goal() == Some(stage);
    let count = match (first, march, repeats) {
        (true, false, 0) => 1,
        (true, true, 0) if !stage.boss() => 10 - stage.local() % 10,
        (false, false, 1 | 5) if stage.number() <= road.cleared() => repeats,
        _ => return Err(INVALID.into()),
    };
    let (mut gold, mut xp, mut ticks, mut wins) = (0, 0, 0, 0);
    let mut last = Value::Null;
    let mut loot = Vec::new();
    let mut issued = Vec::new();
    for i in 0..count {
        let current = if march {
            Stage::new(stage.number() + i)?
        } else {
            stage
        };
        let row = fight(next, current, true)?;
        ticks += row.ticks;
        last = row.replay;
        if !row.won {
            break;
        }
        let reward = next.earn_road_with_loot(current)?;
        for report in row.reports {
            let set = next
                .loadouts
                .iter()
                .find(|p| p.owner() == report.hero_id)
                .ok_or(INVALID)?;
            let h = report.healing;
            next.skills.credit_chapter(
                set,
                report.useful.counts(),
                report.school_uses,
                [h.given, h.received, h.uses, h.mastery],
            )?;
        }
        gold += reward.gold;
        xp += reward.xp;
        for grant in reward.items {
            let item = next.inventory.item(grant.id).ok_or(INVALID)?;
            let mut row = loot_row(item, current, reward.win);
            collections::describe(&mut row["item"], grant.source);
            loot.push(row);
            issued.push(grant);
        }
        wins += 1;
    }
    Ok((
        json!({"from":stage.number(),"first":first,"wins":wins,"gold":gold,"xp":xp,"ticks":ticks,"last":last,"loot":loot}),
        issued,
    ))
}

fn entry(stage: Stage) -> Value {
    let mut view = chapters::describe(stage);
    if stage.boss() {
        view["drops"] = Value::Array(stage.drops().map(forecast).collect());
    }
    view
}

fn income(s: &State) -> Option<Value> {
    let n = s.trails.chapters.cleared();
    let number = if n.is_multiple_of(10) {
        n.checked_sub(1)?
    } else {
        n
    };
    let stage = Stage::new(number).ok()?;
    let row = fight(s, stage, false).ok()?;
    row.won
        .then(|| json!({"stage":number,"ticks":row.ticks,"gold":stage.prize(false).0}))
}

impl Session {
    pub(super) fn chapter_key(&self, key: &str) -> bool {
        self.page == Page::Chapters
            && key == self.prefix
            && key.ends_with(&format!(":{}", self.state.revision))
    }

    pub(super) fn chapter_gear(&mut self, id: &str) -> Result<Value, String> {
        let grant = self
            .chapter_loot
            .iter()
            .find(|i| i.id.get().to_string() == id)
            .ok_or(STALE)?;
        let item = self
            .state
            .inventory
            .item(grant.id)
            .ok_or("Вещи больше нет на складе.")?;
        if item.issued() != *grant {
            return Err(STALE.into());
        }
        if !matches!(
            self.state.inventory.location(grant.id),
            Some(Location::Storage | Location::Equipped(FOUNDER, _))
        ) {
            return Err("Вещь надета на другого героя.".into());
        }
        // Пока открыта запись, другое окно могло изменить склад.
        if self.store.read()?.as_ref() != Some(&self.state) {
            return Err(STALE.into());
        }
        self.selected_hero = FOUNDER;
        self.stock(Some(grant.id), "")
    }

    pub(super) fn chapters(&mut self, receipt: Value) -> Result<Value, String> {
        self.open_page(Page::Chapters)?;
        let s = &self.state;
        let r = &s.trails.chapters;
        let roster = s.roster()?;
        let recruits: Vec<_> = RECRUITS
            .iter()
            .filter(|(id, _)| !roster.heroes().iter().any(|h| h.id.get() == *id))
            .filter_map(|&(id, _)| Some((id, guest(id)?.name)))
            .collect();
        let prices = r.lessons.map(Road::price);
        let entries: Vec<_> = (1..=END)
            .map(|id| Stage::new(id).map(|stage| collections::entry(stage, r)))
            .collect::<Result<_, _>>()?;
        // Из одного правила получаем и места для обзора прежних глав, и
        // характеристики, которые получит основатель на арене.
        let mut lines = Vec::new();
        for chapter in 1..=COUNT {
            let end = Stage::new(chapter * guild_systems::chapters::LENGTH)?;
            lines.push(
                r.line_at(end)
                    .into_iter()
                    .map(HeroId::get)
                    .collect::<Vec<_>>(),
            );
        }
        let gear = s.inventory.equipped(FOUNDER).ok_or(INVALID)?;
        let stats = guild_systems::stats::stats(gear, &s.progress).for_chapter(
            s.progress.level(),
            r.lessons,
            r.guard,
        );
        let bonus = s
            .loadouts
            .iter()
            .find(|pair| pair.owner() == FOUNDER)
            .ok_or(INVALID)?
            .selection()
            .health_bonus();
        let selected = roster.hero(self.selected_hero).map_err(|_| INVALID)?;
        let equipped = s.inventory.equipped(self.selected_hero).ok_or(INVALID)?;
        let current = guild_systems::stats::stats(equipped, &selected.progress);
        let view = json!({
            "collection":crate::gear_page::collections::view(self.selected_hero, &current, r),
            "key":self.prefix, "chapter":r.entered, "cleared":r.cleared(),
            "goal":r.goal().map_or(0,Stage::number),
            "regions":chapters::REGION, "places":chapters::SITES, "entries":entries,
            "gold":s.treasury.balance().gold.to_string(), "prices":prices,
            "lessons":r.lessons, "limit":r.limit(), "guard":r.guard,
            "attack":stats.attack(), "health":stats.start_hp(30).saturating_add(bonus),
            "line":lines[usize::from(r.entered-1)], "lines":lines,
            "capacity":capacity(r.entered), "recruits":recruits,
            "copy":self.profiles.legacy_selected(), "income":income(s), "receipt":receipt
        });
        Ok(self.reply("chapters", view))
    }

    pub(super) fn chapter_order(&mut self, order: Order) -> Result<Value, String> {
        use Order::*;
        if self.profiles.legacy_selected() {
            if self.state.active.is_some() || !self.state.trails.company.bonuses.is_empty() {
                return Err("Дождитесь возвращения отрядов перед созданием продолжения.".into());
            }
            return self.preview_continuation();
        }
        let mut next = self.live.snapshot(&self.state)?;
        let (mut receipt, mut issued) = (Value::Null, Vec::new());
        match order {
            Continue => return Err(STALE.into()),
            Advance => next.trails.chapters.advance()?,
            Train { index } => next.train_road(index)?,
            Guard { on } => {
                next.locks()?.guard(&next.inventory, Some(FOUNDER), &[])?;
                next.trails.chapters.guard = on
            }
            Choose { ids } => {
                let line = ids
                    .into_iter()
                    .map(|n| HeroId::new(n).ok_or(INVALID))
                    .collect::<Result<Vec<_>, _>>()?;
                Road::check_line(next.trails.chapters.entered, &line)?;
                let locks = next.locks()?;
                for id in &line {
                    locks.guard(&next.inventory, Some(*id), &[])?
                }
                next.trails.chapters.line = line;
            }
            Recruit { id } => {
                let hero = HeroId::new(id).ok_or(INVALID)?;
                let r = &next.trails.chapters;
                if r.line.len() >= capacity(r.entered) {
                    return Err(INVALID.into());
                }
                next = next
                    .apply(next.revision, Command::Company(Change::Join(hero)))
                    .map_err(explain)?
                    .ok_or(STALE)?;
                next.trails.chapters.line.push(hero);
                next.validate()?;
                self.persist(next)?;
                self.chapter_loot.clear();
                return self.chapters(Value::Null);
            }
            Fight { stage } => (receipt, issued) = battle(&mut next, Stage::new(stage)?, false, 0)?,
            March { stage } => (receipt, issued) = battle(&mut next, Stage::new(stage)?, true, 0)?,
            Repeat { stage, count } => {
                if count == 0 {
                    return Err(INVALID.into());
                }
                (receipt, issued) = battle(&mut next, Stage::new(stage)?, false, count)?
            }
        }
        if self.state.trails.chapters != next.trails.chapters {
            next.finish_road_change().map_err(explain)?;
            self.persist(next)?;
        }
        // Только подтверждённая выдача разрешает переход к сравнению.
        self.chapter_loot = issued;
        self.chapters(receipt)
    }
}
