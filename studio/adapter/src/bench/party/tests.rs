use super::*;
use guild_systems::campaign::EXPERIENCE;
use serde_json::json;

const PREFIX: &str = "test:1";

fn solo(screen: &Value) -> Value {
    json!({"keys": [null, screen["available"][1]["key"], null, null, null]})
}

fn rejected(demo: &mut Demo, prefix: &str, action: &Value) {
    let before = demo.party.clone();
    let screen = demo.prefix.clone();
    let turns = demo.turns;
    assert!(demo.apply(prefix, action).is_err());
    assert_eq!(demo.party, before);
    assert_eq!(demo.prefix, screen);
    assert_eq!(demo.turns, turns);
}

#[test]
fn первый_экран_должен_предложить_обоих_и_оставить_одного_в_строю() {
    let screen = Demo::new().unwrap().view(PREFIX).unwrap();
    assert_eq!(screen["available"].as_array().unwrap().len(), 2);
    assert_eq!(
        screen["slots"],
        json!([screen["available"][0]["key"], null, null, null, null])
    );
    assert_eq!(screen["locked"], false);
    assert!(screen["_status"].is_string());
}

#[test]
fn новый_строй_должен_пройти_встречу_и_вернуться_на_экран_с_итогом() {
    let mut demo = Demo::new().unwrap();
    let screen = demo.view(PREFIX).unwrap();
    let members = &screen["available"];
    let action = json!({"keys": [null, members[1]["key"], null, null, members[0]["key"]]});
    let generation = demo.party.snapshot().version.generation;
    demo.apply(PREFIX, &action).unwrap();

    let next = demo.view("test:2").unwrap();
    let members = &next["available"];
    assert_eq!(
        next["slots"],
        json!([null, members[1]["key"], null, null, members[0]["key"]])
    );
    assert_eq!(next["locked"], false);
    assert_eq!(
        next["_status"],
        "Встреча завершена. Ходов — 3, участников — 2."
    );
    assert_eq!(demo.party.snapshot().version.generation, generation + 1);
}

#[test]
fn одиночная_встреча_должна_засчитать_результат_только_выбранному_участнику() {
    let mut demo = Demo::new().unwrap();
    let action = solo(&demo.view(PREFIX).unwrap());
    demo.apply(PREFIX, &action).unwrap();
    let heroes = demo.party.snapshot().roster.heroes();
    assert_eq!(heroes[0].progress.total_experience(), 0);
    assert_eq!(heroes[1].progress.total_experience(), EXPERIENCE);
    assert_eq!(
        demo.view("test:2").unwrap()["_status"],
        "Встреча завершена. Ходов — 6, участников — 1."
    );
}

#[test]
fn новый_экран_не_должен_принимать_прежние_ключи() {
    let mut demo = Demo::new().unwrap();
    let old = solo(&demo.view(PREFIX).unwrap());
    demo.view("test:2").unwrap();
    rejected(&mut demo, "test:2", &old);
    rejected(&mut demo, PREFIX, &old);
}

#[test]
fn повтор_команды_не_должен_запустить_вторую_встречу() {
    let mut demo = Demo::new().unwrap();
    let action = solo(&demo.view(PREFIX).unwrap());
    demo.apply(PREFIX, &action).unwrap();
    rejected(&mut demo, PREFIX, &action);
}

#[test]
fn участник_не_должен_занимать_два_места() {
    let mut demo = Demo::new().unwrap();
    let screen = demo.view(PREFIX).unwrap();
    let key = &screen["available"][1]["key"];
    rejected(
        &mut demo,
        PREFIX,
        &json!({"keys":[null, key, null, key, null]}),
    );
}

#[test]
fn строй_не_должен_принимать_чужой_ключ() {
    let mut demo = Demo::new().unwrap();
    demo.view(PREFIX).unwrap();
    rejected(
        &mut demo,
        PREFIX,
        &json!({"keys":[null, "other", null, null, null]}),
    );
}

#[test]
fn команда_не_должна_добавлять_шестое_место() {
    let mut demo = Demo::new().unwrap();
    let mut action = solo(&demo.view(PREFIX).unwrap());
    action["keys"].as_array_mut().unwrap().push(Value::Null);
    rejected(&mut demo, PREFIX, &action);
}

#[test]
fn отказ_после_встречи_не_должен_изменить_строй_или_начислить_опыт() {
    let mut demo = Demo::new().unwrap();
    demo.party = PartyState::restore(demo.party.snapshot().clone(), u64::MAX).unwrap();
    let action = solo(&demo.view(PREFIX).unwrap());
    rejected(&mut demo, PREFIX, &action);
}
