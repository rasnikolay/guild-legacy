use guild_core::{CampaignCommand, battle::BattleOutcome, route::encounter};
use guild_profiles::Snapshot;
use guild_studio::{library::Library, session::Session, wire};
use guild_systems::{campaign::State, treasury::Amount};
use serde_json::{Value, json};
use std::{fs, path::Path};
use tempfile::tempdir;

const CHECKPOINT: u64 = 31;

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
    assert_eq!(fight["view"]["rules_version"], 1);
    assert_eq!(fight["view"]["run"]["speed"], 1);
    assert_eq!(fight["view"]["run"]["paused"], false);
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

fn play(session: &mut Session, last_tick: u64) {
    for tick in CHECKPOINT + 1..=last_tick {
        let frame = session.pulse(1).unwrap();
        assert_eq!(frame["tick"], tick);
        assert_eq!(frame["finished"], tick == last_tick);
        assert_eq!(frame["settle"] == true, tick == last_tick);
        if tick == last_tick {
            let end = frame["events"]
                .as_array()
                .unwrap()
                .iter()
                .find(|event| event["kind"] == "finished")
                .unwrap();
            assert_eq!(end["outcome"], "victory");
        }
    }
}

fn continue_copy(room: u8, remaining: u64, next_page: &str) -> (Value, State, u64) {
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
    assert_eq!(before, wire::migrate(&snapshot).unwrap());
    assert_eq!(before.revision, snapshot.revision());
    assert_eq!(
        before.active.unwrap().completed_steps,
        point.completed_steps
    );

    let stale = begin(&mut session, room, before.revision);
    // Старый клиент передаёт множитель, но у активной точки v3 темп ×1.
    assert_eq!(session.pulse(4).unwrap()["tick"], 1);
    for tick in 2..=CHECKPOINT {
        assert_eq!(session.pulse(1).unwrap()["tick"], tick);
    }
    let frame = session.pulse(0).unwrap();
    assert_eq!(frame["tick"], CHECKPOINT);
    assert_eq!(store.read().unwrap().unwrap(), before);
    let home = go(&mut session, json!({"op":"home"}), "home");
    let checkpoint = store.read().unwrap().unwrap();
    assert_eq!(checkpoint.revision, before.revision + 1);
    assert_eq!(checkpoint.active, before.active);
    assert_eq!(checkpoint.trails.resume.as_ref().unwrap().tick, CHECKPOINT);
    assert_eq!(checkpoint.playback(), before.playback());
    assert_eq!(checkpoint.treasury, before.treasury);
    assert_eq!(checkpoint.inventory, before.inventory);
    assert_eq!(checkpoint.progress, before.progress);
    assert_eq!(checkpoint.skills, before.skills);
    assert_eq!(store.backup().unwrap(), Some(before));
    drop(session);

    let mut session = Session::open(dir.path()).unwrap();
    let reopened = reopen(&mut session, &source, confirm);
    assert_eq!(library.list().unwrap().len(), original.len() + 1);
    assert_eq!(library.selected().unwrap(), id);
    assert_eq!(reopened["home"], home["home"]);
    assert_eq!(store.read().unwrap().unwrap(), checkpoint);
    let run_id = checkpoint.assignment(checkpoint.active.unwrap().attempt);
    let resumed = go(
        &mut session,
        json!({"op":"observe","run_id":run_id.to_string()}),
        "fight",
    );
    assert_eq!(resumed["view"], frame);
    let finish = json!({"op":"finish","key":resumed["key"]});
    let steps = CHECKPOINT + remaining;
    play(&mut session, steps);
    assert_eq!(store.read().unwrap().unwrap(), checkpoint);
    assert_eq!(session.request(finish.clone())["ok"], false);
    assert_eq!(store.read().unwrap().unwrap(), checkpoint);

    // Исход записывает settle. Ключ finish только открывает следующий экран.
    go(&mut session, json!({"op":"settle"}), "run_ack");
    let saved = store.read().unwrap().unwrap();
    assert_eq!(saved.revision, checkpoint.revision + 1);
    assert!(saved.trails.resume.is_none());
    assert_eq!(store.backup().unwrap(), Some(checkpoint));
    assert_eq!(session.request(stale)["ok"], false);
    assert_eq!(store.read().unwrap().unwrap(), saved);
    let result = go(&mut session, finish.clone(), next_page);
    assert_eq!(result["home"]["revision"], saved.revision.to_string());
    assert_eq!(store.read().unwrap().unwrap(), saved);
    assert_eq!(session.request(finish)["ok"], false);
    assert_eq!(store.read().unwrap().unwrap(), saved);
    let after = go(&mut session, json!({"op":"home"}), "home");
    drop(session);
    let mut restarted = Session::open(dir.path()).unwrap();
    let home = go(&mut restarted, json!({"op":"home"}), "home");
    assert_eq!(home["home"], after["home"]);
    assert_eq!(store.read().unwrap().unwrap(), saved);
    assert_eq!(fs::read(source).unwrap(), bytes);
    (result, saved, point.completed_steps + steps)
}

#[test]
fn копия_v3_со_второго_зала_должна_после_перезапуска_перейти_в_третий_без_выдачи() {
    let (result, saved, steps) = continue_copy(2, 226, "fight");
    assert_eq!(result["home"]["room"], 3);
    assert_eq!(result["view"]["room"], 3);
    assert_eq!(result["view"]["tick"], 0);
    assert_eq!(result["view"]["rules_version"], 1);
    let next = saved.active.unwrap();
    assert_eq!(next.encounter, 3);
    assert_eq!(next.completed_steps, steps);
    assert!(saved.last.is_none());
    assert_eq!(saved.treasury.balance(), Amount::default());
    assert_eq!(saved.treasury.wins(), 0);
}

#[test]
fn копия_v3_с_третьего_зала_должна_после_перезапуска_выдать_награду_один_раз() {
    let (result, saved, steps) = continue_copy(3, 346, "receipt");
    assert_eq!(result["view"]["room"], 3);
    assert_eq!(result["view"]["steps"], steps.to_string());
    assert!(saved.active.is_none());
    let last = saved.last.unwrap();
    assert_eq!(last.encounter, 3);
    assert_eq!(last.steps, steps);
    assert_eq!(result["view"]["won"], true);
    assert!(last.reward.is_some());
    assert_eq!(saved.treasury.balance(), Amount { gold: 5, metal: 2 });
    assert_eq!(saved.treasury.wins(), 1);
}
