use super::*;
use guild_systems::chapters::{Farm, Stage};

fn road(limit: u128, completed: u16) -> State {
    let mut s = recruited_in(135.try_into().unwrap());
    for stage in 1..=completed {
        s.earn_road(Stage::new(stage).unwrap()).unwrap();
    }
    s.finish_road_change().unwrap();
    with_free_ids(s, limit)
}

fn reward(s: &mut State) -> Result<(), &'static str> {
    s.earn_road(Stage::new(10).unwrap())?;
    s.finish_road_change().unwrap();
    Ok(())
}

fn settle(mut s: State) -> State {
    for _ in 0..3 {
        s = results(&s).settle(&s).unwrap();
    }
    decode(&encode(&s).unwrap()).unwrap()
}

#[test]
fn немедленная_выдача_не_должна_занять_номер_группы() {
    let mut s = assign(road(1, 9), 2);
    let before = s.clone();
    assert!(reward(&mut s).is_err());
    assert_eq!(s, before);
    assert_eq!(settle(s).inventory.last_item_id().get(), u128::MAX);
}

#[test]
fn двух_номеров_должно_хватить_на_этап_и_поход_в_любом_порядке() {
    for first in [true, false] {
        let mut s = assign(road(2, 9), 2);
        if first {
            reward(&mut s).unwrap();
        }
        let mut end = settle(s);
        if !first {
            reward(&mut end).unwrap();
        }
        assert_eq!(end.inventory.last_item_id().get(), u128::MAX);
        assert_eq!(decode(&encode(&end).unwrap()).unwrap(), end);
    }
}

#[test]
fn выдача_по_сроку_не_должна_занимать_номер_одиночного_похода() {
    for free in [1, 2] {
        let mut s = road(free, 10);
        use guild_systems::inventory::Inventory;
        let old = Inventory::migrate(FOUNDER, (1, 3), [(50, 100)]).unwrap();
        let mut stock = s.inventory.storage().to_vec();
        stock.extend_from_slice(old.storage());
        s.inventory = Inventory::restore(
            s.inventory.last_item_id(),
            s.inventory.heroes().map(|(h, e)| (h, e.clone())),
            stock,
        )
        .unwrap();
        s.inventory
            .equip(HeroId::new(2).unwrap(), old.last_item_id())
            .unwrap();
        let mut s = s.apply(s.revision, Command::Begin).unwrap().unwrap();
        assert!(s.trails.company.runs.is_empty());
        let farm = Farm::new(
            Stage::new(10).unwrap(),
            [HeroId::new(2), None, None, None, None],
            100,
        )
        .unwrap();
        let due = farm.next_at_ms;
        s.trails.chapters.farms.push(farm);
        s.finish_road_change().unwrap();
        let dir = tempfile::tempdir().unwrap();
        let library = crate::library::Library::open(dir.path()).unwrap();
        library.insert_next("next-1", &s).unwrap();
        library.select("next-1").unwrap();
        let mut game = Session::open(dir.path()).unwrap();
        assert_eq!(game.settle_farms(due).unwrap(), free == 2);
        if free == 1 {
            assert_eq!(game.state, s);
            assert!(game.live.farm_hold);
        } else {
            assert_eq!(game.state.inventory.last_item_id().get(), u128::MAX - 1);
        }
        assert_eq!(Session::open(dir.path()).unwrap().state, game.state);
    }
}
