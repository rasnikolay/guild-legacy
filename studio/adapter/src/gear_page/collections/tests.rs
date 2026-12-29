use super::*;
use crate::{gear, gear_page, library::Library, session::Session};
use guild_systems::{
    campaign::{Command, FOUNDER, State},
    ids::ItemId,
    inventory::Slot,
    roster::company::Change,
    stats::stats,
};
use tempfile::TempDir;

mod journal;
mod thresholds;

fn stage(n: impl TryInto<u16>) -> Stage {
    Stage::new(n).unwrap()
}

fn cleared(n: u16) -> State {
    let mut s = State::new(1.try_into().unwrap(), "test", "Гильдия", "Основатель").unwrap();
    for i in 1..=n {
        if i > 1 && stage(i).local() == 1 {
            s.trails.chapters.advance().unwrap();
        }
        s.earn_road(stage(i)).unwrap();
    }
    s.finish_road_change().unwrap();
    s
}

fn open(s: &State) -> (TempDir, Session) {
    let dir = tempfile::tempdir().unwrap();
    let library = Library::open(dir.path()).unwrap();
    library.insert_next("next-1", s).unwrap();
    library.select("next-1").unwrap();
    let game = Session::open(dir.path()).unwrap();
    (dir, game)
}

fn request(game: &mut Session, command: Value) -> Value {
    let mut reply = game.request(command);
    assert_eq!(reply["ok"], true, "{}", reply["error"]);
    reply["view"].take()
}

fn receive(s: &mut State, n: u8) -> ItemId {
    for _ in 0..50 {
        let grants = s.earn_road_with_loot(stage(n)).unwrap().items;
        if let Some(item) = grants.iter().find(|i| i.source.part().is_some()) {
            s.finish_road_change().unwrap();
            return item.id;
        }
    }
    panic!("Контрольная выдача не состоялась");
}

fn equip_part(s: &mut State, n: u8) {
    let id = receive(s, n);
    s.inventory.equip(FOUNDER, id).unwrap();
}

fn current(s: &State) -> Stats {
    stats(s.inventory.equipped(FOUNDER).unwrap(), &s.progress)
}

fn expected_source(part: Part) -> Value {
    let reward = stage(part.stage())
        .drops()
        .find(|r| r.source.part() == Some(part))
        .unwrap();
    let mut value = gear::part_view(part);
    value["first_pct"] = json!(reward.first_pct);
    value["repeat_pct"] = json!(reward.repeat_pct);
    value
}

#[test]
fn прогноз_должен_показать_метку_только_на_доступном_этапе_без_выдачи() {
    let s = cleared(49);
    let (dir, mut game) = open(&s);
    for _ in 0..2 {
        let v = request(&mut game, json!({"op":"chapters"}));
        for n in [50, 60, 70, 80] {
            for (row, drop) in v["entries"][n - 1]["drops"]
                .as_array()
                .unwrap()
                .iter()
                .zip(stage(n as u8).drops())
            {
                let item = &row["item"];
                if n == 50
                    && let Some(part) = drop.source.part()
                {
                    assert_eq!(item["part"], gear::part_view(part));
                    assert_eq!(item["pair_bonus"], bonus(part.pair_bonus().unwrap()));
                    assert_eq!(row["first_pct"], 0);
                    assert_eq!(row["repeat_pct"], 30);
                } else {
                    assert!(item.get("part").is_none());
                    assert!(item.get("pair_bonus").is_none());
                    assert!(item.get("thresholds").is_none());
                }
            }
        }
        assert_eq!(v["collection"]["families"], json!([]));
    }
    let store = Library::open(dir.path()).unwrap().slot("next-1").unwrap();
    assert_eq!(store.read().unwrap(), Some(s));
}

#[test]
fn серия_должна_вернуть_всю_выдачу_по_порядку_с_номерами_побед_и_экземпляров() {
    assert!(check_series(cleared(80), 50) > 0);
}

fn check_series(mut s: State, n: u8) -> usize {
    for _ in 0..s.trails.chapters.limit() {
        s.train_road(0).unwrap();
    }
    s.finish_road_change().unwrap();
    let (dir, mut game) = open(&s);
    let v = request(&mut game, json!({"op":"chapters"}));
    let order =
        json!({"op":"chapter","key":v["key"],"order":{"kind":"repeat","stage":n,"count":1}});
    let mut key = v["key"].clone();
    let mut actual = Vec::new();
    for _ in 0..5 {
        let reply = request(
            &mut game,
            json!({"op":"chapter","key":key,"order":order["order"]}),
        );
        key = reply["key"].clone();
        assert_eq!(reply["receipt"]["wins"], 1);
        actual.extend_from_slice(reply["receipt"]["loot"].as_array().unwrap());
    }
    let mut expected = Vec::new();
    for _ in 0..5 {
        let reward = s.earn_road_with_loot(stage(n)).unwrap();
        for grant in reward.items {
            expected.push((reward.win, grant));
        }
    }
    let marked = expected
        .iter()
        .filter(|(_, g)| g.source.part().is_some())
        .count();
    assert_eq!(actual.len(), expected.len());
    for (row, (win, grant)) in actual.iter().zip(expected) {
        assert_eq!(row["win"], win);
        assert_eq!(row["stage"], n);
        assert_eq!(row["item_id"], grant.id.get().to_string());
        assert_eq!(
            row["item"].get("part").cloned(),
            grant.source.part().map(gear::part_view)
        );
        if let Some(part) = grant.source.part() {
            let forecast = v["entries"][usize::from(n - 1)]["drops"]
                .as_array()
                .unwrap()
                .iter()
                .find(|r| r["item"]["part"]["code"] == part.code())
                .unwrap();
            assert_eq!(row["item"], forecast["item"]);
        }
    }
    assert_eq!(game.request(order)["ok"], false);
    let stored = Library::open(dir.path())
        .unwrap()
        .slot("next-1")
        .unwrap()
        .read()
        .unwrap()
        .unwrap();
    assert_eq!(stored.inventory, s.inventory);
    marked
}

#[test]
fn подсказка_не_должна_открывать_источник_второй_части_раньше_этапа() {
    let mut s = cleared(50);
    equip_part(&mut s, 50);
    let read = |s: &State| gear_page::view(s, "view", None, None).unwrap()["collection"].clone();
    let early = read(&s);
    assert_eq!(early["families"][0]["missing"], json!([]));
    let part = current(&s)
        .equipment()
        .get(Slot::Offhand)
        .unwrap()
        .part()
        .unwrap();
    assert_eq!(
        early["families"][0]["next_bonus"],
        bonus(part.pair_bonus().unwrap())
    );
    assert_eq!(early["bonus"], bonus(Bonus::default()));
    for n in 51..=59 {
        s.earn_road(stage(n)).unwrap();
    }
    s.finish_road_change().unwrap();
    let shown = read(&s);
    assert_eq!(
        shown["families"][0]["missing"],
        json!([expected_source(part.mate().unwrap())])
    );
    assert_eq!(shown["bonus"], early["bonus"]);
}

fn row<'a>(rows: &'a Value, id: ItemId) -> &'a Value {
    rows.as_array()
        .unwrap()
        .iter()
        .find(|r| r["id"] == id.get().to_string())
        .unwrap()
}

#[test]
fn обычная_вещь_вместо_части_пары_должна_показать_потерю_с_учётом_свойств_оружия() {
    let mut s = cleared(80);
    equip_part(&mut s, 50);
    equip_part(&mut s, 60);
    let blade = stage(50)
        .drops()
        .find(|d| d.spec.property.is_some())
        .unwrap();
    let weapon = s.inventory.issue(blade.spec).unwrap();
    s.inventory.equip(FOUNDER, weapon.id).unwrap();
    let before = current(&s);
    let part = before
        .equipment()
        .get(Slot::Offhand)
        .unwrap()
        .part()
        .unwrap();
    let ordinary = s
        .inventory
        .storage()
        .iter()
        .find(|i| i.slot() == part.slot() && i.part().is_none())
        .unwrap()
        .id();
    let (dir, mut game) = open(&s);
    let gear = request(&mut game, json!({"op":"gear"}));
    let bag = request(&mut game, json!({"op":"bag"}));
    let card = row(&gear["rows"], ordinary);
    assert!(card.get("part").is_none());
    let change = &card["collection_change"];
    assert_eq!(change, &row(&bag["rows"], ordinary)["collection_change"]);
    assert_eq!(change["before"]["bonus"], bonus(part.pair_bonus().unwrap()));
    assert_eq!(change["after"]["bonus"], bonus(Bonus::default()));
    assert_eq!(
        change["after"]["families"][0]["missing"],
        json!([expected_source(part)])
    );
    let mut equipped = s.clone();
    equipped.inventory.equip(FOUNDER, ordinary).unwrap();
    let after = current(&equipped);
    assert_ne!(before.basic(1, false), after.basic(1, false));
    assert_ne!(before.basic(2, false), before.attack());
    for (name, stats) in [("before", before), ("after", after)] {
        assert_eq!(
            change[name]["stats"],
            json!({"single":stats.basic(1,false),
            "group":stats.basic(2,false),"health":stats.start_hp(30)})
        );
    }
    assert_eq!(
        Library::open(dir.path())
            .unwrap()
            .slot("next-1")
            .unwrap()
            .read()
            .unwrap(),
        Some(s)
    );
}

#[test]
fn замена_оружия_должна_учитывать_надетую_пару_и_свойство_нового_клинка() {
    let mut s = cleared(80);
    equip_part(&mut s, 50);
    equip_part(&mut s, 60);
    let blade = stage(50)
        .drops()
        .find(|d| d.spec.property.is_some())
        .unwrap();
    let weapon = s.inventory.issue(blade.spec).unwrap();
    let page = gear_page::view(&s, "view", None, None).unwrap();
    let card = row(&page["slots"][Slot::Blade as usize]["items"], weapon.id);
    let before = current(&s);
    s.inventory.equip(FOUNDER, weapon.id).unwrap();
    let after = current(&s);
    assert!(after.basic(1, false) > after.attack());
    assert!(after.basic(2, false) > after.attack());
    for (i, n) in [(0, 1), (1, 2)] {
        assert_eq!(
            card["comparison"][i]["before"],
            before.basic(n, false).to_string()
        );
        assert_eq!(
            card["comparison"][i]["after"],
            after.basic(n, false).to_string()
        );
    }
}

#[test]
fn примерка_второй_части_должна_учитывать_прибавку_здоровья_только_после_замены() {
    let mut s = cleared(80);
    equip_part(&mut s, 70);
    let id = receive(&mut s, 80);
    let page = gear_page::view(&s, "view", None, None).unwrap();
    let slot = Slot::Brooch as usize;
    let card = row(&page["slots"][slot]["items"], id);
    let change = &card["collection_change"];
    assert_eq!(change["before"]["bonus"], bonus(Bonus::default()));
    assert_eq!(
        change["before"]["families"][0]["next_bonus"],
        change["after"]["bonus"]
    );
    assert_eq!(change["before"]["families"][0]["next_threshold"], 2);
    assert_eq!(change["after"]["families"][0]["next_threshold"], 4);
    assert_eq!(change["after"]["families"][0]["missing"], json!([]));
    s.inventory.equip(FOUNDER, id).unwrap();
    let actual = current(&s);
    assert!(actual.collection().bonus.health > 0);
    assert_eq!(change["after"]["stats"]["health"], actual.start_hp(30));
    assert_eq!(change["after"]["bonus"], bonus(actual.collection().bonus));
}

#[test]
fn сводка_глав_и_снаряжения_должна_следовать_выбранному_герою() {
    let mut s = cleared(120);
    let ally = HeroId::new(2).unwrap();
    s = s
        .apply(s.revision, Command::Company(Change::Join(ally)))
        .unwrap()
        .unwrap();
    for n in [50, 60, 85, 95] {
        let id = receive(&mut s, n);
        s.inventory.equip(ally, id).unwrap();
    }
    let (_dir, mut game) = open(&s);
    let founder = request(&mut game, json!({"op":"chapters"}));
    assert_eq!(founder["collection"]["families"], json!([]));
    request(
        &mut game,
        json!({"op":"select_hero","id":"2","page":"home"}),
    );
    let chapters = request(&mut game, json!({"op":"chapters"}));
    let gear = request(&mut game, json!({"op":"gear"}));
    assert_eq!(chapters["collection"], gear["collection"]);
    assert_eq!(chapters["collection"]["hero_id"], "2");
    assert_eq!(chapters["collection"]["families"][0]["count"], 4);
    assert_eq!(chapters["collection"]["families"][0]["missing"], json!([]));
    let back = request(
        &mut game,
        json!({"op":"select_hero","id":"1","page":"gear"}),
    );
    assert_eq!(back["collection"], founder["collection"]);
}

#[test]
fn надетая_часть_должна_показывать_ценность_пары_в_сумке_и_снаряжении() {
    let mut s = cleared(80);
    equip_part(&mut s, 50);
    let (_dir, mut game) = open(&s);
    let gear = request(&mut game, json!({"op":"gear"}));
    let bag = request(&mut game, json!({"op":"bag"}));
    let item = s
        .inventory
        .equipped(FOUNDER)
        .unwrap()
        .get(Slot::Offhand)
        .unwrap();
    let expected = bonus(item.part().unwrap().pair_bonus().unwrap());
    assert_eq!(gear["collection"]["bonus"], bonus(Bonus::default()));
    assert_eq!(
        gear["slots"][Slot::Offhand as usize]["worn"]["pair_bonus"],
        expected
    );
    assert_eq!(row(&bag["rows"], item.id())["pair_bonus"], expected);
    let worn = &gear["slots"][Slot::Offhand as usize]["worn"];
    assert_eq!(
        worn["thresholds"],
        row(&bag["rows"], item.id())["thresholds"]
    );
    assert_eq!(worn["thresholds"][0]["bonus"], expected);
    assert_eq!(worn["thresholds"][1]["count"], 4);
}

#[test]
fn сумка_должна_различать_две_позиции_при_получении_и_потере_бонуса() {
    use guild_systems::inventory::{ItemDef, ItemSpec, Quality};
    let part = Part::new(6).unwrap();
    let mut s = cleared(part.stage());
    equip_part(&mut s, 50);
    let id = (0..50)
        .find_map(|_| {
            s.earn_road_with_loot(stage(part.stage()))
                .unwrap()
                .items
                .into_iter()
                .find(|i| i.source.part() == Some(part))
                .map(|i| i.id)
        })
        .unwrap();
    s.finish_road_change().unwrap();
    s = s.apply(s.revision, Command::Begin).unwrap().unwrap();
    for _ in 0..3 {
        s = s
            .apply(
                s.revision,
                Command::Finish {
                    point: s.active.unwrap(),
                    won: true,
                    steps: 30,
                },
            )
            .unwrap()
            .unwrap();
    }
    let [a, b] = [2, 5].map(|base| {
        s.inventory
            .issue(ItemSpec {
                def: ItemDef::Ring,
                base,
                quality: Quality::Blue,
                property: None,
            })
            .unwrap()
            .id
    });
    s.inventory.equip_at(FOUNDER, a, Slot::Ring1).unwrap();
    s.inventory.equip_at(FOUNDER, b, Slot::Ring2).unwrap();
    for (candidate, remove) in [(id, false), (b, true)] {
        if remove {
            s.inventory.equip_at(FOUNDER, id, Slot::Ring2).unwrap();
        }
        let (_dir, mut game) = open(&s);
        let bag = request(&mut game, json!({"op":"bag"}));
        let item = row(&bag["rows"], candidate);
        let hands = &item["ring_comparisons"];
        assert_eq!(hands.as_array().unwrap().len(), 2);
        for (i, slot) in [Slot::Ring1, Slot::Ring2].into_iter().enumerate() {
            let change = &hands[i]["collection_change"];
            let mut applied = s.clone();
            applied
                .inventory
                .equip_at(FOUNDER, candidate, slot)
                .unwrap();
            let resulting = current(&applied);
            if remove && i == 0 {
                assert!(change.is_null());
            } else {
                assert_eq!(
                    change["after"]["stats"]["single"],
                    resulting.basic(1, false)
                );
                assert_eq!(
                    change["after"]["bonus"],
                    bonus(resulting.collection().bonus)
                );
                assert_ne!(change["before"]["bonus"], change["after"]["bonus"]);
            }
        }
        let forge = request(&mut game, json!({"op":"forge","key":item["key"],"slot":13}));
        assert_eq!(forge["slot"], 13);
        assert_eq!(
            forge["sharpen"]["stats"][2][1],
            hands[1]["collection_change"]["after"]["stats"]["single"]
                .as_u64()
                .unwrap()
                .to_string()
        );
    }
}
