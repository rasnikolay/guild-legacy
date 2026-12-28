use super::*;
use crate::{
    drops,
    growth::PersonalProgress,
    loadouts::skills::{Book, Branch, Record, Selection},
    roster::Hero,
};
use std::num::NonZeroU64;

fn id(n: u64) -> HeroId {
    HeroId::new(n).unwrap()
}

fn trio() -> (Roster, Inventory, Vec<Loadouts>) {
    let mut inventory = Inventory::new(id(1));
    let founder = Hero {
        id: id(1),
        name: "А".into(),
        progress: PersonalProgress::restore(400, None).unwrap(),
    };
    let (mut roster, _) = Roster::migrate(founder, &inventory).unwrap();
    let mut pairs = vec![Loadouts::migrate(id(1), &inventory).unwrap()];
    for n in 2..=3 {
        Change::Join(id(n))
            .apply(&mut roster, &mut inventory, &mut pairs, &Locks::default())
            .unwrap();
    }
    (roster, inventory, pairs)
}

fn slots(ids: [u64; 5]) -> Slots {
    ids.map(HeroId::new)
}

#[test]
fn загрузка_трёх_героев_должна_сохранить_состав_и_их_наборы() {
    let (roster, inventory, pairs) = trio();
    let loaded = Roster::restore(id(1), roster.heroes().to_vec(), &inventory).unwrap();
    validate(&loaded, &inventory, &pairs).unwrap();
    assert_eq!(loaded, roster);
    for pair in &pairs {
        assert_eq!(
            pair.get(Preset::First).slots[0],
            inventory
                .equipped(pair.owner())
                .unwrap()
                .items()
                .next()
                .map(Item::id)
        );
        assert!(pair.get(Preset::Second).slots.iter().all(Option::is_none));
    }
}

#[test]
fn повторное_приглашение_не_должно_выдать_новый_клинок() {
    let (mut roster, mut inventory, mut pairs) = trio();
    let before = inventory.clone();
    assert!(
        Change::Join(id(2))
            .apply(&mut roster, &mut inventory, &mut pairs, &Locks::default())
            .is_err()
    );
    assert_eq!(inventory, before);
}

#[test]
fn отдельные_походы_должны_допускать_все_три_разбиения() {
    let (roster, inventory, _) = trio();
    for split in [
        vec![[3, 0, 1, 0, 2]],
        vec![[0, 2, 0, 3, 0], [0, 0, 0, 0, 1]],
        vec![[1, 0, 0, 0, 0], [0, 2, 0, 0, 0], [0, 0, 3, 0, 0]],
    ] {
        let groups: Vec<_> = split
            .into_iter()
            .map(|ids| {
                Locks::default()
                    .prepare(&roster, &inventory, slots(ids))
                    .unwrap()
            })
            .collect();
        let locks = Locks::collect(
            &roster,
            &inventory,
            groups.iter().map(|(f, ids)| (f, ids.as_slice())),
        )
        .unwrap();
        assert_eq!(locks.busy().heroes.len(), 3);
        assert!(
            roster
                .available(&inventory, locks.busy())
                .unwrap()
                .is_empty()
        );
    }
}

#[test]
fn повтор_героя_между_походами_должен_отклонить_снимок() {
    let (roster, inventory, _) = trio();
    let (a, ai) = Locks::default()
        .prepare(&roster, &inventory, slots([1, 0, 0, 2, 0]))
        .unwrap();
    let (b, bi) = Locks::default()
        .prepare(&roster, &inventory, slots([2, 0, 3, 0, 0]))
        .unwrap();
    assert_eq!(
        Locks::collect(
            &roster,
            &inventory,
            [(&a, ai.as_slice()), (&b, bi.as_slice())]
        ),
        Err(BUSY)
    );
}

#[test]
fn чужой_экземпляр_не_должен_попасть_в_два_похода() {
    let (roster, inventory, _) = trio();
    let (a, ai) = Locks::default()
        .prepare(&roster, &inventory, slots([1, 0, 0, 0, 0]))
        .unwrap();
    let (b, _) = Locks::default()
        .prepare(&roster, &inventory, slots([2, 0, 0, 0, 0]))
        .unwrap();
    assert!(
        Locks::collect(
            &roster,
            &inventory,
            [(&a, ai.as_slice()), (&b, ai.as_slice())]
        )
        .is_err()
    );
}

#[test]
fn отправка_после_просмотра_должна_отменить_обмен() {
    let (mut roster, mut inventory, mut sets) = trio();
    let (a, items) = Locks::default()
        .prepare(&roster, &inventory, slots([2, 0, 0, 0, 0]))
        .unwrap();
    let exchange =
        Exchange::new(&roster, &inventory, &Locks::default(), 7, id(1), items[0]).unwrap();
    let locks = Locks::collect(&roster, &inventory, [(&a, items.as_slice())]).unwrap();
    let before = inventory.clone();
    assert!(
        Change::Exchange(exchange)
            .apply(&mut roster, &mut inventory, &mut sets, &locks)
            .is_err()
    );
    assert_eq!(inventory, before);
}

#[test]
fn занятый_экземпляр_должен_блокировать_всю_партию_разбора() {
    let (roster, mut inventory, _) = trio();
    let other = inventory.issue(drops::for_win(NonZeroU64::MIN)).unwrap().id;
    let (a, items) = Locks::default()
        .prepare(&roster, &inventory, slots([2, 0, 0, 0, 0]))
        .unwrap();
    let locks = Locks::collect(&roster, &inventory, [(&a, items.as_slice())]).unwrap();
    assert_eq!(
        locks.guard(&inventory, None, &[other, items[0]]),
        Err(LOCKED)
    );
}

#[test]
fn итог_пары_должен_дать_личный_опыт_только_участникам_и_один_общий_приз() {
    let (mut roster, mut inventory, _) = trio();
    let (formation, _) = Locks::default()
        .prepare(&roster, &inventory, slots([2, 0, 0, 3, 0]))
        .unwrap();
    let mut treasury = Treasury::default();
    let mut paid = 0;
    for first in [true, false] {
        let result = award_once(
            &mut paid,
            1,
            &mut roster,
            &mut inventory,
            &mut treasury,
            &formation,
            Reward {
                experience: 25,
                gold: 5,
            },
            drops::for_win(NonZeroU64::MIN),
        )
        .unwrap();
        assert_eq!(result.is_some(), first);
    }
    assert_eq!(
        [1, 2, 3].map(|n| roster.hero(id(n)).unwrap().progress.total_experience()),
        [400, 25, 25]
    );
    assert_eq!(
        treasury.balance(),
        crate::treasury::Amount { gold: 5, metal: 2 }
    );
    assert_eq!(inventory.storage().len(), 1);
}

#[test]
fn уровень_основателя_не_должен_открыть_ветвь_спутнику() {
    let (roster, _, mut sets) = trio();
    let mut book = Book {
        training: true,
        guild_drill: true,
        ..Default::default()
    };
    book.heroes.insert(
        id(2),
        Record {
            mastery: [0, 0, 12, 0],
            last: Some((2, 1)),
        },
    );
    sets[1].set_selection(Selection {
        branch: Some(Branch::Assault),
        ..Default::default()
    });
    assert!(book.validate_roster(&sets, &roster).is_err());
}

#[test]
fn второй_набор_спутника_должен_запоминать_его_вещи_и_умения() {
    let (mut roster, mut inventory, mut sets) = trio();
    let locks = Locks::default();
    let choice = Selection {
        passive: Some(crate::loadouts::skills::Passive::Vigor),
        ..Selection::default()
    };
    let blade = inventory.issue(drops::for_win(NonZeroU64::MIN)).unwrap().id;
    inventory.equip(id(2), blade).unwrap();
    sets[1].set_selection(choice);
    Change::Capture(id(2), Preset::Second)
        .apply(&mut roster, &mut inventory, &mut sets, &locks)
        .unwrap();
    for preset in [Preset::First, Preset::Second] {
        Change::Apply(id(2), preset)
            .apply(&mut roster, &mut inventory, &mut sets, &locks)
            .unwrap();
    }
    assert_eq!(sets[1].selection(), choice);
    assert_eq!(
        inventory.location(blade),
        Some(crate::inventory::Location::Equipped(
            id(2),
            crate::inventory::Slot::Blade
        ))
    );
}

#[test]
fn занятый_герой_не_должен_мешать_обмену_двух_свободных() {
    let (mut roster, mut inventory, mut sets) = trio();
    let (formation, items) = Locks::default()
        .prepare(&roster, &inventory, slots([1, 0, 0, 0, 0]))
        .unwrap();
    let locks = Locks::collect(&roster, &inventory, [(&formation, items.as_slice())]).unwrap();
    let blade = inventory
        .equipped(id(3))
        .unwrap()
        .items()
        .next()
        .unwrap()
        .id();
    let exchange = Exchange::new(&roster, &inventory, &locks, 9, id(2), blade).unwrap();
    Change::Exchange(exchange)
        .apply(&mut roster, &mut inventory, &mut sets, &locks)
        .unwrap();
    assert_eq!(
        inventory
            .equipped(id(2))
            .unwrap()
            .items()
            .next()
            .unwrap()
            .id(),
        blade
    );
}

#[test]
fn отказ_выдачи_не_должен_оставить_частичную_награду() {
    let (mut roster, mut inventory, _) = trio();
    let (formation, _) = Locks::default()
        .prepare(&roster, &inventory, slots([2, 0, 0, 3, 0]))
        .unwrap();
    let mut treasury = Treasury::default();
    let mut paid = 0;
    let before = (roster.clone(), inventory.clone(), treasury, paid);
    let mut bad = drops::for_win(NonZeroU64::MIN);
    bad.base = 0;
    assert!(
        award_once(
            &mut paid,
            1,
            &mut roster,
            &mut inventory,
            &mut treasury,
            &formation,
            Reward {
                experience: 25,
                gold: 5
            },
            bad
        )
        .is_err()
    );
    assert_eq!((roster, inventory, treasury, paid), before);
}

#[test]
fn уровень_основателя_не_должен_открывать_бонус_спутника() {
    let (mut roster, mut inventory, mut pairs) = trio();
    let before = roster.clone();
    assert!(
        Change::Choose(id(2), crate::growth::PersonalChoice::Attack)
            .apply(&mut roster, &mut inventory, &mut pairs, &Locks::default())
            .is_err()
    );
    assert_eq!(roster, before);
}

#[test]
fn надевание_со_склада_не_должно_передавать_чужой_экземпляр() {
    let (mut roster, mut inventory, mut pairs) = trio();
    let blade = inventory.issue(drops::for_win(NonZeroU64::MIN)).unwrap().id;
    let locks = Locks::default();
    Change::Equip(id(2), blade)
        .apply(&mut roster, &mut inventory, &mut pairs, &locks)
        .unwrap();
    let before = inventory.clone();
    assert!(
        Change::Equip(id(3), blade)
            .apply(&mut roster, &mut inventory, &mut pairs, &locks)
            .is_err()
    );
    assert_eq!(inventory, before);
}

#[test]
fn поход_одного_спутника_должен_оставить_доступным_бонус_другого() {
    use crate::growth::PersonalChoice;
    let (mut roster, mut inventory, mut pairs) = trio();
    let (both, _) = Locks::default()
        .prepare(&roster, &inventory, slots([2, 3, 0, 0, 0]))
        .unwrap();
    roster.gain_experience(&both, 400).unwrap();
    let (party, items) = Locks::default()
        .prepare(&roster, &inventory, slots([2, 0, 0, 0, 0]))
        .unwrap();
    let locks = Locks::collect(&roster, &inventory, [(&party, items.as_slice())]).unwrap();
    let choose = |n| Change::Choose(id(n), PersonalChoice::Health);
    assert!(
        choose(2)
            .apply(&mut roster, &mut inventory, &mut pairs, &locks)
            .is_err()
    );
    choose(3)
        .apply(&mut roster, &mut inventory, &mut pairs, &locks)
        .unwrap();
    assert_eq!(roster.hero(id(2)).unwrap().progress.choice(), None);
    assert_eq!(
        roster.hero(id(3)).unwrap().progress.choice(),
        Some(PersonalChoice::Health)
    );
}

#[test]
fn новая_сложность_должна_дать_один_приз_и_опыт_каждому_участнику() {
    use drops::atlas_data::{Offer, RETINUE, latest, reward};
    let wins = [(latest(2, 0).unwrap(), 1)].into_iter().collect();
    let offer = Offer::new("test", &wins, RETINUE, false, false).unwrap();
    let d = offer.select(&offer.key).unwrap();
    let spec = d.draw(std::num::NonZeroU128::MIN, 2).unwrap();
    let (mut roster, mut inventory, _) = trio();
    let (formation, _) = Locks::default()
        .prepare(&roster, &inventory, slots([3, 0, 2, 0, 0]))
        .unwrap();
    let mut treasury = Treasury::from_validated(crate::treasury::Amount { gold: 10, metal: 2 }, 1);
    let mut paid = 0;
    for first in [true, false] {
        let issued = award_once(
            &mut paid,
            1,
            &mut roster,
            &mut inventory,
            &mut treasury,
            &formation,
            reward(d.key).unwrap(),
            spec,
        )
        .unwrap();
        assert_eq!(issued.is_some(), first);
    }
    assert_eq!(
        treasury.balance(),
        crate::treasury::Amount { gold: 23, metal: 2 }
    );
    assert_eq!(inventory.storage().len(), 1);
    assert_eq!(
        [1, 2, 3].map(|n| roster.hero(id(n)).unwrap().progress.total_experience()),
        [400, 70, 70]
    );
}
