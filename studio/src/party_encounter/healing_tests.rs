use super::*;
use crate::{
    campaign::{FOUNDER, State},
    formation::{Actor, Selection, Slots},
    growth::{PersonalChoice, PersonalProgress},
    party_state::PartyState,
    roster::JoinFact,
};
use std::num::NonZeroU128;

fn second() -> HeroId {
    HeroId::new(24).unwrap()
}

fn solo() -> Slots {
    [None, None, None, None, Some(second())]
}

fn pair() -> Slots {
    [None, Some(second()), None, None, Some(FOUNDER)]
}

fn encounter(slots: Slots, base_hp: u32, limit: u64) -> Encounter {
    let mut source = State::new(NonZeroU128::MIN, "test", "Г", "А").unwrap();
    source.progress = PersonalProgress::restore(475, Some(PersonalChoice::Health)).unwrap();
    let mut party = PartyState::migrate(&source, 1).unwrap();
    party
        .join(
            party.snapshot().version,
            JoinFact::Confirmed {
                id: second(),
                name: "Б".into(),
            },
        )
        .unwrap();
    party
        .select(
            party.snapshot().version,
            Selection {
                actor: Actor::Player,
                expected: party.snapshot().formation.slots(),
                proposed: slots,
            },
        )
        .unwrap();
    let mut battle = party.begin(party.snapshot().version).unwrap();
    battle.stats.reverse();
    let enemy = Enemy {
        target: Target {
            hp: u32::MAX,
            shield: 0,
        },
        damage: 1,
    };
    Encounter::new(battle, enemy, base_hp, limit).unwrap()
}

fn third_step(fight: &mut Encounter) -> Frame {
    fight.step().unwrap();
    fight.step().unwrap();
    fight.step().unwrap()
}

#[test]
fn без_назначения_отряд_не_должен_лечиться() {
    let mut fight = encounter(pair(), 20, 10);
    assert!(third_step(&mut fight).heals.is_empty());
    assert_eq!(fight.hp(second()), Some(17));
}

#[test]
fn герой_вне_строя_не_должен_заменять_выбранного_лечащего() {
    let mut fight = encounter(solo(), 20, 10);
    fight.set_healer(second()).unwrap();
    assert_eq!(fight.set_healer(FOUNDER), Err(Error::InvalidHealer));
    assert_eq!(third_step(&mut fight).heals, [(second(), 2)]);
}

#[test]
fn назначение_лечащего_не_должно_проходить_после_первого_шага() {
    let mut fight = encounter(solo(), 20, 10);
    fight.step().unwrap();
    assert_eq!(fight.set_healer(second()), Err(Error::AlreadyStarted));
    fight.step().unwrap();
    assert!(fight.step().unwrap().heals.is_empty());
}

#[test]
fn одиночный_герой_должен_лечиться_каждый_третий_шаг() {
    let mut fight = encounter(solo(), 20, 10);
    fight.set_healer(second()).unwrap();
    for tick in 0..9 {
        let frame = fight.step().unwrap();
        assert_eq!(frame.tick, tick);
        if matches!(tick, 2 | 5 | 8) {
            assert_eq!(frame.heals, [(second(), 2)]);
        } else {
            assert!(frame.heals.is_empty());
        }
    }
    assert_eq!(fight.hp(second()), Some(17));
}

#[test]
fn лечение_из_любого_ряда_должно_вернуть_здоровье_обоим_в_порядке_мест() {
    for healer in [second(), FOUNDER] {
        let mut fight = encounter(pair(), 20, 10);
        fight.set_healer(healer).unwrap();
        // Обычный удар до выбытия переднего бойца не ранит заднего.
        let back_hp = fight.hp(FOUNDER).unwrap();
        fight.fighters[1].target.hit(1);
        let frame = third_step(&mut fight);
        let counter = frame.counter.unwrap();
        assert_eq!(
            (counter.position, counter.contact.remaining.hp),
            (Position::F2, 17)
        );
        assert_eq!(frame.heals, [(second(), 2), (FOUNDER, 1)]);
        assert_eq!(fight.hp(second()), Some(19));
        assert_eq!(fight.hp(FOUNDER), Some(back_hp));
    }
}

#[test]
fn полное_здоровье_не_должно_давать_нулевую_запись_или_переполнение() {
    let mut fight = encounter(pair(), u32::MAX, 10);
    fight.set_healer(FOUNDER).unwrap();
    assert_eq!(third_step(&mut fight).heals, [(second(), 2)]);
    assert_eq!(fight.hp(FOUNDER), Some(u32::MAX));
}

#[test]
fn лечение_после_смены_цели_не_должно_воскрешать_выбывшего() {
    let mut fight = encounter(pair(), 2, 10);
    fight.set_healer(FOUNDER).unwrap();
    let frame = third_step(&mut fight);
    assert_eq!(frame.counter.unwrap().position, Position::B3);
    assert_eq!(frame.heals, [(FOUNDER, 1)]);
    assert_eq!(fight.hp(second()), Some(0));
}

#[test]
fn гибель_лечащего_от_ответа_должна_отменить_лечение_на_этом_же_шаге() {
    let mut fight = encounter(pair(), 3, 10);
    fight.set_healer(second()).unwrap();
    let wounded = fight.fighters[1].target.hit(2).remaining.hp;
    let frame = third_step(&mut fight);
    assert!(frame.finished.is_none());
    assert!(frame.heals.is_empty());
    assert_eq!(fight.hp(FOUNDER), Some(wounded));
}

#[test]
fn достижение_лимита_должно_завершать_бой_без_лечения() {
    let mut fight = encounter(solo(), 20, 3);
    fight.set_healer(second()).unwrap();
    let frame = third_step(&mut fight);
    assert_eq!(frame.finished.unwrap().outcome, Outcome::StepLimit);
    assert!(frame.heals.is_empty());
    assert_eq!(fight.hp(second()), Some(17));
}

#[test]
fn победа_на_третьем_шаге_должна_оставить_героя_без_лечения() {
    let mut fight = encounter(solo(), 20, 10);
    fight.set_healer(second()).unwrap();
    fight.enemy.target.hp = 3 * fight.fighters[0].stats.basic(1, false);
    let frame = third_step(&mut fight);
    assert_eq!(frame.finished.unwrap().outcome, Outcome::Victory);
    assert!(frame.heals.is_empty());
    assert_eq!(fight.hp(second()), Some(18));
}

#[test]
fn смертельный_ответ_на_третьем_шаге_должен_привести_к_поражению() {
    let mut fight = encounter(solo(), 3, 10);
    fight.set_healer(second()).unwrap();
    let frame = third_step(&mut fight);
    assert_eq!(frame.finished.unwrap().outcome, Outcome::Defeat);
    assert!(frame.heals.is_empty());
    assert_eq!(fight.hp(second()), Some(0));
}
