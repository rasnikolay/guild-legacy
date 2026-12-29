//! Награды IV–V. Первые победы начисляет модель, серии идут через Session.
use guild_studio::{
    domain::{
        campaign::{Command, ENCOUNTERS, FOUNDER, State},
        chapters::Stage,
        collections::Part,
        inventory::Slot,
        salvage::Review,
        stats::stats,
    },
    library::Library,
    session::Session,
    store::Store,
    transfer, wire,
};
use serde_json::{Value, json};
use std::fs;
use tempfile::TempDir;

fn stage(n: impl TryInto<u16>) -> Stage {
    Stage::new(n).unwrap()
}

fn ready(seed: u128, end: u8) -> State {
    let mut s = State::new(seed.try_into().unwrap(), "r02", "Тест", "Основатель").unwrap();
    for n in 1..=end {
        let step = stage(n);
        if n > 1 && step.local() == 1 {
            s.trails.chapters.advance().unwrap();
        }
        let reward = s.earn_road_with_loot(step).unwrap();
        if let Some(item) = reward.items.first() {
            let slot = if n == 100 {
                Slot::Ring2
            } else {
                item.spec.def.slot()
            };
            s.inventory.equip_at(FOUNDER, item.id, slot).unwrap();
        }
    }
    s.finish_road_change().unwrap();
    s
}

fn open(s: &State) -> (TempDir, Session, Store) {
    let dir = tempfile::tempdir().unwrap();
    let library = Library::open(dir.path()).unwrap();
    let store = Store::open(&dir.path().join("next-1")).unwrap();
    store.initialize(s).unwrap();
    library.select("next-1").unwrap();
    let game = Session::open(dir.path()).unwrap();
    (dir, game, store)
}

fn view(game: &mut Session, command: Value) -> Value {
    let mut r = game.request(command);
    assert_eq!(r["ok"], true, "{}", r["error"]);
    r["view"].take()
}

fn collect(s: &mut State, codes: impl IntoIterator<Item = u8>) {
    for code in codes {
        let part = Part::new(code).unwrap();
        for _ in 0..200 {
            if s.inventory.found_parts() & part.bit() != 0 {
                break;
            }
            s.earn_road(stage(part.stage())).unwrap();
        }
        assert_ne!(s.inventory.found_parts() & part.bit(), 0);
    }
    s.finish_road_change().unwrap();
}

fn wear(s: &mut State, code: u8, slot: Slot) {
    let part = Part::new(code).unwrap();
    let id = s
        .inventory
        .storage()
        .iter()
        .find(|i| i.part() == Some(part))
        .unwrap()
        .id();
    s.inventory.equip_at(FOUNDER, id, slot).unwrap();
}

#[test]
fn обе_строки_одной_победы_должны_совпасть_с_прогнозом_и_журналом_после_перезапуска() {
    // На 128 серия даёт ещё два экземпляра в других победах.
    for (seed, n, count, items) in [
        (31, 158, 1, 2),
        (19, 195, 1, 2),
        (53, 128, 5, 4),
        (49, 199, 5, 2),
    ] {
        let mut s = ready(seed, 200);
        let (dir, mut game, store) = open(&s);
        let map = view(&mut game, json!({"op":"chapters"}));
        let rows = map["entries"][stage(n).index()]["drops"]
            .as_array()
            .unwrap();
        assert_eq!(rows.len(), 2);
        // Studio запускает ровно одну ручную попытку по свежему ключу.
        let mut key = map["key"].clone();
        let mut loot = Vec::new();
        for _ in 0..count {
            let command =
                json!({"op":"chapter","key":key,"order":{"kind":"repeat","stage":n,"count":1}});
            let done = view(&mut game, command.clone());
            assert_eq!(game.request(command)["ok"], false);
            key = done["key"].clone();
            loot.extend(done["receipt"]["loot"].as_array().unwrap().iter().cloned());
        }
        assert_eq!(loot.len(), items);
        assert_eq!(loot[0]["win"], 2);
        assert_eq!(loot[1]["win"], 2);
        assert_ne!(loot[0]["item_id"], loot[1]["item_id"]);
        for (row, item) in rows.iter().zip(&loot) {
            assert_eq!(row["item"], item["item"]);
        }
        for _ in 0..count {
            s.earn_road(stage(n)).unwrap();
        }
        assert_eq!(store.read().unwrap().unwrap().inventory, s.inventory);
        let mut reopened = Session::open(dir.path()).unwrap();
        view(&mut reopened, json!({"op":"gear"}));
        let journal = view(&mut reopened, json!({"op":"collection_journal"}));
        assert_eq!(journal["found"], 2);
        let family = &journal["families"][0];
        assert_eq!(family["count"], 0);
        for row in rows {
            let part = family["parts"]
                .as_array()
                .unwrap()
                .iter()
                .find(|p| p["code"] == row["item"]["part"]["code"])
                .unwrap();
            assert_eq!(part["found"], true);
            assert_eq!(part["stage"], n);
            assert_eq!(part["repeat_pct"], row["repeat_pct"]);
            assert_eq!(part["can_repeat"], true);
            assert_eq!(family["thresholds"], row["item"]["thresholds"]);
            assert_eq!(
                part["stored"],
                loot.iter()
                    .filter(|item| item["item"]["part"]["code"] == part["code"])
                    .count()
            );
        }
    }
}

#[test]
fn перенос_должен_сохранить_три_варианта_всех_мест_и_сорок_восемь_открытий() {
    let mut stock = ready(1, 200);
    collect(&mut stock, 1..=48);
    assert_eq!(stock.inventory.found_parts(), 0xffff_ffff_ffff);
    for first in [1, 17, 33] {
        let mut s = stock.clone();
        for code in first..first + 16 {
            let slot = Part::new(code).unwrap().slot();
            // Проверяем возможность поменять кольца местами.
            let slot = match slot {
                Slot::Ring1 => Slot::Ring2,
                Slot::Ring2 => Slot::Ring1,
                other => other,
            };
            wear(&mut s, code, slot);
        }
        s.finish_road_change().unwrap();
        let dir = tempfile::tempdir().unwrap();
        let path = dir.path().join("check.glstudio");
        fs::write(&path, wire::encode(&s).unwrap()).unwrap();
        let (restored, version) = transfer::preview(&path).unwrap();
        assert_eq!(version, 8);
        assert_eq!(restored, s);
        let gear = restored.inventory.equipped(FOUNDER).unwrap();
        let summary = stats(gear, &restored.progress).collection();
        assert_eq!(summary.counts.iter().filter(|&&n| n == 8).count(), 2);
        let (_dir, mut game, _) = open(&restored);
        view(&mut game, json!({"op":"gear"}));
        let journal = view(&mut game, json!({"op":"collection_journal"}));
        assert_eq!(journal["found"], 48);
        assert_eq!(journal["families"].as_array().unwrap().len(), 6);
        for family in journal["families"].as_array().unwrap() {
            assert_eq!(family["found"], 8);
            assert_eq!(family["parts"].as_array().unwrap().len(), 8);
            assert_eq!(family["thresholds"].as_array().unwrap().len(), 4);
        }
    }
}

#[test]
fn две_копии_кольца_на_разных_руках_не_должны_включать_двойной_бонус() {
    let mut s = ready(53, 128);
    for _ in 0..5 {
        s.earn_road(stage(128)).unwrap();
    }
    wear(&mut s, 6, Slot::Ring1);
    wear(&mut s, 6, Slot::Ring2);
    s.finish_road_change().unwrap();
    let (_dir, mut game, _) = open(&s);
    view(&mut game, json!({"op":"gear"}));
    let journal = view(&mut game, json!({"op":"collection_journal"}));
    let family = &journal["families"][0];
    assert_eq!(family["count"], 1);
    assert_eq!(family["parts"][5]["owners"][0]["count"], 2);
    assert_eq!(family["bonus"], json!({"single":0,"group":0,"health":0}));
}

#[test]
fn разбор_обоих_качеств_должен_сохранить_один_резерв_и_историю_при_повторной_выдаче() {
    let mut s = ready(1, 200);
    s = s.apply(s.revision, Command::Begin).unwrap().unwrap();
    for _ in 0..ENCOUNTERS {
        s = s
            .apply(
                s.revision,
                Command::Finish {
                    point: s.active.unwrap(),
                    won: true,
                    steps: 50,
                },
            )
            .unwrap()
            .unwrap();
    }
    let dir = tempfile::tempdir().unwrap();
    let store = Store::open(dir.path()).unwrap();
    store.initialize(&s).unwrap();
    let reserve = dir.path().join("studio-before-collections.glstudio");
    let original = fs::read(dir.path().join("studio-current.bin")).unwrap();
    let mut iv = s.clone();
    collect(&mut iv, [5, 6]);
    store.commit(&s, &iv).unwrap();
    assert_eq!(fs::read(&reserve).unwrap(), original);
    let mut v = iv.clone();
    collect(&mut v, [47, 48]);
    store.commit(&iv, &v).unwrap();
    let ids: Vec<_> = v
        .inventory
        .storage()
        .iter()
        .filter(|i| i.part().is_some())
        .map(|i| i.id())
        .collect();
    let review = Review::new(&v, &ids).unwrap();
    let spent = v
        .apply(v.revision, Command::Salvage(Box::new(review)))
        .unwrap()
        .unwrap();
    assert_eq!(
        spent.treasury.balance().metal - v.treasury.balance().metal,
        ids.len() as u64
    );
    store.commit(&v, &spent).unwrap();
    let mut next = Store::open(dir.path()).unwrap().read().unwrap().unwrap();
    assert_eq!(next.inventory.found_parts(), v.inventory.found_parts());
    assert!(next.inventory.items().all(|i| i.part().is_none()));
    for _ in 0..200 {
        if !next
            .earn_road_with_loot(stage(199))
            .unwrap()
            .items
            .is_empty()
        {
            break;
        }
    }
    next.finish_road_change().unwrap();
    assert!(next.inventory.last_item_id() > spent.inventory.last_item_id());
    assert_eq!(next.inventory.first_part(), iv.inventory.first_part());
    store.commit(&spent, &next).unwrap();
    assert_eq!(fs::read(&reserve).unwrap(), original);
    assert_eq!(transfer::preview(&reserve).unwrap().0, s);
}

fn ticks(s: &State, n: u8) -> u64 {
    let (_dir, mut game, _) = open(s);
    let map = view(&mut game, json!({"op":"chapters"}));
    let done = view(
        &mut game,
        json!({"op":"chapter","key":map["key"],
        "order":{"kind":"repeat","stage":n,"count":1}}),
    );
    let fight = &done["receipt"]["last"];
    assert_eq!(fight["status"], "win");
    fight["ticks"].as_u64().unwrap()
}

#[test]
fn шестая_и_восьмая_части_первой_семьи_должны_ускорить_повтор_предыдущего_рубежа() {
    // Уровень и полученная добыча одинаковы в каждом сравнении.
    for (end, threshold, target) in [(128, 6, 120), (163, 8, 160)] {
        let mut s = ready(1, end);
        collect(&mut s, 1..=threshold);
        for code in 1..threshold - 1 {
            wear(&mut s, code, Part::new(code).unwrap().slot());
        }
        s.finish_road_change().unwrap();
        let before = ticks(&s, target);
        for code in threshold - 1..=threshold {
            wear(&mut s, code, Part::new(code).unwrap().slot());
        }
        s.finish_road_change().unwrap();
        assert!(ticks(&s, target) < before, "Порог {threshold}");
    }
}
