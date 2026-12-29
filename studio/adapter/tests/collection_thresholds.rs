//! Контрольные повторы на отдельной кампании 3. Вещи получаем из выдачи
//! глав, обычные перчатки для сравнения берём из таблицы вылазок.
use guild_studio::{
    domain::{
        campaign::{Command, FOUNDER, State},
        chapters::Stage,
        drops,
        ids::HeroId,
        inventory::{ItemDef, Slot},
        roster::company::Change,
        stats::stats,
    },
    library::Library,
    session::Session,
    store::Store,
    transfer,
};
use serde_json::{Value, json};

fn stage(n: u8) -> Stage {
    Stage::new(n).unwrap()
}

fn prepared() -> State {
    let mut s = State::new(3.try_into().unwrap(), "r02", "Тест", "Основатель").unwrap();
    for n in 1..=120 {
        if stage(n).local() == 1 && n > 1 {
            s.trails.chapters.advance().unwrap();
        }
        let reward = s.earn_road_with_loot(stage(n)).unwrap();
        if let Some(item) = reward.items.first() {
            let slot = if n == 100 {
                Slot::Ring2
            } else {
                item.spec.def.slot()
            };
            s.inventory.equip_at(FOUNDER, item.id, slot).unwrap();
        }
    }
    // Надеваем две пары II, обычное оружие, доспех и сапоги.
    // Части III остаются на складе до сравнения.
    for (n, line) in [
        (50, 1),
        (60, 1),
        (70, 1),
        (80, 1),
        (85, 0),
        (95, 0),
        (105, 0),
        (115, 0),
        (50, 2),
        (90, 2),
        (100, 2),
    ] {
        let row = stage(n).drops().nth(line).unwrap();
        let id = (0..50)
            .find_map(|_| {
                let r = s.earn_road_with_loot(stage(n)).unwrap();
                r.items
                    .into_iter()
                    .find(|i| i.spec == row.spec && i.source == row.source)
                    .map(|i| i.id)
            })
            .unwrap();
        if line != 0 {
            s.inventory.equip(FOUNDER, id).unwrap();
        }
    }
    let spec = drops::table(2, 0)
        .unwrap()
        .entries()
        .iter()
        .find(|(spec, _)| spec.def == ItemDef::Gloves && spec.base == 4)
        .unwrap()
        .0;
    let gloves = s.inventory.issue(spec).unwrap();
    s.inventory.equip(FOUNDER, gloves.id).unwrap();
    s.finish_road_change().unwrap();
    s
}

fn outfit(base: &State, codes: &[u8]) -> State {
    let mut s = base.clone();
    for &code in codes {
        let id = s
            .inventory
            .storage()
            .iter()
            .find(|i| i.part().is_some_and(|p| p.code() == code))
            .unwrap()
            .id();
        s.inventory.equip(FOUNDER, id).unwrap();
    }
    s.finish_road_change().unwrap();
    s
}

fn repeat(s: &State, n: u8) -> Value {
    let dir = tempfile::tempdir().unwrap();
    let library = Library::open(dir.path()).unwrap();
    Store::open(&dir.path().join("next-1"))
        .unwrap()
        .initialize(s)
        .unwrap();
    library.select("next-1").unwrap();
    let mut client = Session::open(dir.path()).unwrap();
    let map = client.request(json!({"op":"chapters"}));
    let mut result = client.request(json!({"op":"chapter","key":map["view"]["key"],
        "order":{"kind":"repeat","stage":n,"count":1}}));
    assert_eq!(result["page"], "chapters", "{}", result["error"]);
    result["view"]["receipt"]["last"].take()
}

fn outcome(s: &State, n: u8) -> (bool, u64) {
    let battle = repeat(s, n);
    assert!(matches!(battle["status"].as_str(), Some("win" | "fallen")));
    (battle["status"] == "win", battle["ticks"].as_u64().unwrap())
}

#[test]
fn первая_четвёрка_должна_спасти_на_одном_рубеже_ценой_поражения_на_другом() {
    let mut base = prepared();
    // Два урока атаки, одиннадцать занятых мест. На обеих аренах
    // меняются только обычные клинок и перчатки на части первой семьи.
    for slot in [
        Slot::Boots,
        Slot::Chest,
        Slot::Seal,
        Slot::Relic,
        Slot::Ring2,
    ] {
        let id = base
            .inventory
            .equipped(FOUNDER)
            .unwrap()
            .get(slot)
            .unwrap()
            .id();
        base.inventory.unequip(FOUNDER, id).unwrap();
    }
    for _ in 0..2 {
        base.train_road(0).unwrap();
    }
    base.finish_road_change().unwrap();
    let full = outfit(&base, &[3, 4]);
    let results = [&base, &full].map(|s| [110, 120].map(|n| outcome(s, n)));
    assert_eq!(
        results,
        [[(true, 317), (false, 253)], [(false, 342), (true, 437)]]
    );
}

#[test]
fn вторая_четвёрка_должна_ускорить_повтор_после_переноса() {
    let base = prepared();
    assert_eq!(base.progress.level(), 12);
    let full = outfit(&base, &[11, 12]);
    let dir = tempfile::tempdir().unwrap();
    let path = dir.path().join("copy.glstudio");
    transfer::export_new(&path, &full).unwrap();
    let (copy, version) = transfer::preview(&path).unwrap();
    assert_eq!(version, 8);
    assert_eq!(copy, full);
    assert_eq!(outcome(&base, 120), (true, 377));
    assert_eq!(outcome(&copy, 120), (true, 317));
}

#[test]
fn эффект_первой_четвёрки_должен_работать_в_отряде_только_у_владельца() {
    let mut base = prepared();
    for n in 121..=200 {
        if stage(n).local() == 1 {
            base.trails.chapters.advance().unwrap();
        }
        base.earn_road(stage(n)).unwrap();
    }
    base.finish_road_change().unwrap();
    let ally = HeroId::new(2).unwrap();
    base = base
        .apply(base.revision, Command::Company(Change::Join(ally)))
        .unwrap()
        .unwrap();
    base.trails.chapters.line.push(ally);
    base.finish_road_change().unwrap();
    let full = outfit(&base, &[3, 4]);
    let battle = repeat(&full, 180);
    let unchanged = repeat(&base, 180);
    assert_eq!(unchanged["status"], "fallen");
    assert_eq!(battle["status"], "win");
    assert_eq!(battle["heroes"].as_array().unwrap().len(), 2);
    assert_eq!(battle["heroes"][1], unchanged["heroes"][1]);
    let founder = stats(full.inventory.equipped(FOUNDER).unwrap(), &full.progress);
    assert_eq!(founder.collection().counts, [4, 2, 0, 0, 0, 0]);
}
