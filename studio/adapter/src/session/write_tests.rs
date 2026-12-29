use super::*;

fn versions() -> (State, State) {
    let before = State::new(std::num::NonZeroU128::MIN, "test", "Тест", "А").unwrap();
    let next = before
        .apply(before.revision, Command::Begin)
        .unwrap()
        .unwrap();
    (before, next)
}
#[test]
fn сверка_должна_узнать_применённое_изменение() {
    let (a, b) = versions();
    assert_eq!(ReadBack::classify(&a, &b, Some(&b)), ReadBack::Applied);
}
#[test]
fn сверка_должна_узнать_исходную_версию() {
    let (a, b) = versions();
    assert_eq!(ReadBack::classify(&a, &b, Some(&a)), ReadBack::Unchanged);
}
#[test]
fn сверка_должна_отличить_чужой_результат() {
    let (a, b) = versions();
    let mut c = b.clone();
    c.guild = "Б".into();
    assert_eq!(ReadBack::classify(&a, &b, Some(&c)), ReadBack::Diverged);
}
#[test]
fn сверка_не_должна_считать_отказ_чтения_отменой() {
    let (a, b) = versions();
    assert_eq!(ReadBack::classify(&a, &b, None), ReadBack::Unreadable);
}
#[test]
fn ошибка_экрана_после_записи_должна_вернуть_ревизию_и_закрыть_старый_выбор() {
    let dir = tempfile::tempdir().unwrap();
    let mut game = Session::open(dir.path()).unwrap();
    game.open_page(Page::Forge).unwrap();
    let key = game.prefix.clone();
    let mut next = game.state.clone();
    next.revision += 1;
    game.persist(next).unwrap();
    let reply = game.finish_request(Err("Проверка построения страницы".into()));
    assert_eq!(reply["code"], "saved_before_error");
    assert_eq!(reply["saved_revision"], game.state.revision.to_string());
    assert_ne!(key, game.prefix);
    assert_eq!(game.store.read().unwrap().unwrap(), game.state);
}

#[test]
fn финализация_не_должна_занять_ревизию_нужную_для_активного_похода() {
    let (_, mut active) = versions();
    active.revision = u64::MAX - 1;
    assert_eq!(active.finish_batch(), Err(Error::Overflow));
    assert_eq!(active.revision, u64::MAX - 1);
}
