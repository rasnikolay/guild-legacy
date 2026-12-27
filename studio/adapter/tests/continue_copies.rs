use guild_core::{CampaignCommand, battle::BattleOutcome, route::encounter};
use guild_profiles::Snapshot;
use guild_studio::{library::Library, session::Session};
use guild_systems::campaign::State;
use serde_json::{Value, json};
use std::{fs, path::Path};
use tempfile::tempdir;

// В исходном экспорте уже пройдены предыдущие залы. Текущую встречу
// рассчитывает только Session, включая число шагов для следующей записи.
fn active_v3(room: u8) -> Snapshot {
    let base = Snapshot::decode(include_bytes!("fixtures/equipped-v3.json")).unwrap();
    let mut campaign = base.campaign().clone();
    campaign.apply(CampaignCommand::BeginExpedition).unwrap();
    for previous in 1..room {
        let point = campaign.expedition().active().unwrap();
        campaign
            .apply(CampaignCommand::FinishEncounter {
                point,
                outcome: BattleOutcome::Victory,
                steps: 100 + u64::from(previous),
            })
            .unwrap();
    }
    Snapshot::first(campaign)
}

fn go(session: &mut Session, request: Value, page: &str) -> Value {
    let reply = session.request(request);
    assert_eq!(reply["ok"], true, "{}", reply["error"]);
    assert_eq!(reply["page"], page);
    reply
}

fn begin(session: &mut Session, room: u8, revision: u64) -> Value {
    let fight = go(session, json!({"op":"begin"}), "fight");
    assert_eq!(fight["home"]["revision"], revision.to_string());
    assert_eq!(fight["home"]["room"], room);
    assert_eq!(fight["view"]["tick"], 0);
    // Проверяем саму встречу, даже если номер в меню верный.
    let targets = fight["view"]["targets"].as_array().unwrap();
    let setup = encounter(room).unwrap();
    assert_eq!(targets.len(), setup.enemies.len());
    for (target, enemy) in targets.iter().zip(setup.enemies) {
        assert_eq!(target["id"], enemy.id);
        let hp = target["hp"].as_u64().unwrap() + target["shield"].as_u64().unwrap();
        assert_eq!(hp, u64::from(enemy.hp));
    }
    json!({"op":"finish","key":fight["key"]})
}

fn reopen(session: &mut Session, source: &Path, old_confirm: Value) -> Value {
    go(session, json!({"op":"saves"}), "saves");
    // Активен новый просмотр того же файла. Подтверждение предыдущего
    // просмотра не должно создать ещё одну копию.
    go(session, json!({"op":"preview","path":source}), "saves");
    assert_eq!(session.request(old_confirm)["ok"], false);
    let saves = go(session, json!({"op":"cancel_copy"}), "saves");
    let rows = saves["view"]["rows"].as_array().unwrap();
    let current = rows.iter().find(|row| row["current"] == true).unwrap();
    go(session, json!({"op":"open","key":current["key"]}), "home")
}

fn play(session: &mut Session) -> u64 {
    for _ in 0..1800 {
        let frame = session.pulse(4).unwrap();
        if frame["finished"] == true {
            let end = frame["events"]
                .as_array()
                .unwrap()
                .iter()
                .find(|event| event["kind"] == "finished")
                .unwrap();
            assert_eq!(end["outcome"], "victory");
            return frame["tick"].as_u64().unwrap();
        }
    }
    panic!("Встреча не завершилась");
}

fn continue_copy(room: u8, next_page: &str) -> (Value, State, u64) {
    let dir = tempdir().unwrap();
    let source = dir.path().join("source.glsave");
    let snapshot = active_v3(room);
    let point = snapshot.campaign().expedition().active().unwrap();
    let bytes = snapshot.encode();
    assert_eq!(
        serde_json::from_slice::<Value>(&bytes).unwrap()["format"],
        3
    );
    fs::write(&source, &bytes).unwrap();

    let mut session = Session::open(dir.path()).unwrap();
    let library = Library::open(dir.path()).unwrap();
    let original = library.list().unwrap();
    go(&mut session, json!({"op":"saves"}), "saves");
    let preview = go(&mut session, json!({"op":"preview","path":source}), "saves");
    let key = &preview["view"]["preview"]["key"];
    let confirm = json!({"op":"confirm_copy","key":key});
    let copy = go(&mut session, confirm.clone(), "home");
    assert_eq!(copy["home"]["room"], room);
    let id = library.selected().unwrap();
    assert!(!original.contains(&id));
    let store = library.slot(&id).unwrap();
    let before = store.read().unwrap().unwrap();
    assert_eq!(before.revision, snapshot.revision());
    assert_eq!(
        before.active.unwrap().completed_steps,
        point.completed_steps
    );

    let stale = begin(&mut session, room, before.revision);
    assert_eq!(session.pulse(4).unwrap()["tick"], 4);
    let home = go(&mut session, json!({"op":"home"}), "home");
    assert_eq!(home["home"], copy["home"]);
    drop(session);

    let mut session = Session::open(dir.path()).unwrap();
    let reopened = reopen(&mut session, &source, confirm);
    assert_eq!(library.list().unwrap().len(), original.len() + 1);
    assert_eq!(library.selected().unwrap(), id);
    assert_eq!(reopened["home"], copy["home"]);
    let finish = begin(&mut session, room, before.revision);
    let steps = play(&mut session);
    // Устаревший ключ проверяем, когда уже есть готовый к записи исход.
    assert_eq!(session.request(stale)["ok"], false);
    assert_eq!(store.read().unwrap().unwrap(), before);
    let result = go(&mut session, finish.clone(), next_page);
    let saved = store.read().unwrap().unwrap();
    assert_eq!(saved.revision, before.revision + 1);
    assert_eq!(session.request(finish)["ok"], false);
    assert_eq!(store.read().unwrap().unwrap(), saved);
    drop(session);
    let mut restarted = Session::open(dir.path()).unwrap();
    let home = go(&mut restarted, json!({"op":"home"}), "home");
    assert_eq!(home["home"], result["home"]);
    assert_eq!(fs::read(source).unwrap(), bytes);
    (result, saved, point.completed_steps + steps)
}

#[test]
fn копия_v3_со_второго_зала_должна_перейти_в_третий_за_одну_запись() {
    let (result, saved, steps) = continue_copy(2, "fight");
    assert_eq!(result["home"]["room"], 3);
    let next = saved.active.unwrap();
    assert_eq!(next.encounter, 3);
    assert_eq!(next.completed_steps, steps);
    assert!(saved.last.is_none());
}

#[test]
fn копия_v3_с_третьего_зала_должна_завершить_вылазку_за_одну_запись() {
    let (result, saved, steps) = continue_copy(3, "receipt");
    assert_eq!(result["view"]["room"], 3);
    assert_eq!(result["view"]["steps"], steps.to_string());
    assert!(saved.active.is_none());
    let last = saved.last.unwrap();
    assert_eq!(last.encounter, 3);
    assert_eq!(last.steps, steps);
    assert_eq!(result["view"]["won"], true);
    assert!(last.reward.is_some());
}
