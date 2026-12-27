use super::*;
use crate::{campaign::FOUNDER, inventory::Inventory};

#[test]
fn прежние_номера_ячеек_должны_сохраниться() {
    let known = Selection {
        secondary: Some(Secondary::Sweep),
        passive: Some(Passive::Vigor),
        branch: Some(Branch::Defense),
    };
    assert_eq!(known.ids(), [1, 2, 2]);
    assert_eq!(Selection::from_ids([1, 2, 2]), Ok(known));
    assert_eq!(Selection::from_ids([0; 3]), Ok(Selection::default()));
    assert!(Selection::from_ids([0, 5, 0]).is_err());
}

#[test]
fn прежний_зачёт_не_должен_создавать_школы() {
    let mut book = Book::default();
    book.credit(FOUNDER, 1, 1, [2, 1, 0, 0], Selection::default())
        .unwrap();
    assert!(book.schools.is_empty());
    assert_eq!(book.record(FOUNDER).mastery, [2, 1, 0, 0]);
}

#[test]
fn неверная_школа_не_должна_оставить_частичный_зачёт() {
    let mut book = Book::default();
    assert!(
        book.credit_with_schools(FOUNDER, 1, 1, [1, 0, 0, 0], [0, 1], Selection::default())
            .is_err()
    );
    assert_eq!(book, Book::default());
}

#[test]
fn сменные_приёмы_должны_делить_предел_одного_зала() {
    let sets = Loadouts::migrate(FOUNDER, &Inventory::new(FOUNDER)).unwrap();
    let mut book = Book {
        training: true,
        ..Default::default()
    };
    book.schools.nodes[0] = true;
    book.credit(
        FOUNDER,
        1,
        1,
        [0, 0, 3, 0],
        Selection::from_ids([1, 0, 0]).unwrap(),
    )
    .unwrap();
    book.schools.uses_by_hero.insert(FOUNDER, [1, 0]);
    assert!(book.validate(&[sets], 1).is_err());
}
