use super::*;
use crate::{
    campaign::{FOUNDER, State},
    formation::{Actor, Selection, Slots},
    growth::{PersonalChoice, PersonalProgress},
    inventory::{ItemDef, ItemSpec, Property, Quality},
    party_state::{Error as PartyError, PartyState},
    roster::JoinFact,
};
use std::num::NonZeroU128;

fn source() -> State {
    State::new(NonZeroU128::MIN, "test", "Г", "А").unwrap()
}

fn second() -> HeroId {
    HeroId::new(24).unwrap()
}

fn select(proposed: Slots) -> PartyState {
    let mut party = PartyState::migrate(&source(), 1).unwrap();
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
                proposed,
            },
        )
        .unwrap();
    party
}

fn pair(front: HeroId, back: HeroId) -> PartyState {
    select([None, Some(front), None, Some(back), None])
}

fn begin(party: &mut PartyState) -> Battle {
    party.begin(party.snapshot().version).unwrap()
}

fn enemy(hp: u32, damage: u32) -> Enemy {
    Enemy {
        target: Target { hp, shield: 0 },
        damage,
    }
}

#[test]
fn старт_должен_учесть_личную_прибавку_после_переноса() {
    let mut source = source();
    source.progress = PersonalProgress::restore(475, Some(PersonalChoice::Health)).unwrap();
    let mut party = PartyState::migrate(&source, 1).unwrap();
    let fight = Encounter::new(begin(&mut party), enemy(100, 4), 20, 10).unwrap();
    assert_eq!(
        fight.hp(FOUNDER),
        Some(20 + source.progress.bonuses().health)
    );
}

#[test]
fn одиночный_выбор_должен_оставить_только_указанного_героя_на_его_месте() {
    let mut party = select([None, None, None, None, Some(second())]);
    let mut fight = Encounter::new(begin(&mut party), enemy(100, 4), 20, 10).unwrap();
    assert_eq!(fight.hp(FOUNDER), None);
    let frame = fight.step().unwrap();
    assert!(matches!(frame.attacks.as_slice(), [(id, _)] if *id == second()));
    let counter = frame.counter.unwrap();
    assert_eq!((counter.position, counter.hero), (Position::B3, second()));
}

#[test]
fn обмен_рядами_должен_изменить_получателя_первого_удара() {
    for (front, back) in [(FOUNDER, second()), (second(), FOUNDER)] {
        let mut party = pair(front, back);
        let mut fight = Encounter::new(begin(&mut party), enemy(100, 4), 20, 10).unwrap();
        let preview = fight.next_target();
        let counter = fight.step().unwrap().counter.unwrap();
        assert_eq!(preview, Some((Position::F2, front)));
        assert_eq!(Some((counter.position, counter.hero)), preview);
        assert_eq!((fight.hp(front), fight.hp(back)), (Some(16), Some(20)));
    }
}

#[test]
fn отряд_должен_атаковать_в_порядке_строя_при_любом_порядке_характеристик() {
    let mut party = pair(second(), FOUNDER);
    let mut battle = begin(&mut party);
    battle.stats.reverse();
    let mut fight = Encounter::new(battle, enemy(100, 4), 20, 10).unwrap();
    let frame = fight.step().unwrap();
    assert!(
        frame
            .attacks
            .iter()
            .map(|(id, _)| *id)
            .eq([second(), FOUNDER])
    );
}

#[test]
fn удар_должен_учитывать_состояние_щита_в_момент_контакта() {
    let mut source = source();
    let item = source
        .inventory
        .issue(ItemSpec {
            def: ItemDef::Blade,
            base: 8,
            quality: Quality::Blue,
            property: Some(Property::Shield(4)),
        })
        .unwrap();
    source.inventory.equip(FOUNDER, item.id).unwrap();
    let mut party = PartyState::migrate(&source, 1).unwrap();
    let mut opponent = enemy(100, 4);
    opponent.target.shield = 10;
    let mut fight = Encounter::new(begin(&mut party), opponent, 20, 10).unwrap();
    let first = fight.step().unwrap().attacks[0].1;
    let second = fight.step().unwrap().attacks[0].1;
    assert_eq!(
        (first.shield_loss, first.hp_loss, second.hp_loss),
        (10, 2, 8)
    );
}

#[test]
fn после_выбытия_бой_должен_продолжиться_только_с_живым_героем() {
    let mut party = pair(second(), FOUNDER);
    let mut fight = Encounter::new(begin(&mut party), enemy(100, u32::MAX), 20, 10).unwrap();
    let first = fight.step().unwrap();
    assert!(first.finished.is_none());
    assert_eq!(fight.hp(second()), Some(0));
    assert_eq!(fight.next_target(), Some((Position::B2, FOUNDER)));
    let next = fight.step().unwrap();
    assert!(matches!(next.attacks.as_slice(), [(id, _)] if *id == FOUNDER));
    assert_eq!(next.counter.unwrap().hero, FOUNDER);
}

#[test]
fn выбытие_последнего_на_границе_лимита_должно_дать_поражение() {
    let mut party = PartyState::migrate(&source(), 1).unwrap();
    let mut fight = Encounter::new(begin(&mut party), enemy(100, 20), 20, 1).unwrap();
    assert_eq!(
        fight.step().unwrap().finished.unwrap().outcome,
        Outcome::Defeat
    );
}

#[test]
fn победа_на_границе_лимита_должна_остановить_остальные_удары() {
    let mut party = pair(FOUNDER, second());
    let mut fight = Encounter::new(begin(&mut party), enemy(1, 20), 20, 1).unwrap();
    let frame = fight.step().unwrap();
    assert_eq!(frame.finished.unwrap().outcome, Outcome::Victory);
    assert_eq!(frame.attacks.len(), 1);
    assert_eq!(frame.attacks[0].1.hp_loss, 1);
    assert!(frame.counter.is_none());
}

#[test]
fn лимит_должен_завершать_встречу_после_заданного_числа_обменов() {
    let mut party = PartyState::migrate(&source(), 1).unwrap();
    let battle = begin(&mut party);
    let ticket = battle.ticket;
    let mut fight = Encounter::new(battle, enemy(100, 4), 20, 2).unwrap();
    let first = fight.step().unwrap();
    assert_eq!((first.tick, first.finished), (0, None));
    let last = fight.step().unwrap();
    assert_eq!(last.tick, 1);
    assert_eq!(fight.hp(FOUNDER), Some(12));
    assert_eq!(
        last.finished,
        Some(Finished {
            ticket,
            outcome: Outcome::StepLimit
        })
    );
    party.leave(ticket).unwrap();
}

#[test]
fn итог_должен_вернуть_ключ_текущего_входа_после_возврата_в_бой() {
    let mut party = PartyState::migrate(&source(), 1).unwrap();
    let old = begin(&mut party);
    party.leave(old.ticket).unwrap();
    let battle = begin(&mut party);
    let ticket = battle.ticket;
    let mut fight = Encounter::new(battle, enemy(1, 4), 20, 10).unwrap();
    let result = fight.step().unwrap().finished.unwrap();
    assert_eq!(result.ticket, ticket);
    assert_eq!(party.finish(old.ticket, true), Err(PartyError::StaleBattle));
    party
        .finish(result.ticket, result.outcome == Outcome::Victory)
        .unwrap();
}

#[test]
fn следующий_шаг_не_должен_повторять_итог_или_удары() {
    let mut party = PartyState::migrate(&source(), 1).unwrap();
    let mut fight = Encounter::new(begin(&mut party), enemy(100, 4), 20, 1).unwrap();
    let last = fight.step().unwrap();
    assert!(last.finished.is_some());
    let remaining = (fight.enemy(), fight.hp(FOUNDER));
    assert_eq!(fight.next_target(), None);
    assert_eq!(fight.step(), None);
    assert_eq!((fight.enemy(), fight.hp(FOUNDER)), remaining);
}

#[test]
fn повтор_характеристик_одного_героя_не_должен_подменять_другого() {
    let mut party = pair(FOUNDER, second());
    let mut battle = begin(&mut party);
    battle.stats[1].0 = FOUNDER;
    let (ticket, error) = Encounter::new(battle, enemy(100, 4), 20, 10).unwrap_err();
    assert_eq!(error, Error::InvalidParty);
    party.leave(ticket).unwrap();
}

#[test]
fn нулевой_лимит_должен_вернуть_ключ_без_старта_расчёта() {
    let mut party = PartyState::migrate(&source(), 1).unwrap();
    let battle = begin(&mut party);
    let ticket = battle.ticket;
    assert_eq!(
        Encounter::new(battle, enemy(100, 4), 20, 0).unwrap_err(),
        (ticket, Error::InvalidLimit)
    );
    party.leave(ticket).unwrap();
}
