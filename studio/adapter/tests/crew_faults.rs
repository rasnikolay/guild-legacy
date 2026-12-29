#![cfg(feature = "prototypes")]

use guild_profiles::MAX_BYTES;
use guild_studio::{
    transfer,
    wire::{self, crew::Crew, squad::Campaign},
};
use guild_systems::{
    campaign::{Command, ENCOUNTERS, FOUNDER, State},
    formation::{Actor, Selection},
    growth::{PersonalChoice, PersonalProgress},
    ids::HeroId,
    inventory::Inventory,
    party_state::Error,
    roster::JoinFact,
};
use serde_json::{Value, json};
use sha2::{Digest, Sha256};
use std::{fs, num::NonZeroU128};
use tempfile::tempdir;

fn source() -> State {
    let mut state = State::new(NonZeroU128::MAX, "test", "А", "Участник 1").unwrap();
    state.revision = i64::MAX as u64;
    state
}

fn apply(state: &State, command: Command) -> State {
    state.apply(state.revision, command).unwrap().unwrap()
}

fn win(state: &State, steps: u64) -> State {
    apply(
        state,
        Command::Finish {
            point: state.active.unwrap(),
            won: true,
            steps,
        },
    )
}

fn large_start(size: usize) -> State {
    let start = |count: u64| {
        let mut state = source();
        let stock = (0..count).map(|i| (u64::MAX - i, u32::MAX));
        state.inventory = Inventory::migrate(FOUNDER, (7, 5), stock).unwrap();
        apply(&state, Command::Begin)
    };
    // В серии v4 следующая пара занимает 20 + 10 цифр и две запятые.
    let extra = size - wire::encode(&start(2)).unwrap().len();
    let mut state = start(2 + (extra / 32) as u64);
    state.guild.push_str(&"A".repeat(extra % 32));
    assert_eq!(wire::encode(&state).unwrap().len(), size);
    state
}

fn round_trip(state: &State) -> Campaign {
    let dir = tempdir().unwrap();
    let old = dir.path().join("source.glstudio");
    let new = dir.path().join("copy.glparty");
    transfer::export_new(&old, state).unwrap();
    let migrated = transfer::preview_squad(&old, 2).unwrap();
    transfer::export_squad(&new, &migrated).unwrap();
    transfer::preview_squad(&new, 3).unwrap()
}

#[test]
fn перенос_должен_сохранить_весь_большой_склад_на_первой_точке() {
    let state = large_start(MAX_BYTES - 4096);
    let reopened = round_trip(&state);
    // Не печатаем десятки тысяч вещей при расхождении.
    assert!(reopened.old_route().unwrap() == state);
}

#[test]
fn перенос_без_запаса_для_итога_не_должен_публиковать_копию() {
    // Вход разрешён в v4 ровно с таким запасом. В v5 добавляется раздел отряда.
    let state = large_start(MAX_BYTES - 2048);
    let dir = tempdir().unwrap();
    let old = dir.path().join("source.glstudio");
    let new = dir.path().join("copy.glparty");
    transfer::export_new(&old, &state).unwrap();
    let original = fs::read(&old).unwrap();
    let migrated = Campaign::migrate(&state, 2).unwrap();
    let error = transfer::export_squad(&new, &migrated).unwrap_err();
    assert!(error.contains("места"), "{error}");
    assert_eq!(transfer::preview_squad(&old, 2).err(), Some(error));
    assert!(fs::read(old).unwrap() == original);
    assert_eq!(fs::read_dir(dir.path()).unwrap().count(), 1);
}

#[test]
fn последняя_точка_должна_допускать_итог_на_последней_ревизии() {
    let mut state = source();
    state.revision = u64::MAX - u64::from(ENCOUNTERS) - 1;
    state = apply(&state, Command::Begin);
    // Оставляем ровно по одному шагу и по одной записи на каждую следующую встречу.
    state = win(&state, u64::MAX - u64::from(ENCOUNTERS - 1));
    for _ in 2..ENCOUNTERS {
        state = win(&state, 1);
    }
    let resumed = round_trip(&state).old_route().unwrap();
    let closed = win(&resumed, 1);
    assert_eq!(closed, win(&state, 1));
    assert_eq!(closed.revision, u64::MAX);
    assert_eq!(closed.last.unwrap().steps, u64::MAX);
}

#[test]
fn обмен_не_должен_оставить_старый_маршрут_без_ревизий_для_продолжения() {
    let mut state = source();
    state.inventory = Inventory::migrate(FOUNDER, (7, 5), [(9, 6)]).unwrap();
    state.revision = u64::MAX - u64::from(ENCOUNTERS) - 1;
    let active = apply(&state, Command::Begin);
    let mut copy = round_trip(&active);
    let original = copy.encode().unwrap();
    let saved = copy.party.snapshot();
    let spare = saved.inventory.storage()[0].id();
    let preview = copy.party.preview(saved.version, FOUNDER, spare).unwrap();
    // В v4 каждая оставшаяся встреча требует отдельной записи. Отказ допустим
    // при подтверждении обмена или при проверке черновика перед публикацией.
    let bytes = match copy.party.confirm(preview) {
        Err(error) => {
            assert_eq!(error, Error::Overflow);
            assert_eq!(copy.encode().unwrap(), original);
            original
        }
        Ok(()) => copy.encode().unwrap_or(original),
    };
    let saved = Campaign::decode(&bytes, 4).unwrap().old_route().unwrap();
    assert_eq!(saved.apply(saved.revision, Command::Begin), Ok(None));
}

#[test]
fn личный_выбор_при_переносе_не_должен_добавлять_героя_или_вещи() {
    let mut state = source();
    state.progress = PersonalProgress::from_legacy(475);
    let chosen = apply(&state, Command::Choose(PersonalChoice::Health));
    let reopened = round_trip(&chosen);
    let saved = reopened.party.snapshot();
    assert_eq!(saved.roster.heroes().len(), 1);
    assert_eq!(
        saved.roster.hero(FOUNDER).unwrap().progress,
        chosen.progress
    );
    assert_eq!(saved.inventory, chosen.inventory);
    assert_eq!(saved.version.revision, chosen.revision);
}

#[test]
fn выбор_со_старой_ревизией_не_должен_отменять_перенесённую_расстановку() {
    let mut copy = Campaign::migrate(&source(), 2).unwrap();
    let before = copy.party.snapshot();
    let version = before.version;
    let initial = before.formation.slots();
    let moved = [None, None, None, None, Some(FOUNDER)];
    copy.party
        .select(
            version,
            Selection {
                actor: Actor::Player,
                expected: initial,
                proposed: moved,
            },
        )
        .unwrap();
    let bytes = copy.encode().unwrap();
    let mut reopened = Campaign::decode(&bytes, 3).unwrap();
    let mut stale = reopened.party.snapshot().version;
    assert_eq!(stale.revision, version.revision + 1);
    // Поколение и ожидаемые места актуальны. Устарела только ревизия.
    stale.revision = version.revision;
    assert_eq!(
        reopened.party.select(
            stale,
            Selection {
                actor: Actor::Player,
                expected: moved,
                proposed: initial,
            }
        ),
        Err(Error::StaleVersion)
    );
    assert_eq!(reopened.encode().unwrap(), bytes);
}

#[test]
fn просмотр_не_должен_принимать_обрыв_после_контрольной_суммы() {
    let dir = tempdir().unwrap();
    let path = dir.path().join("partial.glparty");
    let active = apply(&source(), Command::Begin);
    let mut bytes = Campaign::migrate(&active, 2).unwrap().encode().unwrap();
    assert_eq!(bytes.pop(), Some(b'}'));
    fs::write(&path, &bytes).unwrap();
    assert!(transfer::preview_squad(&path, 3).is_err());
    assert_eq!(fs::read(path).unwrap(), bytes);
}

fn joined() -> Campaign {
    let mut copy = Campaign::migrate(&source(), 2).unwrap();
    copy.party
        .join(
            copy.party.snapshot().version,
            JoinFact::Confirmed {
                id: HeroId::new(2).unwrap(),
                name: "Участник 2".into(),
            },
        )
        .unwrap();
    copy
}

// Сохраняем порядок полей при пересчёте суммы, чтобы проверить именно связь
// между разделами уже прочитанной записи. Сам Crew ещё не проверяет эти связи.
fn reject_crew(copy: &Campaign, edit: impl FnOnce(&mut Value), reason: &str) {
    let original = String::from_utf8(copy.encode().unwrap()).unwrap();
    let mut file: Value = serde_json::from_str(&original).unwrap();
    let crew = &mut file["body"]["crew"];
    let canonical = |value: &Value| {
        serde_json::to_string(&serde_json::from_value::<Crew>(value.clone()).unwrap()).unwrap()
    };
    let before = canonical(crew);
    edit(crew);
    let after = canonical(crew);
    let body = original
        .split_once("\"body\":")
        .unwrap()
        .1
        .rsplit_once(",\"checksum\":")
        .unwrap()
        .0;
    assert!(body.contains(&before));
    let edited = body.replacen(&before, &after, 1);
    file["checksum"] = json!(format!("{:x}", Sha256::digest(edited.as_bytes())));
    let dir = tempdir().unwrap();
    let path = dir.path().join("copy.glparty");
    fs::write(&path, serde_json::to_vec(&file).unwrap()).unwrap();
    let error = transfer::preview_squad(&path, 3).unwrap_err();
    assert!(error.contains(reason), "{error}");
}

#[test]
fn выбранное_место_не_должно_заменять_факт_вступления() {
    let copy = Campaign::migrate(&source(), 2).unwrap();
    reject_crew(&copy, |crew| crew["slots"][1] = json!(2), "расстановка");
}

#[test]
fn перенос_не_должен_принимать_один_клинок_у_двух_героев() {
    reject_crew(
        &joined(),
        |crew| {
            crew["gear"][1][1][0] = crew["gear"][0][1][0].clone();
        },
        "имущества",
    );
}

#[test]
fn перенос_не_должен_достраивать_неполное_назначение_по_строю() {
    let mut copy = joined();
    let saved = copy.party.snapshot();
    copy.party
        .select(
            saved.version,
            Selection {
                actor: Actor::Player,
                expected: saved.formation.slots(),
                proposed: [Some(FOUNDER), HeroId::new(2), None, None, None],
            },
        )
        .unwrap();
    let battle = copy.party.begin(copy.party.snapshot().version).unwrap();
    copy.party.leave(battle.ticket).unwrap();
    reject_crew(
        &copy,
        |crew| {
            let members = crew["route"][0]["members"].as_array_mut().unwrap();
            assert_eq!(members.len(), 2);
            members.pop();
        },
        "похода",
    );
}
