//! Единственная точка записи глав. Клиент указывает намерение и номер
//! показанного этапа. Число побед, время и добыча вычисляются здесь.
use super::{Command, Page, STALE, Session, State, explain};
use crate::arena::chapters::{self, fight};
use guild_systems::formation::Slots;
use guild_systems::{
    campaign::FOUNDER,
    chapters::{COUNT, Drop, END, INVALID, Road, Stage, capacity},
    ids::HeroId,
    inventory::{IssuedItem, Item, Location, Property, Quality, Slot},
    roster::company::{Change, GUESTS},
};
use serde::Deserialize;
use serde_json::{Value, json};

mod collections;
pub(super) mod farms;
mod parties;
#[cfg(test)]
mod tests;

#[derive(Deserialize)]
#[serde(deny_unknown_fields, tag = "kind", rename_all = "snake_case")]
pub(super) enum Order {
    Fight {
        stage: u16,
    },
    Repeat {
        stage: u16,
        count: u8,
    },
    Deploy {
        stage: u16,
        slots: [u64; 5],
        confirmed: bool,
    },
    Farm {
        stage: u16,
        slots: [u64; 5],
        confirmed: bool,
    },
    StopFarm {
        hero: u64,
    },
    Advance,
    Train {
        index: usize,
    },
    Guard {
        on: bool,
    },
    Choose {
        ids: Vec<u64>,
    },
    Recruit {
        id: u64,
    },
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

/// Ручной бой и минутный расчёт пользуются одной выдачей. Опыт и
/// владение получают только те герои, которые действительно сражались.
fn award(
    next: &mut State,
    stage: Stage,
    slots: Slots,
    reports: Vec<crate::arena::BattleReport>,
) -> Result<guild_systems::chapters::RoadReward, String> {
    let reward = next.earn_road_for(stage, slots)?;
    for report in reports {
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
    Ok(reward)
}

fn battle(
    next: &mut State,
    stage: Stage,
    slots: Slots,
) -> Result<(Value, Vec<IssuedItem>), String> {
    let first = next.trails.chapters.goal() == Some(stage);
    let formation = next.road_party(stage, slots)?;
    let row = chapters::fight_in(next, stage, formation, true)?;
    let (mut gold, mut xp) = (0, 0);
    let mut loot = Vec::new();
    let mut issued = Vec::new();
    if row.won {
        let reward = award(next, stage, slots, row.reports)?;
        gold = reward.gold;
        xp = reward.xp;
        for grant in reward.items {
            let item = next.inventory.item(grant.id).ok_or(INVALID)?;
            let mut item_row = loot_row(item, stage, reward.win);
            collections::describe(&mut item_row["item"], grant.source);
            loot.push(item_row);
            issued.push(grant);
        }
    }
    Ok((
        json!({"from":stage.number(),"first":first,"wins":u8::from(row.won),"gold":gold,"xp":xp,
            "ticks":row.ticks,"last":row.replay,"loot":loot,"slots":slots.map(|id| id.map_or(0, HeroId::get))}),
        issued,
    ))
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
        let recruits: Vec<_> = GUESTS
            .iter()
            .filter(|g| !roster.heroes().iter().any(|h| h.id.get() == g.id))
            .map(|g| (g.id, g.name))
            .collect();
        let prices = r.lessons.map(Road::price);
        let entries: Vec<_> = (1..=END)
            .map(|id| Stage::new(id).map(|stage| collections::entry(stage, r)))
            .collect::<Result<_, _>>()?;
        // Из одного правила получаем и места для обзора прежних глав, и
        // характеристики, которые получит основатель на арене.
        let mut lines = Vec::new();
        for chapter in 1..=COUNT {
            let end = Stage::end_of(chapter)?;
            lines.push(
                r.line_at(end)
                    .into_iter()
                    .map(HeroId::get)
                    .collect::<Vec<_>>(),
            );
        }
        let gear = s.inventory.equipped(FOUNDER).ok_or(INVALID)?;
        let stats = guild_systems::stats::stats(gear, &s.progress)
            .with_guild(s.circle.bonuses(FOUNDER))
            .for_chapter(s.progress.level(), r.lessons, r.guard);
        let bonus = s
            .loadouts
            .iter()
            .find(|pair| pair.owner() == FOUNDER)
            .ok_or(INVALID)?
            .selection()
            .health_bonus();
        let selected = roster.hero(self.selected_hero).map_err(|_| INVALID)?;
        let equipped = s.inventory.equipped(self.selected_hero).ok_or(INVALID)?;
        let current = guild_systems::stats::stats(equipped, &selected.progress)
            .with_guild(s.circle.bonuses(self.selected_hero));
        let view = json!({
                   "collection":crate::gear_page::collections::view(self.selected_hero, &current, r),
                   "heroes":parties::heroes(s)?, "limits": (1..=COUNT).map(capacity).collect::<Vec<_>>(),
                   "key":self.prefix, "chapter":r.entered, "cleared":r.cleared(),
                   "goal":r.goal().map_or(0,Stage::number),
        "can_advance":r.goal().is_none() && r.entered<COUNT,"complete":r.cleared()==END,
        "length":guild_systems::chapters::LENGTH,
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
        let mut recalled = false;
        let mut paid_recall = false;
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
            Fight { stage } | Repeat { stage, count: 1 } => {
                let stage = Stage::new(stage)?;
                if matches!(order, Fight { .. }) != (next.trails.chapters.goal() == Some(stage)) {
                    return Err(INVALID.into());
                }
                let slots = next.road_formation(stage)?.slots();
                (receipt, issued) = battle(&mut next, stage, slots)?;
            }
            Repeat { .. } => return Err(INVALID.into()),
            Deploy {
                stage,
                slots,
                confirmed,
            }
            | Farm {
                stage,
                slots,
                confirmed,
            } => {
                let farm = matches!(order, Farm { .. });
                let stage = Stage::new(stage)?;
                if !next.trails.chapters.permits(stage)
                    || farm && stage.number() > next.trails.chapters.cleared()
                {
                    return Err(INVALID.into());
                }
                // Отзыв и проверка заработанных минут относятся к одному решению.
                // Старт нового назначения ниже использует собственную отметку.
                let now = farms::clock_ms()?;
                let slots = parties::prepare(&mut next, slots, confirmed, now)?;
                recalled = confirmed;
                // Состав проверяется после отзыва, но до единственной записи.
                next.road_party(stage, slots)?;
                if farm {
                    farms::start(&mut next, stage, slots, farms::clock_ms()?)?;
                } else {
                    (receipt, issued) = battle(&mut next, stage, slots)?;
                }
            }
            StopFarm { hero } => {
                paid_recall = farms::recall(
                    self,
                    &mut next,
                    HeroId::new(hero).ok_or(INVALID)?,
                    farms::clock_ms()?,
                )?;
            }
        }
        // При поражении отзыв всё равно состоялся. Без отзыва ошибочная
        // попытка и пустое обновление не меняют ревизию.
        if recalled || self.state.trails.chapters != next.trails.chapters {
            next.finish_road_change().map_err(explain)?;
            let active = recalled.then(|| super::runs::ids(&self.state));
            if paid_recall {
                self.persist_inner(next, None, super::WriteKind::PaidRecall)?;
            } else {
                self.persist(next)?;
            }
            if let Some(ids) = active {
                self.live.forget_departed(&ids, &self.state);
            }
        }
        // Только подтверждённая выдача разрешает переход к сравнению.
        self.chapter_loot = issued;
        self.chapters(receipt)
    }
}
