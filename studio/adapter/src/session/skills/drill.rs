//! Проверки ответа progress через временный профиль и настоящий сеанс.
use super::{Action, Branch, Command, HeroId, Plan, Selection, Session, State, Value, json};
use guild_systems::{
    campaign::{ENCOUNTERS, FOUNDER},
    roster::company::Change,
    treasury::{Amount, Treasury},
};

// Полный профиль проходит проверку при чтении. Счётчики относятся
// к завершённым встречам, итог задаётся без запуска боя.
fn profile(slots: [u8; 5]) -> State {
    let mut s = State::new(std::num::NonZeroU128::MIN, "test", "Г", "А").unwrap();
    for _ in 0..16 {
        s = s.apply(s.revision, Command::Begin).unwrap().unwrap();
        for _ in 0..ENCOUNTERS {
            let cmd = Command::Finish {
                point: s.active.unwrap(),
                won: true,
                steps: 97,
            };
            s = s.apply(s.revision, cmd).unwrap().unwrap();
        }
    }
    let join = Command::Company(Change::Join(HeroId::new(2).unwrap()));
    s = s.apply(s.revision, join).unwrap().unwrap();
    s.skills.training = true;
    s.treasury = Treasury::from_validated(Amount { gold: 65, metal: 8 }, s.treasury.wins());
    let record = s.skills.heroes.entry(FOUNDER).or_default();
    record.mastery[2] = 12;
    record.last = Some((s.last.unwrap().attempt, ENCOUNTERS));
    s.loadouts[0].set_selection(Selection::default().with_slots(slots).unwrap());
    s
}

fn session(s: &State) -> (tempfile::TempDir, Session) {
    let dir = tempfile::tempdir().unwrap();
    let library = crate::library::Library::open(dir.path()).unwrap();
    library.insert_next("next-1", s).unwrap();
    library.select("next-1").unwrap();
    let session = Session::open(dir.path()).unwrap();
    (dir, session)
}

fn progress(s: &State) -> Value {
    let (_dir, mut session) = session(s);
    let read = session.request(json!({"op":"progress"}));
    assert_eq!(read["ok"], true);
    assert!(session.state == *s);
    read
}

fn action<'a>(read: &'a Value, id: &str) -> &'a Value {
    read["view"]["skills"]["actions"]
        .as_array()
        .unwrap()
        .iter()
        .find(|r| r["id"] == id)
        .unwrap()
}

#[test]
fn разбор_должен_учитывать_оба_места_сохраняя_первое() {
    for (slots, first) in [([1, 2, 3, 0, 0], "sweep"), ([1, 3, 2, 0, 0], "brace_hit")] {
        let s = profile(slots);
        let read = progress(&s);
        assert_eq!(read["view"]["skills"]["secondary"], first);
        assert_eq!(read["view"]["battle_set"]["slots"][1], first);
        assert_eq!(action(&read, "sweep")["selected"], true);
        assert_eq!(action(&read, "brace_hit")["selected"], true);
        assert_eq!(
            action(&read, "assault")["sweep_pair"],
            json!({"before":[3,1],"after":[3,3]})
        );
    }
}

#[test]
fn разбор_не_должен_считать_резерв_выбором() {
    let mut s = profile([1, 3, 0, 0, 0]);
    for reserve in [0, 1] {
        s.loadouts[0].restore_reserves([reserve, 0, 0]).unwrap();
        let read = progress(&s);
        assert_eq!(
            read["view"]["skills"]["reserve"],
            if reserve == 1 { "sweep" } else { "none" }
        );
        assert_eq!(action(&read, "sweep")["selected"], false);
        assert!(action(&read, "assault").get("sweep_pair").is_none());
    }
}

fn paid_profile() -> State {
    let mut s = profile([1, 3, 2, 0, 0]);
    Plan::new(&s, &s.skills, FOUNDER, Action::GuildDrill)
        .unwrap()
        .apply(&mut s)
        .unwrap();
    s
}

#[test]
fn разбор_должен_отличать_оплату_от_личного_выбора() {
    let mut s = paid_profile();
    let paid = progress(&s);
    assert_eq!(action(&paid, "assault")["available"], true);
    assert!(action(&paid, "assault")["sweep_pair"].is_object());
    Plan::new(&s, &s.skills, FOUNDER, Action::Branch(Branch::Assault))
        .unwrap()
        .apply(&mut s)
        .unwrap();
    let selected = progress(&s);
    assert_eq!(action(&selected, "assault")["selected"], true);
    assert!(action(&selected, "assault").get("sweep_pair").is_none());
    assert_eq!(
        selected["view"]["battle_set"]["slots"],
        paid["view"]["battle_set"]["slots"]
    );
}

#[test]
fn разбор_не_должен_давать_ключ_занятому_участнику() {
    let s = paid_profile();
    let command = crate::session::atlas::begin(&s, "send").unwrap();
    let busy = s.apply(s.revision, command).unwrap().unwrap();
    let read = progress(&busy);
    assert_eq!(action(&read, "assault")["key"], "");
    assert_eq!(action(&read, "assault")["available"], false);
    assert!(action(&read, "assault")["sweep_pair"].is_object());
}

#[test]
fn разбор_не_должен_переходить_к_другому_участнику() {
    let s = profile([1, 3, 2, 0, 0]);
    let (_dir, mut game) = session(&s);
    let first = game.request(json!({"op":"progress"}));
    assert!(action(&first, "assault")["sweep_pair"].is_object());
    let other = game.request(json!({"op":"select_hero","id":"2","page":"progress"}));
    assert_eq!(other["view"]["hero_id"], "2");
    assert_eq!(action(&other, "sweep")["selected"], false);
    assert!(action(&other, "assault").get("sweep_pair").is_none());
    assert!(game.state == s);
}
