use guild_studio::{Legacy, book, gear, progress, smith, trial, wire};
use guild_systems::{
    campaign::{Command, Error, FOUNDER, State},
    forge::{self, Action},
    growth::{GrowthError, PersonalChoice, PersonalProgress},
    ids::ItemId,
    inventory::{Item, Slot, Source},
    treasury::Amount,
};
use std::num::NonZeroU128;

const V1: &[u8] = include_bytes!("fixtures/v1.json");
const V2: &[u8] = include_bytes!("fixtures/v2.json");
const V3: &[u8] = include_bytes!("fixtures/equipped-v3.json");

fn old(data: &[u8]) -> State {
    wire::migrate(&Legacy::decode(data).unwrap()).unwrap()
}
fn fresh() -> State {
    State::new(NonZeroU128::MIN, "r02", "Тест", "Рен").unwrap()
}
fn save(s: &State, command: Command) -> State {
    let next = s.apply(s.revision, command).unwrap().unwrap();
    wire::decode(&wire::encode(&next).unwrap()).unwrap()
}
fn advance(s: &State, won: bool) -> State {
    save(
        s,
        Command::Finish {
            point: s.active.unwrap(),
            won,
            steps: 97,
        },
    )
}
fn win(s: &State) -> State {
    let mut next = save(s, Command::Begin);
    for _ in 0..3 {
        next = advance(&next, true)
    }
    next
}
fn weapon(s: &State) -> &Item {
    s.inventory
        .equipped(FOUNDER)
        .unwrap()
        .get(Slot::Blade)
        .unwrap()
}
fn operation(s: &State, item: ItemId, action: Action) -> Command {
    Command::Forge(Box::new(
        forge::preview(&s.inventory, &s.treasury, s.revision, item, action).unwrap(),
    ))
}

#[test]
fn копия_v1_должна_дойти_до_повторного_открытия_после_победы() {
    let start = old(V1);
    let s = win(&start);
    assert_eq!(s.treasury.wins(), 1);
    assert_eq!(
        s.progress.total_experience(),
        start.progress.total_experience() + 25
    );
    assert_eq!(
        s.inventory.storage().len(),
        start.inventory.storage().len() + 1
    );
    assert_eq!(old(V1), start);
}
#[test]
fn копия_v2_должна_выдать_новый_предмет_за_границами_старых_чисел() {
    let start = old(V2);
    assert_eq!(start.revision, i64::MAX as u64);
    assert_eq!(weapon(&start).id().get(), u128::from(u64::MAX));
    let s = win(&start);
    let id = s.last.unwrap().reward.unwrap().id;
    assert_eq!(id.get(), u128::from(u64::MAX) + 1);
    let gear = gear::view(&s, "probe");
    let row = gear["slots"][0]["items"]
        .as_array()
        .unwrap()
        .last()
        .unwrap();
    assert_eq!(row["key"], format!("probe:{}", id.get()));
    assert_eq!(weapon(&save(&s, Command::Equip(id))).id(), id);
}
#[test]
fn после_заточки_и_смены_клинка_в_копии_v3_должна_сохраниться_ступень() {
    let start = old(V3);
    assert_eq!(weapon(&start).value(), 5);
    let id = weapon(&start).id();
    let s = win(&start);
    let offer = operation(&s, id, Action::Sharpen);
    let after = save(&s, offer.clone());
    assert_eq!(after.treasury.balance(), Amount { gold: 2, metal: 0 });
    assert_eq!(
        after.apply(s.revision, offer.clone()),
        Err(Error::StaleRevision)
    );
    assert!(after.apply(after.revision, offer).is_err());
    let second = win(&after);
    let blue = second.last.unwrap().reward.unwrap().id;
    let swapped = save(&second, Command::Equip(blue));
    let back = save(&swapped, Command::Equip(id));
    assert_eq!(weapon(&back).level(), 1);
    assert_eq!(weapon(&back).value(), 6);
    assert_eq!(weapon(&back).issued(), weapon(&start).issued());
    assert_eq!(back.treasury.balance(), Amount { gold: 7, metal: 0 });
    assert_eq!(old(V3), start);
}
#[test]
fn разбор_не_должен_удалить_последний_итог_или_вернуть_вещь_при_загрузке() {
    let s = win(&fresh());
    let reward = s.last.unwrap().reward.unwrap();
    let next = save(&s, operation(&s, reward.id, Action::Salvage));
    assert_eq!(next.last.unwrap().reward, Some(reward));
    assert!(next.last.unwrap().salvaged);
    assert!(next.inventory.item(reward.id).is_none());
    assert_eq!(next.treasury.balance().metal, 3);
    assert!(win(&next).last.unwrap().reward.unwrap().id > reward.id);
}
#[test]
fn замена_бонуса_дома_не_должна_сдвинуть_точку_или_повторить_запись() {
    let mut start = fresh();
    start.progress = PersonalProgress::from_legacy(375);
    let won = win(&start);
    let s = advance(&save(&won, Command::Begin), true);
    let chosen = save(&s, Command::Choose(PersonalChoice::Attack));
    let changed = save(&chosen, Command::Choose(PersonalChoice::Health));
    assert_eq!(changed.active, s.active);
    assert_eq!(changed.progress.total_experience(), 400);
    assert_eq!(changed.progress.bonuses().health, 5);
    assert_eq!(changed.progress.bonuses().attack, 0);
    assert_eq!(
        changed.apply(changed.revision, Command::Choose(PersonalChoice::Health)),
        Ok(None)
    );
    assert_eq!(changed.apply(changed.revision, Command::Begin), Ok(None));
    assert!(
        progress::view(&changed, "after")["options"][1]["active"]
            .as_bool()
            .unwrap()
    );
}
#[test]
fn поражение_после_двух_залов_не_должно_дать_награду() {
    let start = win(&fresh());
    let s = advance(&advance(&save(&start, Command::Begin), true), true);
    let lost = advance(&s, false);
    assert_eq!(lost.progress, start.progress);
    assert_eq!(lost.treasury, start.treasury);
    assert_eq!(lost.inventory, start.inventory);
    assert_eq!(lost.last.unwrap().steps, 291);
    assert!(lost.last.unwrap().reward.is_none());
}
#[test]
fn прежнее_подтверждение_не_должно_выдать_награду_вторично() {
    let s = advance(&advance(&save(&fresh(), Command::Begin), true), true);
    let next = advance(&s, true);
    let repeated = Command::Finish {
        point: s.active.unwrap(),
        won: true,
        steps: 97,
    };
    assert_eq!(next.apply(next.revision, repeated), Err(Error::StaleResult));
    assert_eq!(next.treasury.wins(), 1);
    assert_eq!(next.inventory.storage().len(), 1);
}
#[test]
fn переполнение_опыта_не_должно_оставлять_частичную_выдачу() {
    // Уже записанная последняя встреча из версии без проверки при старте.
    let mut s = advance(&advance(&save(&fresh(), Command::Begin), true), true);
    s.progress = PersonalProgress::restore(u64::MAX - 24, None).unwrap();
    let before = wire::encode(&s).unwrap();
    let result = s.apply(
        s.revision,
        Command::Finish {
            point: s.active.unwrap(),
            won: true,
            steps: 10,
        },
    );
    assert_eq!(result, Err(Error::Growth(GrowthError::ExperienceOverflow)));
    assert_eq!(before, wire::encode(&s).unwrap());
}
#[test]
fn запись_не_должна_переходить_через_предел_ревизии() {
    let mut s = fresh();
    s.revision = u64::MAX;
    assert_eq!(s.apply(s.revision, Command::Begin), Err(Error::Overflow));
    assert!(s.active.is_none());
}
#[test]
fn кампания_не_должна_начинать_вылазку_если_нельзя_записать_последний_зал() {
    let mut s = fresh();
    s.revision = u64::MAX - 3;
    assert_eq!(s.apply(s.revision, Command::Begin), Err(Error::Overflow));
    assert!(s.active.is_none());
}

#[test]
fn последняя_допустимая_вылазка_должна_сохраниться_на_предельной_ревизии() {
    let mut s = fresh();
    s.revision = u64::MAX - 4;
    let end = win(&s);
    assert_eq!(end.revision, u64::MAX);
    assert_eq!(end.treasury.wins(), 1);
}

#[test]
fn закрепление_не_должно_занимать_последнюю_ревизию_для_завершения() {
    let mut s = fresh();
    s.revision = u64::MAX - 4;
    let active = save(&s, Command::Begin);
    let id = weapon(&active).id();
    assert_eq!(
        active.apply(active.revision, Command::Pin(id, true)),
        Err(Error::Overflow)
    );
    assert!(
        active
            .apply(active.revision, Command::Begin)
            .unwrap()
            .is_none()
    );
}
#[test]
fn интерфейс_должен_согласовать_условия_кузницы_со_складом() {
    let s = win(&fresh());
    let reward = s.last.unwrap().reward.unwrap();
    assert_eq!(reward.source, Source::Route);
    let slot = gear::view(&s, "scope");
    let row = &slot["slots"][0]["items"][0];
    let card = smith::view(&s, reward.id, "scope").unwrap();
    assert!(card["sharpen"]["allowed"].as_bool().unwrap());
    assert_eq!(
        card["sharpen"]["token"],
        format!("{}:sharpen", row["key"].as_str().unwrap())
    );
    assert!(trial::view(&s, Some(reward.id)).is_ok());
    assert!(!book::view(&s).as_array().unwrap().is_empty());
}
