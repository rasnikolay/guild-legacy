use super::*;
use crate::{
    campaign::{Command, ENCOUNTERS},
    formation::{Actor, FormationError, Slots},
    growth::{GrowthError, PersonalBonuses, PersonalChoice, PersonalProgress},
    inventory::{Location, Slot as GearSlot},
    party_encounter::{Encounter, Enemy},
    stats::Target,
};

fn source() -> State {
    let mut source = State::new(NonZeroU128::MIN, "test", "Г", "А").unwrap();
    source.progress = PersonalProgress::restore(475, Some(PersonalChoice::Health)).unwrap();
    source.inventory = Inventory::migrate(FOUNDER, (7, 9), [(u64::MAX, 5), (9, 6)]).unwrap();
    source
}

fn second() -> HeroId {
    HeroId::new(24).unwrap()
}

fn join(party: &mut PartyState) -> ItemId {
    party
        .join(
            party.snapshot().version,
            JoinFact::Confirmed {
                id: second(),
                name: "Б".into(),
            },
        )
        .unwrap()
        .id
}

fn select(party: &mut PartyState, proposed: Slots) -> Result<Change, Error> {
    let data = party.snapshot();
    party.select(
        data.version,
        Selection {
            actor: Actor::Player,
            expected: data.formation.slots(),
            proposed,
        },
    )
}

fn solo() -> Slots {
    [None, None, None, None, Some(second())]
}

fn pair(source: &State) -> PartyState {
    let mut party = PartyState::migrate(source, 1).unwrap();
    join(&mut party);
    select(
        &mut party,
        [None, Some(second()), None, Some(FOUNDER), None],
    )
    .unwrap();
    party
}

fn xp(party: &PartyState, id: HeroId) -> u64 {
    party
        .snapshot()
        .roster
        .hero(id)
        .unwrap()
        .progress
        .total_experience()
}

#[test]
fn перенос_должен_сохранить_состав_вещи_и_личный_выбор() {
    let source = source();
    let party = PartyState::migrate(&source, 7).unwrap();
    let data = party.snapshot();
    assert_eq!(
        data.version,
        Version {
            generation: 7,
            revision: source.revision
        }
    );
    assert_eq!(
        data.roster.heroes(),
        &[Hero {
            id: FOUNDER,
            name: source.founder,
            progress: source.progress,
        }]
    );
    assert_eq!(data.inventory, source.inventory);
    assert_eq!(
        data.formation.slots(),
        [Some(FOUNDER), None, None, None, None]
    );
}

#[test]
fn перенос_не_должен_принимать_невалидный_источник() {
    let mut source = source();
    source.revision = 0;
    assert!(matches!(
        PartyState::migrate(&source, 7),
        Err(Error::InvalidSource(_))
    ));
}

fn continued() -> State {
    let source = source().apply(1, Command::Begin).unwrap().unwrap();
    source
        .apply(
            source.revision,
            Command::Finish {
                point: source.active.unwrap(),
                won: true,
                steps: 19,
            },
        )
        .unwrap()
        .unwrap()
}

#[test]
fn перенос_должен_продолжить_попытку_без_новой_записи() {
    let source = continued();
    let mut party = PartyState::migrate(&source, 3).unwrap();
    let before = party.snapshot().clone();
    let battle = party.begin(before.version).unwrap();
    assert_eq!(party.snapshot(), &before);
    assert_eq!(before.continuation, source.active);
    assert_eq!(battle.ticket.attempt.get(), source.active.unwrap().attempt);
}

#[test]
fn присоединение_не_должно_дополнять_выбранный_строй() {
    let mut party = PartyState::migrate(&source(), 1).unwrap();
    let old = party.snapshot().formation.clone();
    let id = join(&mut party);
    assert_eq!(party.snapshot().formation, old);
    assert_eq!(id.get(), u128::from(u64::MAX) + 1);
    assert_eq!(xp(&party, second()), 0);
}

#[test]
fn план_должен_сохранить_пустые_места_и_взять_снаряжение_только_участника() {
    let mut party = PartyState::migrate(&source(), 1).unwrap();
    let blade = join(&mut party);
    select(&mut party, solo()).unwrap();
    let battle = party.begin(party.snapshot().version).unwrap();
    assert_eq!(battle.plan.formation.slots(), solo());
    assert_eq!(battle.plan.equipment.len(), 1);
    assert_eq!(
        battle.plan.equipment[&(second(), Slot(GearSlot::Blade as u16))],
        blade
    );
    assert_eq!(battle.stats.len(), 1);
    assert_eq!(battle.stats[0].0, second());
    assert_eq!(battle.stats[0].1.personal(), PersonalBonuses::default());
}

#[test]
fn обмен_дома_должен_обновить_назначение_и_план_при_продолжении() {
    let mut party = pair(&source());
    let battle = party.begin(party.snapshot().version).unwrap();
    party.leave(battle.ticket).unwrap();
    let blade = ItemId::new(7).unwrap();
    let preview = party
        .preview(party.snapshot().version, second(), blade)
        .unwrap();
    assert_eq!(preview.previous_owner(), Some((FOUNDER, "А")));
    let replaced = preview.replaced().unwrap().id();
    party.confirm(preview).unwrap();
    let data = party.snapshot();
    assert_eq!(
        data.inventory.location(replaced),
        Some(Location::Equipped(FOUNDER, GearSlot::Blade))
    );
    let active = data.assignments.active.as_ref().unwrap();
    assert_eq!(
        active.members[0],
        Member {
            hero: second(),
            equipped: vec![blade]
        }
    );
    let resumed = party.begin(data.version).unwrap();
    assert_eq!(resumed.ticket.attempt, battle.ticket.attempt);
    assert_eq!(
        resumed.stats[0]
            .1
            .equipment()
            .get(GearSlot::Blade)
            .unwrap()
            .id(),
        blade
    );
}

#[test]
fn бой_не_должен_принимать_подтверждение_обмена() {
    let mut party = pair(&source());
    let preview = party
        .preview(party.snapshot().version, second(), ItemId::new(7).unwrap())
        .unwrap();
    party.begin(party.snapshot().version).unwrap();
    let before = party.clone();
    assert_eq!(party.confirm(preview), Err(Error::InBattle));
    assert_eq!(party, before);
}

#[test]
fn обмен_не_должен_принимать_просмотр_до_смены_строя() {
    let mut party = pair(&source());
    let preview = party
        .preview(party.snapshot().version, second(), ItemId::new(7).unwrap())
        .unwrap();
    select(&mut party, solo()).unwrap();
    let before = party.clone();
    assert_eq!(
        party.confirm(preview),
        Err(Error::Roster(roster::Error::StalePreview))
    );
    assert_eq!(party, before);
}

#[test]
fn обмен_не_должен_занимать_последнюю_ревизию_для_итога() {
    let mut source = source();
    source.revision = u64::MAX - 4;
    let mut party = pair(&source);
    let battle = party.begin(party.snapshot().version).unwrap();
    party.leave(battle.ticket).unwrap();
    let preview = party
        .preview(party.snapshot().version, second(), ItemId::new(7).unwrap())
        .unwrap();
    let before = party.clone();
    assert_eq!(party.confirm(preview), Err(Error::Overflow));
    assert_eq!(party, before);
}

#[test]
fn выход_домой_не_должен_разрешать_смену_состава() {
    let mut party = pair(&source());
    let battle = party.begin(party.snapshot().version).unwrap();
    party.leave(battle.ticket).unwrap();
    let before = party.clone();
    assert_eq!(
        select(&mut party, solo()),
        Err(Error::Formation(FormationError::ActiveAttempt))
    );
    assert_eq!(party, before);
}

#[test]
fn повтор_расстановки_не_должен_менять_ревизию() {
    let mut party = pair(&source());
    let before = party.clone();
    assert_eq!(
        select(&mut party, before.snapshot().formation.slots()),
        Ok(Change::Unchanged)
    );
    assert_eq!(party, before);
}

#[test]
fn старая_ревизия_не_должна_разрешать_старт() {
    let mut party = pair(&source());
    let old = party.snapshot().version;
    select(&mut party, solo()).unwrap();
    let before = party.clone();
    assert_eq!(party.begin(old), Err(Error::StaleVersion));
    assert_eq!(party, before);
}

#[test]
fn победа_не_должна_давать_опыт_оставшемуся_дома() {
    let mut party = pair(&source());
    select(&mut party, solo()).unwrap();
    let before = xp(&party, FOUNDER);
    let battle = party.begin(party.snapshot().version).unwrap();
    party.finish(battle.ticket, true).unwrap();
    assert_eq!(xp(&party, FOUNDER), before);
    assert_eq!(xp(&party, second()), EXPERIENCE);
}

#[test]
fn победа_должна_начислить_каждому_по_одной_порции() {
    let mut party = pair(&source());
    let before = xp(&party, FOUNDER);
    let battle = party.begin(party.snapshot().version).unwrap();
    party.finish(battle.ticket, true).unwrap();
    assert_eq!(xp(&party, FOUNDER), before + EXPERIENCE);
    assert_eq!(xp(&party, second()), EXPERIENCE);
}

#[test]
fn повтор_итога_не_должен_начислять_опыт_снова() {
    let mut party = pair(&source());
    let battle = party.begin(party.snapshot().version).unwrap();
    party.finish(battle.ticket, true).unwrap();
    let before = party.clone();
    assert_eq!(party.finish(battle.ticket, true), Err(Error::StaleBattle));
    assert_eq!(party, before);
}

#[test]
fn новый_вход_не_должен_принимать_итог_прежнего_боя_той_же_попытки() {
    let mut party = pair(&source());
    let old = party.begin(party.snapshot().version).unwrap();
    party.leave(old.ticket).unwrap();
    party.begin(party.snapshot().version).unwrap();
    let before = party.clone();
    assert_eq!(party.finish(old.ticket, true), Err(Error::StaleBattle));
    assert_eq!(party, before);
}

#[test]
fn итог_прежней_попытки_не_должен_закрывать_следующую() {
    let mut party = pair(&source());
    let old = party.begin(party.snapshot().version).unwrap();
    party.finish(old.ticket, false).unwrap();
    let new = party.begin(party.snapshot().version).unwrap();
    assert_ne!(old.ticket.attempt, new.ticket.attempt);
    let before = party.clone();
    assert_eq!(party.finish(old.ticket, true), Err(Error::StaleBattle));
    assert_eq!(party, before);
}

#[test]
fn переполнение_у_второго_не_должно_менять_опыт_первого_или_закрывать_попытку() {
    let mut source = source();
    source.progress = PersonalProgress::restore(u64::MAX, None).unwrap();
    let mut party = pair(&source);
    let battle = party.begin(party.snapshot().version).unwrap();
    let before = party.clone();
    assert_eq!(
        party.finish(battle.ticket, true),
        Err(Error::Roster(roster::Error::Growth(
            GrowthError::ExperienceOverflow
        )))
    );
    assert_eq!(party, before);
}

fn active_pair() -> Snapshot {
    let mut party = pair(&source());
    party.begin(party.snapshot().version).unwrap();
    party.snapshot().clone()
}

fn transferred() -> Snapshot {
    PartyState::migrate(&continued(), 1)
        .unwrap()
        .snapshot()
        .clone()
}

#[test]
fn выход_посреди_встречи_должен_сохранить_весь_отряд_без_начислений() {
    let mut party = pair(&source());
    let battle = party.begin(party.snapshot().version).unwrap();
    let before = party.snapshot().clone();
    let ticket = battle.ticket;
    let enemy = Enemy {
        target: Target {
            hp: u32::MAX,
            shield: 0,
        },
        damage: u32::MAX,
    };
    let mut fight = Encounter::new(battle, enemy, 20, 10).unwrap();
    assert!(fight.step().unwrap().finished.is_none());
    assert_eq!(fight.hp(second()), Some(0));

    party.leave(ticket).unwrap();
    assert_eq!(party.snapshot(), &before);
    let resumed = party.begin(before.version).unwrap();
    assert_eq!(resumed.ticket.attempt, ticket.attempt);
    assert_eq!(resumed.plan.formation, before.formation);
    assert_eq!(
        resumed.stats.iter().map(|(id, _)| *id).collect::<Vec<_>>(),
        [second(), FOUNDER]
    );
}

#[test]
fn восстановление_после_обрыва_должно_сохранить_план_и_пропуски_без_новой_записи() {
    let mut party = pair(&source());
    let battle = party.begin(party.snapshot().version).unwrap();
    let mut expected = party.snapshot().clone();
    let mut restored = PartyState::restore(expected.clone(), 2).unwrap();
    expected.version.generation = 2;
    let resumed = restored.begin(expected.version).unwrap();
    assert_eq!(restored.snapshot(), &expected);
    assert_eq!(resumed.plan, battle.plan);
    assert_eq!(resumed.stats, battle.stats);
}

#[test]
fn восстановление_не_должно_принимать_билет_оборванной_встречи() {
    let mut party = pair(&source());
    let old = party.begin(party.snapshot().version).unwrap();
    let mut restored = PartyState::restore(party.snapshot().clone(), 2).unwrap();
    let current = restored.begin(restored.snapshot().version).unwrap();
    let before = restored.clone();
    assert_eq!(restored.leave(old.ticket), Err(Error::StaleBattle));
    assert_eq!(restored.finish(old.ticket, true), Err(Error::StaleBattle));
    assert_eq!(restored, before);
    restored.finish(current.ticket, true).unwrap();
    assert_eq!(xp(&restored, second()), EXPERIENCE);
}

#[test]
fn восстановление_не_должно_принимать_просмотр_из_прежнего_сеанса() {
    let party = pair(&source());
    let preview = party
        .preview(party.snapshot().version, second(), ItemId::new(7).unwrap())
        .unwrap();
    let mut restored = PartyState::restore(party.snapshot().clone(), 2).unwrap();
    let before = restored.clone();
    assert_eq!(
        restored.confirm(preview),
        Err(Error::Roster(roster::Error::StalePreview))
    );
    assert_eq!(restored, before);
}

#[test]
fn восстановление_не_должно_принимать_выбор_мест_из_прежнего_сеанса() {
    let party = pair(&source());
    let saved = party.snapshot();
    let mut restored = PartyState::restore(saved.clone(), 2).unwrap();
    let selection = Selection {
        actor: Actor::Player,
        expected: saved.formation.slots(),
        proposed: solo(),
    };
    let before = restored.clone();
    assert_eq!(
        restored.select(saved.version, selection),
        Err(Error::StaleVersion)
    );
    assert_eq!(restored, before);
}

#[test]
fn восстановление_не_должно_добавлять_основателя_в_одиночный_строй_спутника() {
    let mut party = pair(&source());
    select(&mut party, solo()).unwrap();
    party.begin(party.snapshot().version).unwrap();
    let mut restored = PartyState::restore(party.snapshot().clone(), 2).unwrap();
    let resumed = restored.begin(restored.snapshot().version).unwrap();
    assert_eq!(resumed.plan.formation.slots(), solo());
}

#[test]
fn выбор_после_загрузки_не_должен_принимать_устаревшие_места_при_свежей_версии() {
    let mut party = pair(&source());
    let old = party.snapshot().formation.slots();
    select(&mut party, solo()).unwrap();
    let mut restored = PartyState::restore(party.snapshot().clone(), 2).unwrap();
    let before = restored.clone();
    let selection = Selection {
        actor: Actor::Player,
        expected: old,
        proposed: old,
    };
    assert_eq!(
        restored.select(restored.snapshot().version, selection),
        Err(Error::Formation(FormationError::StaleSelection))
    );
    assert_eq!(restored, before);
}

#[test]
fn восстановление_должно_сохранить_перенесённую_точку_до_итога() {
    let source = continued();
    let mut party = PartyState::migrate(&source, 1).unwrap();
    join(&mut party);
    let battle = party.begin(party.snapshot().version).unwrap();
    party.leave(battle.ticket).unwrap();
    let mut restored = PartyState::restore(party.snapshot().clone(), 2).unwrap();
    let resumed = restored.begin(restored.snapshot().version).unwrap();
    assert_eq!(restored.snapshot().continuation, source.active);
    assert_eq!(resumed.ticket.attempt, battle.ticket.attempt);
    restored.finish(resumed.ticket, false).unwrap();
    assert_eq!(restored.snapshot().continuation, None);
}

#[test]
fn восстановление_не_должно_терять_последний_номер_закрытой_попытки() {
    let mut party = pair(&source());
    let battle = party.begin(party.snapshot().version).unwrap();
    party.finish(battle.ticket, true).unwrap();
    let mut restored = PartyState::restore(party.snapshot().clone(), 2).unwrap();
    let next = restored.begin(restored.snapshot().version).unwrap();
    assert_eq!(next.ticket.attempt.get(), battle.ticket.attempt.get() + 1);
}

#[test]
fn восстановление_не_должно_принимать_чужого_владельца_вне_строя() {
    let mut party = PartyState::migrate(&source(), 1).unwrap();
    join(&mut party);
    let mut saved = party.snapshot().clone();
    saved.inventory = source().inventory;
    saved.inventory.add_hero(HeroId::new(25).unwrap()).unwrap();
    assert_eq!(
        PartyState::restore(saved, 2),
        Err(Error::Roster(roster::Error::OwnerMismatch))
    );
}

#[test]
fn восстановление_не_должно_принимать_подмену_основателя() {
    let mut saved = pair(&source()).snapshot().clone();
    saved.roster =
        Roster::restore(second(), saved.roster.heroes().to_vec(), &saved.inventory).unwrap();
    assert!(matches!(
        PartyState::restore(saved, 2),
        Err(Error::InvalidSource(_))
    ));
}

#[test]
fn восстановление_не_должно_принимать_строй_из_другого_списка() {
    let mut saved = PartyState::migrate(&source(), 1)
        .unwrap()
        .snapshot()
        .clone();
    saved.formation = pair(&source()).snapshot().formation.clone();
    assert_eq!(
        PartyState::restore(saved, 2),
        Err(Error::Formation(FormationError::Unavailable(second())))
    );
}

#[test]
fn восстановление_не_должно_принимать_строй_с_превышением_лимита() {
    let mut party = pair(&source());
    let third = HeroId::new(25).unwrap();
    party
        .join(
            party.snapshot().version,
            JoinFact::Confirmed {
                id: third,
                name: "В".into(),
            },
        )
        .unwrap();
    let mut saved = party.snapshot().clone();
    saved.formation = Formation::restore(
        [Some(FOUNDER), Some(second()), None, None, Some(third)],
        formation::Roster {
            available: &[FOUNDER, second(), third],
            limit: 3,
        },
    )
    .unwrap();
    assert_eq!(
        PartyState::restore(saved, 2),
        Err(Error::Formation(FormationError::InvalidSize))
    );
}

#[test]
fn восстановление_не_должно_принимать_другой_порядок_назначенных_участников() {
    let mut saved = active_pair();
    saved.assignments.active.as_mut().unwrap().members.reverse();
    assert_eq!(
        PartyState::restore(saved, 2),
        Err(Error::Assignment(assignments::Error::ChangedFormation))
    );
}

#[test]
fn восстановление_не_должно_принимать_неполный_список_вещей() {
    let mut saved = active_pair();
    saved.assignments.active.as_mut().unwrap().members[0]
        .equipped
        .clear();
    assert_eq!(
        PartyState::restore(saved, 2),
        Err(Error::Roster(roster::Error::OwnerMismatch))
    );
}

#[test]
fn восстановление_не_должно_принимать_те_же_вещи_у_других_участников() {
    let mut saved = active_pair();
    let members = &saved.assignments.active.as_ref().unwrap().members;
    saved
        .inventory
        .exchange(
            second(),
            FOUNDER,
            members[0].equipped[0],
            Some(members[1].equipped[0]),
        )
        .unwrap();
    assert_eq!(
        PartyState::restore(saved, 2),
        Err(Error::Roster(roster::Error::OwnerMismatch))
    );
}

#[test]
fn восстановление_не_должно_принимать_непоследнюю_активную_попытку() {
    let mut saved = active_pair();
    saved.assignments.last_attempt += 1;
    assert_eq!(
        PartyState::restore(saved, 2),
        Err(Error::Assignment(assignments::Error::InvalidAttempts))
    );
}

#[test]
fn восстановление_не_должно_открывать_фон_как_свободный_отряд() {
    let mut saved = active_pair();
    saved.assignments.background = saved.assignments.active.take();
    assert!(matches!(
        PartyState::restore(saved, 2),
        Err(Error::InvalidSource(_))
    ));
}

#[test]
fn восстановление_не_должно_принимать_вмешательство_без_фона() {
    let mut saved = active_pair();
    saved.assignments.intervening = true;
    assert!(matches!(
        PartyState::restore(saved, 2),
        Err(Error::InvalidSource(_))
    ));
}

#[test]
fn восстановление_не_должно_принимать_точку_без_назначения() {
    let mut saved = transferred();
    saved.assignments.active = None;
    assert!(matches!(
        PartyState::restore(saved, 2),
        Err(Error::InvalidSource(_))
    ));
}

#[test]
fn восстановление_не_должно_принимать_точку_другой_попытки() {
    let mut saved = transferred();
    saved.continuation.as_mut().unwrap().attempt += 1;
    assert!(matches!(
        PartyState::restore(saved, 2),
        Err(Error::InvalidSource(_))
    ));
}

#[test]
fn восстановление_не_должно_принимать_новый_строй_для_перенесённой_точки() {
    let mut saved = active_pair();
    saved.continuation = continued().active;
    assert!(matches!(
        PartyState::restore(saved, 2),
        Err(Error::InvalidSource(_))
    ));
}

#[test]
fn восстановление_не_должно_принимать_невозможный_прогресс_встречи() {
    let mut saved = transferred();
    for (encounter, completed_steps) in [
        (0, 0),
        (1, 1),
        (2, 0),
        (2, u64::MAX - 1),
        (ENCOUNTERS + 1, 10),
    ] {
        saved.continuation = Some(Checkpoint {
            attempt: 1,
            encounter,
            completed_steps,
        });
        assert!(matches!(
            PartyState::restore(saved.clone(), 2),
            Err(Error::InvalidSource(_))
        ));
    }
}

#[test]
fn восстановление_не_должно_принимать_нулевую_ревизию() {
    let mut saved = active_pair();
    saved.version.revision = 0;
    assert!(matches!(
        PartyState::restore(saved, 2),
        Err(Error::InvalidSource(_))
    ));
}

#[test]
fn восстановление_не_должно_принимать_нулевое_поколение_снимка() {
    let mut saved = active_pair();
    saved.version.generation = 0;
    assert!(matches!(
        PartyState::restore(saved, 2),
        Err(Error::InvalidSource(_))
    ));
}

#[test]
fn восстановление_не_должно_повторять_или_оборачивать_поколение() {
    let saved = active_pair();
    let restored = PartyState::restore(saved, u64::MAX).unwrap();
    for generation in [u64::MAX, u64::MAX - 1, 0] {
        assert_eq!(
            PartyState::restore(restored.snapshot().clone(), generation),
            Err(Error::StaleVersion)
        );
    }
}

#[test]
fn восстановление_не_должно_пропускать_вторую_встречу_при_единственной_записи() {
    let mut saved = transferred();
    assert_eq!(saved.continuation.unwrap().encounter, 2);
    saved.version.revision = u64::MAX - 1;
    assert_eq!(PartyState::restore(saved, 2), Err(Error::Overflow));
}

#[test]
fn восстановление_должно_принимать_ровно_две_записи_для_двух_встреч() {
    let mut saved = transferred();
    saved.version.revision = u64::MAX - 2;
    let restored = PartyState::restore(saved, 2).unwrap();
    assert_eq!(restored.snapshot().continuation, continued().active);
}

#[test]
fn восстановление_не_должно_принимать_попытку_без_ревизии_для_итога() {
    let mut saved = active_pair();
    saved.version.revision = u64::MAX;
    assert_eq!(PartyState::restore(saved, 2), Err(Error::Overflow));
}

#[test]
fn восстановление_должно_оставить_последнюю_ревизию_для_итога() {
    let mut saved = active_pair();
    saved.version.revision = u64::MAX - 1;
    let mut restored = PartyState::restore(saved, 2).unwrap();
    let battle = restored.begin(restored.snapshot().version).unwrap();
    restored.finish(battle.ticket, true).unwrap();
    assert_eq!(restored.snapshot().version.revision, u64::MAX);
    let mut home = PartyState::restore(restored.snapshot().clone(), 3).unwrap();
    let before = home.clone();
    assert_eq!(home.begin(home.snapshot().version), Err(Error::Overflow));
    assert_eq!(home, before);
}
