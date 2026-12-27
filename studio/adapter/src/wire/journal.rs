//! Один владелец на все строки. State::validate сверяет его до записи и после чтения.
//! Сопоставление кодов с текущим каталогом остаётся в book::restore.
use super::{INVALID, number};
use guild_systems::bestiary::{Code, Confirmed, Evidence, Observation, Record, Snapshot};
use serde::{Deserialize, Deserializer, Serialize};
use std::{collections::BTreeSet, num::NonZeroU64};

#[derive(Serialize, Deserialize)]
pub(super) struct Journal(String, Vec<Row>);

#[derive(Serialize, Deserialize)]
struct Row(
    Code,
    Option<Code>,
    Vec<Fact>,
    Vec<Code>,
    Option<(Code, NonZeroU64)>,
);

#[derive(Serialize, Deserialize)]
struct Fact(#[serde(with = "Kind")] Observation);

#[derive(Serialize, Deserialize)]
#[serde(remote = "Observation")]
enum Kind {
    #[serde(rename = "n")]
    Note(Code),
    #[serde(rename = "m")]
    Move(Code),
    #[serde(rename = "s")]
    Synergy(Code),
}

// Отсутствие поля сохраняет прежнюю сумму. Явный null не должен исчезать при её проверке.
pub(super) fn present<'de, D: Deserializer<'de>>(d: D) -> Result<Option<Journal>, D::Error> {
    Journal::deserialize(d).map(Some)
}

fn validate(rows: &[Confirmed]) -> Result<(), &'static str> {
    let mut entries = BTreeSet::new();
    for row in rows {
        if !entries.insert(row.entry) || row.evidence == Evidence::default() {
            return Err(INVALID);
        }
    }
    Ok(())
}

impl Journal {
    pub(super) fn capture(snapshot: &Snapshot) -> Result<Self, &'static str> {
        validate(&snapshot.rows)?;
        let rows = snapshot
            .rows
            .iter()
            .map(|row| {
                let evidence = &row.evidence;
                Row(
                    row.entry,
                    evidence.body,
                    evidence.observations.iter().copied().map(Fact).collect(),
                    evidence.sources.iter().copied().collect(),
                    evidence.record.map(|r| (r.id, r.ticks)),
                )
            })
            .collect();
        Ok(Self(snapshot.campaign.to_string(), rows))
    }

    pub(super) fn restore(self) -> Result<Snapshot, &'static str> {
        let campaign = number(&self.0)?;
        let mut rows = Vec::with_capacity(self.1.len());
        for Row(entry, body, facts, sources, record) in self.1 {
            let mut evidence = Evidence {
                body,
                record: record.map(|(id, ticks)| Record { id, ticks }),
                ..Evidence::default()
            };
            for Fact(fact) in facts {
                if !evidence.observations.insert(fact) {
                    return Err(INVALID);
                }
            }
            for source in sources {
                if !evidence.sources.insert(source) {
                    return Err(INVALID);
                }
            }
            rows.push(Confirmed {
                campaign,
                entry,
                evidence,
            });
        }
        validate(&rows)?;
        Ok(Snapshot { campaign, rows })
    }
}
