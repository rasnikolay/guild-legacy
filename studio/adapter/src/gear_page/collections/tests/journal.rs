use super::*;
use guild_systems::salvage::Review;

fn inspect(game: &mut Session) -> Value {
    let mut reply = game.request(json!({"op":"collection_journal"}));
    assert_eq!(reply["ok"], true, "{}", reply["error"]);
    assert_eq!(reply["page"], "collection_journal");
    assert!(reply.get("home").is_none());
    reply["view"].take()
}

#[test]
fn просмотр_до_первой_находки_не_должен_раскрывать_семьи_или_менять_профиль() {
    for s in [cleared(0), cleared(120)] {
        let (dir, mut game) = open(&s);
        let gear = request(&mut game, json!({"op":"gear"}));
        assert!(gear.get("collection_journal").is_none());
        let store = Library::open(dir.path()).unwrap().slot("next-1").unwrap();
        let before = store.read_versioned().unwrap();
        let view = inspect(&mut game);
        assert_eq!(view["families"], json!([]));
        assert_eq!(view["found"], 0);
        assert_eq!(view["bonus"], bonus(Bonus::default()));
        assert_eq!(store.read_versioned().unwrap(), before);
    }
}

#[test]
fn журнал_должен_помнить_последнюю_разобранную_часть_после_загрузки() {
    let mut s = cleared(50);
    s = s.apply(s.revision, Command::Begin).unwrap().unwrap();
    while let Some(point) = s.active {
        s = s
            .apply(
                s.revision,
                Command::Finish {
                    point,
                    won: true,
                    steps: 50,
                },
            )
            .unwrap()
            .unwrap();
    }
    let id = receive(&mut s, 50);
    let review = Review::new(&s, &[id]).unwrap();
    let spent = s
        .apply(s.revision, Command::Salvage(Box::new(review)))
        .unwrap()
        .unwrap();
    assert!(spent.inventory.item(id).is_none());
    let (_dir, mut game) = open(&spent);
    request(&mut game, json!({"op":"gear"}));
    let view = inspect(&mut game);
    let family = &view["families"][0];
    assert_eq!(view["found"], 1);
    assert_eq!(family["found"], 1);
    assert_eq!(family["count"], 0);
    assert_eq!(family["bonus"], bonus(Bonus::default()));
    assert_eq!(family["parts"].as_array().unwrap().len(), 1);
    let part = &family["parts"][0];
    assert_eq!(part["found"], true);
    assert_eq!(part["worn"], false);
    assert_eq!(part["owners"], json!([]));
    assert_eq!(part["stored"], 0);
    assert_eq!(part["can_repeat"], true);
}

#[test]
fn цель_должна_различать_доступный_этап_и_доступный_повтор_без_начала_боя() {
    for n in [58, 59, 60, 120] {
        let mut s = cleared(n);
        receive(&mut s, 50);
        let (dir, mut game) = open(&s);
        let map = request(&mut game, json!({"op":"chapters"}));
        let view = inspect(&mut game);
        assert_eq!(view["families"].as_array().unwrap().len(), 1);
        let rows = view["families"][0]["parts"].as_array().unwrap();
        assert_eq!(
            rows.len(),
            match n {
                58 => 1,
                120 => 4,
                _ => 2,
            }
        );
        for row in rows {
            let stage = row["stage"].as_u64().unwrap() as usize;
            let source = map["entries"][stage - 1]["drops"]
                .as_array()
                .unwrap()
                .iter()
                .find(|r| r["item"]["part"]["code"] == row["code"])
                .unwrap();
            assert_eq!(row["first_pct"], source["first_pct"]);
            assert_eq!(row["repeat_pct"], source["repeat_pct"]);
            assert_eq!(row["can_repeat"], stage <= usize::from(n));
            assert_eq!(row["found"], stage == 50);
        }
        let store = Library::open(dir.path()).unwrap().slot("next-1").unwrap();
        assert_eq!(store.read().unwrap(), Some(s.clone()));
        let reply = request(
            &mut game,
            json!({"op":"chapter","key":map["key"],
            "order":{"kind":"guard","on":s.trails.chapters.guard}}),
        );
        assert_eq!(reply["cleared"], n);
        assert!(reply["receipt"].is_null());
        assert_eq!(store.read().unwrap(), Some(s));
    }
}

fn shared_collection() -> State {
    let mut s = cleared(120);
    let ally = HeroId::new(2).unwrap();
    s = s
        .apply(s.revision, Command::Company(Change::Join(ally)))
        .unwrap()
        .unwrap();
    for owner in [FOUNDER, ally] {
        let id = receive(&mut s, 50);
        s.inventory.equip(owner, id).unwrap();
    }
    for _ in 0..2 {
        receive(&mut s, 50);
    }
    equip_part(&mut s, 85);
    s
}

#[test]
fn копии_должны_занимать_одну_строку_с_реальными_владельцами_и_складом() {
    let (_dir, mut game) = open(&shared_collection());
    let gear = request(&mut game, json!({"op":"gear"}));
    let view = inspect(&mut game);
    assert_eq!(view["found"], 2);
    assert_eq!(view["bonus"], gear["collection"]["bonus"]);
    let family = &view["families"][0];
    assert_eq!(family["found"], 2);
    assert_eq!(family["count"], 2);
    assert_eq!(family["parts"].as_array().unwrap().len(), 4);
    let first = &family["parts"][0];
    assert_eq!(first["stored"], 2);
    assert_eq!(first["worn"], true);
    assert_eq!(first["owners"].as_array().unwrap().len(), 2);
    assert_eq!(first["owners"][0]["hero_id"], "1");
    assert_eq!(first["owners"][1]["hero_id"], "2");
    assert_eq!(first["owners"][1]["count"], 1);
}

#[test]
fn смена_героя_должна_изменить_надетые_части_и_бонусы_с_сохранением_истории() {
    let (_dir, mut game) = open(&shared_collection());
    request(&mut game, json!({"op":"gear"}));
    let view = inspect(&mut game);
    let first = &view["families"][0]["parts"][0];
    let gear = request(
        &mut game,
        json!({"op":"select_hero","id":"2","page":"gear"}),
    );
    let other = inspect(&mut game);
    assert_eq!(other["hero_id"], "2");
    assert_eq!(other["hero_name"], first["owners"][1]["name"]);
    assert_eq!(other["bonus"], gear["collection"]["bonus"]);
    assert_ne!(other["bonus"], view["bonus"]);
    assert_eq!(other["families"][0]["count"], 1);
    assert_eq!(other["families"][0]["parts"][0], *first);
    assert_eq!(other["families"][0]["parts"][2]["worn"], false);
}

#[test]
fn журнал_не_должен_принимать_указание_начать_повтор() {
    let s = cleared(50);
    let (dir, mut game) = open(&s);
    request(&mut game, json!({"op":"chapters"}));
    let refused = game.request(json!({"op":"collection_journal",
        "order":{"kind":"repeat","stage":50,"count":1}}));
    assert_eq!(refused["ok"], false);
    let store = Library::open(dir.path()).unwrap().slot("next-1").unwrap();
    assert_eq!(store.read().unwrap(), Some(s));
}

#[test]
fn журнал_должен_сохранять_каждую_строку_выдачи_известных_семей_по_коду() {
    let mut s = cleared(guild_systems::chapters::END);
    for n in [50, 70] {
        receive(&mut s, n);
    }
    let (_dir, mut game) = open(&s);
    let gear = request(&mut game, json!({"op":"gear"}));
    assert_eq!(gear["collection"]["families"], json!([]));
    let view = inspect(&mut game);
    let families = view["families"].as_array().unwrap();
    assert_eq!(families.len(), 2);
    for family in families {
        let rows = family["parts"].as_array().unwrap();
        let sample = Part::new(rows[0]["code"].as_u64().unwrap() as u8).unwrap();
        assert_eq!(family["count"], 0);
        assert_eq!(family["found"], 1);
        assert_eq!(
            family["thresholds"].as_array().unwrap().len(),
            sample.thresholds().count()
        );
        let expected: Vec<_> = sample.active_family().collect();
        assert_eq!(rows.len(), expected.len());
        for (row, part) in rows.iter().zip(expected) {
            let drop = stage(part.stage())
                .drops()
                .find(|d| d.source.part() == Some(part))
                .unwrap();
            assert_eq!(row["code"], part.code());
            assert_eq!(row["stage"], part.stage());
            assert_eq!(row["repeat_pct"], drop.repeat_pct);
        }
    }
}
