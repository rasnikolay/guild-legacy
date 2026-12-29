//! Godot values never cross the worker boundary.
mod selection;
mod session;
mod worker;

use crate::battle::GuildBattle;
use godot::prelude::*;
use guild_core::{battle::BattleOutcome, expedition::RouteResult, progression::Weapon};
pub(crate) use session::Ticket;
use session::{Command, Preview, Row, View};
use std::path::PathBuf;
use worker::Worker;

#[derive(GodotClass)]
#[class(init, base=RefCounted)]
struct GuildProfiles {
    base: Base<RefCounted>,
    worker: Worker,
}

#[godot_api]
impl GuildProfiles {
    #[func]
    fn submit(&mut self, request: AnyDictionary) -> bool {
        self.worker
            .submit(parse(&request).unwrap_or(Command::Invalid))
    }

    #[func]
    fn poll(&mut self) -> VarDictionary {
        match self.worker.poll() {
            None => VarDictionary::new(),
            Some(Err(session::CREATED_NOT_SELECTED)) => vdict! {
                "ok" => false, "error" => session::CREATED_NOT_SELECTED, "copy_created" => true
            },
            Some(Err(message)) => vdict! { "ok" => false, "error" => message },
            Some(Ok(view)) => present(view),
        }
    }
}

fn parse(request: &AnyDictionary) -> Option<Command> {
    let field = |key: &str| request.get(key)?.try_to::<String>().ok();
    let path = |key: &str| {
        let value = PathBuf::from(field(key)?);
        value.is_absolute().then_some(value)
    };
    Some(match field("op")?.as_str() {
        "init" => Command::Init(path("root")?),
        "create" => Command::Create {
            founder: field("founder")?,
            guild: field("guild")?,
        },
        "begin" => Command::Begin,
        "finish" => {
            let battle = request.get("battle")?.try_to::<Gd<GuildBattle>>().ok()?;
            let (ticket, outcome, steps) = battle.bind().result()?;
            Command::Finish {
                ticket,
                outcome,
                steps,
            }
        }
        "list" => Command::List,
        "open" => Command::Open(field("id")?),
        "equip" => Command::Equip(field("id")?),
        "export" => Command::Export(field("id")?, path("path")?),
        "preview" => Command::Preview(path("path")?),
        "preview_backup" => Command::PreviewBackup(field("id")?),
        "confirm" => Command::Confirm,
        "cancel" => Command::Cancel,
        _ => return None,
    })
}

fn present(view: View) -> VarDictionary {
    let mut slots = VarArray::new();
    for row in &view.slots {
        slots.push(&slot(row));
    }
    let mut storage = VarArray::new();
    for &(item, delta) in &view.storage {
        let mut data = weapon(item, view.session);
        data.set("delta", delta);
        storage.push(&data);
    }
    let equipped = view
        .equipped
        .map(|item| weapon(item, view.session))
        .unwrap_or_default();
    let last = view.last.map(|r| summary(r, &view)).unwrap_or_default();
    let mut result = vdict! {
        "ok" => true,
        "founder" => view.founder.as_str(),
        "gold" => i64::try_from(view.gold).unwrap_or(i64::MAX),
        "encounter" => view.encounter,
        "last" => &last,
        "current_id" => view.current_id,
        "slots" => &slots,
        "guild" => view.guild,
        "level" => view.level,
        "equipped" => &equipped,
        "storage" => &storage,
    };
    if view.unconfirmed {
        result.set("write_unconfirmed", true);
    }
    if let Some(preview) = view.preview {
        let fields = match preview {
            Preview::Save(row) => slot(&row),
            Preview::Backup(row) => {
                let mut fields = slot(&row);
                fields.set("is_backup", true);
                fields
            }
        };
        result.set("preview", &fields);
    }
    if let Some((ticket, battle, setup)) = view.prepared {
        let mut targets = VarArray::new();
        for enemy in setup.enemies {
            targets.push(&vdict! {"id" => enemy.id, "hp" => enemy.hp});
        }
        result.set("battle", &GuildBattle::for_campaign(ticket, battle));
        result.set("targets", &targets);
        result.set("hero_hp", setup.hero_hp);
    }
    result
}

fn summary(route: RouteResult, view: &View) -> VarDictionary {
    let mut loot = VarDictionary::new();
    if let Some(reward) = route.reward {
        loot = weapon(reward.weapon, view.session);
        let delta = view
            .storage
            .iter()
            .find(|(w, _)| w.id == reward.weapon.id)
            .map_or(0, |(_, delta)| *delta);
        loot.set("delta", delta);
    }
    vdict! {
        "victory" => route.outcome == BattleOutcome::Victory,
        "elapsed_ticks" => i64::try_from(route.steps).unwrap_or(i64::MAX),
        "gold" => route.reward.map_or(0, |r| r.gold as i64),
        "experience" => route.reward.map_or(0, |r| r.experience),
        "weapon" => &loot,
    }
}

fn slot(row: &Row) -> VarDictionary {
    vdict! {
        "id" => row.id.as_str(),
        "label" => row.label.as_str(),
        "guild" => row.guild.as_str(),
        "revision" => row.revision,
        "level" => row.level,
        "requires_copy" => row.requires_copy,
    }
}

fn weapon(item: Weapon, session: u64) -> VarDictionary {
    let number = item.id.0;
    vdict! {
        "id" => format!("{session}:{number}"),
        "name" => format!("Клинок №{number}"),
        "damage" => item.damage.get(),
        "wide" => number.get().is_multiple_of(2),
    }
}
