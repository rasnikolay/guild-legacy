use super::*;
use Group::{Active, Background};

fn hero(id: u64) -> HeroId {
    HeroId::new(id).unwrap()
}

fn item(id: u128) -> ItemId {
    ItemId::new(id).unwrap()
}

fn member(id: u64, equipment: &[u128]) -> Member {
    Member {
        hero: hero(id),
        equipped: equipment.iter().copied().map(item).collect(),
    }
}

fn both() -> (Assignments, AttemptId, AttemptId) {
    let mut groups = Assignments::default();
    let background = groups
        .start(Background, vec![member(1, &[11, 12])])
        .unwrap();
    let active = groups.start(Active, vec![member(2, &[21])]).unwrap();
    (groups, active, background)
}

fn reject_start(group: Group, members: Vec<Member>, expected: Error) {
    let mut groups = Assignments::default();
    groups.start(Background, vec![member(1, &[11])]).unwrap();
    let before = groups.snapshot().clone();
    assert_eq!(groups.start(group, members), Err(expected));
    assert_eq!(groups.snapshot(), &before);
}

#[test]
fn старт_не_должен_принимать_пустой_отряд() {
    reject_start(Active, vec![], Error::EmptyGroup);
}

#[test]
fn старт_не_должен_вытеснять_занятый_фон() {
    reject_start(
        Background,
        vec![member(2, &[21])],
        Error::Occupied(Background),
    );
}

#[test]
fn старт_не_должен_забирать_героя_из_фона() {
    reject_start(
        Active,
        vec![member(2, &[21]), member(1, &[])],
        Error::HeroBusy(hero(1)),
    );
}

#[test]
fn старт_не_должен_забирать_вещь_из_фона() {
    reject_start(
        Active,
        vec![member(2, &[21, 11])],
        Error::ItemBusy(item(11)),
    );
}

#[test]
fn старт_не_должен_дублировать_участника_внутри_отряда() {
    reject_start(
        Active,
        vec![member(2, &[21]), member(2, &[22])],
        Error::HeroBusy(hero(2)),
    );
}

#[test]
fn старт_не_должен_дублировать_экземпляр_внутри_отряда() {
    reject_start(
        Active,
        vec![member(2, &[21]), member(3, &[21])],
        Error::ItemBusy(item(21)),
    );
}

#[test]
fn поход_после_выхода_домой_должен_сохранить_состав_и_обновить_занятость_вещей() {
    let mut groups = Assignments::default();
    let active = groups.start(Active, vec![member(2, &[21])]).unwrap();
    groups
        .refit_active_at_home(active, vec![member(2, &[u128::MAX])])
        .unwrap();
    assert_eq!(groups.group(Active).unwrap().attempt, active);
    assert_eq!(groups.hero_group(hero(2)), Some(Active));
    assert_eq!(groups.item_group(item(21)), None);
    assert_eq!(groups.item_group(item(u128::MAX)), Some(Active));
}

#[test]
fn фон_не_должен_забирать_обновлённое_снаряжение_активной_группы() {
    let mut groups = Assignments::default();
    let active = groups.start(Active, vec![member(2, &[21])]).unwrap();
    groups
        .refit_active_at_home(active, vec![member(2, &[u128::MAX])])
        .unwrap();
    assert_eq!(
        groups.start(Background, vec![member(1, &[u128::MAX])]),
        Err(Error::ItemBusy(item(u128::MAX)))
    );
}

#[test]
fn завершение_активного_похода_должно_сохранять_самостоятельный_фон() {
    let (mut groups, active, background) = both();
    groups.finish(Active, active).unwrap();
    assert_eq!(groups.controlled_group(), None);
    assert_eq!(groups.group(Background).unwrap().attempt, background);
    assert_eq!(groups.item_group(item(12)), Some(Background));
}

#[test]
fn старый_отзыв_не_должен_забирать_повторно_назначенного_героя() {
    let (mut groups, _, first) = both();
    groups.recall_member(first, hero(1)).unwrap();
    groups.start(Background, vec![member(1, &[11])]).unwrap();
    let before = groups.snapshot().clone();
    assert_eq!(
        groups.recall_member(first, hero(1)),
        Err(Error::StaleAttempt)
    );
    assert_eq!(groups.snapshot(), &before);
}

#[test]
fn восстановление_должно_сохранять_полные_номера_героев_и_вещей() {
    let mut groups = Assignments::default();
    groups
        .start(Active, vec![member(u64::MAX, &[u128::MAX])])
        .unwrap();
    let loaded = Assignments::restore(groups.snapshot().clone()).unwrap();
    let participant = &loaded.group(Active).unwrap().members[0];
    assert_eq!(participant.hero.get(), u64::MAX);
    assert_eq!(participant.equipped[0].get(), u128::MAX);
}

#[test]
fn обмен_дома_не_должен_затрагивать_вещи_фона() {
    let (mut groups, active, _) = both();
    let before = groups.snapshot().clone();
    assert_eq!(
        groups.refit_active_at_home(active, vec![member(2, &[22, 12])]),
        Err(Error::ItemBusy(item(12)))
    );
    assert_eq!(groups.snapshot(), &before);
}

#[test]
fn обмен_дома_не_должен_заменять_участников() {
    let (mut groups, active, _) = both();
    let before = groups.snapshot().clone();
    assert_eq!(
        groups.refit_active_at_home(active, vec![member(3, &[31])]),
        Err(Error::ChangedFormation)
    );
    assert_eq!(groups.snapshot(), &before);
}

#[test]
fn возврат_управления_должен_продолжить_те_же_попытки_после_загрузки() {
    let (mut groups, _, background) = both();
    let before = groups.snapshot().clone();
    groups.intervene(background).unwrap();
    let mut loaded = Assignments::restore(groups.snapshot().clone()).unwrap();
    assert_eq!(loaded.controlled_group(), Some(Background));
    loaded.return_control(background).unwrap();
    assert_eq!(loaded.controlled_group(), Some(Active));
    assert_eq!(loaded.snapshot(), &before);
}

#[test]
fn при_вмешательстве_активный_поход_не_должен_завершаться() {
    let (mut groups, active, background) = both();
    groups.intervene(background).unwrap();
    let before = groups.snapshot().clone();
    assert_eq!(groups.finish(Active, active), Err(Error::ActivePaused));
    assert_eq!(groups.snapshot(), &before);
}

#[test]
fn на_паузе_активный_отряд_не_должен_менять_вещи() {
    let (mut groups, active, background) = both();
    groups.intervene(background).unwrap();
    assert_eq!(
        groups.refit_active_at_home(active, vec![member(2, &[22])]),
        Err(Error::ActivePaused)
    );
    assert_eq!(groups.item_group(item(21)), Some(Active));
}

#[test]
fn отзыв_последнего_должен_вернуть_управление_прежней_группе() {
    let (mut groups, active, background) = both();
    groups.intervene(background).unwrap();
    assert_eq!(groups.recall_member(background, hero(1)), Ok(None));
    assert_eq!(groups.controlled_group(), Some(Active));
    assert_eq!(groups.group(Active).unwrap().attempt, active);
    assert_eq!(groups.group(Background), None);
    assert_eq!(groups.hero_group(hero(1)), None);
    assert_eq!(groups.item_group(item(12)), None);
}

#[test]
fn отзыв_одного_должен_защитить_оставшихся_от_ответа_прежнего_состава() {
    let mut groups = Assignments::default();
    let first = groups
        .start(Background, vec![member(1, &[11]), member(2, &[21])])
        .unwrap();
    let next = groups.recall_member(first, hero(1)).unwrap().unwrap();
    groups.start(Active, vec![member(1, &[11])]).unwrap();
    assert_eq!(groups.finish(Background, first), Err(Error::StaleAttempt));
    assert_eq!(
        groups.group(Background),
        Some(&Assignment {
            attempt: next,
            members: vec![member(2, &[21])]
        })
    );
}

#[test]
fn повтор_завершения_после_загрузки_не_должен_освобождать_новый_отряд() {
    let mut groups = Assignments::default();
    let first = groups.start(Background, vec![member(1, &[11])]).unwrap();
    groups.finish(Background, first).unwrap();
    let mut loaded = Assignments::restore(groups.snapshot().clone()).unwrap();
    let next = loaded.start(Background, vec![member(1, &[11])]).unwrap();
    loaded.intervene(next).unwrap();
    let before = loaded.snapshot().clone();
    assert_eq!(loaded.finish(Background, first), Err(Error::StaleAttempt));
    assert_eq!(loaded.snapshot(), &before);
}

#[test]
fn завершение_не_должно_принимать_номер_соседней_группы() {
    let (mut groups, active, _) = both();
    let before = groups.snapshot().clone();
    assert_eq!(groups.finish(Background, active), Err(Error::StaleAttempt));
    assert_eq!(groups.snapshot(), &before);
}

#[test]
fn восстановление_не_должно_назначать_фон_старому_походу() {
    let mut groups = Assignments::default();
    groups.start(Active, vec![member(1, &[11])]).unwrap();
    let loaded = Assignments::restore(groups.snapshot().clone()).unwrap();
    assert_eq!(loaded.snapshot(), groups.snapshot());
    assert_eq!(loaded.group(Background), None);
}

#[test]
fn восстановление_не_должно_допускать_двойную_занятость_героя() {
    let mut snapshot = both().0.snapshot().clone();
    snapshot.active.as_mut().unwrap().members[0].hero = hero(1);
    assert_eq!(
        Assignments::restore(snapshot).unwrap_err(),
        Error::HeroBusy(hero(1))
    );
}

#[test]
fn восстановление_не_должно_допускать_двойную_занятость_вещи() {
    let mut snapshot = both().0.snapshot().clone();
    snapshot.active.as_mut().unwrap().members[0]
        .equipped
        .push(item(11));
    assert_eq!(
        Assignments::restore(snapshot).unwrap_err(),
        Error::ItemBusy(item(11))
    );
}

#[test]
fn восстановление_не_должно_допускать_один_номер_на_две_попытки() {
    let (groups, active, _) = both();
    let mut snapshot = groups.snapshot().clone();
    snapshot.background.as_mut().unwrap().attempt = active;
    assert_eq!(
        Assignments::restore(snapshot).unwrap_err(),
        Error::InvalidAttempts
    );
}

#[test]
fn восстановление_не_должно_принимать_счётчик_меньше_текущего_номера() {
    let mut snapshot = both().0.snapshot().clone();
    snapshot.last_attempt -= 1;
    assert_eq!(
        Assignments::restore(snapshot).unwrap_err(),
        Error::InvalidAttempts
    );
}

#[test]
fn восстановление_не_должно_допускать_вмешательство_без_фона() {
    let snapshot = Snapshot {
        intervening: true,
        ..Snapshot::default()
    };
    assert_eq!(
        Assignments::restore(snapshot).unwrap_err(),
        Error::MissingBackground
    );
}

#[test]
fn при_исчерпании_номеров_частичный_отзыв_не_должен_менять_состав() {
    let mut groups = Assignments::default();
    let background = groups
        .start(Background, vec![member(1, &[11]), member(2, &[21])])
        .unwrap();
    let mut snapshot = groups.snapshot().clone();
    snapshot.last_attempt = u64::MAX;
    let mut loaded = Assignments::restore(snapshot.clone()).unwrap();
    assert_eq!(
        loaded.recall_member(background, hero(1)),
        Err(Error::AttemptsExhausted)
    );
    assert_eq!(loaded.snapshot(), &snapshot);
}
