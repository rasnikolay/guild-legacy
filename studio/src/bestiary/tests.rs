use super::*;
use Observation::{Move, Note, Synergy};

const A: NonZeroU128 = NonZeroU128::MIN;
const B: NonZeroU128 = NonZeroU128::MAX;
const ONE: Code = Code::MIN;
const TWO: Code = Code::new(2).unwrap();

fn catalog() -> Catalog<'static> {
    BTreeMap::from([
        (
            ONE,
            Entry {
                title: "A",
                body: Some((ONE, "A0")),
                observations: BTreeMap::from([
                    (Move(ONE), "A1"),
                    (Note(ONE), "A2"),
                    (Synergy(ONE), "A3"),
                ]),
                sources: BTreeMap::from([(ONE, "A4"), (TWO, "A5")]),
                record_id: Some(ONE),
            },
        ),
        (
            TWO,
            Entry {
                title: "B",
                body: Some((ONE, "B0")),
                observations: BTreeMap::from([(Move(ONE), "B1"), (Move(TWO), "B2")]),
                sources: BTreeMap::from([(ONE, "B3")]),
                record_id: Some(ONE),
            },
        ),
    ])
}

fn event(evidence: Evidence) -> Confirmed {
    Confirmed {
        campaign: A,
        entry: ONE,
        evidence,
    }
}

fn observed() -> Confirmed {
    event(Evidence {
        observations: BTreeSet::from([Move(ONE)]),
        ..Evidence::default()
    })
}

fn result(id: Code, ticks: u64) -> Record {
    Record {
        id,
        ticks: NonZeroU64::new(ticks).unwrap(),
    }
}

fn complete() -> Confirmed {
    event(Evidence {
        body: Some(ONE),
        observations: BTreeSet::from([Move(ONE), Synergy(ONE)]),
        sources: BTreeSet::from([TWO]),
        record: Some(result(ONE, 9)),
    })
}

fn only_move() -> Row<'static> {
    Row {
        title: "A",
        body: None,
        observations: vec!["A1"],
        sources: vec![],
        best_ticks: None,
    }
}

#[test]
fn прежний_профиль_должен_начать_без_знаний() {
    let catalog = catalog();
    let book = Bestiary::restore(A, None, &catalog);
    assert!(book.rows(A, &catalog).is_empty());
}

#[test]
fn замеченный_приём_не_должен_открывать_другие_сведения_с_тем_же_кодом() {
    let catalog = catalog();
    let mut book = Bestiary::restore(A, None, &catalog);
    book.observe(observed(), &catalog);
    assert_eq!(book.rows(A, &catalog), [only_move()]);
}

#[test]
fn источник_должен_открываться_независимо_от_описания() {
    let catalog = catalog();
    let mut book = Bestiary::restore(A, None, &catalog);
    book.observe(observed(), &catalog);
    book.observe(
        event(Evidence {
            sources: BTreeSet::from([TWO]),
            ..Evidence::default()
        }),
        &catalog,
    );
    assert_eq!(
        book.rows(A, &catalog),
        [Row {
            sources: vec!["A5"],
            ..only_move()
        }]
    );
}

#[test]
fn перенос_должен_восстановить_ровно_подтверждённые_сведения() {
    let catalog = catalog();
    let mut book = Bestiary::restore(A, None, &catalog);
    book.observe(complete(), &catalog);
    let loaded = Bestiary::restore(A, Some(book.snapshot()), &catalog);
    assert_eq!(
        loaded.rows(A, &catalog),
        [Row {
            title: "A",
            body: Some("A0"),
            observations: vec!["A1", "A3"],
            sources: vec!["A5"],
            best_ticks: NonZeroU64::new(9),
        }]
    );
}

#[test]
fn повтор_после_переноса_не_должен_накапливать_отчёты() {
    let catalog = catalog();
    let mut book = Bestiary::restore(A, None, &catalog);
    assert!(book.observe(complete(), &catalog));
    let saved = book.snapshot();
    let mut loaded = Bestiary::restore(A, Some(saved.clone()), &catalog);
    for _ in 0..100 {
        assert!(!loaded.observe(complete(), &catalog));
    }
    assert_eq!(loaded.snapshot(), saved);
}

#[test]
fn рекорд_должен_сохранить_лучшее_время_независимо_от_порядка() {
    let catalog = catalog();
    let mut book = Bestiary::restore(A, None, &catalog);
    for ticks in [9, 6, 8, 6] {
        book.observe(
            event(Evidence {
                record: Some(result(ONE, ticks)),
                ..Evidence::default()
            }),
            &catalog,
        );
    }
    assert_eq!(book.rows(A, &catalog)[0].best_ticks, NonZeroU64::new(6));
}

#[test]
fn смена_условий_рекорда_не_должна_оставлять_прежний_порог() {
    let mut catalog = catalog();
    let mut book = Bestiary::restore(A, None, &catalog);
    book.observe(complete(), &catalog);
    catalog.get_mut(&ONE).unwrap().record_id = Some(TWO);
    book.observe(
        event(Evidence {
            record: Some(result(TWO, 12)),
            ..Evidence::default()
        }),
        &catalog,
    );
    assert_eq!(book.rows(A, &catalog)[0].best_ticks, NonZeroU64::new(12));
}

#[test]
fn другая_кампания_не_должна_видеть_выдачу() {
    let catalog = catalog();
    let mut book = Bestiary::restore(A, None, &catalog);
    book.observe(complete(), &catalog);
    assert!(book.rows(B, &catalog).is_empty());
}

#[test]
fn чужой_снимок_не_должен_открывать_строки_даже_при_совпадении_вложенной_кампании() {
    let catalog = catalog();
    let saved = Snapshot {
        campaign: B,
        rows: vec![complete()],
    };
    let loaded = Bestiary::restore(A, Some(saved), &catalog);
    assert!(loaded.rows(A, &catalog).is_empty());
}

#[test]
fn чужая_строка_не_должна_менять_знания_соседней_строки_при_загрузке() {
    let catalog = catalog();
    let foreign = Confirmed {
        campaign: B,
        ..complete()
    };
    let saved = Snapshot {
        campaign: A,
        rows: vec![foreign, observed()],
    };
    let loaded = Bestiary::restore(A, Some(saved), &catalog);
    assert_eq!(loaded.rows(A, &catalog), [only_move()]);
}

#[test]
fn событие_не_должно_сохранять_код_из_соседней_строки_впрок() {
    let mut catalog = catalog();
    let mut book = Bestiary::restore(A, None, &catalog);
    let mut mixed = observed();
    mixed.evidence.observations.insert(Move(TWO));
    book.observe(mixed, &catalog);
    catalog
        .get_mut(&ONE)
        .unwrap()
        .observations
        .insert(Move(TWO), "A6");
    assert_eq!(book.rows(A, &catalog), [only_move()]);
}

#[test]
fn чтение_новой_редакции_должно_проверять_каждый_факт_заново() {
    let mut catalog = catalog();
    let mut book = Bestiary::restore(A, None, &catalog);
    book.observe(complete(), &catalog);
    let entry = catalog.get_mut(&ONE).unwrap();
    entry.body = Some((TWO, "A7"));
    entry.observations.remove(&Synergy(ONE));
    entry.sources.remove(&TWO);
    entry.record_id = Some(TWO);
    assert_eq!(book.rows(A, &catalog), [only_move()]);
}

#[test]
fn исчезновение_единственного_факта_не_должно_оставлять_заголовок() {
    let mut catalog = catalog();
    let mut book = Bestiary::restore(A, None, &catalog);
    book.observe(observed(), &catalog);
    catalog.get_mut(&ONE).unwrap().observations.clear();
    assert!(book.rows(A, &catalog).is_empty());
}

#[test]
fn восстановление_должно_отфильтровать_устаревшие_сведения_до_повторного_сохранения() {
    let mut catalog = catalog();
    let saved = Snapshot {
        campaign: A,
        rows: vec![
            complete(),
            Confirmed {
                entry: TWO,
                ..observed()
            },
        ],
    };
    catalog.remove(&TWO);
    let entry = catalog.get_mut(&ONE).unwrap();
    entry.body = None;
    entry.observations.remove(&Synergy(ONE));
    entry.sources.clear();
    entry.record_id = None;
    let loaded = Bestiary::restore(A, Some(saved), &catalog);
    assert_eq!(loaded.snapshot().rows, [observed()]);
}
