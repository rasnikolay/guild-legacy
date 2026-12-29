//! Автономный снимок R04 в памяти. Владелец передаёт контекст из своей точки
//! продолжения, сохраняет результат encode до показа и заменяет его результатом
//! choose до перехода дальше. Для каждого нового показа нужен свежий prefix
//! с сеансом и ревизией. Сверка ревизии при замене остаётся у владельца.

use crate::path_choices;
use guild_systems::journey::{Choice, Effect, Fork, Journey, Offer, Route, Snapshot, Stop};
use serde::{Deserialize, Serialize};
use serde_json::Value;
use std::num::{NonZeroU32, NonZeroU64, NonZeroU128};

const FORMAT: &str = "guild-route-v1";
const INVALID: &str = "Некорректный снимок маршрута";
const MISMATCH: &str = "Снимок не соответствует текущей вылазке";
// Три остановки даже с максимальными идентификаторами занимают меньше 1 КиБ.
const MAX_BYTES: usize = 1024;
const MAX_PREFIX_BYTES: usize = 128;

/// Ожидаемые данные из родительского состояния, независимо от содержимого снимка.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct Owner {
    pub campaign: NonZeroU128,
    pub attempt: NonZeroU64,
    pub route: Route,
}

impl Owner {
    fn route_name(self) -> &'static str {
        match self.route {
            Route::Direct => "direct",
            Route::Branching => "branching",
        }
    }

    fn prefix(self, prefix: &str) -> Result<String, String> {
        if prefix.len() > MAX_PREFIX_BYTES || prefix.trim().is_empty() {
            return Err("Некорректный ключ показа".into());
        }
        Ok(format!("{}:{prefix}", self.campaign))
    }
}

#[derive(Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
struct Record {
    format: String,
    // Десятичные строки сохраняют точность и при чтении JSON вне Rust.
    campaign: String,
    attempt: String,
    route: String,
    stops: Vec<SavedStop>,
    finished: bool,
}

// Вторая позиция обязательна. null означает показ без ответа. Вид ответа
// однозначно следует из предложения, повторно хранить параметры не нужно.
#[derive(Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
enum SavedStop {
    First([NonZeroU32; 2], Option<NonZeroU32>),
    Second([NonZeroU32; 2], Option<NonZeroU32>),
    Effects([(NonZeroU32, i32); 3], Option<NonZeroU32>),
}

impl From<&Stop> for SavedStop {
    fn from(stop: &Stop) -> Self {
        let answer = stop.choice.map(|choice| match choice {
            Choice::Path(_, id) | Choice::Effect(id) => id,
        });
        match stop.offer {
            Offer::Paths(Fork::First, ids) => Self::First(ids, answer),
            Offer::Paths(Fork::Second, ids) => Self::Second(ids, answer),
            Offer::Effects(options) => Self::Effects(options.map(|e| (e.id, e.magnitude)), answer),
        }
    }
}

impl From<SavedStop> for Stop {
    fn from(saved: SavedStop) -> Self {
        let paths = |fork, ids, answer: Option<NonZeroU32>| Stop {
            offer: Offer::Paths(fork, ids),
            choice: answer.map(|id| Choice::Path(fork, id)),
        };
        match saved {
            SavedStop::First(ids, answer) => paths(Fork::First, ids, answer),
            SavedStop::Second(ids, answer) => paths(Fork::Second, ids, answer),
            SavedStop::Effects(options, answer) => Stop {
                offer: Offer::Effects(options.map(|(id, magnitude)| Effect { id, magnitude })),
                choice: answer.map(Choice::Effect),
            },
        }
    }
}

pub fn encode(owner: Owner, journey: &Journey) -> Result<Vec<u8>, String> {
    let state = journey.snapshot();
    if state.attempt != owner.attempt || state.route != owner.route {
        return Err(MISMATCH.into());
    }
    let record = Record {
        format: FORMAT.into(),
        campaign: owner.campaign.to_string(),
        attempt: state.attempt.to_string(),
        route: owner.route_name().into(),
        stops: state.stops.iter().map(SavedStop::from).collect(),
        finished: state.finished,
    };
    let bytes = serde_json::to_vec(&record).map_err(|_| INVALID)?;
    if bytes.len() > MAX_BYTES {
        return Err(INVALID.into());
    }
    Ok(bytes)
}

pub fn decode(owner: Owner, bytes: &[u8]) -> Result<Journey, String> {
    // Serde также принимает позиционный массив вместо структуры.
    if bytes.len() > MAX_BYTES || bytes.trim_ascii_start().first() != Some(&b'{') {
        return Err(INVALID.into());
    }
    let record: Record = serde_json::from_slice(bytes).map_err(|_| INVALID)?;
    if record.format != FORMAT {
        return Err(INVALID.into());
    }
    if record.campaign != owner.campaign.to_string()
        || record.attempt != owner.attempt.to_string()
        || record.route != owner.route_name()
    {
        return Err(MISMATCH.into());
    }
    let state = Snapshot {
        attempt: owner.attempt,
        route: owner.route,
        stops: record.stops.into_iter().map(Stop::from).collect(),
        finished: record.finished,
    };
    Journey::restore(owner.attempt, state).map_err(|_| INVALID.into())
}

pub fn view(owner: Owner, bytes: &[u8], prefix: &str) -> Result<Value, String> {
    path_choices::view(&decode(owner, bytes)?, &owner.prefix(prefix)?)
}

/// Исходные байты остаются у вызывающей стороны при любом отказе.
pub fn choose(owner: Owner, bytes: &[u8], prefix: &str, token: &str) -> Result<Vec<u8>, String> {
    let mut journey = decode(owner, bytes)?;
    path_choices::choose(&mut journey, &owner.prefix(prefix)?, token)?;
    encode(owner, &journey)
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    const OWNER: Owner = Owner {
        campaign: NonZeroU128::MAX,
        attempt: NonZeroU64::MAX,
        route: Route::Branching,
    };
    const DIRECT: Owner = Owner {
        route: Route::Direct,
        ..OWNER
    };
    const OTHER: Owner = Owner {
        campaign: NonZeroU128::MIN,
        ..OWNER
    };

    fn id(value: u32) -> NonZeroU32 {
        NonZeroU32::new(value).unwrap()
    }

    fn paths(fork: Fork) -> Offer {
        Offer::Paths(fork, [id(u32::MAX), id(1)])
    }

    fn effects() -> [Effect; 3] {
        [(3, i32::MAX), (u32::MAX, i32::MIN), (1, 0)].map(|(n, magnitude)| Effect {
            id: id(n),
            magnitude,
        })
    }

    fn start(owner: Owner) -> Vec<u8> {
        encode(owner, &Journey::start(owner.attempt, owner.route)).unwrap()
    }

    fn open(bytes: &[u8], offer: Offer) -> Vec<u8> {
        let mut journey = decode(OWNER, bytes).unwrap();
        journey.open(OWNER.attempt, offer).unwrap();
        encode(OWNER, &journey).unwrap()
    }

    fn first() -> Vec<u8> {
        open(&start(OWNER), paths(Fork::First))
    }

    fn token(bytes: &[u8], prefix: &str, index: usize) -> String {
        view(OWNER, bytes, prefix).unwrap()["options"][index]["token"]
            .as_str()
            .unwrap()
            .to_owned()
    }

    fn answer(bytes: &[u8], prefix: &str, index: usize) -> Vec<u8> {
        choose(OWNER, bytes, prefix, &token(bytes, prefix, index)).unwrap()
    }

    fn completed() -> Vec<u8> {
        let bytes = answer(&first(), "1:1", 0);
        let bytes = open(&bytes, Offer::Effects(effects()));
        let bytes = answer(&bytes, "2:2", 1);
        let bytes = open(&bytes, paths(Fork::Second));
        answer(&bytes, "3:3", 1)
    }

    fn changed(bytes: &[u8], edit: impl FnOnce(&mut Value)) -> Vec<u8> {
        let mut value: Value = serde_json::from_slice(bytes).unwrap();
        edit(&mut value);
        serde_json::to_vec(&value).unwrap()
    }

    #[test]
    fn маршрут_должен_восстановить_обе_развилки_и_действующий_эффект() {
        let journey = decode(OWNER, &completed()).unwrap();
        assert_eq!(journey.path(Fork::First), Some(id(u32::MAX)));
        assert_eq!(journey.effect(), Some(effects()[1]));
        assert_eq!(journey.path(Fork::Second), Some(id(1)));
        assert_eq!(journey.pending(), None);
    }

    #[test]
    fn маршрут_должен_сохранить_порядок_и_параметры_предложений_до_ответа() {
        let mut journey = Journey::start(OWNER.attempt, OWNER.route);
        journey.open(OWNER.attempt, paths(Fork::First)).unwrap();
        journey
            .choose(OWNER.attempt, Choice::Path(Fork::First, id(1)))
            .unwrap();
        journey
            .open(OWNER.attempt, Offer::Effects(effects()))
            .unwrap();
        let bytes = encode(OWNER, &journey).unwrap();
        assert_eq!(decode(OWNER, &bytes).unwrap(), journey);
        assert_eq!(
            view(OWNER, &bytes, "2:2").unwrap(),
            path_choices::view(&journey, &OWNER.prefix("2:2").unwrap()).unwrap()
        );
    }

    #[test]
    fn маршрут_должен_сохранить_после_выхода_только_принятые_пути() {
        let mut journey = decode(OWNER, &completed()).unwrap();
        journey.finish(OWNER.attempt).unwrap();
        let saved = encode(OWNER, &journey).unwrap();
        let restored = decode(OWNER, &saved).unwrap();
        assert!(restored.snapshot().finished);
        assert_eq!(restored.effect(), None);
        assert_eq!(restored, journey);
    }

    #[test]
    fn маршрут_не_должен_принимать_повтор_ответа_после_загрузки() {
        let bytes = first();
        let token = token(&bytes, "1:1", 0);
        let next = choose(OWNER, &bytes, "1:1", &token).unwrap();
        assert!(choose(OWNER, &next, "1:1", &token).is_err());
    }

    #[test]
    fn маршрут_не_должен_принимать_ключ_прошлого_показа() {
        let bytes = first();
        assert!(choose(OWNER, &bytes, "2:1", &token(&bytes, "1:1", 0)).is_err());
    }

    #[test]
    fn маршрут_не_должен_загружать_снимок_другого_владельца() {
        assert!(decode(OTHER, &first()).is_err());
    }

    #[test]
    fn маршрут_не_должен_принимать_ответ_другого_владельца_при_совпадении_показа() {
        let original = first();
        let other = encode(OTHER, &decode(OWNER, &original).unwrap()).unwrap();
        assert!(choose(OTHER, &other, "1:1", &token(&original, "1:1", 0)).is_err());
    }

    #[test]
    fn маршрут_должен_различать_соседние_попытки_у_границы_u64() {
        let bytes = first();
        let previous = Owner {
            attempt: NonZeroU64::new(u64::MAX - 1).unwrap(),
            ..OWNER
        };
        assert_eq!(
            decode(OWNER, &bytes).unwrap().snapshot().attempt,
            OWNER.attempt
        );
        assert!(decode(previous, &bytes).is_err());
    }

    #[test]
    fn маршрут_не_должен_загружать_переставленные_развилки() {
        let bytes = changed(&completed(), |v| {
            v["stops"].as_array_mut().unwrap().swap(0, 2)
        });
        assert!(decode(OWNER, &bytes).is_err());
    }

    #[test]
    fn прямой_маршрут_не_должен_получать_предложений_при_загрузке() {
        assert_eq!(view(DIRECT, &start(DIRECT), "1:1").unwrap(), json!({}));
    }

    #[test]
    fn прямой_маршрут_не_должен_принимать_вставленное_предложение() {
        let bytes = changed(&first(), |v| v["route"] = json!("direct"));
        assert!(decode(DIRECT, &bytes).is_err());
    }

    #[test]
    fn прямой_маршрут_не_должен_принимать_подмену_типа_пути() {
        assert!(decode(DIRECT, &first()).is_err());
    }

    #[test]
    fn снимок_не_должен_принимать_неизвестную_версию() {
        let bytes = changed(&first(), |v| v["format"] = json!("guild-route-v2"));
        assert!(decode(OWNER, &bytes).is_err());
    }

    #[test]
    fn снимок_не_должен_принимать_неизвестное_поле() {
        let bytes = changed(&first(), |v| v["extra"] = json!(false));
        assert!(decode(OWNER, &bytes).is_err());
    }

    #[test]
    fn снимок_не_должен_принимать_неизвестный_вид_предложения() {
        let bytes = changed(&first(), |v| {
            v["stops"][0] = json!({"other": [[1, 2], null]})
        });
        assert!(decode(OWNER, &bytes).is_err());
    }

    #[test]
    fn снимок_не_должен_принимать_дробное_число_вместо_идентификатора() {
        let bytes = changed(&first(), |v| v["stops"][0]["first"][0][0] = json!(1.5));
        assert!(decode(OWNER, &bytes).is_err());
    }

    #[test]
    fn снимок_не_должен_принимать_ответ_вне_предложения() {
        let bytes = changed(&first(), |v| v["stops"][0]["first"][1] = json!(2));
        assert!(decode(OWNER, &bytes).is_err());
    }

    #[test]
    fn снимок_не_должен_принимать_данные_сверх_лимита() {
        let mut bytes = first();
        bytes.resize(MAX_BYTES, b' ');
        assert!(decode(OWNER, &bytes).is_ok());
        bytes.push(b' ');
        assert!(decode(OWNER, &bytes).is_err());
    }
}
