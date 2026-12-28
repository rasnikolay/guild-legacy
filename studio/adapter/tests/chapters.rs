use guild_studio::{
    domain::{
        campaign::{FOUNDER, State},
        chapters::{Road, Stage, capacity},
        ids::HeroId,
    },
    store::Store,
    wire,
};
fn initial() -> State {
    State::new(1.try_into().unwrap(), "r02", "Гильдия", "Основатель").unwrap()
}
#[test]
fn вместимость_должна_включать_основателя() {
    let ids: Vec<_> = (1..=8).map(|id| HeroId::new(id).unwrap()).collect();
    for (i, n) in [1, 1, 1, 2, 3, 4, 5, 6, 7, 7].into_iter().enumerate() {
        let chapter = i as u8 + 1;
        assert_eq!(capacity(chapter), n);
        for len in 1..=8 {
            assert_eq!(Road::check_line(chapter, &ids[..len]).is_ok(), len <= n)
        }
    }
}
#[test]
fn глава_не_должна_принимать_отряд_без_основателя() {
    assert!(Road::check_line(5, &[HeroId::new(2).unwrap()]).is_err());
}
#[test]
fn глава_не_должна_учитывать_две_копии_героя() {
    assert!(Road::check_line(4, &[FOUNDER, FOUNDER]).is_err());
}
#[test]
fn незавершённый_этап_должен_блокировать_следующий() {
    let mut s = initial();
    assert!(s.earn_road(Stage::new(2).unwrap()).is_err());
    assert_eq!(s, initial());
}
#[test]
fn повтор_должен_начислить_только_обычную_добычу() {
    let mut s = initial();
    let one = Stage::new(1).unwrap();
    let (a, b) = s.earn_road(one).unwrap();
    s.finish_road_change().unwrap();
    let mut loaded = wire::decode(&wire::encode(&s).unwrap()).unwrap();
    let (c, d) = loaded.earn_road(one).unwrap();
    loaded.finish_road_change().unwrap();
    assert_eq!((c, d), one.prize(false));
    assert!(c < a);
    assert_eq!(
        (
            loaded.treasury.balance().gold,
            loaded.progress.total_experience()
        ),
        (a + c, b + d)
    );
    assert_eq!(loaded.trails.chapters.cleared(), 1);
    assert_eq!(loaded.treasury.wins(), 0);
}
#[test]
fn первая_запись_глав_должна_сохранить_прежние_байты() {
    let dir = tempfile::tempdir().unwrap();
    let store = Store::open(dir.path()).unwrap();
    let before = initial();
    let bytes = wire::encode(&before).unwrap();
    assert!(
        serde_json::from_slice::<serde_json::Value>(&bytes).unwrap()["body"]
            .get("chapters")
            .is_none()
    );
    store.initialize(&before).unwrap();
    let mut after = before.clone();
    after.earn_road(Stage::new(1).unwrap()).unwrap();
    after.finish_road_change().unwrap();
    store.commit(&before, &after).unwrap();
    assert_eq!(
        std::fs::read(dir.path().join("studio-before-chapters.glstudio")).unwrap(),
        bytes
    );
    assert_eq!(store.read().unwrap(), Some(after));
}
