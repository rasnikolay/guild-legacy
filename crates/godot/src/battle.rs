use crate::profiles::Ticket;
use godot::prelude::*;
use guild_core::{
    Encounter,
    battle::{Attack, Battle, BattleCommand, BattleEvent, BattleOutcome, Enemy, Rejection},
};

#[derive(GodotClass)]
#[class(init, base=RefCounted)]
pub(crate) struct GuildBattle {
    base: Base<RefCounted>,
    encounter: Option<Encounter<Battle>>,
    ticket: Option<Ticket>,
    outcome: Option<(BattleOutcome, u64)>,
}

impl GuildBattle {
    pub(crate) fn for_campaign(ticket: Ticket, battle: Battle) -> Gd<Self> {
        Gd::from_init_fn(|base| Self {
            base,
            encounter: Some(Encounter::new(battle, 17)),
            ticket: Some(ticket),
            outcome: None,
        })
    }

    // Neither the ticket nor the outcome comes from the scene's event dictionaries.
    pub(crate) fn result(&self) -> Option<(Ticket, BattleOutcome, u64)> {
        let (outcome, steps) = self.outcome?;
        Some((self.ticket?, outcome, steps))
    }
}

#[godot_api]
impl GuildBattle {
    #[func]
    fn configure(&mut self, hero_hp: i64, damage: i64, enemies: AnyArray) -> bool {
        if self.ticket.is_some() {
            return false;
        }
        let Some(battle) = parse_battle(hero_hp, damage, &enemies) else {
            return false;
        };
        self.outcome = None;
        self.encounter = Some(Encounter::new(battle, 17));
        true
    }

    #[func]
    fn select_target(&mut self, id: i64) -> bool {
        self.issue(id, BattleCommand::Select)
    }

    #[func]
    fn power_strike(&mut self, id: i64) -> bool {
        self.issue(id, BattleCommand::PowerStrike)
    }

    // Only the simulation can decide whether a queued command is still applicable.
    fn issue(&mut self, id: i64, command: fn(u32) -> BattleCommand) -> bool {
        if self.outcome.is_some() {
            return false;
        }
        let (Some(encounter), Ok(id)) = (&mut self.encounter, u32::try_from(id)) else {
            return false;
        };
        encounter.issue(command(id));
        true
    }

    #[func]
    fn pulse(&mut self, speed: i64) -> VarArray {
        let mut events = VarArray::new();
        if self.outcome.is_some() {
            return events;
        }
        let (Some(encounter), Some(playback)) = (&mut self.encounter, super::playback(speed))
        else {
            return events;
        };
        // Check the whole pulse against Godot's signed int before advancing the encounter.
        let Ok(start) = i64::try_from(encounter.next_tick().0) else {
            return events;
        };
        if start.checked_add(speed).is_none() {
            return events;
        }
        // Empty batches count as ticks too.
        for (batch, tick) in encounter.pulse(playback).into_iter().zip(start..) {
            for event in batch {
                if let BattleEvent::Finished(outcome) = event {
                    self.outcome = Some((outcome, tick as u64 + 1));
                }
                events.push(&event_dict(tick, event));
            }
        }
        events
    }
}

fn parse_battle(hero_hp: i64, damage: i64, enemies: &AnyArray) -> Option<Battle> {
    let hero_hp = u32::try_from(hero_hp).ok()?;
    let damage = u32::try_from(damage).ok()?;
    let enemies = enemies
        .iter_shared()
        .map(|value| {
            let enemy = value.try_to::<AnyDictionary>().ok()?;
            Some(Enemy {
                id: enemy.get("id")?.try_to().ok()?,
                hp: enemy.get("hp")?.try_to().ok()?,
                damage: enemy.get("damage")?.try_to().ok()?,
            })
        })
        .collect::<Option<Vec<_>>>()?;
    Battle::new(hero_hp, damage, enemies).ok()
}

fn event_dict(tick: i64, event: BattleEvent) -> VarDictionary {
    let mut fields = vdict! { "tick" => tick };
    let kind = match event {
        BattleEvent::Selected(id) => {
            fields.set("target_id", id);
            "selected"
        }
        BattleEvent::QueuedPowerStrike(id) => {
            set_attack(&mut fields, Attack::PowerStrike(id));
            "queued"
        }
        BattleEvent::Rejected(command, reason) => {
            match command {
                BattleCommand::Select(id) => fields.set("target_id", id),
                BattleCommand::PowerStrike(id) => set_attack(&mut fields, Attack::PowerStrike(id)),
            }
            fields.set(
                "reason",
                match reason {
                    Rejection::TargetUnavailable => "target_unavailable",
                    Rejection::AbilityUnavailable => "ability_unavailable",
                },
            );
            "rejected"
        }
        BattleEvent::Started(attack) => {
            set_attack(&mut fields, attack);
            "started"
        }
        BattleEvent::Contact { attack, damage, hp } => {
            set_attack(&mut fields, attack);
            fields.set("damage", damage);
            fields.set("hp", hp);
            "contact"
        }
        BattleEvent::Finished(outcome) => {
            fields.set(
                "outcome",
                match outcome {
                    BattleOutcome::Victory => "victory",
                    BattleOutcome::Defeat => "defeat",
                },
            );
            "finished"
        }
    };
    fields.set("kind", kind);
    fields
}

fn set_attack(fields: &mut VarDictionary, attack: Attack) {
    // Even for a counter, target_id identifies the enemy while hp refers to the hero.
    let (name, id) = match attack {
        Attack::Basic(id) => ("basic", id),
        Attack::PowerStrike(id) => ("power_strike", id),
        Attack::Counter(id) => ("counter", id),
    };
    fields.set("attack", name);
    fields.set("target_id", id);
}
