use super::*;
use guild_systems::{
    campaign::{FOUNDER, State},
    formation::Position,
    roster::JoinFact,
};
use std::num::NonZeroU128;

const PREFIX: &str = "test:7";

fn single(campaign: u128, generation: u64, revision: u64) -> PartyState {
    let mut source = State::new(NonZeroU128::new(campaign).unwrap(), "test", "Г", "А").unwrap();
    source.revision = revision;
    PartyState::migrate(&source, generation).unwrap()
}

fn join(party: &mut PartyState, id: u64) {
    party
        .join(
            party.snapshot().version,
            JoinFact::Confirmed {
                id: HeroId::new(id).unwrap(),
                name: "А".into(),
            },
        )
        .unwrap();
}

fn pair() -> PartyState {
    let mut party = single(1, 1, 1);
    join(&mut party, 2);
    party
}

fn member(screen: &Value, index: usize) -> Option<String> {
    Some(
        screen["available"][index]["key"]
            .as_str()
            .unwrap()
            .to_owned(),
    )
}

fn moved(party: &PartyState) -> [Option<String>; 5] {
    [None, member(&view(party, PREFIX), 0), None, None, None]
}

fn rejected(party: &mut PartyState, prefix: &str, keys: &[Option<String>]) {
    let before = party.clone();
    assert!(apply(party, prefix, keys).is_err());
    assert_eq!(*party, before);
}

#[test]
fn экран_должен_предложить_обоих_без_изменения_исходных_мест() {
    let screen = view(&pair(), PREFIX);
    let first = member(&screen, 0);
    assert_ne!(first, member(&screen, 1));
    assert_eq!(screen["available"].as_array().unwrap().len(), 2);
    for entry in screen["available"].as_array().unwrap() {
        assert!(!entry["role"].as_str().unwrap().trim().is_empty());
    }
    assert_eq!(screen["slots"], json!([first, null, null, null, null]));
    assert_eq!(screen["limit"], 2);
    assert_eq!(screen["locked"], false);
}

#[test]
fn обмен_рядов_должен_изменить_первую_цель_в_плане() {
    let mut party = pair();
    let screen = view(&party, PREFIX);
    let keys = [member(&screen, 0), None, None, None, member(&screen, 1)];
    apply(&mut party, PREFIX, &keys).unwrap();
    let first = party.begin(party.snapshot().version).unwrap();
    assert_eq!(
        first.plan.formation.first_target(|_| true),
        Some((Position::F1, FOUNDER))
    );
    party.finish(first.ticket, false).unwrap();

    let screen = view(&party, PREFIX);
    let swapped = [None, member(&screen, 1), None, None, member(&screen, 0)];
    apply(&mut party, PREFIX, &swapped).unwrap();
    let next = party.begin(party.snapshot().version).unwrap();
    assert_eq!(
        next.plan.formation.first_target(|_| true),
        Some((Position::F2, HeroId::new(2).unwrap()))
    );
}

#[test]
fn выбор_одного_участника_должен_сохранить_его_место_в_заднем_ряду() {
    let mut party = pair();
    let keys = [None, None, None, None, member(&view(&party, PREFIX), 1)];
    apply(&mut party, PREFIX, &keys).unwrap();
    let screen = view(&party, PREFIX);
    assert_eq!(
        screen["slots"],
        json!([null, null, null, null, member(&screen, 1)])
    );
    assert_eq!(
        party.snapshot().formation.first_target(|_| true),
        Some((Position::B3, HeroId::new(2).unwrap()))
    );
}

#[test]
fn запрос_не_должен_работать_без_префикса_сеанса() {
    let mut party = pair();
    assert_eq!(view(&party, "")["locked"], true);
    let keys = moved(&party);
    rejected(&mut party, "", &keys);
}

#[test]
fn запрос_не_должен_принимать_ключ_другого_сеанса() {
    let mut party = pair();
    let screen = view(&party, PREFIX);
    let other = view(&party, "test:70");
    let keys = [member(&screen, 0), member(&other, 1), None, None, None];
    rejected(&mut party, PREFIX, &keys);
}

#[test]
fn запрос_не_должен_принимать_ключ_другого_владельца() {
    let other = single(u128::MAX, 1, 1);
    let mut party = single(u128::MAX - 1, 1, 1);
    rejected(&mut party, PREFIX, &moved(&other));
}

#[test]
fn запрос_не_должен_подменять_участника_по_номеру_в_списке() {
    let mut party = pair();
    let mut other = single(1, 1, 1);
    join(&mut other, u64::MAX);
    let keys = [None, None, member(&view(&other, PREFIX), 1), None, None];
    rejected(&mut party, PREFIX, &keys);
}

#[test]
fn запрос_не_должен_терять_точность_поколения() {
    let old = single(1, u64::MAX - 1, 1);
    let mut party = single(1, u64::MAX, 1);
    rejected(&mut party, PREFIX, &moved(&old));
}

#[test]
fn запрос_не_должен_повторно_принимать_ключ_прошлой_ревизии() {
    let mut party = single(1, 1, u64::MAX - 2);
    let mut keys = moved(&party);
    apply(&mut party, PREFIX, &keys).unwrap();
    keys.swap(1, 4);
    rejected(&mut party, PREFIX, &keys);
}

#[test]
fn запрос_не_должен_принимать_изменённый_ключ() {
    let mut party = pair();
    let mut keys = moved(&party);
    keys[1].as_mut().unwrap().push(' ');
    rejected(&mut party, PREFIX, &keys);
}

#[test]
fn запрос_не_должен_принимать_неверное_число_мест() {
    let mut party = pair();
    let mut keys = moved(&party).to_vec();
    rejected(&mut party, PREFIX, &keys[..4]);
    keys.push(None);
    rejected(&mut party, PREFIX, &keys);
}

#[test]
fn запрос_не_должен_оставлять_строй_пустым() {
    rejected(&mut pair(), PREFIX, &[None, None, None, None, None]);
}

#[test]
fn запрос_не_должен_занимать_два_места_одним_участником() {
    let mut party = pair();
    let mut keys = moved(&party);
    keys[4] = keys[1].clone();
    rejected(&mut party, PREFIX, &keys);
}

#[test]
fn запрос_не_должен_подтверждать_неизменённый_строй() {
    let mut party = pair();
    let mut keys = moved(&party);
    keys.swap(0, 1);
    rejected(&mut party, PREFIX, &keys);
}

#[test]
fn бой_должен_запрещать_перестановку_со_свежими_ключами() {
    let mut party = pair();
    party.begin(party.snapshot().version).unwrap();
    assert_eq!(view(&party, PREFIX)["locked"], true);
    let keys = moved(&party);
    rejected(&mut party, PREFIX, &keys);
}

#[test]
fn возврат_домой_не_должен_снимать_блокировку_до_итога() {
    let mut party = pair();
    let battle = party.begin(party.snapshot().version).unwrap();
    party.leave(battle.ticket).unwrap();
    assert_eq!(view(&party, PREFIX)["locked"], true);
    let keys = moved(&party);
    rejected(&mut party, PREFIX, &keys);
}

#[test]
fn экран_не_должен_разрешать_запись_без_следующей_ревизии() {
    let mut party = single(1, 1, u64::MAX);
    assert_eq!(view(&party, PREFIX)["locked"], true);
    let keys = moved(&party);
    rejected(&mut party, PREFIX, &keys);
}

#[test]
fn запрос_не_должен_обходить_ограничение_размера_списка() {
    let mut party = pair();
    join(&mut party, 3);
    assert_eq!(view(&party, PREFIX)["locked"], true);
    let same_version = single(1, 1, party.snapshot().version.revision);
    rejected(&mut party, PREFIX, &moved(&same_version));
}
