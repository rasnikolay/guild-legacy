use super::*;
use guild_systems::{
    campaign::{FOUNDER, State},
    formation::{Actor, Selection},
    growth::PersonalChoice,
    ids::ItemId,
    inventory::{Location, Slot},
    party_state::Error,
    roster::JoinFact,
};
use std::num::NonZeroU128;

fn source() -> State {
    let mut state = State::new(NonZeroU128::MAX, "test", "Г", "А").unwrap();
    state.revision = u64::MAX - 10;
    state.progress = PersonalProgress::restore(475, Some(PersonalChoice::Health)).unwrap();
    state.inventory = Inventory::migrate(FOUNDER, (7, 9), [(u64::MAX, 5), (9, 6), (3, 4)]).unwrap();
    let stored = ItemId::new(3).unwrap();
    state.inventory.sharpen(stored).unwrap();
    state.inventory.set_pinned(stored, true).unwrap();
    state
}

fn second() -> HeroId {
    HeroId::new(u64::MAX).unwrap()
}

fn joined() -> PartyState {
    let mut party = PartyState::migrate(&source(), 4).unwrap();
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
}

fn bytes(party: &PartyState) -> Vec<u8> {
    serde_json::to_vec(&Crew::capture(party).unwrap()).unwrap()
}

fn transfer(party: &PartyState) -> PartyState {
    let crew: Crew = serde_json::from_slice(&bytes(party)).unwrap();
    crew.restore(party.snapshot().version.generation + 1)
        .unwrap()
}

#[test]
fn перенос_должен_сохранить_героя_дома_и_порядок_склада() {
    let party = joined();
    let mut expected = party.snapshot().clone();
    expected.version.generation = 5;
    assert_eq!(transfer(&party).snapshot(), &expected);
}

#[test]
fn повторный_перенос_должен_сохранить_обмен_и_назначение_в_порядке_поля() {
    let mut party = joined();
    let selection = Selection {
        actor: Actor::Player,
        expected: party.snapshot().formation.slots(),
        proposed: [None, Some(second()), None, None, Some(FOUNDER)],
    };
    party.select(party.snapshot().version, selection).unwrap();
    let battle = party.begin(party.snapshot().version).unwrap();
    party.leave(battle.ticket).unwrap();
    let mut opened = transfer(&party);
    let incoming = ItemId::new(7).unwrap();
    let preview = opened
        .preview(opened.snapshot().version, second(), incoming)
        .unwrap();
    let returned = preview.replaced().unwrap().id();
    opened.confirm(preview).unwrap();
    let restored = transfer(&opened);
    let data = restored.snapshot();
    assert_eq!(
        data.inventory.location(incoming),
        Some(Location::Equipped(second(), Slot::Blade))
    );
    assert_eq!(
        data.inventory.location(returned),
        Some(Location::Equipped(FOUNDER, Slot::Blade))
    );
    assert_eq!(data.assignments, opened.snapshot().assignments);
    assert_eq!(data.formation, party.snapshot().formation);
}

#[test]
fn перенос_должен_сохранить_счётчик_выше_оставшихся_номеров() {
    let mut state = source();
    let inventory = &state.inventory;
    state.inventory = Inventory::restore(
        ItemId::new(u128::MAX).unwrap(),
        inventory.heroes().map(|(id, gear)| (id, gear.clone())),
        inventory.storage().to_vec(),
    )
    .unwrap();
    let party = PartyState::migrate(&state, 4).unwrap();
    assert_eq!(
        transfer(&party).snapshot().inventory.last_item_id().get(),
        u128::MAX
    );
}

#[test]
fn открытие_должно_продолжить_прежнюю_попытку_без_новой_ревизии() {
    let mut state = source();
    state.active = Some(Checkpoint {
        attempt: 1,
        encounter: 2,
        completed_steps: 19,
    });
    state.trails.history = state.legacy_history().unwrap();
    let party = PartyState::migrate(&state, 4).unwrap();
    let mut restored = transfer(&party);
    restored.begin(restored.snapshot().version).unwrap();
    assert_eq!(restored.snapshot().continuation, state.active);
    assert_eq!(
        restored.snapshot().assignments,
        party.snapshot().assignments
    );
    assert_eq!(restored.snapshot().version.revision, state.revision);
}

#[test]
fn перенос_не_должен_сохранять_поколение_или_живой_билет() {
    let mut party = joined();
    let battle = party.begin(party.snapshot().version).unwrap();
    let mut restored = transfer(&party);
    assert_eq!(bytes(&restored), bytes(&party));
    let fresh = restored.begin(restored.snapshot().version).unwrap();
    assert_eq!(
        restored.finish(battle.ticket, true),
        Err(Error::StaleBattle)
    );
    restored.leave(fresh.ticket).unwrap();
}

#[test]
fn новая_попытка_после_переноса_должна_получить_следующий_номер() {
    let mut party = PartyState::migrate(&source(), 1).unwrap();
    let battle = party.begin(party.snapshot().version).unwrap();
    party.finish(battle.ticket, false).unwrap();
    let mut restored = transfer(&party);
    restored.begin(restored.snapshot().version).unwrap();
    assert_eq!(restored.snapshot().assignments.last_attempt, 2);
}

#[test]
fn открытие_не_должно_принимать_поколение_ниже_двух() {
    for generation in 0..=1 {
        assert!(
            Crew::capture(&joined())
                .unwrap()
                .restore(generation)
                .is_err()
        );
    }
}

#[test]
fn открытие_не_должно_принимать_замену_основателя_другим_героем() {
    let mut crew = Crew::capture(&joined()).unwrap();
    crew.founder = second().get();
    assert!(crew.restore(5).is_err());
}

#[test]
fn открытие_не_должно_принимать_личный_выбор_без_нужного_опыта() {
    let mut crew = Crew::capture(&joined()).unwrap();
    crew.heroes[0].growth.0 = 0;
    assert!(crew.restore(5).is_err());
}

#[test]
fn открытие_не_должно_принимать_чужого_владельца_снаряжения_дома() {
    let mut crew = Crew::capture(&joined()).unwrap();
    crew.gear[1].0 = 8;
    assert!(crew.restore(5).is_err());
}

#[test]
fn открытие_не_должно_принимать_вещь_одновременно_на_складе_и_на_герое() {
    let mut crew = Crew::capture(&joined()).unwrap();
    crew.storage.push(SavedItem::Pair(7, 9));
    assert!(crew.restore(5).is_err());
}

#[test]
fn открытие_не_должно_подменять_вещи_назначения_текущим_снаряжением() {
    let mut party = joined();
    party.begin(party.snapshot().version).unwrap();
    let mut crew = Crew::capture(&party).unwrap();
    crew.route.0.as_mut().unwrap().members[0].1[0] = "9".into();
    assert!(crew.restore(5).is_err());
}

#[test]
fn открытие_не_должно_принимать_точку_без_назначения() {
    let mut crew = Crew::capture(&joined()).unwrap();
    crew.last_attempt = 1;
    crew.route.1 = Some(Point(1, 2, 19));
    assert!(crew.restore(5).is_err());
}

#[test]
fn открытие_не_должно_принимать_повтор_героя_в_строю() {
    let mut crew = Crew::capture(&joined()).unwrap();
    crew.slots[4] = Some(FOUNDER.get());
    assert!(crew.restore(5).is_err());
}

#[test]
fn чтение_не_должно_принимать_поколение_из_файла() {
    let mut value: serde_json::Value = serde_json::from_slice(&bytes(&joined())).unwrap();
    value["generation"] = 42.into();
    assert!(serde_json::from_value::<Crew>(value).is_err());
}
