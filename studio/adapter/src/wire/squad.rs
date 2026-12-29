//! Автономный формат стенда отряда. Версия 5 никогда не записывается поверх v4.
//! Участники получают опыт в контрольном бою отдельно от последнего итога R02.
//! Храним вещи один раз. Экраны могут передавать только команды, не баланс или исход.
use super::{
    Amount, FOUNDER, INVALID, Issue, Journal, MAX_BYTES, Outcome, ResultRecord, Sha256, State,
    TOO_LARGE, Treasury, crew::Crew,
};
use guild_systems::{
    bestiary::Snapshot as Observations, inventory::Inventory, party_state::PartyState,
    roster::PARTY_LIMIT,
};
use serde::{Deserialize, Serialize};
use sha2::Digest;

const KIND: &str = "guild-party-lab";
const FORMAT: u32 = 5;
const WRONG: &str = "Данные отряда не соответствуют кампании.";
const NO_SPACE: &str = "В копии нет места для записи итога.";

mod continuation;
use super::{SavedRun, SavedTempo, SavedTrails, Trails, present_run};
use super::{grants, outfits, room, skills, sorting};

#[derive(Clone, Debug, Eq, PartialEq)]
pub struct Campaign {
    pub party: PartyState,
    story: String,
    guild: String,
    treasury: Treasury,
    last: Option<Outcome>,
    journal: Option<Observations>,
    trails: Trails,
    loadouts: Vec<guild_systems::loadouts::Loadouts>,
    skills: guild_systems::skills::Book,
    sort_rules: guild_systems::sorting::Rules,
    sort_history: guild_systems::sorting::History,
}

#[derive(Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
struct Envelope {
    kind: String,
    format: u32,
    body: Contents,
    checksum: String,
}

#[derive(Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
struct Contents {
    crew: Crew,
    story: String,
    guild: String,
    funds: (u64, u64, u64),
    last: Option<ResultRecord>,
    journal: Option<Journal>,
    #[serde(default, skip_serializing_if = "SavedTrails::empty")]
    trails: SavedTrails,
    #[serde(default, skip_serializing_if = "SavedTempo::empty")]
    tempo: SavedTempo,
    #[serde(
        default,
        skip_serializing_if = "Option::is_none",
        deserialize_with = "present_run"
    )]
    run_tempo: Option<SavedRun>,
    #[serde(
        default,
        skip_serializing_if = "Vec::is_empty",
        deserialize_with = "outfits::present"
    )]
    loadouts: Vec<outfits::SavedOwner>,
    #[serde(
        default,
        skip_serializing_if = "Option::is_none",
        deserialize_with = "grants::present"
    )]
    grants: Option<grants::SavedHistory>,
    #[serde(
        default,
        skip_serializing_if = "Option::is_none",
        deserialize_with = "sorting::present"
    )]
    sorting: Option<sorting::SavedSort>,
    #[serde(
        default,
        skip_serializing_if = "Option::is_none",
        deserialize_with = "skills::present"
    )]
    skills: Option<skills::SavedBook>,
    #[serde(
        default,
        skip_serializing_if = "Option::is_none",
        deserialize_with = "room::present"
    )]
    room: Option<room::SavedRoom>,
    #[serde(
        default,
        skip_serializing_if = "Option::is_none",
        deserialize_with = "room::battle"
    )]
    battle: Option<room::SavedBattle>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    schools: Option<skills::SavedSchools>,
}

impl Contents {
    fn digest(&self) -> Result<String, String> {
        let bytes = serde_json::to_vec(self).map_err(|_| INVALID)?;
        Ok(format!("{:x}", Sha256::digest(bytes)))
    }
}

impl Campaign {
    pub fn migrate(source: &State, generation: u64) -> Result<Self, String> {
        // Отдельный формат v5 не должен обрезать расширенный набор до четырёх мест.
        if generation < 2
            || source.trails.company != Default::default()
            || outfits::extended(source)
            || super::extended_skills(source)
            || !source.circle.is_empty()
        {
            return Err(WRONG.into());
        }
        let party = PartyState::migrate(source, generation).map_err(|_| WRONG)?;
        Ok(Self {
            party,
            story: source.story.clone(),
            guild: source.guild.clone(),
            treasury: source.treasury,
            last: source.last,
            journal: source.journal.clone(),
            trails: source.trails.clone(),
            loadouts: source.loadouts.clone(),
            skills: source.skills.clone(),
            sort_rules: source.sort_rules,
            sort_history: source.sort_history.clone(),
        })
    }

    pub fn treasury(&self) -> Treasury {
        self.treasury
    }

    pub fn last(&self) -> Option<Outcome> {
        self.last
    }

    pub fn guild(&self) -> &str {
        &self.guild
    }

    /// Общее имущество временно сворачивается до одного владельца, чтобы
    /// использовать проверку истории v4 без второй копии её правил. Эта
    /// проекция не записывается и никогда не отправляется обратно в Studio.
    fn projection(&self) -> Result<State, String> {
        let saved = self.party.snapshot();
        if saved.roster.heroes().len() > PARTY_LIMIT || saved.inventory.extended() {
            return Err(WRONG.into());
        }
        let closed = self.last.map_or(0, |row| row.attempt);
        let last_attempt = saved.assignments.last_attempt;
        if last_attempt < closed
            || (saved.assignments.active.is_some() && last_attempt == closed)
            || (saved.continuation.is_some() && saved.roster.heroes().len() != 1)
        {
            return Err(WRONG.into());
        }
        let founder = saved.roster.hero(FOUNDER).map_err(|_| WRONG)?;
        let worn = saved.inventory.equipped(FOUNDER).ok_or(WRONG)?.clone();
        let mut storage = saved.inventory.storage().to_vec();
        for (hero, gear) in saved.inventory.heroes() {
            if hero != FOUNDER {
                storage.extend(gear.items().copied());
            }
        }
        let inventory =
            Inventory::restore(saved.inventory.last_item_id(), [(FOUNDER, worn)], storage)
                .map_err(|_| WRONG)?;
        let copy = State {
            campaign: saved.campaign,
            story: self.story.clone(),
            guild: self.guild.clone(),
            founder: founder.name.clone(),
            revision: saved.version.revision,
            treasury: self.treasury,
            progress: founder.progress,
            inventory,
            active: saved.continuation,
            last: self.last,
            journal: self.journal.clone(),
            trails: self.trails.clone(),
            loadouts: self.loadouts.clone(),
            skills: self.skills.clone(),
            circle: Default::default(),
            sort_rules: self.sort_rules,
            sort_history: self.sort_history.clone(),
        };
        if super::extended_skills(&copy) {
            return Err(WRONG.into());
        }
        copy.validate()?;
        Ok(copy)
    }

    /// Пока не закончена старая вылазка, её точка и бой принадлежат R02.
    /// Домашняя инициализация нового отряда не завершает попытку за игрока.
    pub fn old_route(&self) -> Result<State, String> {
        let data = self.party.snapshot();
        if data.continuation.is_none() || data.roster.heroes().len() != 1 {
            return Err("Нет одиночной вылазки для продолжения.".into());
        }
        self.projection()
    }

    pub fn encode(&self) -> Result<Vec<u8>, String> {
        self.projection()?;
        let amount = self.treasury.balance();
        let body = Contents {
            crew: Crew::capture(&self.party)?,
            story: self.story.clone(),
            guild: self.guild.clone(),
            funds: (amount.gold, amount.metal, self.treasury.wins()),
            last: self.last.map(|r| {
                ResultRecord(
                    r.attempt,
                    r.encounter,
                    r.steps,
                    r.reward.map(Issue::from),
                    r.salvaged,
                )
            }),
            journal: self.journal.as_ref().map(Journal::capture).transpose()?,
            trails: SavedTrails::capture(&self.trails),
            tempo: SavedTempo::capture(self.trails.defaults),
            run_tempo: self.trails.playback.map(SavedRun::from),
            loadouts: outfits::capture(&self.loadouts),
            grants: Some(grants::SavedHistory::capture(&self.trails.history)),
            sorting: sorting::capture(self.sort_rules, &self.sort_history)?,
            schools: skills::capture_schools(&self.skills),
            skills: skills::capture(&self.skills, &self.loadouts),
            room: room::capture(&self.trails),
            battle: self.trails.last_battle.map(Into::into),
        };
        let envelope = Envelope {
            kind: KIND.into(),
            format: FORMAT,
            checksum: body.digest()?,
            body,
        };
        let bytes = serde_json::to_vec(&envelope).map_err(|_| INVALID)?;
        self.check_size(bytes.len())?;
        Ok(bytes)
    }

    fn check_size(&self, len: usize) -> Result<(), String> {
        if len > MAX_BYTES {
            return Err(TOO_LARGE.into());
        }
        let snapshot = self.party.snapshot();
        // У незаконченной старой вылазки может впервые появиться запись
        // в справочнике. У обычного отряда в конце меняются опыт и ревизия.
        let margin = if snapshot.continuation.is_some() {
            2048
        } else if snapshot.assignments.active.is_some() {
            128
        } else {
            0
        };
        if len > MAX_BYTES - margin {
            return Err(NO_SPACE.into());
        }
        Ok(())
    }

    pub fn decode(bytes: &[u8], generation: u64) -> Result<Self, String> {
        if bytes.len() > MAX_BYTES {
            return Err(TOO_LARGE.into());
        }
        let envelope: Envelope = serde_json::from_slice(bytes).map_err(|_| INVALID)?;
        if envelope.kind != KIND || envelope.format != FORMAT {
            return Err("Нужна отдельная копия отряда.".into());
        }
        if envelope.body.digest()? != envelope.checksum {
            return Err("Контрольная сумма копии отряда не совпадает.".into());
        }
        if envelope
            .body
            .skills
            .as_ref()
            .is_some_and(skills::SavedBook::has_extension)
        {
            return Err(WRONG.into());
        }
        let Contents {
            crew,
            story,
            guild,
            funds: (gold, metal, wins),
            last,
            journal,
            trails,
            tempo,
            run_tempo,
            loadouts,
            grants,
            sorting,
            skills,
            schools,
            room,
            battle,
        } = envelope.body;
        outfits::check_width(&loadouts, false)?;
        let party = crew.restore(generation)?;
        let mut restored = Self {
            loadouts: outfits::restore(loadouts, &party.snapshot().inventory)?,
            skills: Default::default(),
            sort_rules: Default::default(),
            sort_history: Default::default(),
            party,
            story,
            guild,
            treasury: Treasury::from_validated(Amount { gold, metal }, wins),
            last: match last {
                Some(ResultRecord(attempt, encounter, steps, reward, salvaged)) => Some(Outcome {
                    attempt,
                    encounter,
                    steps,
                    reward: reward.map(Issue::reward).transpose()?,
                    salvaged,
                }),
                None => None,
            },
            journal: journal.map(Journal::restore).transpose()?,
            trails: trails.with_tempo(tempo, run_tempo)?,
        };
        restored.trails.last_battle = battle.map(Into::into);
        room::restore(room, &mut restored.trails)?;
        let snapshot = restored.party.snapshot();
        restored.skills = skills::restore(skills, &mut restored.loadouts, &snapshot.inventory)?;
        skills::restore_schools(&mut restored.skills, schools)?;
        (restored.sort_rules, restored.sort_history) = sorting::restore(
            sorting,
            &snapshot.inventory,
            restored.last,
            snapshot.continuation.map(|point| point.attempt),
        )?;
        restored.trails.history = trails.history(
            grants,
            wins,
            &mut restored.trails,
            restored.last,
            snapshot.continuation.is_some(),
        )?;
        restored.projection()?;
        restored.check_size(bytes.len())?;
        Ok(restored)
    }
}

#[cfg(test)]
mod tests;
