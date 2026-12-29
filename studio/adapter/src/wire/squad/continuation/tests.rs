use super::*;
use crate::{book, wire};
use guild_core::{Campaign as Original, CampaignCommand, battle::BattleOutcome};
use guild_profiles::Snapshot;
use guild_systems::{
    campaign::{Command, ENCOUNTERS, EXPERIENCE},
    ids::HeroId,
    roster::JoinFact,
};
use std::num::NonZeroU128;

fn home() -> State {
    State::new(NonZeroU128::MIN, "test", "Гильдия", "Участник 1").unwrap()
}

fn step(state: &State, command: Command) -> State {
    let mut next = state.apply(state.revision, command).unwrap().unwrap();
    let mut journal = book::restore(state, next.journal.take());
    book::observe(state, &mut journal);
    book::observe(&next, &mut journal);
    let observations = journal.snapshot();
    if !observations.rows.is_empty() {
        next.journal = Some(observations);
    }
    next
}

fn finish(state: &State, won: bool) -> State {
    step(
        state,
        Command::Finish {
            point: state.active.unwrap(),
            won,
            steps: 120,
        },
    )
}

fn reopen(copy: &Campaign) -> Campaign {
    let generation = copy.party.snapshot().version.generation + 1;
    Campaign::decode(&copy.encode().unwrap(), generation).unwrap()
}

fn commit(copy: &Campaign, next: &State) -> Campaign {
    let saved = reopen(&copy.advance_solo(next).unwrap());
    assert_eq!(&saved.solo().unwrap(), next);
    saved
}

fn original() -> Original {
    Original::new(NonZeroU128::MIN, "test", "Гильдия").unwrap()
}

fn encounter(original: &mut Original, outcome: BattleOutcome) {
    original.apply(CampaignCommand::BeginExpedition).unwrap();
    let point = original.expedition().active().unwrap();
    original
        .apply(CampaignCommand::FinishEncounter {
            point,
            outcome,
            steps: 75,
        })
        .unwrap();
}

#[test]
fn перенос_r01_должен_продолжить_вторую_встречу_и_учесть_первую() {
    let mut original = original();
    encounter(&mut original, BattleOutcome::Victory);
    let state = wire::migrate(&Snapshot::first(original)).unwrap();
    let copy = reopen(&Campaign::migrate(&state, 2).unwrap());
    let second = copy.solo().unwrap();
    assert_eq!(second, state);
    assert_eq!(second.active.unwrap().encounter, 2);
    assert_eq!(second.apply(second.revision, Command::Begin).unwrap(), None);
    let third = finish(&second, true);
    let copy = commit(&copy, &third);
    let end = commit(&copy, &finish(&third, true));
    assert_eq!(end.last().unwrap().steps, 75 + 120 + 120);
    assert!(end.party.snapshot().assignments.active.is_none());
}

#[test]
fn перенос_r02_должен_сохранить_имущество_казну_и_журнал_после_поражения_на_третьей_встрече() {
    let mut state = step(&home(), Command::Begin);
    for _ in 0..ENCOUNTERS {
        state = finish(&state, true);
    }
    let item = state.last.unwrap().reward.unwrap().id;
    state = step(&state, Command::Pin(item, true));
    state = step(&state, Command::Begin);
    state = finish(&finish(&state, true), true);
    let copy = reopen(&Campaign::migrate(&state, 2).unwrap());
    assert_eq!(copy.old_route().unwrap(), state);
    let end = commit(&copy, &finish(&copy.solo().unwrap(), false));
    let after = end.solo().unwrap();
    assert_eq!(after.inventory, state.inventory);
    assert_eq!(after.treasury, state.treasury);
    assert_eq!(after.progress, state.progress);
    assert_eq!(after.journal, state.journal);
    assert!(after.last.unwrap().reward.is_none());
}

#[test]
fn новая_вылазка_не_должна_выдавать_награду_второй_раз() {
    let mut copy = Campaign::migrate(&home(), 2).unwrap();
    let mut state = step(&copy.solo().unwrap(), Command::Begin);
    copy = commit(&copy, &state);
    for _ in 0..ENCOUNTERS {
        state = finish(&state, true);
        copy = commit(&copy, &state);
    }
    assert!(copy.advance_solo(&state).is_err());
    assert_eq!(copy.treasury().wins(), 1);
    assert_eq!(copy.party.snapshot().inventory.storage().len(), 1);
    assert_eq!(copy.solo().unwrap().progress.total_experience(), EXPERIENCE);
}

#[test]
fn после_одиночной_вылазки_отряд_должен_получить_новый_номер_и_сохранить_опыт() {
    // В первой записи R01 уже есть история. Ревизия меньше номера вылазки.
    let mut original = original();
    for _ in 0..7 {
        encounter(&mut original, BattleOutcome::Defeat);
    }
    let source = wire::migrate(&Snapshot::first(original)).unwrap();
    let mut copy = Campaign::migrate(&source, 2).unwrap();
    for _ in 0..3 {
        let battle = copy.party.begin(copy.party.snapshot().version).unwrap();
        copy.party.finish(battle.ticket, true).unwrap();
    }
    let previous = copy.party.snapshot().assignments.last_attempt;
    let state = step(&copy.solo().unwrap(), Command::Begin);
    assert_eq!(state.active.unwrap().attempt, 8);
    assert_eq!(state.last, source.last);
    let copy = commit(&copy, &state);
    let mut copy = commit(&copy, &finish(&state, false));
    assert_eq!(
        copy.solo().unwrap().progress.total_experience(),
        3 * EXPERIENCE
    );
    copy.party.begin(copy.party.snapshot().version).unwrap();
    let active = copy.party.snapshot().assignments.active.as_ref().unwrap();
    assert!(active.attempt.get() > previous);
}

#[test]
fn выход_из_боя_отряда_не_должен_разрешать_одиночную_вылазку() {
    let mut copy = Campaign::migrate(&home(), 2).unwrap();
    let battle = copy.party.begin(copy.party.snapshot().version).unwrap();
    copy.party.leave(battle.ticket).unwrap();
    let copy = reopen(&copy);
    assert!(copy.solo().is_err());
    let next = step(&copy.projection().unwrap(), Command::Begin);
    assert!(copy.advance_solo(&next).is_err());
}

#[test]
fn после_найма_один_герой_в_строю_не_должен_открывать_одиночную_вылазку() {
    let mut copy = Campaign::migrate(&home(), 2).unwrap();
    copy.party
        .join(
            copy.party.snapshot().version,
            JoinFact::Confirmed {
                id: HeroId::new(2).unwrap(),
                name: "Участник 2".into(),
            },
        )
        .unwrap();
    assert_eq!(copy.party.snapshot().formation.participants().count(), 1);
    assert!(copy.solo().is_err());
    let next = step(&copy.projection().unwrap(), Command::Begin);
    assert!(copy.advance_solo(&next).is_err());
}

#[test]
fn шаг_не_должен_принимать_чужую_кампанию_с_той_же_ревизией() {
    let copy = Campaign::migrate(&home(), 2).unwrap();
    let foreign = State {
        campaign: NonZeroU128::MAX,
        ..home()
    };
    assert!(copy.advance_solo(&step(&foreign, Command::Begin)).is_err());
}

#[test]
fn шаг_не_должен_менять_сценарий() {
    let copy = Campaign::migrate(&home(), 2).unwrap();
    let foreign = State {
        story: "other".into(),
        ..home()
    };
    assert!(copy.advance_solo(&step(&foreign, Command::Begin)).is_err());
}

#[test]
fn шаг_не_должен_подменять_основателя() {
    let copy = Campaign::migrate(&home(), 2).unwrap();
    let foreign = State {
        founder: "Участник 2".into(),
        ..home()
    };
    assert!(copy.advance_solo(&step(&foreign, Command::Begin)).is_err());
}

#[test]
fn шаг_не_должен_пропускать_ревизию() {
    let copy = Campaign::migrate(&home(), 2).unwrap();
    let next = finish(&step(&home(), Command::Begin), true);
    assert!(copy.advance_solo(&next).is_err());
}

#[test]
fn начало_не_должно_допускать_переполнение_поколения_при_записи_итога() {
    let copy = Campaign::migrate(&home(), u64::MAX).unwrap();
    assert!(copy.advance_solo(&step(&home(), Command::Begin)).is_err());
    assert_eq!(copy.solo().unwrap(), home());
}

#[test]
fn шаг_не_должен_подменять_гильдию() {
    let copy = Campaign::migrate(&home(), 2).unwrap();
    let foreign = State {
        guild: "Другая гильдия".into(),
        ..home()
    };
    assert!(copy.advance_solo(&step(&foreign, Command::Begin)).is_err());
}

#[test]
fn начало_не_должно_терять_невосстановимый_номер_отряда() {
    let mut copy = Campaign::migrate(&home(), 2).unwrap();
    let mut snapshot = copy.party.snapshot().clone();
    snapshot.assignments.last_attempt = u64::MAX;
    copy.party = PartyState::restore(snapshot, 3).unwrap();
    assert!(copy.advance_solo(&step(&home(), Command::Begin)).is_err());
    assert_eq!(copy.party.snapshot().assignments.last_attempt, u64::MAX);
}

#[test]
fn одиночная_вылазка_должна_завершиться_с_одним_оставшимся_поколением() {
    let mut copy = Campaign::migrate(&home(), u64::MAX - 1).unwrap();
    let mut state = step(&home(), Command::Begin);
    copy = copy.advance_solo(&state).unwrap();
    for _ in 0..ENCOUNTERS {
        state = finish(&state, true);
        copy = copy.advance_solo(&state).unwrap();
    }
    assert_eq!(copy.solo().unwrap(), state);
    assert_eq!(copy.party.snapshot().version.generation, u64::MAX);
}
