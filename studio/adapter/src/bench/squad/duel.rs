use crate::{gear, names};
use guild_systems::{
    campaign::{EXPERIENCE, FOUNDER},
    formation::Position,
    ids::HeroId,
    inventory::{Equipment, Slot},
    party_encounter::{Encounter, Enemy, Finished, Outcome},
    party_state::{PartyState, Ticket},
    stats::Target,
};
use serde_json::{Value, json};

const INVALID: &str = "Не удалось подготовить встречу отряда.";
const FOE: Target = Target { hp: 35, shield: 6 };

pub(super) struct Duel {
    engine: Encounter,
    ticket: Option<Ticket>,
    actors: Vec<HeroId>,
    frame: Value,
}

pub(super) fn appearance(worn: &Equipment) -> Result<Value, String> {
    let weapon = worn.get(Slot::Blade).ok_or(INVALID)?;
    let shape = |slot| worn.get(slot).map(names::shape).unwrap_or("");
    Ok(json!({
        "wide":gear::wide(weapon), "chest":worn.get(Slot::Chest).is_some(),
        "gloves":worn.get(Slot::Gloves).is_some(),"boots":worn.get(Slot::Boots).is_some(),
        "shapes":{"blade":shape(Slot::Blade), "chest":shape(Slot::Chest),
                    "gloves":shape(Slot::Gloves), "boots":shape(Slot::Boots)}
    }))
}

fn index(position: Position) -> i32 {
    Position::ALL
        .iter()
        .position(|p| *p == position)
        .map_or(-1, |i| i as i32)
}

fn target(battle: &Encounter) -> i32 {
    battle.next_target().map_or(-1, |(p, _)| index(p))
}

impl Duel {
    /// Вызывается на отдельном черновике. До успешного сохранения назначения
    /// владелец не показывает поле и не принимает команды.
    pub(super) fn begin(party: &mut PartyState) -> Result<Self, String> {
        let data = party.snapshot();
        if data.continuation.is_some() {
            return Err("Сначала завершите начатую одиночную вылазку.".into());
        }
        let mut actors = Vec::new();
        let mut heroes = Vec::new();
        for pos in Position::ALL {
            if let Some(id) = data.formation.hero_at(pos) {
                let hero = data.roster.hero(id).map_err(|_| INVALID)?;
                hero.progress
                    .total_experience()
                    .checked_add(EXPERIENCE)
                    .ok_or("Недостаточно места для записи опыта.")?;
                let worn = data.inventory.equipped(id).ok_or(INVALID)?;
                heroes.push(
                    json!({"role":if id==FOUNDER{"a"}else{"b"}, "name":crate::exchange::label(&data.roster,id)?,
                    "slot":index(pos),"hit":0,"attack":0,"heal":0,"appearance":appearance(worn)?}),
                );
                actors.push(id);
            }
        }
        let plan = party.begin(data.version).map_err(|_| INVALID)?;
        let ticket = Some(plan.ticket);
        let mut engine = Encounter::new(
            plan,
            Enemy {
                target: FOE,
                damage: 4,
            },
            30,
            16,
        )
        .map_err(|_| INVALID)?;
        if let Some(healer) = actors.iter().copied().find(|id| *id != FOUNDER) {
            engine.set_healer(healer).map_err(|_| INVALID)?;
        }
        for (&hero, view) in actors.iter().zip(&mut heroes) {
            let hp = engine.hp(hero).ok_or(INVALID)?;
            view["max"] = hp.into();
            view["hp"] = hp.into();
        }
        let frame = json!({"turn":0,"heroes":heroes,
            "enemy":{"max":FOE.hp,"hp":FOE.hp,"shield":FOE.shield,"max_shield":FOE.shield},
            "target":target(&engine),"previous":-1,"status":"live"});
        Ok(Self {
            engine,
            ticket,
            actors,
            frame,
        })
    }

    pub(super) fn frame(&self) -> &Value {
        &self.frame
    }

    pub(super) fn active_ticket(&self) -> Option<Ticket> {
        self.ticket
    }

    pub(super) fn advance(&mut self) -> Result<Option<Finished>, String> {
        let updates = self.engine.step().ok_or("Встреча уже завершена.")?;
        let enemy = self.engine.enemy();
        let frame = &mut self.frame;
        frame["turn"] = (updates.tick + 1).into();
        frame["target"] = target(&self.engine).into();
        frame["previous"] = updates
            .counter
            .as_ref()
            .map_or(-1, |c| index(c.position))
            .into();
        frame["enemy"]["hp"] = enemy.hp.into();
        frame["enemy"]["shield"] = enemy.shield.into();
        for (i, &id) in self.actors.iter().enumerate() {
            let hero = &mut frame["heroes"][i];
            hero["hp"] = self.engine.hp(id).ok_or(INVALID)?.into();
            hero["attack"] = updates
                .attacks
                .iter()
                .find(|(h, _)| *h == id)
                .map_or(0, |(_, c)| c.hp_loss + c.shield_loss)
                .into();
            hero["hit"] = updates
                .counter
                .as_ref()
                .filter(|c| c.hero == id)
                .map_or(0, |c| c.contact.hp_loss)
                .into();
            hero["heal"] = updates
                .heals
                .iter()
                .find(|(h, _)| *h == id)
                .map_or(0, |(_, v)| *v)
                .into();
        }
        if let Some(finish) = &updates.finished {
            self.ticket = None;
            frame["status"] = match finish.outcome {
                Outcome::Victory => "won",
                Outcome::Defeat => "lost",
                Outcome::StepLimit => "limit",
            }
            .into();
        }
        Ok(updates.finished)
    }
}
