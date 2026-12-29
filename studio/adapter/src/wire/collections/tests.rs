use crate::{
    gear,
    library::Library,
    session::Session,
    smith, transfer,
    wire::{Envelope, decode, encode},
};
use guild_systems::{
    campaign::{Command, FOUNDER, State},
    chapters::Stage,
    collections::Part,
    ids::ItemId,
    stats::stats,
};
use serde_json::{Value, json};
use std::fs;

mod reserve;

#[cfg(feature = "prototypes")]
#[test]
fn отдельный_формат_отряда_не_должен_принимать_метки_глав() {
    use crate::wire::crew::Crew;
    use guild_systems::party_state::PartyState;
    let s = State::new(1.try_into().unwrap(), "test", "Гильдия", "Основатель").unwrap();
    let party = PartyState::migrate(&s, 2).unwrap();
    let mut copy = serde_json::to_value(Crew::capture(&party).unwrap()).unwrap();
    let marked = first();
    let mut issued = saved(&marked);
    let first = marked.inventory.first_part().unwrap();
    copy["counter"] = json!(first.get().to_string());
    copy["storage"] = json!([[row(&mut issued, first), 0]]);
    let crew: Crew = serde_json::from_value(copy).unwrap();
    assert!(crew.restore(3).is_err());
}

#[test]
fn история_обычной_вылазки_не_должна_принимать_награду_главы() {
    let s = first();
    let item = s.inventory.item(s.inventory.first_part().unwrap()).unwrap();
    assert!(crate::wire::Issue::from(item.issued()).reward().is_err());
}

fn step(s: &State, cmd: Command) -> State {
    s.apply(s.revision, cmd).unwrap().unwrap()
}

fn base() -> State {
    let mut s = State::new(1.try_into().unwrap(), "test", "Гильдия", "Основатель").unwrap();
    for n in 1..=80 {
        s.earn_road(Stage::new(n).unwrap()).unwrap();
        if n == 40 {
            s.trails.chapters.advance().unwrap();
        }
    }
    s.finish_road_change().unwrap();
    assert!(s.inventory.first_part().is_none());
    s
}

fn receive(s: &mut State, stage: u8) -> ItemId {
    let stage = Stage::new(stage).unwrap();
    for _ in 0..50 {
        let grants = s.earn_road_with_loot(stage).unwrap().items;
        if let Some(item) = grants.iter().find(|i| i.source.part().is_some()) {
            s.finish_road_change().unwrap();
            return item.id;
        }
    }
    panic!("Контрольная выдача не состоялась");
}

fn first() -> State {
    let mut s = base();
    receive(&mut s, 50);
    s
}

// Пересчёт суммы позволяет проверить именно смысл исправленного тела.
fn bytes(body: Value) -> Vec<u8> {
    let mut envelope: Envelope = serde_json::from_value(body).unwrap();
    envelope.checksum = envelope.body.checksum().unwrap();
    serde_json::to_vec(&envelope).unwrap()
}

fn saved(s: &State) -> Value {
    serde_json::from_slice(&encode(s).unwrap()).unwrap()
}

fn row(v: &mut Value, id: ItemId) -> &mut Value {
    let id = id.get().to_string();
    let item = v["body"]["storage"]
        .as_array_mut()
        .unwrap()
        .iter_mut()
        .find(|row| row[0][0] == id)
        .unwrap();
    &mut item[0]
}

fn legacy() -> State {
    // До обновления та же строка повтора выдавала обычную вещь.
    let s = first();
    let mut old = saved(&s);
    row(&mut old, s.inventory.first_part().unwrap())[5] = json!("Route");
    old["body"].as_object_mut().unwrap().remove("collections");
    let original = bytes(old);
    let restored = decode(&original).unwrap();
    assert_eq!(encode(&restored).unwrap(), original);
    restored
}

#[test]
fn прежняя_выдача_не_должна_получить_метку_при_повторе() {
    let mut s = legacy();
    assert_eq!(s.inventory.found_parts(), 0);
    let old = s.inventory.storage().to_vec();
    let id = receive(&mut s, 50);
    let s = decode(&encode(&s).unwrap()).unwrap();
    assert_eq!(s.inventory.first_part(), Some(id));
    for item in old {
        assert_eq!(s.inventory.item(item.id()), Some(&item));
        assert!(item.part().is_none());
    }
}

#[test]
fn подмена_источника_в_старом_снимке_не_должна_создать_часть() {
    let s = legacy();
    let mut forged = saved(&s);
    let id = first().inventory.first_part().unwrap();
    row(&mut forged, id)[5] = json!({"Collection":1});
    assert!(decode(&bytes(forged)).is_err());
}

#[test]
fn метка_не_должна_переехать_на_старый_экземпляр_той_же_вещи() {
    let mut s = legacy();
    let old = first().inventory.first_part().unwrap();
    let id = receive(&mut s, 50);
    assert_eq!(
        s.inventory.item(old).unwrap().issued().spec,
        s.inventory.item(id).unwrap().issued().spec
    );
    let mut forged = saved(&s);
    row(&mut forged, id)[5] = json!("Route");
    row(&mut forged, old)[5] = json!({"Collection":1});
    // Даже при подмене строки в описи номер меньше первого допустимого.
    forged["body"]["collections"][2][0][0] = json!(old.get().to_string());
    assert!(decode(&bytes(forged)).is_err());
}

#[test]
fn опись_должна_отвергать_подмену_и_дубли_действующих_номеров() {
    let s = first();
    let id = s.inventory.first_part().unwrap().get().to_string();
    for entries in [
        json!([]),
        json!([[id, 2]]),
        json!([[id, 1], [id, 1]]),
        json!([["1", 1]]),
    ] {
        let mut v = saved(&s);
        v["body"]["collections"][2] = entries;
        assert!(decode(&bytes(v)).is_err());
    }
}

#[test]
fn код_должен_совпадать_с_видом_вещи_и_действующим_каталогом() {
    let s = first();
    for code in [0, 2, 3, 9, 49, 255] {
        let mut v = saved(&s);
        row(&mut v, s.inventory.first_part().unwrap())[5] = json!({"Collection":code});
        v["body"]["collections"][2][0][1] = json!(code);
        assert!(decode(&bytes(v)).is_err());
    }
}

#[test]
fn запись_должна_отвергать_неполный_или_неверный_учёт_открытий() {
    let s = first();
    for invalid in [
        Value::Null,
        json!(["2"]),
        json!(["2", 1]),
        json!([null, 1, []]),
    ] {
        let mut v = saved(&s);
        v["body"]["collections"] = invalid;
        assert!(decode(&serde_json::to_vec(&v).unwrap()).is_err());
    }
    for mask in [0, 2, 5, 1_u64 << 48 | 1, u64::MAX] {
        let mut v = saved(&s);
        v["body"]["collections"][1] = json!(mask);
        assert!(decode(&bytes(v)).is_err());
    }
}

#[test]
fn перенос_должен_сохранить_снаряжение_склад_и_бой_при_том_же_номере() {
    let mut s = first();
    let id = s.inventory.first_part().unwrap();
    let other = receive(&mut s, 60);
    let spare = receive(&mut s, 70);
    s = step(&s, Command::Equip(id));
    s = step(&s, Command::Equip(other));
    s = step(&s, Command::Begin);
    s = step(
        &s,
        Command::SaveRoom {
            point: s.active.unwrap(),
            tick: 3,
            playback: s.playback().unwrap(),
        },
    );
    let source = tempfile::tempdir().unwrap();
    let target = tempfile::tempdir().unwrap();
    let path = source.path().join("copy.glstudio");
    let left = Library::open(source.path()).unwrap();
    left.insert_next("next-1", &s).unwrap();
    let before = left.slot("next-1").unwrap().read().unwrap().unwrap();
    transfer::export_new(&path, &before).unwrap();
    let (copy, version) = transfer::preview(&path).unwrap();
    assert_eq!(version, 8);
    let right = Library::open(target.path()).unwrap();
    right.insert_next("next-1", &copy).unwrap();
    right.select("next-1").unwrap();
    let back = right.slot("next-1").unwrap().read().unwrap().unwrap();
    assert_eq!(back, s);
    let room = back.trails.resume.as_ref().unwrap();
    assert_eq!(
        stats(&room.gear, &back.progress).collection().counts,
        [2, 0, 0, 0, 0, 0]
    );
    assert!(
        back.inventory
            .storage()
            .iter()
            .any(|i| i.id() == spare && i.part() == Part::new(9))
    );
    assert_eq!(encode(&back).unwrap(), fs::read(path).unwrap());
    Session::open(target.path()).unwrap().pulse(1).unwrap();
    assert_eq!(left.slot("next-1").unwrap().read().unwrap(), Some(s));
}

#[test]
fn сохранённый_бой_не_должен_подменять_экземпляр_отсутствующим() {
    let mut s = first();
    let id = s.inventory.first_part().unwrap();
    let removed = receive(&mut s, 50);
    s.inventory.remove_from_storage(removed).unwrap();
    s = step(&s, Command::Equip(id));
    s = step(&s, Command::Begin);
    s = step(
        &s,
        Command::SaveRoom {
            point: s.active.unwrap(),
            tick: 3,
            playback: s.playback().unwrap(),
        },
    );
    let mut v = saved(&s);
    let rows = v["body"]["room"][1][4].as_array_mut().unwrap();
    let part = rows.iter_mut().find(|r| r[0][5].is_object()).unwrap();
    part[0][0] = json!(removed.get().to_string());
    assert!(decode(&bytes(v)).is_err());
}

#[test]
fn склад_и_кузница_должны_различать_одинаковые_вещи_по_номеру() {
    let mut s = legacy();
    let old = first().inventory.first_part().unwrap();
    let new = receive(&mut s, 50);
    let s = decode(&encode(&s).unwrap()).unwrap();
    let cards = gear::view(&s, "card");
    let p = Part::new(1).unwrap();
    let rows = cards["slots"][p.slot() as usize]["items"]
        .as_array()
        .unwrap();
    let card = |id: ItemId| {
        rows.iter()
            .find(|r| r["id"] == id.get().to_string())
            .unwrap()
    };
    let forge = smith::view(&s, new, "forge").unwrap();
    assert_eq!(
        card(new)["part"],
        json!({"code":1,"family":1,"index":1,"name":"Пламя","stage":50,"slot":p.slot() as usize})
    );
    assert_eq!(forge["part"], card(new)["part"]);
    assert!(
        forge["details"]
            .as_str()
            .unwrap()
            .contains(card(new)["source"].as_str().unwrap())
    );
    assert_eq!(card(old)["quality"], card(new)["quality"]);
    assert_eq!(card(old)["source"], "Награда за вылазку");
    assert!(card(old).get("part").is_none());
    assert!(card(old).get("collection_change").is_none());
    assert!(smith::view(&s, old, "forge").unwrap().get("part").is_none());
}

fn compare(s: &State, id: ItemId) -> Value {
    let current = stats(s.inventory.equipped(FOUNDER).unwrap(), &s.progress);
    gear::inventory_card(s.inventory.item(id).unwrap(), &current, "gear", true, false)
}

#[test]
fn оценка_при_сборке_и_снятии_пары_должна_быть_симметричной() {
    let mut s = base();
    for (stage, other) in [(50, 60), (70, 80)] {
        let piece = receive(&mut s, stage);
        let mate = receive(&mut s, other);
        let spec = s.inventory.item(piece).unwrap().issued().spec;
        // Старая выдача той же базы и качества. Во втором проходе первая пара надета.
        let ordinary = s.inventory.issue(spec).unwrap().id;
        s = step(&s, Command::Equip(mate));
        s = step(&s, Command::Equip(ordinary));
        let gain = compare(&s, piece);
        let baseline = if spec.def.slot().is_attack() { 5 } else { 1 };
        let part = s.inventory.item(piece).unwrap().part().unwrap();
        let bonus = part.pair_bonus().unwrap();
        let points = 5 * (bonus.single + bonus.group) + bonus.health;
        assert_eq!(gain["score"]["before"], baseline.to_string());
        assert_eq!(gain["score"]["after"], (baseline + points).to_string());
        assert!(gain["score"]["hint"].as_str().unwrap().contains("комплект"));
        s = step(&s, Command::Equip(piece));
        let actual = stats(s.inventory.equipped(FOUNDER).unwrap(), &s.progress);
        assert_eq!(
            gain["collection_change"]["after"]["stats"],
            json!({
                "single":actual.basic(1,false),"group":actual.basic(2,false),"health":actual.start_hp(30)
            })
        );
        let loss = compare(&s, ordinary);
        assert_eq!(loss["score"]["before"], gain["score"]["after"]);
        assert_eq!(loss["score"]["after"], gain["score"]["before"]);
        assert_eq!(
            loss["collection_change"]["after"],
            gain["collection_change"]["before"]
        );
        assert_eq!(
            loss["collection_change"]["before"],
            gain["collection_change"]["after"]
        );
    }
}

#[test]
fn второй_экземпляр_не_должен_повторно_увеличить_оценку_пары() {
    let mut s = first();
    let first = s.inventory.first_part().unwrap();
    let mate = receive(&mut s, 60);
    let another = receive(&mut s, 50);
    s = step(&s, Command::Equip(first));
    s = step(&s, Command::Equip(mate));
    let row = compare(&s, another);
    assert_eq!(row["score"]["before"], "5");
    assert_eq!(row["score"]["after"], "5");
    assert_eq!(row["score"]["delta"], "0");
    assert_eq!(
        row["collection_change"]["before"],
        row["collection_change"]["after"]
    );
}
