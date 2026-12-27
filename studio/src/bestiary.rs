//! Кампания передаёт только подтверждённые факты и сохраняет их вместе со своим
//! прогрессом. Для повтора достаточно объединения множеств и лучшего времени
//! в шагах симуляции. Порядок событий и полные отчёты не храним.
//!
//! Заголовок называет предмет любого факта строки. Даже краткое описание требует
//! отдельного подтверждения. Код постоянен в пределах строки и вида сведений.
//! Редактура текста сохраняет код, изменение смысла или условий рекорда требует
//! нового кода. Интерфейс получает только результат `rows`.

use std::collections::{BTreeMap, BTreeSet};
use std::num::{NonZeroU32, NonZeroU64, NonZeroU128};

pub type Code = NonZeroU32;
pub type Catalog<'a> = BTreeMap<Code, Entry<'a>>;

pub struct Entry<'a> {
    pub title: &'a str,
    pub body: Option<(Code, &'a str)>,
    pub observations: BTreeMap<Observation, &'a str>,
    pub sources: BTreeMap<Code, &'a str>,
    pub record_id: Option<Code>,
}

impl<'a> Entry<'a> {
    fn body_for(&self, evidence: &Evidence) -> Option<&'a str> {
        let (id, text) = self.body?;
        (evidence.body == Some(id)).then_some(text)
    }

    fn record_for(&self, evidence: &Evidence) -> Option<Record> {
        evidence.record.filter(|r| Some(r.id) == self.record_id)
    }
}

#[derive(Clone, Copy, Debug, Eq, Ord, PartialEq, PartialOrd)]
pub enum Observation {
    Note(Code),
    Move(Code),
    Synergy(Code),
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct Record {
    pub id: Code,
    pub ticks: NonZeroU64,
}

/// Только увиденное в конкретной строке. Отсутствие результата не означает поражение.
#[derive(Clone, Debug, Default, Eq, PartialEq)]
pub struct Evidence {
    pub body: Option<Code>,
    pub observations: BTreeSet<Observation>,
    pub sources: BTreeSet<Code>,
    pub record: Option<Record>,
}

#[derive(Clone, Debug, Eq, PartialEq)]
pub struct Confirmed {
    pub campaign: NonZeroU128,
    pub entry: Code,
    pub evidence: Evidence,
}

#[derive(Clone, Debug, Eq, PartialEq)]
pub struct Snapshot {
    pub campaign: NonZeroU128,
    pub rows: Vec<Confirmed>,
}

#[derive(Debug, Eq, PartialEq)]
pub struct Row<'a> {
    pub title: &'a str,
    pub body: Option<&'a str>,
    pub observations: Vec<&'a str>,
    pub sources: Vec<&'a str>,
    pub best_ticks: Option<NonZeroU64>,
}

#[derive(Clone)]
pub struct Bestiary {
    campaign: NonZeroU128,
    known: BTreeMap<Code, Evidence>,
}

impl Bestiary {
    /// У прежнего профиля нет снимка. Победы и инвентарь не доказывают наблюдения.
    pub fn restore(campaign: NonZeroU128, saved: Option<Snapshot>, catalog: &Catalog<'_>) -> Self {
        let mut book = Self {
            campaign,
            known: BTreeMap::new(),
        };
        if let Some(snapshot) = saved.filter(|s| s.campaign == campaign) {
            for row in snapshot.rows {
                book.observe(row, catalog);
            }
        }
        book
    }

    pub fn snapshot(&self) -> Snapshot {
        Snapshot {
            campaign: self.campaign,
            rows: self
                .known
                .iter()
                .map(|(&entry, evidence)| Confirmed {
                    campaign: self.campaign,
                    entry,
                    evidence: evidence.clone(),
                })
                .collect(),
        }
    }

    /// Возвращает true только при изменении знаний. Неизвестные коды нельзя
    /// записать впрок, даже если в том же событии есть допустимые сведения.
    pub fn observe(&mut self, event: Confirmed, catalog: &Catalog<'_>) -> bool {
        if event.campaign != self.campaign {
            return false;
        }
        let Some(entry) = catalog.get(&event.entry) else {
            return false;
        };
        let mut seen = event.evidence;
        if entry.body_for(&seen).is_none() {
            seen.body = None;
        }
        seen.observations
            .retain(|id| entry.observations.contains_key(id));
        seen.sources.retain(|id| entry.sources.contains_key(id));
        seen.record = entry.record_for(&seen);
        if seen == Evidence::default() {
            return false;
        }

        let known = self.known.entry(event.entry).or_default();
        let mut changed = false;
        if seen.body.is_some() && seen.body != known.body {
            known.body = seen.body;
            changed = true;
        }
        for id in seen.observations {
            changed |= known.observations.insert(id);
        }
        for id in seen.sources {
            changed |= known.sources.insert(id);
        }
        if let Some(result) = seen.record
            && known
                .record
                .is_none_or(|old| old.id != result.id || result.ticks < old.ticks)
        {
            known.record = Some(result);
            changed = true;
        }
        changed
    }

    /// При каждой выдаче заново сверяем конкретные факты с текущей редакцией.
    pub fn rows<'a>(&self, campaign: NonZeroU128, catalog: &Catalog<'a>) -> Vec<Row<'a>> {
        if campaign != self.campaign {
            return Vec::new();
        }
        self.known
            .iter()
            .filter_map(|(id, evidence)| {
                let entry = catalog.get(id)?;
                let row = Row {
                    title: entry.title,
                    body: entry.body_for(evidence),
                    observations: evidence
                        .observations
                        .iter()
                        .filter_map(|k| entry.observations.get(k).copied())
                        .collect(),
                    sources: evidence
                        .sources
                        .iter()
                        .filter_map(|k| entry.sources.get(k).copied())
                        .collect(),
                    best_ticks: entry.record_for(evidence).map(|r| r.ticks),
                };
                (row.body.is_some()
                    || !row.observations.is_empty()
                    || !row.sources.is_empty()
                    || row.best_ticks.is_some())
                .then_some(row)
            })
            .collect()
    }
}

#[cfg(test)]
#[path = "bestiary/tests.rs"]
mod tests;
