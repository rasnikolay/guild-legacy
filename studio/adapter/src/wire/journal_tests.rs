use super::*;
use crate::book;
use guild_systems::bestiary::{
    Code, Confirmed, Evidence, Observation, Record, Snapshot as JournalSnapshot,
};
use serde_json::{Value, json};
use std::num::NonZeroU64;

fn start() -> State {
    State::new(NonZeroU128::MAX, "test", "A", "B").unwrap()
}

fn sample() -> State {
    let mut state = start();
    let campaign = state.campaign;
    state.journal = Some(JournalSnapshot {
        campaign,
        rows: vec![Confirmed {
            campaign,
            entry: Code::MIN,
            evidence: Evidence {
                body: Some(Code::MAX),
                observations: [
                    Observation::Note(Code::MIN),
                    Observation::Move(Code::MIN),
                    Observation::Synergy(Code::MAX),
                ]
                .into(),
                sources: [Code::MIN, Code::MAX].into(),
                record: Some(Record {
                    id: Code::MIN,
                    ticks: NonZeroU64::MAX,
                }),
            },
        }],
    });
    state
}

#[test]
fn формат_должен_сохранить_все_виды_наблюдений_и_рекорд_выше_i64() {
    let state = sample();
    let restored = decode(&encode(&state).unwrap()).unwrap();
    assert_eq!(restored.journal, state.journal);
}

#[test]
fn перенос_v3_должен_оставить_журнал_отсутствующим() {
    let campaign = guild_core::Campaign::new(NonZeroU128::MIN, "test", "A").unwrap();
    let state = migrate(&Snapshot::first(campaign)).unwrap();
    assert_eq!(state.journal, None);
}

#[test]
fn прежний_v4_должен_сохранить_каноническое_тело_без_журнала() {
    let original = concat!(
        r#"{"id":"1","story":"test","guild":"A","founder":"B","revision":1,"#,
        r#""funds":[0,0,0],"growth":[0,null],"counter":"1","gear":[[1,3]],"#,
        r#""storage":[],"route":[null,null]}"#
    );
    let body: Body = serde_json::from_str(original).unwrap();
    assert_eq!(serde_json::to_string(&body).unwrap(), original);
    let checksum = body.checksum().unwrap();
    let old = Envelope {
        kind: KIND.into(),
        format: 4,
        body,
        checksum,
    };
    let state = decode(&serde_json::to_vec(&old).unwrap()).unwrap();
    assert_eq!(state.journal, None);
    assert_eq!(decode(&encode(&state).unwrap()).unwrap(), state);
}

#[test]
fn журнал_должен_пережить_смену_последнего_итога() {
    let mut state = start();
    state.last = Some(Outcome {
        attempt: 1,
        encounter: guild_systems::campaign::ENCOUNTERS,
        steps: 120,
        reward: None,
        salvaged: false,
    });
    state.trails.loss = CURRENT.latest(0, 0);
    let mut first = book::restore(&state, None);
    assert!(book::observe(&state, &mut first));
    state.journal = Some(first.snapshot());
    let mut loaded = decode(&encode(&state).unwrap()).unwrap();
    loaded.last = Some(Outcome {
        attempt: 2,
        encounter: 1,
        steps: 40,
        reward: None,
        salvaged: false,
    });
    let saved = loaded.journal.take();
    let mut next = book::restore(&loaded, saved);
    book::observe(&loaded, &mut next);
    loaded.journal = Some(next.snapshot());
    let restored = decode(&encode(&loaded).unwrap()).unwrap();
    assert_eq!(restored.journal, state.journal);
}

#[test]
fn запись_не_должна_присваивать_чужую_строку() {
    let mut state = sample();
    state.journal.as_mut().unwrap().rows[0].campaign = NonZeroU128::MIN;
    assert!(encode(&state).is_err());
}

#[test]
fn запись_не_должна_дублировать_строку() {
    let mut state = sample();
    let rows = &mut state.journal.as_mut().unwrap().rows;
    rows.push(rows[0].clone());
    assert!(encode(&state).is_err());
}

// Проверяем структуру независимо от защиты контрольной суммой.
fn modified(change: impl FnOnce(&mut Value)) -> Result<State, String> {
    let mut body = Body::capture(&sample()).unwrap();
    let mut journal = serde_json::to_value(body.journal).unwrap();
    change(&mut journal);
    body.journal = Some(serde_json::from_value(journal).unwrap());
    body.restore()
}

#[test]
fn чтение_не_должно_присваивать_чужой_журнал() {
    assert!(modified(|j| j[0] = json!("1")).is_err());
}

#[test]
fn чтение_не_должно_объединять_противоречивые_строки() {
    assert!(
        modified(|j| {
            let mut other = j[1][0].clone();
            other[1] = json!(1);
            j[1].as_array_mut().unwrap().push(other);
        })
        .is_err()
    );
}

#[test]
fn чтение_не_должно_принимать_повтор_наблюдения() {
    assert!(
        modified(|j| {
            let facts = j[1][0][2].as_array_mut().unwrap();
            facts.push(facts[0].clone());
        })
        .is_err()
    );
}

#[test]
fn чтение_не_должно_принимать_повтор_источника() {
    assert!(modified(|j| j[1][0][3] = json!([1, 1])).is_err());
}

#[test]
fn чтение_не_должно_считать_null_отсутствующим_полем() {
    let mut body = serde_json::to_value(Body::capture(&start()).unwrap()).unwrap();
    body["journal"] = Value::Null;
    assert!(serde_json::from_value::<Body>(body).is_err());
}

#[test]
fn чтение_не_должно_принимать_строку_без_сведений() {
    assert!(modified(|j| j[1][0] = json!([1, null, [], [], null])).is_err());
}

#[test]
fn чтение_не_должно_принимать_нулевой_код() {
    assert!(serde_json::from_value::<Journal>(json!(["1", [[1, null, [], [0], null]]])).is_err());
}

#[test]
fn сумма_должна_учитывать_журнал() {
    let mut data: Envelope = serde_json::from_slice(&encode(&sample()).unwrap()).unwrap();
    data.body.journal = None;
    assert!(decode(&serde_json::to_vec(&data).unwrap()).is_err());
}

#[test]
fn запись_не_должна_обрезать_журнал_сверх_лимита() {
    let mut state = sample();
    let evidence = &mut state.journal.as_mut().unwrap().rows[0].evidence;
    // Девять цифр и разделитель на каждый код.
    evidence.sources = (100_000_000..)
        .take(MAX_BYTES / 10 + 1)
        .map(|code| Code::new(code).unwrap())
        .collect();
    assert_eq!(encode(&state).unwrap_err(), TOO_LARGE);
}
