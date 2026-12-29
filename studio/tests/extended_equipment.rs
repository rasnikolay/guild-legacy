//! Проверки настоящих экземпляров и прав на них в одной кампании.
use guild_systems::{
    campaign::{Command, ENCOUNTERS, FOUNDER, State},
    chapters::{LENGTH, Stage},
    ids::{HeroId, ItemId},
    inventory::{ItemDef, ItemSpec, Location, Quality, Slot},
    loadouts::{Plan, Preset},
    roster::company::{Change, Exchange},
    stats::stats,
};
use std::num::NonZeroU128;

fn start() -> State {
    State::new(NonZeroU128::MIN, "test", "Гильдия", "Основатель").unwrap()
}

fn step(s: &State, cmd: Command) -> State {
    s.apply(s.revision, cmd).unwrap().unwrap()
}

fn ring(s: &mut State, base: u32) -> ItemId {
    s.inventory
        .issue(ItemSpec {
            def: ItemDef::Ring,
            base,
            quality: Quality::Blue,
            property: None,
        })
        .unwrap()
        .id
}

fn second() -> HeroId {
    HeroId::new(2).unwrap()
}

fn pair() -> State {
    step(&start(), Command::Company(Change::Join(second())))
}

#[test]
fn к_концу_третьей_главы_должны_собраться_шестнадцать_разных_вещей_без_случайных_выдач() {
    let mut s = start();
    for _ in 0..6 {
        s = step(&s, Command::Begin);
        for _ in 0..ENCOUNTERS {
            s = step(
                &s,
                Command::Finish {
                    point: s.active.unwrap(),
                    won: true,
                    steps: 50,
                },
            );
        }
        let id = s.last.unwrap().reward.unwrap().id;
        s = step(&s, Command::Equip(id));
    }
    let old = s.inventory.equipped(FOUNDER).unwrap().ids();
    assert!(old[..4].iter().all(Option::is_some));
    assert!(!s.inventory.extended());
    for n in 1..=3 * LENGTH {
        let won = s.earn_road_with_loot(Stage::new(n).unwrap()).unwrap();
        if n % 10 == 0 {
            let slot = Slot::ALL[usize::from(n / 10) + 3];
            let item = won.items[0];
            assert!(s.inventory.item(item.id).unwrap().fits(slot));
            s.inventory.equip_at(FOUNDER, item.id, slot).unwrap();
        }
        if n % LENGTH == 0 && n < 3 * LENGTH {
            s.trails.chapters.advance().unwrap();
        }
    }
    s.finish_road_change().unwrap();
    let gear = s.inventory.equipped(FOUNDER).unwrap();
    assert_eq!(gear.ids()[..4], old[..4]);
    assert_eq!(
        gear.items()
            .map(|i| i.id())
            .collect::<std::collections::BTreeSet<_>>()
            .len(),
        Slot::COUNT
    );
    for (index, slot) in Slot::ALL.into_iter().enumerate() {
        assert_eq!(slot as usize, index);
        assert_eq!(gear.get(slot).unwrap().slot(), slot);
    }
    let power = stats(gear, &s.progress);
    // Учитываем все 16 мест с их реальными значениями, включая оба кольца.
    assert_eq!(
        power.attack() - power.personal().attack,
        9 + 1 + 2 + 2 + 2 + 3 + 4 + 3
    );
    assert_eq!(
        power.health_bonus() - power.personal().health,
        1 + 1 + 2 + 2 + 2 + 2 + 2 + 3
    );
}

#[test]
fn повтор_должен_позволять_найти_каждый_новый_вид_после_переноса() {
    let mut s = start();
    for n in 1..=120 {
        s.earn_road(Stage::new(n).unwrap()).unwrap();
        if n == 40 || n == 80 {
            s.trails.chapters.advance().unwrap();
        }
    }
    s.inventory = start().inventory;
    for n in (10u16..=120).step_by(10) {
        let stage = Stage::new(n).unwrap();
        let main = stage.drops().next().unwrap();
        assert_eq!(main.repeat_pct, 15);
        let item = (0..256)
            .find_map(|_| {
                let reward = s.earn_road_with_loot(stage).unwrap();
                assert!(reward.win > 1);
                reward.items.into_iter().find(|i| i.spec == main.spec)
            })
            .expect("В проверяемой кампании должен встретиться повтор основной вещи");
        s.inventory
            .equip_at(FOUNDER, item.id, Slot::ALL[usize::from(n / 10) + 3])
            .unwrap();
    }
    s.finish_road_change().unwrap();
    assert_eq!(s.inventory.equipped(FOUNDER).unwrap().items().count(), 13);
}

#[test]
fn кольцо_должно_заменять_только_выбранное_место_с_тем_же_прогнозом() {
    let mut s = start();
    let [a, b, c] = [2, 3, 7].map(|n| ring(&mut s, n));
    assert!(s.apply(s.revision, Command::Equip(a)).is_err());
    assert!(
        s.apply(s.revision, Command::EquipAt(a, Slot::Helm))
            .is_err()
    );
    s = step(&s, Command::EquipAt(a, Slot::Ring1));
    s = step(&s, Command::EquipAt(b, Slot::Ring2));
    let base = stats(s.inventory.equipped(FOUNDER).unwrap(), &s.progress);
    let incoming = s.inventory.item(c).unwrap();
    for (slot, gain) in [(Slot::Ring1, 5), (Slot::Ring2, 4)] {
        let preview = base.compare_item_at(incoming, slot).unwrap();
        let after = step(&s, Command::EquipAt(c, slot));
        assert_eq!(preview.after.attack(), base.attack() + gain);
        assert_eq!(
            preview.after,
            stats(after.inventory.equipped(FOUNDER).unwrap(), &s.progress)
        );
        assert_eq!(
            after.inventory.location(c),
            Some(Location::Equipped(FOUNDER, slot))
        );
        assert_eq!(after.inventory.storage().len(), 1);
    }
}

#[test]
fn сохранённый_набор_должен_вернуть_обе_позиции_после_перестановки() {
    let mut s = start();
    let a = ring(&mut s, 2);
    let b = ring(&mut s, 3);
    s = step(&s, Command::EquipAt(a, Slot::Ring1));
    s = step(&s, Command::EquipAt(b, Slot::Ring2));
    let plan = Plan::new(&s, FOUNDER, Preset::Second, Some("Кольца")).unwrap();
    s = step(&s, Command::Loadout(Box::new(plan)));
    let mut layout = s.inventory.equipped(FOUNDER).unwrap().ids();
    layout.swap(Slot::Ring1 as usize, Slot::Ring2 as usize);
    let swapped = step(&s, Command::Outfit(vec![(FOUNDER, Box::new(layout))]));
    assert_eq!(
        swapped.inventory.location(b),
        Some(Location::Equipped(FOUNDER, Slot::Ring1))
    );
    let plan = Plan::new(&swapped, FOUNDER, Preset::Second, None).unwrap();
    let restored = step(&swapped, Command::Loadout(Box::new(plan)));
    assert_eq!(restored.inventory, s.inventory);
}

#[test]
fn обмен_должен_учитывать_две_разные_позиции_и_обоих_владельцев() {
    let mut s = pair();
    let a = ring(&mut s, 2);
    let b = ring(&mut s, 4);
    s = step(&s, Command::EquipAt(a, Slot::Ring2));
    s = step(
        &s,
        Command::Company(Change::EquipAt(second(), b, Slot::Ring1)),
    );
    let roster = s.roster().unwrap();
    let locks = s.locks().unwrap();
    assert!(Exchange::new(&roster, &s.inventory, &locks, s.revision, second(), a).is_err());
    let offer = Exchange::new_at(
        &roster,
        &s.inventory,
        &locks,
        s.revision,
        second(),
        a,
        Slot::Ring1,
    )
    .unwrap();
    assert_eq!(offer.preview().slot(), Slot::Ring1);
    let traded = step(&s, Command::Company(Change::Exchange(offer)));
    assert_eq!(
        traded.inventory.location(a),
        Some(Location::Equipped(second(), Slot::Ring1))
    );
    assert_eq!(
        traded.inventory.location(b),
        Some(Location::Equipped(FOUNDER, Slot::Ring2))
    );
    assert!(traded.inventory.storage().is_empty());
}

#[test]
fn общая_примерка_должна_занять_одну_ревизию_и_допускать_возврат() {
    let mut s = pair();
    let first = ring(&mut s, 2);
    let next = ring(&mut s, 3);
    let previous =
        [FOUNDER, second()].map(|h| (h, Box::new(s.inventory.equipped(h).unwrap().ids())));
    let mut rows = previous.clone();
    rows[0].1[12] = Some(first);
    rows[1].1[13] = Some(next);
    let after = step(&s, Command::Outfit(rows.to_vec()));
    assert_eq!(after.revision, s.revision + 1);
    assert!(
        after
            .apply(s.revision, Command::Outfit(previous.to_vec()))
            .is_err()
    );
    let back = step(&after, Command::Outfit(previous.to_vec()));
    assert_eq!(back.inventory, s.inventory);
}

#[test]
fn подбор_не_должен_забирать_вещь_у_другого_даже_если_первая_строка_её_снимает() {
    let mut s = pair();
    let a = ring(&mut s, 2);
    let clear = s.inventory.equipped(FOUNDER).unwrap().ids();
    s = step(&s, Command::EquipAt(a, Slot::Ring2));
    let mut other = s.inventory.equipped(second()).unwrap().ids();
    other[12] = Some(a);
    let plan = Command::Outfit(vec![
        (FOUNDER, Box::new(clear)),
        (second(), Box::new(other)),
    ]);
    assert!(s.apply(s.revision, plan).is_err());
    assert_eq!(
        s.inventory.location(a),
        Some(Location::Equipped(FOUNDER, Slot::Ring2))
    );
}

#[test]
fn второй_экземпляр_не_должен_появиться_ни_на_другой_руке_ни_у_спутника() {
    let mut s = pair();
    let a = ring(&mut s, 2);
    let layout = |h| Box::new(s.inventory.equipped(h).unwrap().ids());
    let mut first = layout(FOUNDER);
    first[12] = Some(a);
    for h in [FOUNDER, second()] {
        let mut other = layout(h);
        other[13] = Some(a);
        let rows = vec![(FOUNDER, first.clone()), (h, other)];
        assert!(s.apply(s.revision, Command::Outfit(rows)).is_err());
    }
    first[13] = Some(a);
    assert!(
        s.apply(s.revision, Command::Outfit(vec![(FOUNDER, first)]))
            .is_err()
    );
    assert_eq!(s.inventory.location(a), Some(Location::Storage));
}
