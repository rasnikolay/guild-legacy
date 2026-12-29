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
            let name = super::identity::name(person);
            if heroes.iter().any(|m| m.hero == hero) {
                reason = format!("{name} выбран дважды. Освободите одно место.");
                break;
            }
            if locks.busy().heroes.contains(&hero) {
                reason = match locks.guard_site(hero) {
                    Some(site) => format!(
                        "{name} · {}. Отзовите или замените героя.",
                        site.guard_reason
                    ),
                    None => {
                        format!("{name} уже в походе. Дождитесь возвращения или замените героя.")
                    }
                };
                break;
            }
            let Some(gear) = s.inventory.equipped(hero) else {
                reason = format!("Проверьте снаряжение героя {name}.");
                break;
            };
            heroes.push(Member {
                hero,
                name: name.to_owned(),
                items: gear.items().copied().collect(),
            });
        }
        let mut personal_warnings = Vec::new();
        let if_won = if reason.is_empty() {
            match locks.prepare(roster, &s.inventory, slots) {
                Ok((formation, _)) => {
                    // Прогноз берём по текущим местам, отдельно для каждой примерки.
                    if let Some(d) = offer.select(&offer.key)
                        && let Ok(scenario) = super::comparison::manual_scenario(d)
                        && let Ok(members) =
                            super::members(roster, &s.inventory, &s.loadouts, &formation)
                        && let Ok(rows) = scenario.formation_opening(&members, &formation)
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
    departures: [Departure; 2],
    goals: [Option<usize>; 2],
    teams: [Team; 2],
    reason: String,
}
impl Review {
    pub fn new(s: &State, offer: &Offer, slots: [Slots; 2]) -> Result<Self, String> {
        Self::pair(s, [offer, offer], slots)
    }

    pub fn pair(s: &State, offers: [&Offer; 2], slots: [Slots; 2]) -> Result<Self, String> {
        Self::with_goals(s, offers, slots, [None; 2])
    }

    pub(crate) fn with_goals(
        s: &State,
        offers: [&Offer; 2],
        slots: [Slots; 2],
        goals: [Option<usize>; 2],
    ) -> Result<Self, String> {
        let roster = s.roster()?;
        let locks = s.locks()?;
        let read = |i: usize| -> Result<_, String> {
            let offer = offers[i];
            let select = |o: &Offer| {
                let key = match goals[i] {
                    Some(index) => &o.loot.get(index)?.goal_key,
                    None => &o.key,
                };
                o.select(key)
                    .filter(|d| d.goal.is_some() == goals[i].is_some())
            };
            let departure = select(offer).ok_or(STALE)?;
            let current = super::targets::offer(s, "teams", offer.variant)?;
            if select(&current) != Some(departure) {
                return Err(STALE.into());
            }
            Ok((
                departure,
                Team::read(s, &roster, &locks, slots[i], &current),
            ))
        };
        let (a, first) = read(0)?;
        let (b, second) = read(1)?;
        let mut review = Self {
            campaign: s.campaign,
            revision: s.revision,
            departures: [a, b],
            goals,
            teams: [first, second],
            reason: String::new(),
        };
        if let Err(message) = review.check(s) {
            review.reason = message;
        }
        Ok(review)
    }

    fn dispatches(&self) -> Result<[Command; 2], String> {
        let [a, b] = self.departures;
        Ok([
            Command::Dispatch(Mission::new(a)?, self.teams[0].slots),
            Command::Dispatch(Mission::new(b)?, self.teams[1].slots),
        ])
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
        if self.departures.iter().any(|d| d.completed == 0) {
            return Err("Сначала победите на выбранной сложности.".into());
        }
        let [first, second] = self.dispatches()?;
        let draft = simulate(s, first)?;
        if let Err(message) = simulate(&draft, second) {
            let second = self.departures[1];
            if (second.key.route, second.key.difficulty) == (0, 0)
                && second.completed < atlas_data::INTRO_WINS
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
        let teams = [0, 1].map(|i| {
            let mut row = self.teams[i].view();
            row["route_id"] = self.departures[i].key.route.into();
            row["difficulty"] = self.departures[i].key.difficulty.into();
            row["grant_version"] = self.departures[i].key.version.into();
            if let Some(index) = self.goals[i] {
                row["goal_index"] = index.into();
            }
            row
        });
        let key = self.departures[0].key;
        json!({"route_id":key.route,"difficulty":key.difficulty,
            "teams":teams,"reason":self.reason,"allowed":self.reason.is_empty()})
    }

    /// Обе команды применять последовательно к одной копии, без сохранения между ними.
    pub fn commands(&self, s: &State) -> Result<[Command; 2], String> {
        if self.campaign != s.campaign {
            return Err(STALE.into());
        }
        if !self.reason.is_empty() {
            return Err(self.reason.clone());
        }
        let [a, b] = self.departures.map(|d| {
            let v = atlas_data::get(d.key.route, d.key.difficulty).ok_or(STALE)?;
            super::targets::offer(s, "teams", v)
        });
        let fresh = Self::with_goals(
            s,
            [&a?, &b?],
            self.teams.each_ref().map(|t| t.slots),
            self.goals,
        )?;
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
