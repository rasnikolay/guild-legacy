//! Те же поля у наблюдаемого боя, сохранённой личной строки и повторного просмотра.
use guild_systems::room::{Fatal, Impact, ThreatReport};
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};

#[derive(Serialize, Deserialize)]
#[serde(remote = "Impact", deny_unknown_fields)]
struct Row {
    contacts: u32,
    hp_loss: u32,
    blocked: u32,
    interrupted: u32,
}

#[derive(Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
struct Hit {
    actor_id: u32,
    action_id: u64,
    tick: u64,
    threat: String,
    phase: String,
}

#[derive(Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct SavedThreat {
    #[serde(with = "Row")]
    pressure: Impact,
    #[serde(with = "Row")]
    flank: Impact,
    #[serde(with = "Row")]
    heavy: Impact,
    fatal: Option<Hit>,
}

impl From<&ThreatReport> for SavedThreat {
    fn from(t: &ThreatReport) -> Self {
        Self {
            pressure: t.pressure,
            flank: t.flank,
            heavy: t.heavy,
            fatal: t.fatal.as_ref().map(|h| Hit {
                actor_id: h.actor_id,
                action_id: h.action_id,
                tick: h.tick,
                threat: h.threat.clone(),
                phase: h.phase.clone(),
            }),
        }
    }
}
impl From<SavedThreat> for ThreatReport {
    fn from(t: SavedThreat) -> Self {
        Self {
            pressure: t.pressure,
            flank: t.flank,
            heavy: t.heavy,
            fatal: t.fatal.map(|h| Fatal {
                actor_id: h.actor_id,
                action_id: h.action_id,
                tick: h.tick,
                threat: h.threat,
                phase: h.phase,
            }),
        }
    }
}

#[cfg(test)]
pub(crate) fn read(view: &Value) -> Result<Vec<ThreatReport>, String> {
    let rows = view["heroes"].as_array().ok_or(super::INVALID)?;
    rows.iter()
        .map(|row| {
            serde_json::from_value::<SavedThreat>(row["threat_report"].clone())
                .map(Into::into)
                .map_err(|_| super::INVALID.to_owned())
        })
        .collect()
}
pub(crate) fn view(report: &ThreatReport) -> Value {
    json!(SavedThreat::from(report))
}
