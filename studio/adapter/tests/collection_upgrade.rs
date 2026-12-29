//! У старой кампании v7 уже есть победы III, но только четыре исходных места.
use guild_studio::{
    domain::{
        campaign::{Command, ENCOUNTERS, FOUNDER, State},
        chapters::Stage,
        collections::Part,
        inventory::Inventory,
        salvage::Review,
    },
    store::Store,
    transfer, wire,
};
use serde_json::Value;
use std::fs;

fn prior(stage: Stage, first_win: u32) -> State {
    let mut s = State::new(1.try_into().unwrap(), "r02", "Тест", "Основатель").unwrap();
    for n in 1..=stage.number() {
        let step = Stage::new(n).unwrap();
        if n > 1 && step.local() == 1 {
            s.trails.chapters.advance().unwrap();
        }
        s.earn_road(step).unwrap();
    }
    for _ in 2..first_win {
        s.earn_road(stage).unwrap();
    }
    // До выдачи вещей в главах записывались только победы и доход.
    s.inventory = Inventory::new(FOUNDER);
    s.finish_road_change().unwrap();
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
    s
}

fn next_part(s: &State, stage: Stage) -> State {
    let mut next = s.clone();
    for _ in 0..50 {
        if !next.earn_road_with_loot(stage).unwrap().items.is_empty() {
            next.finish_road_change().unwrap();
            return next;
        }
    }
    panic!("Контрольная выдача не состоялась");
}

fn version(raw: &[u8]) -> u64 {
    serde_json::from_slice::<Value>(raw).unwrap()["format"]
        .as_u64()
        .unwrap()
}

#[test]
fn первая_часть_в_исходном_месте_должна_перевести_запись_в_v8_с_точным_резервом() {
    for (n, code, win) in [(85, 3, 18), (95, 4, 9), (105, 11, 4)] {
        let stage = Stage::new(n).unwrap();
        let original = prior(stage, win);
        let dir = tempfile::tempdir().unwrap();
        let store = Store::open(dir.path()).unwrap();
        store.initialize(&original).unwrap();
        let current = dir.path().join("studio-current.bin");
        let reserve = dir.path().join("studio-before-collections.glstudio");
        let mut raw = fs::read(&current).unwrap();
        raw.push(b'\n');
        fs::write(&current, &raw).unwrap();
        assert_eq!(version(&raw), 7);
        let old = store.read().unwrap().unwrap();
        assert_eq!(old, original);
        assert!(old.inventory.first_part().is_none());
        assert_eq!(fs::read(&current).unwrap(), raw);
        assert!(!reserve.exists());
        let next = next_part(&old, stage);
        assert_eq!(next.trails.chapters.wins[usize::from(n - 1)], win);
        assert_eq!(next.inventory.found_parts(), Part::new(code).unwrap().bit());
        store.commit(&old, &next).unwrap();
        assert_eq!(version(&fs::read(&current).unwrap()), 8, "этап {n}");
        assert_eq!(fs::read(&reserve).unwrap(), raw);
        assert_eq!(
            fs::read(dir.path().join("studio-before-equipment.glstudio")).unwrap(),
            raw
        );
        let again = Store::open(dir.path()).unwrap().read().unwrap().unwrap();
        assert_eq!(again, next);
        let first = again.inventory.first_part().unwrap();
        let review = Review::new(&again, &[first]).unwrap();
        let spent = again
            .apply(again.revision, Command::Salvage(Box::new(review)))
            .unwrap()
            .unwrap();
        store.commit(&again, &spent).unwrap();
        let spent = Store::open(dir.path()).unwrap().read().unwrap().unwrap();
        assert!(spent.inventory.item(first).is_none());
        assert_eq!(spent.inventory.found_parts(), again.inventory.found_parts());
        assert_eq!(version(&fs::read(&current).unwrap()), 8);
        let other = next_part(&spent, stage);
        store.commit(&spent, &other).unwrap();
        assert_eq!(other.inventory.first_part(), Some(first));
        assert!(other.inventory.last_item_id() > first);
        assert_eq!(
            Store::open(dir.path()).unwrap().read().unwrap(),
            Some(other)
        );
        assert_eq!(fs::read(&reserve).unwrap(), raw);
        let (saved, version) = transfer::preview(&reserve).unwrap();
        assert_eq!(version, 7);
        let copy = tempfile::tempdir().unwrap();
        let backup = Store::open(copy.path()).unwrap();
        backup.initialize(&saved).unwrap();
        let recovered = backup.read().unwrap().unwrap();
        assert_eq!(recovered, original);
        assert_eq!(next_part(&recovered, stage), next);
        assert_eq!(wire::decode(&raw).unwrap(), original);
    }
}
