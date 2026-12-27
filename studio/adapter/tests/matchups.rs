//! R02.2. Сравниваем снимки для экрана с боями из одной точки после двух побед.
//! У учебной пары другой запас здоровья, поэтому длина всей серии не сопоставима.
use guild_studio::{session::Session, store::Store};
use guild_systems::campaign::ENCOUNTERS;
use serde_json::{Value, json};
use tempfile::{TempDir, tempdir};

fn request(session: &mut Session, command: Value) -> Value {
    let reply = session.request(command);
    assert_eq!(reply["ok"], true, "{}", reply["error"]);
    reply
}

fn action(session: &mut Session, op: &str) -> Value {
    request(session, json!({"op": op}))
}

fn finish_room(session: &mut Session, fight: &Value) -> Value {
    assert_eq!(fight["page"], "fight");
    for _ in 0..1800 {
        if session.pulse(4).unwrap()["finished"] == true {
            return request(session, json!({"op":"finish", "key":fight["key"]}));
        }
    }
    panic!("Встреча не завершилась");
}

fn win(session: &mut Session) -> String {
    action(session, "home");
    let mut reply = action(session, "begin");
    for _ in 0..ENCOUNTERS {
        reply = finish_room(session, &reply);
    }
    assert_eq!(reply["page"], "receipt");
    assert_eq!(reply["view"]["won"], true);
    action(session, "gear")["view"]["focus_id"]
        .as_str()
        .unwrap()
        .to_owned()
}

fn from_stock(session: &mut Session, op: &str, id: &str) -> Value {
    // Каждый переход меняет ключи, в том числе возврат из тренировки.
    let gear = action(session, "gear");
    let item = gear["view"]["slots"][0]["items"]
        .as_array()
        .unwrap()
        .iter()
        .find(|item| item["id"] == id)
        .expect("Награда должна быть на складе");
    request(session, json!({"op":op, "key":item["key"]}))
}

fn equip(session: &mut Session, id: &str) {
    let gear = from_stock(session, "equip", id);
    assert_eq!(gear["view"]["slots"][0]["worn"]["id"], id);
}

fn pair() -> (TempDir, Session, String, String) {
    let dir = tempdir().unwrap();
    let mut session = Session::open(dir.path()).unwrap();
    let first = win(&mut session);
    let second = win(&mut session);
    equip(&mut session, &first);
    (dir, session, first, second)
}

fn control(session: &mut Session) -> Value {
    action(session, "home");
    let trial = action(session, "trial");
    assert_eq!(trial["view"]["mode"], "control");
    trial
}

fn candidate(session: &mut Session, id: &str) -> Value {
    let trial = from_stock(session, "trial", id);
    assert_eq!(trial["view"]["mode"], "candidate");
    assert_eq!(trial["view"]["candidate_id"], id);
    trial
}

fn scenario<'a>(trial: &'a Value, id: &str) -> &'a Value {
    trial["view"]["scenarios"]
        .as_array()
        .unwrap()
        .iter()
        .find(|row| row["id"] == id)
        .expect("Нет условия сравнения")
}

fn compare<T>(measure: fn(&mut Session) -> T) -> ([Value; 2], T, T) {
    let (dir, mut before, _, second) = pair();
    let snapshot = Store::open(dir.path()).unwrap().read().unwrap().unwrap();
    let trials = [control(&mut before), candidate(&mut before, &second)];

    // Отдельная копия позволяет начать обе вылазки с тем же прогрессом.
    let copy = tempdir().unwrap();
    Store::open(copy.path())
        .unwrap()
        .initialize(&snapshot)
        .unwrap();
    let mut after = Session::open(copy.path()).unwrap();
    equip(&mut after, &second);
    action(&mut before, "home");
    action(&mut after, "home");
    (trials, measure(&mut before), measure(&mut after))
}

fn opening_damage(session: &mut Session) -> u64 {
    let fight = action(session, "begin");
    let targets = fight["view"]["targets"].as_array().unwrap();
    assert_eq!(targets.len(), 2);
    assert!(
        targets
            .iter()
            .all(|t| t["hp"].as_u64().unwrap() > 0 && t["shield"] == 0)
    );
    let initial = targets[0]["hp"].as_u64().unwrap();
    for _ in 0..1800 {
        let frame = session.pulse(1).unwrap();
        let hp = frame["targets"][0]["hp"].as_u64().unwrap();
        if hp < initial {
            assert!(hp > 0, "Остаток здоровья ограничил урон");
            return initial - hp;
        }
    }
    panic!("Не было первого попадания");
}

#[test]
fn первый_вариант_должен_нанести_больше_урона_первым_ударом_при_двух_живых_целях() {
    let (trials, first, second) = compare(opening_damage);
    assert!(first > second);
    for trial in trials {
        let row = scenario(&trial, "group");
        for (side, damage) in [("before", first), ("after", second)] {
            let hit = &row[side]["contacts"][0];
            assert_eq!(hit["alive"], 2);
            assert_eq!(row["forecast"][side], damage);
            assert_eq!(hit["hp_loss"], damage);
        }
    }
}

struct Breakthrough {
    losses: Vec<u64>,
    tick: u64,
}

fn shield_break(session: &mut Session) -> Breakthrough {
    let mut fight = action(session, "begin");
    for _ in 1..ENCOUNTERS {
        fight = finish_room(session, &fight);
    }
    let targets = fight["view"]["targets"].as_array().unwrap();
    assert_eq!(targets.len(), 1);
    let mut shield = targets[0]["shield"].as_u64().unwrap();
    assert!(shield > 0);
    let mut losses = Vec::new();
    // Шаг ×1 фиксирует момент пробития в самой встрече, без округления кадра.
    for _ in 0..1800 {
        let frame = session.pulse(1).unwrap();
        let remaining = frame["targets"][0]["shield"].as_u64().unwrap();
        if remaining < shield {
            losses.push(shield - remaining);
            if remaining == 0 {
                return Breakthrough {
                    losses,
                    tick: frame["tick"].as_u64().unwrap(),
                };
            }
            shield = remaining;
        }
    }
    panic!("Щит не снят");
}

#[test]
fn второй_вариант_должен_пробить_щит_раньше_за_указанное_в_тренировке_число_ударов() {
    let (trials, first, second) = compare(shield_break);
    assert!(second.losses.len() < first.losses.len());
    assert!(second.tick < first.tick);
    for trial in trials {
        let row = scenario(&trial, "shield");
        for (side, result) in [("before", &first), ("after", &second)] {
            let hits = &row[side]["contacts"];
            assert_eq!(hits[0]["shield"], result.losses.iter().sum::<u64>());
            assert_eq!(row["forecast"][side], result.losses[0]);
            assert_eq!(row[side]["shield_hits"], result.losses.len());
            for (index, &loss) in result.losses.iter().enumerate() {
                assert_eq!(hits[index]["shield_loss"], loss);
                assert_eq!(
                    hits[index]["shield_left"] == 0,
                    index + 1 == result.losses.len()
                );
            }
        }
    }
}

#[test]
fn обратная_замена_должна_поменять_колонки_в_ответе_сеанса() {
    let (_dir, mut session, first, second) = pair();
    let direct = candidate(&mut session, &second);
    equip(&mut session, &second);
    let reverse = candidate(&mut session, &first);
    for id in ["group", "shield"] {
        let expected = scenario(&direct, id);
        let actual = scenario(&reverse, id);
        assert_ne!(
            expected["forecast"]["before"],
            expected["forecast"]["after"]
        );
        for (from, to) in [("before", "after"), ("after", "before")] {
            assert_eq!(actual["forecast"][to], expected["forecast"][from]);
            assert!(
                actual[to] == expected[from],
                "Серия {id} не соответствует выбору"
            );
        }
    }
}

#[test]
fn тренировка_не_должна_менять_имущество_и_прогресс() {
    let (dir, mut session, _, second) = pair();
    let store = Store::open(dir.path()).unwrap();
    let saved = store.read().unwrap().unwrap();
    let home = action(&mut session, "home");
    let unchanged = |trial: Value| {
        assert!(trial["home"] == home["home"], "Изменились данные сеанса");
        assert!(
            store.read().unwrap().unwrap() == saved,
            "Изменилось сохранение"
        );
    };
    unchanged(control(&mut session));
    unchanged(candidate(&mut session, &second));
}
