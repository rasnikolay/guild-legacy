//! Раздел общего снимка R03. В файл попадает только подтверждённое состояние
//! отряда. Новое поколение для каждого открытия выдаёт владелец сеанса.
use super::{BAD_ITEM, Choice, Point, SavedItem, item_id, number, stock, unpack};
use guild_systems::{
    assignments::{self, Assignment, AttemptId, Member},
    campaign::Checkpoint,
    formation::{self, Formation, Position},
    growth::PersonalProgress,
    ids::HeroId,
    inventory::{Equipment, Inventory},
    party_state::{PartyState, Snapshot},
    roster::{Busy, Hero, PARTY_LIMIT, Roster, Version},
};
use serde::{Deserialize, Serialize};

const BAD_ROSTER: &str = "Некорректный список героев";
const BAD_FORMATION: &str = "Некорректная расстановка героев";
const BAD_ATTEMPT: &str = "Данные похода не соответствуют отряду";
const SAVED_GENERATION: u64 = 1;

// Как в v4, читаем u64 напрямую из JSON в Rust. Для u128 нужны десятичные строки.
#[derive(Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Crew {
    campaign: String,
    revision: u64,
    founder: u64,
    heroes: Vec<Person>,
    slots: [Option<u64>; Position::ALL.len()],
    counter: String,
    gear: Vec<(u64, Vec<SavedItem>)>,
    storage: Vec<SavedItem>,
    last_attempt: u64,
    route: (Option<Active>, Option<Point>),
}

#[derive(Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
struct Person {
    id: u64,
    name: String,
    growth: (u64, Option<Choice>),
}

#[derive(Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
struct Active {
    attempt: u64,
    members: Vec<(u64, Vec<String>)>,
}

fn hero_id(id: u64) -> Result<HeroId, &'static str> {
    HeroId::new(id).ok_or(BAD_ROSTER)
}

impl Person {
    fn capture(hero: &Hero) -> Self {
        Self {
            id: hero.id.get(),
            name: hero.name.clone(),
            growth: (
                hero.progress.total_experience(),
                hero.progress.choice().map(Choice),
            ),
        }
    }

    fn restore(self) -> Result<Hero, &'static str> {
        let (xp, choice) = self.growth;
        Ok(Hero {
            id: hero_id(self.id)?,
            name: self.name,
            progress: PersonalProgress::restore(xp, choice.map(|c| c.0))
                .map_err(|_| "Некорректные данные развития героя")?,
        })
    }
}

impl Active {
    fn capture(active: &Assignment) -> Self {
        let members = active
            .members
            .iter()
            .map(|member| {
                let equipped = member
                    .equipped
                    .iter()
                    .map(|id| id.get().to_string())
                    .collect();
                (member.hero.get(), equipped)
            })
            .collect();
        Self {
            attempt: active.attempt.get(),
            members,
        }
    }

    fn restore(self) -> Result<Assignment, &'static str> {
        let attempt = AttemptId::new(self.attempt).ok_or(BAD_ATTEMPT)?;
        let mut members = Vec::with_capacity(self.members.len());
        for (id, items) in self.members {
            members.push(Member {
                hero: hero_id(id)?,
                equipped: items
                    .iter()
                    .map(|id| item_id(id))
                    .collect::<Result<_, _>>()?,
            });
        }
        Ok(Assignment { attempt, members })
    }
}

impl Crew {
    pub fn capture(party: &PartyState) -> Result<Self, String> {
        let data = party.snapshot();
        if data.inventory.first_part().is_some() {
            return Err(BAD_ITEM.into());
        }
        if data.assignments.background.is_some() || data.assignments.intervening {
            return Err(BAD_ATTEMPT.into());
        }
        Ok(Self {
            campaign: data.campaign.to_string(),
            revision: data.version.revision,
            founder: data.roster.founder().get(),
            heroes: data.roster.heroes().iter().map(Person::capture).collect(),
            slots: data.formation.slots().map(|id| id.map(HeroId::get)),
            counter: data.inventory.last_item_id().get().to_string(),
            gear: data
                .inventory
                .heroes()
                .map(|(id, gear)| (id.get(), gear.items().map(SavedItem::from).collect()))
                .collect(),
            storage: stock(data.inventory.storage()),
            last_attempt: data.assignments.last_attempt,
            route: (
                data.assignments.active.as_ref().map(Active::capture),
                data.continuation
                    .map(|p| Point(p.attempt, p.encounter, p.completed_steps)),
            ),
        })
    }

    pub fn restore(self, generation: u64) -> Result<PartyState, String> {
        if generation <= SAVED_GENERATION {
            return Err("Для открытия отряда требуется новое поколение сеанса".into());
        }
        let mut owners = Vec::with_capacity(self.gear.len());
        for (id, gear) in self.gear {
            let items = gear
                .into_iter()
                .map(SavedItem::restore)
                .collect::<Result<Vec<_>, _>>()?;
            let equipment = Equipment::restore(items.into_iter().map(|item| (item.slot(), item)))
                .map_err(|_| BAD_ITEM)?;
            owners.push((hero_id(id)?, equipment));
        }
        let inventory = Inventory::restore(item_id(&self.counter)?, owners, unpack(self.storage)?)
            .map_err(|_| BAD_ITEM)?;
        // В автономном формате отряда нет учёта выдачи в главах.
        if inventory.first_part().is_some() {
            return Err(BAD_ITEM.into());
        }
        let heroes = self
            .heroes
            .into_iter()
            .map(Person::restore)
            .collect::<Result<_, _>>()?;
        let roster =
            Roster::restore(hero_id(self.founder)?, heroes, &inventory).map_err(|_| BAD_ROSTER)?;
        let available = roster
            .available(&inventory, Busy::default())
            .map_err(|_| BAD_ROSTER)?;
        let mut slots = [None; Position::ALL.len()];
        for (slot, id) in slots.iter_mut().zip(self.slots) {
            *slot = id.map(hero_id).transpose()?;
        }
        let formation = Formation::restore(
            slots,
            formation::Roster {
                available: &available,
                limit: PARTY_LIMIT,
            },
        )
        .map_err(|_| BAD_FORMATION)?;
        let (active, point) = self.route;
        let saved = Snapshot {
            campaign: number(&self.campaign)?,
            version: Version {
                generation: SAVED_GENERATION,
                revision: self.revision,
            },
            roster,
            inventory,
            formation,
            assignments: assignments::Snapshot {
                last_attempt: self.last_attempt,
                active: active.map(Active::restore).transpose()?,
                background: None,
                intervening: false,
            },
            continuation: point.map(|Point(attempt, encounter, completed_steps)| Checkpoint {
                attempt,
                encounter,
                completed_steps,
            }),
        };
        // Сверяем участников и вещи с назначением, не подменяя его текущим строем.
        PartyState::restore(saved, generation).map_err(|_| BAD_ATTEMPT.into())
    }
}

#[cfg(test)]
mod tests;
