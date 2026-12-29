//! Связанный сценарий R03. Всё происходит на копии в памяти, включая полное
//! кодирование и повторное открытие. Внешние файлы принимает только transfer.
use crate::{exchange::Exchange, lineup, wire::squad::Campaign};
use guild_systems::{
    campaign::{Command, ENCOUNTERS, State},
    ids::HeroId,
    roster::JoinFact,
};
use serde::Deserialize;
use serde_json::{Value, json};
use std::num::NonZeroU128;

mod duel;
#[cfg(test)]
mod tests;
use duel::Duel;

const DENIED: &str = "Вернитесь к нужному экрану и повторите выбор.";

enum Page {
    Home,
    Lineup,
    Gear(Box<Exchange>),
    Battle(Box<Duel>),
}

#[derive(Deserialize)]
#[serde(rename_all = "snake_case")]
enum Request {
    Open(String),
    Positions([Option<String>; 5]),
    Exchange(Value),
    Turn(bool),
    Reopen(bool),
    Invite(bool),
    Back(bool),
}

pub struct Demo {
    page: Page,
    campaign: Campaign,
    saved: Vec<u8>,
    note: String,
}

fn fixture() -> Result<State, String> {
    let mut source = State::new(NonZeroU128::MIN, "sample-03", "Учебный отряд", "Участник 1")
        .map_err(|_| DENIED)?;
    // Воспроизводим пять принятых результатов только в примере. При переносе
    // настоящего состояния состав и все вещи берутся исключительно из файла.
    for _ in 0..5 {
        source = source
            .apply(source.revision, Command::Begin)
            .map_err(|_| DENIED)?
            .ok_or(DENIED)?;
        for _ in 0..ENCOUNTERS {
            let point = source.active.ok_or(DENIED)?;
            source = source
                .apply(
                    source.revision,
                    Command::Finish {
                        point,
                        won: true,
                        steps: 300,
                    },
                )
                .map_err(|_| DENIED)?
                .ok_or(DENIED)?;
        }
    }
    Ok(source)
}

impl Demo {
    pub fn new() -> Result<Self, String> {
        Self::from_copy(Campaign::migrate(&fixture()?, 2)?)
    }

    fn from_copy(campaign: Campaign) -> Result<Self, String> {
        Ok(Self {
            saved: campaign.encode()?,
            campaign,
            page: Page::Home,
            note: "Начните с одного героя или пригласите второго.".into(),
        })
    }

    fn persist(&mut self, next: Campaign) -> Result<(), String> {
        let bytes = next.encode()?;
        self.campaign = next;
        self.saved = bytes;
        Ok(())
    }

    fn reopen(&mut self) -> Result<(), String> {
        let generation = self
            .campaign
            .party
            .snapshot()
            .version
            .generation
            .checked_add(1)
            .ok_or("Сеанс исчерпан.")?;
        let restored = Campaign::decode(&self.saved, generation)?;
        self.campaign = restored;
        self.page = Page::Home;
        self.note = "Копия открыта заново. Прежние подтверждения отозваны.".into();
        Ok(())
    }

    fn invite_enabled(&self) -> bool {
        let data = self.campaign.party.snapshot();
        self.campaign.treasury().wins() > 0
            && data.roster.heroes().len() == 1
            && data.assignments.active.is_none()
    }

    fn invite(&mut self) -> Result<(), String> {
        if !self.invite_enabled() {
            return Err(DENIED.into());
        }
        let mut next = self.campaign.clone();
        let fact = JoinFact::Confirmed {
            id: HeroId::new(2).ok_or(DENIED)?,
            name: "Участник 2".into(),
        };
        next.party
            .join(next.party.snapshot().version, fact)
            .map_err(|_| "Не удалось подтвердить нового участника.")?;
        self.persist(next)?;
        self.note = "Второй герой доступен. Поставьте его в строй по желанию.".into();
        Ok(())
    }

    pub fn view(&mut self, prefix: &str) -> Result<Value, String> {
        let party = &self.campaign.party;
        let s = party.snapshot();
        let (page, body) = match &mut self.page {
            Page::Home => {
                let slots = s.formation.slots();
                let mut roster = Vec::new();
                let mut ordered: Vec<_> = s.roster.heroes().iter().collect();
                ordered.sort_by_key(|h| {
                    slots
                        .iter()
                        .position(|v| *v == Some(h.id))
                        .unwrap_or(slots.len())
                });
                for hero in ordered {
                    let gear = s.inventory.equipped(hero.id).ok_or(DENIED)?;
                    let equipped: Vec<_> = gear.items().map(crate::gear::item_title).collect();
                    let slot = slots.iter().position(|v| *v == Some(hero.id));
                    roster.push(json!({"name":crate::exchange::label(&s.roster,hero.id)?,"slot":slot, "gear":equipped,
                        "appearance":duel::appearance(gear)?,
                        "role":if hero.id==s.roster.founder(){"a"}else{"b"},
                        "xp":hero.progress.total_experience().to_string(),
                        "level":hero.progress.level().to_string()}));
                }
                (
                    "home",
                    json!({
                        "roster":roster,"invite":self.invite_enabled(),"note":self.note,
                        "locked":s.assignments.active.is_some(),
                        "guild":self.campaign.guild(),"gold":self.campaign.treasury().balance().gold.to_string(),
                        "revision":s.version.revision.to_string(),
                    }),
                )
            }
            Page::Lineup => ("lineup", lineup::view(party, prefix)),
            Page::Gear(g) => ("exchange", g.view(party, prefix)?),
            Page::Battle(battle) => ("battle", battle.frame().clone()),
        };
        Ok(json!({"page":page,"body":body,"_status":"Отряд · самостоятельная копия в памяти"}))
    }

    fn start(&mut self) -> Result<(), String> {
        let mut next = self.campaign.clone();
        let battle = Duel::begin(&mut next.party)?;
        self.persist(next)?;
        self.page = Page::Battle(Box::new(battle));
        self.note = "При выходе встреча начнётся заново с тем же строем.".into();
        Ok(())
    }

    pub fn apply(&mut self, prefix: &str, value: &Value) -> Result<(), String> {
        let action = Request::deserialize(value).map_err(|_| DENIED)?;
        match (&mut self.page, action) {
            (Page::Home, Request::Invite(true)) => self.invite()?,
            (Page::Home, Request::Reopen(true)) => self.reopen()?,
            (Page::Home, Request::Open(name)) => match name.as_str() {
                "lineup" if self.campaign.party.snapshot().assignments.active.is_none() => {
                    self.page = Page::Lineup
                }
                "exchange" => self.page = Page::Gear(Box::default()),
                "battle" => self.start()?,
                _ => return Err(DENIED.into()),
            },
            (Page::Lineup, Request::Positions(keys)) => {
                let mut next = self.campaign.clone();
                lineup::apply(&mut next.party, prefix, &keys)?;
                self.persist(next)?;
                self.note = "Места отряда сохранены.".into();
                self.page = Page::Home;
            }
            (Page::Gear(g), Request::Exchange(cmd)) => {
                let mut next = self.campaign.clone();
                g.apply(&mut next.party, prefix, &cmd)?;
                if next.party.snapshot().version != self.campaign.party.snapshot().version {
                    self.persist(next)?;
                    self.note = "Передача подтверждена. Снаряжение обновлено.".into();
                }
            }
            (Page::Battle(battle), Request::Turn(true)) => {
                if let Some(result) = battle.advance()? {
                    let mut next = self.campaign.clone();
                    let win = result.outcome == guild_systems::party_encounter::Outcome::Victory;
                    let update = next
                        .party
                        .finish(result.ticket, win)
                        .map_err(|_| "Не удалось подтвердить исход.".to_owned())
                        .and_then(|_| self.persist(next));
                    if let Err(reason) = update {
                        self.reopen()?;
                        self.note = reason;
                    } else {
                        self.note = if win {
                            "Участникам выдан опыт. Расстановка сохранена."
                        } else {
                            "Встреча окончена. Можно изменить расстановку."
                        }
                        .into();
                    }
                }
            }
            (Page::Home, Request::Back(_)) => return Err(DENIED.into()),
            (page, Request::Back(true)) => {
                if let Page::Battle(battle) = page
                    && let Some(ticket) = battle.active_ticket()
                {
                    self.campaign.party.leave(ticket).map_err(|_| DENIED)?;
                    self.note = "Встреча прервана. Состав и снаряжение сохранены.".into();
                }
                self.page = Page::Home;
            }
            _ => return Err(DENIED.into()),
        }
        Ok(())
    }
}
