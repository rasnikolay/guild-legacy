#![cfg(feature = "prototypes")]
use guild_studio::{
    book, transfer,
    wire::{self, squad::Campaign},
};
use guild_systems::{
    campaign::{Command, ENCOUNTERS, FOUNDER, State},
    formation::{Actor, Selection},
    ids::HeroId,
    inventory::{Inventory, Location, Slot},
    roster::JoinFact,
};
use std::{fs, num::NonZeroU128};
use tempfile::tempdir;

fn next(s: State, command: Command) -> State {
    s.apply(s.revision, command).unwrap().unwrap()
}

fn advance(s: State) -> State {
    let point = s.active.unwrap();
    next(
        s,
        Command::Finish {
            point,
            won: true,
            steps: 240,
        },
    )
}

fn sample() -> State {
    let mut s = State::new(NonZeroU128::MAX, "test", "Гильдия", "Участник 1").unwrap();
    s.inventory = Inventory::migrate(FOUNDER, (7, 5), [(u64::MAX, 2)]).unwrap();
    s.revision = i64::MAX as u64;
    let mut log = book::restore(&s, None);
    for _ in 0..5 {
        s = next(s, Command::Begin);
        for _ in 0..ENCOUNTERS {
            s = advance(s);
            book::observe(&s, &mut log);
        }
    }
    s.journal = Some(log.snapshot());
    s
}

#[test]
fn обратный_перенос_должен_сохранить_ряд_и_одного_владельца_награды() {
    let source = sample();
    let reward = source.last.unwrap().reward.unwrap();
    assert!(reward.id.get() > u128::from(u64::MAX));
    let dir = tempdir().unwrap();
    let first = dir.path().join("a.glstudio");
    let second = dir.path().join("b.glparty");
    let third = dir.path().join("c.glparty");
    transfer::export_new(&first, &source).unwrap();
    let bytes = fs::read(&first).unwrap();
    let mut copy = transfer::preview_squad(&first, 2).unwrap();
    let guest = HeroId::new(2).unwrap();
    assert_eq!(
        copy.party.snapshot().formation.slots(),
        [Some(FOUNDER), None, None, None, None]
    );
    copy.party
        .join(
            copy.party.snapshot().version,
            JoinFact::Confirmed {
                id: guest,
                name: "Участник 2".into(),
            },
        )
        .unwrap();
    let preview = copy
        .party
        .preview(copy.party.snapshot().version, guest, reward.id)
        .unwrap();
    copy.party.confirm(preview).unwrap();
    let slots = [None, Some(guest), None, None, Some(FOUNDER)];
    copy.party
        .select(
            copy.party.snapshot().version,
            Selection {
                actor: Actor::Player,
                expected: copy.party.snapshot().formation.slots(),
                proposed: slots,
            },
        )
        .unwrap();
    transfer::export_squad(&second, &copy).unwrap();
    let midway = transfer::preview_squad(&second, 3).unwrap();
    transfer::export_squad(&third, &midway).unwrap();
    let end = transfer::preview_squad(&third, 4).unwrap();
    let restored = end.party.snapshot();
    assert_eq!(restored.formation.slots(), slots);
    assert_eq!(
        restored.inventory.location(reward.id),
        Some(Location::Equipped(guest, Slot::Boots))
    );
    assert_eq!(
        restored
            .inventory
            .items()
            .filter(|i| i.id() == reward.id)
            .count(),
        1
    );
    assert_eq!(end.treasury(), source.treasury);
    assert_eq!(end.last(), source.last);
    assert_eq!(restored.version.revision, source.revision + 3);
    assert_eq!(restored.campaign, source.campaign);
    assert_eq!(fs::read(second).unwrap(), fs::read(third).unwrap());
    assert_eq!(fs::read(first).unwrap(), bytes);
    assert_eq!(wire::decode(&bytes).unwrap(), source);
}

#[test]
fn повторное_открытие_должно_вернуть_точную_старую_встречу() {
    let original = advance(next(sample(), Command::Begin));
    let copy = Campaign::migrate(&original, 2).unwrap();
    let data = copy.encode().unwrap();
    assert_eq!(
        Campaign::decode(&data, 3).unwrap().old_route().unwrap(),
        original
    );
}

#[test]
fn старый_просмотр_не_должен_действовать_на_перенесённой_копии() {
    let sample = sample();
    let copy = Campaign::migrate(&sample, 2).unwrap();
    let p = copy
        .party
        .preview(
            copy.party.snapshot().version,
            FOUNDER,
            sample.last.unwrap().reward.unwrap().id,
        )
        .unwrap();
    let bytes = copy.encode().unwrap();
    let mut new = Campaign::decode(&bytes, 3).unwrap();
    assert!(new.party.confirm(p).is_err());
    assert_eq!(new.encode().unwrap(), bytes);
}

#[test]
fn повторный_экспорт_не_должен_затереть_занятый_файл() {
    let folder = tempdir().unwrap();
    let path = folder.path().join("test.glparty");
    let copy = Campaign::migrate(&sample(), 2).unwrap();
    fs::write(&path, b"kept").unwrap();
    assert!(transfer::export_squad(&path, &copy).is_err());
    assert_eq!(fs::read(path).unwrap(), b"kept");
}

#[test]
fn читатель_студии_не_должен_открыть_будущий_формат() {
    let copy = Campaign::migrate(&sample(), 2).unwrap();
    assert!(wire::decode(&copy.encode().unwrap()).is_err());
}

#[test]
fn проверка_должна_заметить_повреждение_байтов() {
    let copy = Campaign::migrate(&sample(), 2).unwrap();
    let bytes =
        String::from_utf8(copy.encode().unwrap())
            .unwrap()
            .replacen("Участник 1", "Участник 3", 1);
    assert!(
        Campaign::decode(bytes.as_bytes(), 3)
            .unwrap_err()
            .contains("сумма")
    );
}
