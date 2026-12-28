//! Две независимые примерки текущего снаряжения. Общая отправка требует
//! повторной проверки обеих команд до записи единственного черновика.
use guild_systems::{
    campaign::{Command, Error, State, mission::Mission},
    drops::atlas_data::{self, Departure, Offer},
    formation::Slots,
    ids::HeroId,
    inventory::Item,
    roster::{Roster, company::Locks},
};
use serde_json::{Value, json};
use std::num::NonZeroU128;

const STALE: &str = "Обновите сравнение двух отрядов.";
#[derive(Clone, Debug, Eq, PartialEq)]
struct Member {
    hero: HeroId,
    name: String,
    items: Vec<Item>,
}
#[derive(Clone, Debug, Eq, PartialEq)]
struct Team {
    slots: Slots,
    heroes: Vec<Member>,
    if_won: Option<Value>,
    personal_warnings: Vec<Value>,
    reason: String,
}
impl Team {
    fn read(s: &State, roster: &Roster, locks: &Locks, slots: Slots, offer: &Offer) -> Self {
        let mut heroes: Vec<Member> = Vec::new();
        let mut reason = String::new();
        for hero in slots.into_iter().flatten() {
            let Ok(person) = roster.hero(hero) else {
                reason = format!("Герой №{} недоступен. Выберите другого.", hero.get());
                break;
            };
            let name = &person.name;
            if heroes.iter().any(|m| m.hero == hero) {
                reason = format!("{name} выбран дважды. Освободите одно место.");
                break;
            }
            if locks.busy().heroes.contains(&hero) {
                reason = format!("{name} уже в походе. Дождитесь возвращения или замените героя.");
                break;
            }
            let Some(gear) = s.inventory.equipped(hero) else {
                reason = format!("Проверьте снаряжение героя {name}.");
                break;
            };
            heroes.push(Member {
                hero,
                name: name.clone(),
                items: gear.items().copied().collect(),
            });
        }
        let mut personal_warnings = Vec::new();
        let if_won = if reason.is_empty() {
            match locks.prepare(roster, &s.inventory, slots) {
                Ok((formation, _)) => {
                    // Прогноз берём по текущим местам, отдельно для каждой примерки.
                    if let Some(d) = offer.select(&offer.key)
                        && let Ok(scenario) = crate::arena::Scenario::for_departure(d)
                        && let Ok(members) =
                            super::members(roster, &s.inventory, &s.loadouts, &formation)
                        && let Ok(rows) = scenario.with_tactics().opening(&members)
                    {
                        personal_warnings = super::milestones::warnings(s, &formation, &rows);
                    }
                    super::milestones::experience(roster, &formation, offer.reward.experience)
                        .and_then(|members| Review::if_won(s, offer, members))
                }
                Err(message) => {
                    reason = message.into();
                    None
                }
            }
        } else {
            None
        };
        Self {
            slots,
            heroes,
            if_won,
            personal_warnings,
            reason,
        }
    }
    fn view(&self) -> Value {
        let heroes = self
            .heroes
            .iter()
            .map(|m| {
                json!({
                    "hero_id":m.hero.get().to_string(),"name":m.name,
                    "item_ids":m.items.iter().map(|i|i.id().get().to_string()).collect::<Vec<_>>()
                })
            })
            .collect::<Vec<_>>();
        json!({"slots":self.slots.map(|id|id.map(|h|h.get().to_string()).unwrap_or_default()),"heroes":heroes,"reason":self.reason,"if_won":self.if_won,"personal_warnings":self.personal_warnings})
    }
}

#[derive(Clone, Debug, Eq, PartialEq)]
pub struct Review {
    campaign: NonZeroU128,
    revision: u64,
    departure: Departure,
    teams: [Team; 2],
    reason: String,
}
impl Review {
    pub fn new(s: &State, offer: &Offer, slots: [Slots; 2]) -> Result<Self, String> {
        let departure = offer.select(&offer.key).ok_or(STALE)?;
        let current = super::targets::offer(s, "teams", offer.variant)?;
        if current.select(&current.key) != Some(departure) {
            return Err(STALE.into());
        }
        let roster = s.roster()?;
        let locks = s.locks()?;
        let teams = slots.map(|row| Team::read(s, &roster, &locks, row, &current));
        let mut review = Self {
            campaign: s.campaign,
            revision: s.revision,
            departure,
            teams,
            reason: String::new(),
        };
        if let Err(message) = review.check(s) {
            review.reason = message;
        }
        Ok(review)
    }

    fn dispatches(&self) -> Result<[Command; 2], String> {
        let mission = Mission::new(self.departure)?;
        Ok(self
            .teams
            .each_ref()
            .map(|t| Command::Dispatch(mission.clone(), t.slots)))
    }

    fn check(&self, s: &State) -> Result<(), String> {
        for (i, t) in self.teams.iter().enumerate() {
            if !t.reason.is_empty() {
                return Err(format!("Отряд {}. {}", i + 1, t.reason));
            }
        }
        for left in &self.teams[0].heroes {
            for right in &self.teams[1].heroes {
                if left.hero == right.hero {
                    return Err(format!(
                        "{} выбран в оба отряда. Замените героя в одном из них.",
                        left.name
                    ));
                }
                if let Some(item) = left
                    .items
                    .iter()
                    .find(|i| right.items.iter().any(|j| j.id() == i.id()))
                {
                    return Err(format!(
                        "Вещь №{} указана у двух героев. Проверьте снаряжение.",
                        item.id().get()
                    ));
                }
            }
        }
        if self.departure.completed == 0 {
            return Err("Сначала победите на выбранной сложности.".into());
        }
        let [first, second] = self.dispatches()?;
        let draft = simulate(s, first)?;
        if let Err(message) = simulate(&draft, second) {
            if (self.departure.key.route, self.departure.key.difficulty) == (0, 0)
                && self.departure.completed < atlas_data::INTRO_WINS
                && draft.training_busy()
            {
                return Err(
                    "До завершения гарантированных выдач отправляйте отряды по очереди.".into(),
                );
            }
            return Err(format!("Отряд 2. {message}"));
        }
        Ok(())
    }

    pub fn view(&self) -> Value {
        json!({"route_id":self.departure.key.route,"difficulty":self.departure.key.difficulty,
            "teams":self.teams.each_ref().map(Team::view),"reason":self.reason,"allowed":self.reason.is_empty()})
    }

    /// Обе команды применять последовательно к одной копии, без сохранения между ними.
    pub fn commands(&self, s: &State) -> Result<[Command; 2], String> {
        if self.campaign != s.campaign {
            return Err(STALE.into());
        }
        if !self.reason.is_empty() {
            return Err(self.reason.clone());
        }
        let key = self.departure.key;
        let offer = super::targets::offer(
            s,
            "teams",
            atlas_data::get(key.route, key.difficulty).ok_or(STALE)?,
        )?;
        let fresh = Self::new(s, &offer, self.teams.each_ref().map(|t| t.slots))?;
        if !fresh.reason.is_empty() {
            return Err(fresh.reason);
        }
        if self != &fresh {
            for m in self.teams.iter().flat_map(|t| &t.heroes) {
                for item in &m.items {
                    if s.inventory
                        .equipped(m.hero)
                        .and_then(|gear| gear.get(item.slot()))
                        != Some(item)
                    {
                        return Err(format!(
                            "У героя {} изменилась вещь №{}. {STALE}",
                            m.name,
                            item.id().get()
                        ));
                    }
                }
            }
            return Err(STALE.into());
        }
        fresh.dispatches()
    }
}

fn simulate(s: &State, cmd: Command) -> Result<State, String> {
    s.apply(s.revision, cmd)
        .map_err(|error| match error {
            Error::Invalid(message) => message,
            Error::Overflow => "Достигнут предел значений. Две отправки недоступны.",
            _ => STALE,
        })?
        .ok_or_else(|| STALE.into())
}

#[cfg(test)]
mod tests;
