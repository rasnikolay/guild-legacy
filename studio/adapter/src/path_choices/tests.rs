use super::*;
use guild_systems::journey::{Effect, Route};
use std::num::NonZeroU64;

const SESSION: &str = "7:19";
const ATTEMPT: NonZeroU64 = NonZeroU64::MAX;

fn id(n: u32) -> NonZeroU32 {
    NonZeroU32::new(n).unwrap()
}

fn paths(fork: Fork) -> Offer {
    Offer::Paths(fork, [id(2), id(1)])
}

fn effects() -> [Effect; 3] {
    [(3, 5), (1, -2), (u32::MAX, 10)].map(|(n, magnitude)| Effect {
        id: id(n),
        magnitude,
    })
}

fn pending(offer: Offer) -> Journey {
    let mut journey = Journey::start(ATTEMPT, Route::Branching);
    journey.open(ATTEMPT, offer).unwrap();
    journey
}

fn resume(journey: &Journey) -> Journey {
    Journey::restore(ATTEMPT, journey.snapshot().clone()).unwrap()
}

fn answer(journey: &Journey, index: usize) -> String {
    view(journey, SESSION).unwrap()["options"][index]["token"]
        .as_str()
        .unwrap()
        .to_owned()
}

fn assert_rejected(mut journey: Journey, prefix: &str, token: &str) {
    let before = journey.clone();
    assert!(choose(&mut journey, prefix, token).is_err());
    assert_eq!(journey, before);
}

#[test]
fn экран_должен_вернуть_пустой_словарь_для_прямого_маршрута() {
    let journey = Journey::start(ATTEMPT, Route::Direct);
    assert_eq!(view(&journey, SESSION).unwrap(), json!({}));
}

#[test]
fn экран_должен_показать_пути_в_сохранённом_порядке() {
    let page = view(&pending(paths(Fork::First)), SESSION).unwrap();
    assert_eq!(page["kind"], "paths");
    let options = page["options"].as_array().unwrap();
    assert_eq!(options.len(), 2);
    assert_eq!(options[0]["title"], "Обходной");
    assert_eq!(options[1]["title"], "Прямой");
    for row in options {
        for field in ["title", "summary", "consequence", "token"] {
            assert!(!row[field].as_str().unwrap().trim().is_empty());
        }
    }
    assert_ne!(options[0]["token"], options[1]["token"]);
}

#[test]
fn экран_должен_восстановить_параметры_и_срок_усилений() {
    let journey = pending(Offer::Effects(effects()));
    let page = view(&resume(&journey), SESSION).unwrap();
    assert_eq!(page, view(&journey, SESSION).unwrap());
    assert_eq!(page["kind"], "effects");
    let options = page["options"].as_array().unwrap();
    assert_eq!(options.len(), 3);
    for (row, effect) in options.iter().zip(effects()) {
        assert_eq!(row["summary"], format!("Изменение {:+}", effect.magnitude));
        assert_eq!(row["duration"], "До конца вылазки");
        for field in ["title", "consequence", "token"] {
            assert!(!row[field].as_str().unwrap().trim().is_empty());
        }
    }
}

#[test]
fn ответ_после_загрузки_должен_использовать_параметры_из_предложения() {
    let mut journey = resume(&pending(Offer::Effects(effects())));
    let token = answer(&journey, 2);
    choose(&mut journey, SESSION, &token).unwrap();
    assert_eq!(resume(&journey).effect(), Some(effects()[2]));
}

#[test]
fn экран_должен_показать_предыдущее_решение_после_загрузки() {
    let mut journey = pending(paths(Fork::First));
    let token = answer(&journey, 0);
    choose(&mut journey, SESSION, &token).unwrap();
    journey.open(ATTEMPT, Offer::Effects(effects())).unwrap();
    let page = view(&resume(&journey), SESSION).unwrap();
    assert_eq!(page["previous"], "Выбран путь «Обходной».");
}

#[test]
fn экран_не_должен_выдавать_ключи_без_сеанса() {
    assert!(view(&pending(paths(Fork::First)), "").is_err());
}

#[test]
fn ответ_не_должен_действовать_в_новом_сеансе_после_загрузки() {
    let journey = pending(paths(Fork::First));
    assert_rejected(resume(&journey), "8:19", &answer(&journey, 0));
}

#[test]
fn ответ_не_должен_действовать_в_другой_попытке() {
    let token = answer(&pending(paths(Fork::First)), 0);
    let attempt = NonZeroU64::new(ATTEMPT.get() - 1).unwrap();
    let mut other = Journey::start(attempt, Route::Branching);
    other.open(attempt, paths(Fork::First)).unwrap();
    assert_rejected(other, SESSION, &token);
}

#[test]
fn ответ_не_должен_повторяться_после_загрузки() {
    let mut journey = pending(paths(Fork::First));
    let token = answer(&journey, 1);
    choose(&mut journey, SESSION, &token).unwrap();
    assert_rejected(resume(&journey), SESSION, &token);
}

#[test]
fn ответ_не_должен_переходить_на_следующую_развилку_с_теми_же_номерами() {
    let mut journey = pending(paths(Fork::First));
    let token = answer(&journey, 0);
    choose(&mut journey, SESSION, &token).unwrap();
    journey.open(ATTEMPT, paths(Fork::Second)).unwrap();
    assert_rejected(journey, SESSION, &token);
}

#[test]
fn ответ_не_должен_действовать_после_перестановки_других_вариантов() {
    let token = answer(&pending(Offer::Effects(effects())), 0);
    let mut reordered = effects();
    reordered.swap(1, 2);
    assert_rejected(pending(Offer::Effects(reordered)), SESSION, &token);
}

#[test]
fn ответ_не_должен_действовать_после_изменения_величины_усиления() {
    let token = answer(&pending(Offer::Effects(effects())), 1);
    let mut changed = effects();
    changed[1].magnitude += 1;
    assert_rejected(pending(Offer::Effects(changed)), SESSION, &token);
}

#[test]
fn ответ_не_должен_действовать_при_ином_предыдущем_решении() {
    let after_path = |n| {
        let mut journey = pending(paths(Fork::First));
        journey
            .choose(ATTEMPT, Choice::Path(Fork::First, id(n)))
            .unwrap();
        journey.open(ATTEMPT, Offer::Effects(effects())).unwrap();
        journey
    };
    assert_rejected(after_path(2), SESSION, &answer(&after_path(1), 0));
}

#[test]
fn ответ_не_должен_действовать_после_выхода() {
    let mut journey = pending(Offer::Effects(effects()));
    let token = answer(&journey, 0);
    journey.finish(ATTEMPT).unwrap();
    assert_rejected(journey, SESSION, &token);
}
