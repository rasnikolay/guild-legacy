use super::*;

const ATTEMPT: NonZeroU64 = NonZeroU64::new(8).unwrap();
const OLD: NonZeroU64 = NonZeroU64::new(7).unwrap();

fn id(value: u32) -> NonZeroU32 {
    NonZeroU32::new(value).unwrap()
}

fn paths(fork: Fork) -> Offer {
    Offer::Paths(fork, [id(1), id(2)])
}

fn effects() -> [Effect; 3] {
    [3, 1, 2].map(|n| Effect {
        id: id(n),
        magnitude: n as i32 * 5,
    })
}

fn at_stop(offer: Offer) -> Journey {
    let mut journey = Journey::start(ATTEMPT, Route::Branching);
    journey.open(ATTEMPT, offer).unwrap();
    journey
}

fn resume(journey: Journey) -> Journey {
    Journey::restore(ATTEMPT, journey.snapshot().clone()).unwrap()
}

#[test]
fn поход_должен_сохранить_порядок_предложений_до_ответа() {
    let journey = resume(at_stop(Offer::Effects(effects())));
    assert_eq!(journey.pending(), Some(Offer::Effects(effects())));
    assert_eq!(journey.effect(), None);
}

#[test]
fn поход_должен_продолжиться_с_выбранным_путём_и_параметрами_усиления() {
    let mut journey = at_stop(paths(Fork::First));
    journey
        .choose(ATTEMPT, Choice::Path(Fork::First, id(2)))
        .unwrap();
    journey.open(ATTEMPT, Offer::Effects(effects())).unwrap();
    journey.choose(ATTEMPT, Choice::Effect(id(1))).unwrap();
    journey.open(ATTEMPT, paths(Fork::Second)).unwrap();

    let journey = resume(journey);
    assert_eq!(journey.path(Fork::First), Some(id(2)));
    assert_eq!(journey.effect(), Some(effects()[1]));
    assert_eq!(journey.pending(), Some(paths(Fork::Second)));
}

#[test]
fn поход_не_должен_заново_открывать_решённую_развилку() {
    let mut journey = at_stop(paths(Fork::First));
    journey
        .choose(ATTEMPT, Choice::Path(Fork::First, id(1)))
        .unwrap();
    let mut journey = resume(journey);
    assert_eq!(
        journey.open(ATTEMPT, paths(Fork::First)),
        Err(Error::UnexpectedStop)
    );
}

#[test]
fn поход_не_должен_принимать_повтор_ответа_после_загрузки() {
    let mut journey = at_stop(Offer::Effects(effects()));
    let answer = Choice::Effect(id(2));
    journey.choose(ATTEMPT, answer).unwrap();
    let mut journey = resume(journey);
    let before = journey.clone();
    assert_eq!(journey.choose(ATTEMPT, answer), Err(Error::NoPendingChoice));
    assert_eq!(journey, before);
}

#[test]
fn поход_не_должен_получить_ответ_предыдущей_попытки() {
    let mut journey = at_stop(Offer::Effects(effects()));
    let before = journey.clone();
    assert_eq!(
        journey.choose(OLD, Choice::Effect(id(1))),
        Err(Error::WrongAttempt)
    );
    assert_eq!(journey, before);
}

#[test]
fn поход_не_должен_принять_ответ_с_прошлой_развилки_при_совпадении_номеров() {
    let mut journey = at_stop(paths(Fork::First));
    let answer = Choice::Path(Fork::First, id(2));
    journey.choose(ATTEMPT, answer).unwrap();
    journey.open(ATTEMPT, paths(Fork::Second)).unwrap();
    assert_eq!(journey.choose(ATTEMPT, answer), Err(Error::NotOffered));
    assert_eq!(journey.pending(), Some(paths(Fork::Second)));
}

#[test]
fn поход_не_должен_давать_усиление_вне_предложения() {
    let mut journey = at_stop(Offer::Effects(effects()));
    let before = journey.clone();
    assert_eq!(
        journey.choose(ATTEMPT, Choice::Effect(id(4))),
        Err(Error::NotOffered)
    );
    assert_eq!(journey, before);
}

#[test]
fn поход_не_должен_подменять_предложение_до_ответа() {
    let mut journey = at_stop(Offer::Effects(effects()));
    let before = journey.clone();
    let mut changed = effects();
    changed[0].magnitude += 1;
    assert_eq!(
        journey.open(ATTEMPT, Offer::Effects(changed)),
        Err(Error::PendingChoice)
    );
    assert_eq!(journey, before);
}

#[test]
fn поход_не_должен_предлагать_один_вид_усиления_дважды() {
    let mut journey = Journey::start(ATTEMPT, Route::Branching);
    let mut options = effects();
    options[2].id = options[0].id;
    assert_eq!(
        journey.open(ATTEMPT, Offer::Effects(options)),
        Err(Error::DuplicateOption)
    );
    assert_eq!(journey.pending(), None);
}

#[test]
fn поход_должен_закончиться_с_историей_пути_без_усиления() {
    let mut journey = at_stop(paths(Fork::First));
    journey
        .choose(ATTEMPT, Choice::Path(Fork::First, id(2)))
        .unwrap();
    journey.open(ATTEMPT, Offer::Effects(effects())).unwrap();
    journey.choose(ATTEMPT, Choice::Effect(id(3))).unwrap();
    journey.open(ATTEMPT, paths(Fork::Second)).unwrap();
    journey
        .choose(ATTEMPT, Choice::Path(Fork::Second, id(1)))
        .unwrap();
    journey.finish(ATTEMPT).unwrap();

    let journey = resume(journey);
    assert_eq!(journey.path(Fork::First), Some(id(2)));
    assert_eq!(journey.path(Fork::Second), Some(id(1)));
    assert_eq!(journey.effect(), None);
    assert!(journey.snapshot().finished);
}

#[test]
fn поход_не_должен_принять_ответ_после_выхода_на_развилке() {
    let mut journey = at_stop(paths(Fork::First));
    journey.finish(ATTEMPT).unwrap();
    let mut journey = resume(journey);
    assert_eq!(journey.pending(), None);
    assert_eq!(
        journey.choose(ATTEMPT, Choice::Path(Fork::First, id(2))),
        Err(Error::Finished)
    );
}

#[test]
fn прежний_маршрут_не_должен_получить_выбор_после_обновления() {
    let mut journey = resume(Journey::start(ATTEMPT, Route::Direct));
    assert_eq!(
        journey.open(ATTEMPT, paths(Fork::First)),
        Err(Error::DirectRoute)
    );
    assert_eq!(journey.pending(), None);
}

#[test]
fn поход_не_должен_загрузить_путь_вне_предложения() {
    let mut saved = at_stop(paths(Fork::First)).snapshot().clone();
    saved.stops[0].choice = Some(Choice::Path(Fork::First, id(3)));
    assert_eq!(Journey::restore(ATTEMPT, saved), Err(Error::NotOffered));
}

#[test]
fn поход_не_должен_загрузить_активное_усиление_после_завершения() {
    let mut journey = at_stop(Offer::Effects(effects()));
    journey.choose(ATTEMPT, Choice::Effect(id(2))).unwrap();
    let mut saved = journey.snapshot().clone();
    saved.finished = true;
    assert_eq!(
        Journey::restore(ATTEMPT, saved),
        Err(Error::InvalidSnapshot)
    );
}

#[test]
fn поход_не_должен_пропускать_первую_развилку() {
    let mut journey = Journey::start(ATTEMPT, Route::Branching);
    assert_eq!(
        journey.open(ATTEMPT, paths(Fork::Second)),
        Err(Error::UnexpectedStop)
    );
}

#[test]
fn поход_не_должен_повторно_предлагать_усиление() {
    let mut journey = at_stop(Offer::Effects(effects()));
    journey.choose(ATTEMPT, Choice::Effect(id(2))).unwrap();
    let mut journey = resume(journey);
    assert_eq!(
        journey.open(ATTEMPT, Offer::Effects(effects())),
        Err(Error::UnexpectedStop)
    );
}

#[test]
fn поход_не_должен_закончиться_по_команде_предыдущей_попытки() {
    let mut journey = at_stop(Offer::Effects(effects()));
    journey.choose(ATTEMPT, Choice::Effect(id(2))).unwrap();
    let before = journey.clone();
    assert_eq!(journey.finish(OLD), Err(Error::WrongAttempt));
    assert_eq!(journey, before);
}

#[test]
fn поход_не_должен_продолжаться_по_снимку_другой_попытки() {
    let journey = Journey::start(OLD, Route::Branching);
    assert_eq!(
        Journey::restore(ATTEMPT, journey.snapshot().clone()),
        Err(Error::WrongAttempt)
    );
}
