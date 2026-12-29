use super::*;
use crate::{campaign::FOUNDER, inventory::Inventory};

#[test]
fn прежние_номера_ячеек_должны_сохраниться() {
    let known = Selection {
        belt: None,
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

fn training() -> (State, Book) {
    let mut state = State::new(std::num::NonZeroU128::MIN, "test", "Г", "А").unwrap();
    state.treasury = crate::treasury::Treasury::from_validated(Amount { gold: 30, metal: 4 }, 6);
    (
        state,
        Book {
            training: true,
            ..Default::default()
        },
    )
}

#[test]
fn коды_новых_школ_должны_сохранять_порядок_ячеек() {
    let watch = Selection {
        belt: None,
        secondary: Some(Secondary::Cover),
        passive: Some(Passive::FormationGuard),
        branch: Some(Branch::Warden),
    };
    let breach = Selection {
        belt: None,
        secondary: Some(Secondary::Sunder),
        passive: Some(Passive::Focus),
        branch: Some(Branch::Breaker),
    };
    for (id, choice) in [(3, watch), (4, breach)] {
        assert_eq!(choice.ids(), [id; 3]);
        assert_eq!(Selection::from_ids([id; 3]), Ok(choice));
    }
}

#[test]
fn покупка_одной_школы_должна_оставить_точный_дефицит_до_второй() {
    let (mut state, mut book) = training();
    let first = Plan::new(&state, &book, FOUNDER, Action::Watch).unwrap();
    first.confirm(&mut state, &mut book).unwrap();
    assert_eq!(state.treasury.balance(), Amount { gold: 12, metal: 1 });
    let next = Plan::new(&state, &book, FOUNDER, Action::Breach).unwrap();
    assert_eq!(next.missing(), Amount { gold: 12, metal: 1 });
    for _ in 0..2 {
        state.treasury = state.treasury.after_victory(6).unwrap();
    }
    state.treasury = state.treasury.after_salvage(1).unwrap();
    let ready = Plan::new(&state, &book, FOUNDER, Action::Breach).unwrap();
    ready.confirm(&mut state, &mut book).unwrap();
    assert_eq!(book.schools.nodes, [true, true]);
    assert_eq!(state.treasury.balance(), Amount::default());
}

#[test]
fn школу_не_должны_повторно_оплачивать_за_спутника() {
    use crate::{campaign::Command, roster::company::Change};
    let other = HeroId::new(2).unwrap();
    let initial = State::new(std::num::NonZeroU128::MIN, "test", "Г", "А").unwrap();
    let mut s = initial
        .apply(initial.revision, Command::Company(Change::Join(other)))
        .unwrap()
        .unwrap();
    let (funded, mut book) = training();
    s.treasury = funded.treasury;
    let old = Plan::new(&s, &book, other, Action::Breach).unwrap();
    Plan::new(&s, &book, FOUNDER, Action::Breach)
        .unwrap()
        .confirm(&mut s, &mut book)
        .unwrap();
    assert!(old.confirm(&mut s, &mut book).is_err());
    let active = Plan::new(&s, &book, other, Action::Secondary(Secondary::Sunder)).unwrap();
    active.confirm(&mut s, &mut book).unwrap();
    assert_eq!(s.loadouts[0].selection(), Selection::default());
    assert_eq!(s.loadouts[1].selection().secondary, Some(Secondary::Sunder));
    assert_eq!(s.treasury.balance(), Amount { gold: 6, metal: 2 });
}

#[test]
fn школа_должна_требовать_тренировку_даже_при_полной_казне() {
    let (s, _) = training();
    for action in [Action::Watch, Action::Breach] {
        let plan = Plan::new(&s, &Book::default(), FOUNDER, action).unwrap();
        assert_eq!(plan.reason(), Some("Сначала откройте тренировку."));
    }
}

#[test]
fn зачёт_школы_должен_делить_с_прежними_приёмами_одну_отметку_зала() {
    let (_, mut book) = training();
    book.schools.nodes[0] = true;
    let selection = Selection::from_ids([3, 0, 0]).unwrap();
    assert!(
        book.credit_with_schools(FOUNDER, 1, 1, [2, 1, 0, 0], [9, 0], selection)
            .unwrap()
    );
    assert!(!book.credit(FOUNDER, 1, 1, [2, 1, 0, 0], selection).unwrap());
    assert!(
        !book
            .credit_with_schools(FOUNDER, 1, 1, [2, 1, 0, 0], [1, 0], selection)
            .unwrap()
    );
    assert_eq!(book.schools.uses(FOUNDER), [3, 0]);
    assert_eq!(book.record(FOUNDER).mastery, [2, 1, 0, 0]);
}

#[test]
fn ветвь_должна_требовать_владение_своим_приёмом_и_личный_уровень() {
    let (mut s, mut book) = training();
    book.guild_drill = true;
    book.schools.nodes = [true, true];
    let choice = Selection::from_ids([3, 3, 0]).unwrap();
    for n in 1..=4 {
        book.credit_with_schools(FOUNDER, n, 1, [0; 4], [3, 0], choice)
            .unwrap();
    }
    let watch = Action::Branch(Branch::Warden);
    assert_eq!(
        Plan::new(&s, &book, FOUNDER, watch).unwrap().reason(),
        Some("Нужен 5-й уровень героя.")
    );
    s.progress.gain_experience(400).unwrap();
    assert!(
        Plan::new(&s, &book, FOUNDER, Action::Branch(Branch::Breaker))
            .unwrap()
            .reason()
            .is_some()
    );
    Plan::new(&s, &book, FOUNDER, watch)
        .unwrap()
        .confirm(&mut s, &mut book)
        .unwrap();
    assert_eq!(s.loadouts[0].selection().branch, Some(Branch::Warden));
    assert_eq!(book.schools.uses(FOUNDER), [12, 0]);
}

#[test]
fn закрытый_приём_не_должен_попадать_в_запасной_набор() {
    let (mut s, book) = training();
    let mut set = s.loadouts[0].get(Preset::First).clone();
    set.name = "Запас".into();
    set.selection = Selection::from_ids([0, 4, 0]).unwrap();
    s.loadouts[0]
        .save(Preset::Second, set, &s.inventory)
        .unwrap();
    assert!(
        book.validate_roster(&s.loadouts, &s.roster().unwrap())
            .is_err()
    );
}

#[test]
fn пробой_не_должен_переносить_лишнее_усиление_в_здоровье() {
    let choice = Selection::from_ids([4, 4, 0]).unwrap();
    assert_eq!(choice.sunder_preview(8, 12), (12, 4));
    assert_eq!(choice.sunder_preview(8, 0), (0, 10));
    assert_eq!(
        Selection::from_ids([4; 3]).unwrap().sunder_preview(8, 12),
        (12, 8)
    );
}

#[test]
fn смена_специализации_должна_сохранять_личное_владение_обеих_школ() {
    let (mut s, mut book) = training();
    s.progress.gain_experience(400).unwrap();
    book.schools.nodes = [true, true];
    book.guild_drill = true;
    for (code, start) in [(3, 1), (4, 5)] {
        let selection = Selection::from_ids([code, code, 0]).unwrap();
        let uses = if code == 3 { [3, 0] } else { [0, 3] };
        for n in start..start + 4 {
            book.credit_with_schools(FOUNDER, n, 1, [0; 4], uses, selection)
                .unwrap();
        }
    }
    for branch in [Branch::Warden, Branch::Breaker, Branch::Warden] {
        let change = Plan::new(&s, &book, FOUNDER, Action::Branch(branch)).unwrap();
        change.confirm(&mut s, &mut book).unwrap();
        assert_eq!(s.loadouts[0].selection().branch, Some(branch));
    }
    assert_eq!(book.schools.uses(FOUNDER), [12, 12]);
    assert_eq!(s.treasury.balance(), Amount { gold: 30, metal: 4 });
    book.validate_roster(&s.loadouts, &s.roster().unwrap())
        .unwrap();
}
