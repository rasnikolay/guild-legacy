use super::*;
use crate::{ids::HeroId, inventory::Inventory};

fn first() -> Variant {
    get(0, 0).unwrap()
}

#[test]
fn первые_шесть_побед_должны_сохранить_прежние_гарантии() {
    let key = latest(0, 0).unwrap();
    for completed in 0..6 {
        let pool = table(key, completed).unwrap();
        assert_eq!(
            pool.entries(),
            &[(
                super::super::for_win(std::num::NonZeroU64::new(completed + 1).unwrap()),
                100
            )]
        );
    }
    assert_eq!(table(key, 6).unwrap().entries().len(), 6);
}

#[test]
fn повторная_отправка_не_должна_занять_ту_же_гарантию() {
    let key = latest(0, 0).unwrap();
    let mut wins = Wins::from([(key, 5)]);
    let offer = Offer::new("one", &wins, first(), false, true).unwrap();
    assert!(offer.key.is_empty());
    assert!(offer.loot[0].goal_key.is_empty());
    wins.insert(key, 6);
    assert!(
        !Offer::new("two", &wins, first(), false, true)
            .unwrap()
            .key
            .is_empty()
    );
}

#[test]
fn старая_карта_не_должна_выбрать_новую_цель_по_прежней_строке() {
    let old = Offer::new("a", &Wins::new(), first(), false, false).unwrap();
    let updated = Offer::new("a", &Wins::from([(old.grant, 1)]), first(), false, false).unwrap();
    assert!(updated.select(&old.loot[0].goal_key).is_none());
    let reopened = Offer::new("b", &Wins::new(), first(), false, false).unwrap();
    assert!(reopened.select(&old.key).is_none());
}

#[test]
fn сохранённая_отправка_должна_выдать_прежнюю_вещь_независимо_от_новых_побед() {
    let old = Offer::new("a", &Wins::new(), first(), false, false).unwrap();
    let departure = old.select(&old.loot[0].goal_key).unwrap();
    assert_eq!(
        departure.draw(NonZeroU128::MIN, 1).unwrap(),
        old.loot[0].spec
    );
    assert_eq!(departure.goal, Some(old.loot[0].spec));
    assert_ne!(
        table(old.grant, 1).unwrap().entries()[0].0,
        old.loot[0].spec
    );
}

#[test]
fn цель_должна_сверяться_по_всем_свойствам_и_номеру_выдачи() {
    let offer = Offer::new("a", &Wins::new(), first(), false, false).unwrap();
    let mut departure = offer.select(&offer.loot[0].goal_key).unwrap();
    let mut inventory = Inventory::new(HeroId::FIRST);
    let issued = inventory.issue(offer.loot[0].spec).unwrap();
    let copy = inventory.issue(issued.spec).unwrap();
    let item = inventory.item(issued.id).unwrap();
    let info = crate::sorting::automatic::ordinary_r02(item);
    assert!(departure.evidence(issued, item, info).unwrap().target);
    assert!(departure.evidence(copy, item, info).is_none());
    departure.goal.as_mut().unwrap().property = None;
    assert!(departure.pool().is_err());
}

#[test]
fn источник_должен_вести_только_на_доступный_маршрут() {
    assert_eq!(
        source(&Wins::new(), Amount { gold: 60, metal: 6 }, false),
        Some((0, 0))
    );
    assert_eq!(
        source(&Wins::new(), Amount { gold: 60, metal: 6 }, true),
        None
    );
}
