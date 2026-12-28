use super::*;
use guild_systems::{campaign::FOUNDER, inventory::Slot, roster::company::Change};

fn apply(s: &State, command: Command) -> State {
    s.apply(s.revision, command).unwrap().unwrap()
}
fn sample(wins: u64) -> (State, Offer, [Slots; 2]) {
    let mut s = State::new(NonZeroU128::MIN, "test", "Г", "А").unwrap();
    for _ in 0..wins {
        s = apply(&s, Command::Begin);
        for _ in 0..3 {
            s = apply(
                &s,
                Command::Finish {
                    point: s.active.unwrap(),
                    won: true,
                    steps: 30,
                },
            );
        }
    }
    let b = HeroId::new(2).unwrap();
    s = apply(&s, Command::Company(Change::Join(b)));
    let offer = super::super::targets::offer(&s, "map", atlas_data::get(0, 0).unwrap()).unwrap();
    (
        s,
        offer,
        [
            [None, Some(FOUNDER), None, None, None],
            [None, None, None, None, Some(b)],
        ],
    )
}

#[test]
fn одинаковые_клинки_должны_сохранить_свои_номера_и_места() {
    let (s, o, slots) = sample(6);
    let r = Review::new(&s, &o, slots).unwrap();
    let v = r.view();
    assert_eq!(v["allowed"], true, "{v}");
    let ids = [0, 1].map(|i| v["teams"][i]["heroes"][0]["item_ids"][0].clone());
    assert_ne!(ids[0], ids[1]);
    let [a, b] = r.commands(&s).unwrap();
    let draft = apply(&apply(&s, a), b);
    for (i, run) in draft.trails.company.runs.values().enumerate() {
        assert_eq!(run.formation.slots(), slots[i]);
        assert_eq!(run.item_ids[0].get().to_string(), ids[i]);
    }
    assert_eq!(draft.trails.company.runs.len(), 2);
    assert!(draft.trails.company.series.orders.is_empty());
    assert!(s.active.is_none());
}

#[test]
fn общий_герой_должен_мешать_только_совместной_отправке() {
    let (s, o, [a, _]) = sample(6);
    let r = Review::new(&s, &o, [a, a]).unwrap();
    let v = r.view();
    for i in 0..2 {
        assert_eq!(v["teams"][i]["reason"], "");
    }
    assert!(r.commands(&s).unwrap_err().contains(&s.founder));
}

#[test]
fn пустой_второй_отряд_должен_оставить_первую_примерку() {
    let (s, o, [a, _]) = sample(6);
    let r = Review::new(&s, &o, [a, Slots::default()]).unwrap();
    let v = r.view();
    assert_eq!(v["teams"][0]["reason"], "");
    assert_ne!(v["teams"][1]["reason"], "");
    assert!(r.commands(&s).is_err());
}

#[test]
fn обмен_между_владельцами_не_должен_сохранить_подтверждение() {
    let (mut s, o, slots) = sample(6);
    let r = Review::new(&s, &o, slots).unwrap();
    let b = HeroId::new(2).unwrap();
    let blade = |hero| {
        s.inventory
            .equipped(hero)
            .unwrap()
            .get(Slot::Blade)
            .unwrap()
            .id()
    };
    let (left, right) = (blade(FOUNDER), blade(b));
    s.inventory.exchange(FOUNDER, b, left, Some(right)).unwrap();
    let before = s.clone();
    let message = r.commands(&s).unwrap_err();
    assert!(message.contains(&format!("№{}", left.get())), "{message}");
    assert_eq!(s, before);
}

#[test]
fn занятость_второго_должна_отменить_старое_назначение() {
    let (s, o, slots) = sample(6);
    let r = Review::new(&s, &o, slots).unwrap();
    let [_, second] = r.commands(&s).unwrap();
    let busy = apply(&s, second);
    let before = busy.clone();
    let message = r.commands(&busy).unwrap_err();
    assert!(
        message.contains("Отряд 2") && message.contains("походе"),
        "{message}"
    );
    assert_eq!(busy, before);
}

#[test]
fn отказ_второй_отправки_не_должен_создать_первый_поход() {
    let (s, o, slots) = sample(1);
    let before = s.clone();
    let r = Review::new(&s, &o, slots).unwrap();
    assert!(r.commands(&s).unwrap_err().contains("по очереди"));
    assert_eq!(s, before);
}

#[test]
fn победа_на_другом_пути_не_должна_открыть_двойную_отправку() {
    let (s, _, slots) = sample(6);
    let o = super::super::targets::offer(&s, "map", atlas_data::get(1, 0).unwrap()).unwrap();
    assert!(
        Review::new(&s, &o, slots)
            .unwrap()
            .commands(&s)
            .unwrap_err()
            .contains("победите")
    );
}
