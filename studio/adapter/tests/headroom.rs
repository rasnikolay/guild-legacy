use guild_profiles::MAX_BYTES;
use guild_studio::{store::Store, wire::encode};
use guild_systems::{
    campaign::{Command, ENCOUNTERS, FOUNDER, State},
    forge::{self, Action},
    inventory::Inventory,
};
use std::num::NonZeroU128;
use tempfile::{TempDir, tempdir};

const START_LIMIT: usize = MAX_BYTES - 2048;

fn apply(state: &State, command: Command) -> State {
    state.apply(state.revision, command).unwrap().unwrap()
}

fn victory(state: &State) -> Command {
    Command::Finish {
        point: state.active.unwrap(),
        won: true,
        steps: 100,
    }
}

fn home(count: u64) -> State {
    let mut state = State::new(NonZeroU128::MIN, "test", "A", "Имя").unwrap();
    let stock = (0..count).map(|i| (u64::MAX - i, u32::MAX));
    state.inventory = Inventory::migrate(FOUNDER, (1, 3), stock).unwrap();

    // Одна завершённая вылазка открывает разбор имущества.
    state = apply(&state, Command::Begin);
    for _ in 0..ENCOUNTERS {
        state = apply(&state, victory(&state));
    }
    state
}

fn size(state: &State) -> usize {
    encode(state).unwrap().len()
}

fn setup(start_size: usize) -> (TempDir, Store, State) {
    // В серии v4 каждая следующая пара занимает 20 + 10 цифр и две запятые.
    // Счётчик остаётся тем же. Остаток добираем однобайтовыми буквами.
    let extra = start_size - size(&apply(&home(2), Command::Begin));
    let mut state = home(2 + (extra / 32) as u64);
    state.guild.push_str(&"A".repeat(extra % 32));
    assert_eq!(size(&apply(&state, Command::Begin)), start_size);

    let dir = tempdir().unwrap();
    let store = Store::open(dir.path()).unwrap();
    store.initialize(&state).unwrap();
    (dir, store, state)
}

fn commit(store: &Store, state: &State, command: Command) -> State {
    let next = apply(state, command);
    store.commit(state, &next).unwrap();
    next
}

fn assert_refused(store: &Store, previous: &State, current: &State, next: &State) -> State {
    assert_eq!(
        store.commit(current, next).unwrap_err(),
        "Для записи итога освободите место на складе."
    );
    // Не выводим весь склад при несовпадении.
    let saved = store.read().unwrap().unwrap();
    assert!(&saved == current);
    assert!(store.backup().unwrap().as_ref() == Some(previous));
    saved
}

#[test]
fn начало_должно_стать_доступным_после_освобождения_места() {
    let (_dir, store, home) = setup(START_LIMIT + 1);
    let id = home.inventory.storage()[0].id();
    let pinned = commit(&store, &home, Command::Pin(id, true));
    assert!(size(&pinned) > size(&home));
    assert!(size(&apply(&pinned, Command::Begin)) > START_LIMIT);
    let current = commit(&store, &pinned, Command::Pin(id, false));
    assert!(size(&current) <= START_LIMIT);

    let start = apply(&current, Command::Begin);
    assert_eq!(size(&start), START_LIMIT + 1);
    let current = assert_refused(&store, &pinned, &current, &start);

    let preview = forge::preview(
        &current.inventory,
        &current.treasury,
        current.revision,
        id,
        Action::Salvage,
    )
    .unwrap();
    let freed = commit(&store, &current, Command::Forge(Box::new(preview)));
    let started = commit(&store, &freed, Command::Begin);
    assert!(size(&started) <= START_LIMIT);
    assert!(store.read().unwrap().as_ref() == Some(&started));
}

#[test]
fn закрепление_в_активной_попытке_не_должно_расходовать_запас_для_итога() {
    let (_dir, store, home) = setup(START_LIMIT);
    let start = commit(&store, &home, Command::Begin);
    let id = start.inventory.storage()[0].id();
    let pinned = apply(&start, Command::Pin(id, true));
    assert_eq!(pinned.active, start.active);
    assert!(size(&pinned) > START_LIMIT);
    let resumed = assert_refused(&store, &home, &start, &pinned);
    assert!(
        resumed
            .apply(resumed.revision, Command::Begin)
            .unwrap()
            .is_none()
    );
    let advanced = commit(&store, &resumed, victory(&resumed));
    assert_ne!(advanced.active, resumed.active);
    assert!(size(&advanced) > START_LIMIT);

    // У награды закрепление меняет одну цифру, не увеличивая запись.
    let reward = advanced.last.unwrap().reward.unwrap();
    let marked = commit(&store, &advanced, Command::Pin(reward.id, true));
    assert_eq!(size(&marked), size(&advanced));
    assert!(store.read().unwrap().as_ref() == Some(&marked));
}

#[test]
fn вылазка_с_запасом_ровно_2048_байт_должна_сохранить_итог() {
    let (_dir, store, home) = setup(START_LIMIT);
    let mut state = commit(&store, &home, Command::Begin);
    let attempt = state.active.unwrap().attempt;
    for _ in 0..ENCOUNTERS {
        state = commit(&store, &state, victory(&state));
    }

    let saved = store.read().unwrap().unwrap();
    assert!(size(&saved) > START_LIMIT);
    assert!(saved.active.is_none());
    let result = saved.last.unwrap();
    assert_eq!(result.attempt, attempt);
    let reward = result.reward.unwrap();
    assert_eq!(saved.inventory.item(reward.id).unwrap().issued(), reward);
}
