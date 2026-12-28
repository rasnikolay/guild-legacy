//! Единственная точка записи глав. Клиент указывает намерение и номер
//! показанного этапа. Число побед, время и добыча вычисляются здесь.
use super::{Command, Page, STALE, Session, State, explain};
use crate::arena::chapters::{self, fight};
use guild_systems::{
    campaign::FOUNDER,
    chapters::{COUNT, END, INVALID, Road, Stage, capacity},
    ids::HeroId,
    roster::company::{Change, RECRUITS},
};
use serde::Deserialize;
use serde_json::{Value, json};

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

fn battle(next: &mut State, stage: Stage, march: bool, repeats: u8) -> Result<Value, String> {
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
        let (g, x) = next.earn_road(current)?;
        gold += g;
        xp += x;
        wins += 1;
    }
    Ok(
        json!({"from":stage.number(),"first":first,"wins":wins,"gold":gold,"xp":xp,"ticks":ticks,"last":last}),
    )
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
    pub(super) fn chapters(&mut self, receipt: Value) -> Result<Value, String> {
        self.open_page(Page::Chapters)?;
        let s = &self.state;
        let r = &s.trails.chapters;
        let roster = s.roster()?;
        let recruits: Vec<_> = RECRUITS
            .iter()
            .filter(|(id, _)| !roster.heroes().iter().any(|h| h.id.get() == *id))
            .collect();
        let prices = r.lessons.map(Road::price);
        let entries: Vec<_> = (1..=END)
            .map(|id| Stage::new(id).map(chapters::describe))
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
        let view = json!({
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
        let mut receipt = Value::Null;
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
                return self.chapters(Value::Null);
            }
            Fight { stage } => receipt = battle(&mut next, Stage::new(stage)?, false, 0)?,
            March { stage } => receipt = battle(&mut next, Stage::new(stage)?, true, 0)?,
            Repeat { stage, count } => {
                if count == 0 {
                    return Err(INVALID.into());
                }
                receipt = battle(&mut next, Stage::new(stage)?, false, count)?
            }
        }
        if self.state.trails.chapters != next.trails.chapters {
            next.finish_road_change().map_err(explain)?;
            self.persist(next)?;
        }
        self.chapters(receipt)
    }
}
