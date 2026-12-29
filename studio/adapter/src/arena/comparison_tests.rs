use super::*;
use guild_systems::{
    drops::for_win,
    tempo::{Playback, Speed},
};
use preview_tests::example;
use scenario_tests::starter;
use std::num::NonZeroU64;

fn cover(id: u64, win: u64) -> (Stats, Build) {
    let mut s = state(1);
    // В одном составе выдачи разных побед должны иметь разные ItemId.
    for n in 1..win {
        s.inventory
            .issue(for_win(NonZeroU64::new(n).unwrap()))
            .unwrap();
    }
    let item = s
        .inventory
        .issue(for_win(NonZeroU64::new(win).unwrap()))
        .unwrap();
    s.inventory.equip(FOUNDER, item.id).unwrap();
    let mut b = starter(id).1;
    b.secondary = Some(Secondary::Cover);
    (
        stats(s.inventory.equipped(FOUNDER).unwrap(), &s.progress),
        b,
    )
}

#[test]
fn ключ_должен_совпасть_между_залами_и_после_переноса() {
    let team = vec![cover(1, 6), cover(2, 1)];
    let p = example(1, team.clone());
    let mut q = example(3, team);
    q.seed += 1;
    let key = p.comparison_key().unwrap();
    let point = serde_json::from_value(json!(q.checkpoint(15))).unwrap();
    assert_eq!(q.restore(&point).unwrap().comparison_key().unwrap(), key);
}

#[test]
fn равные_характеристики_не_должны_скрывать_смену_экземпляра() {
    let mut s = state(1);
    let mut next = || {
        equip(&mut s, ItemDef::Blade, 8, Some(Property::Group(3)));
        example(
            1,
            vec![(
                stats(s.inventory.equipped(FOUNDER).unwrap(), &s.progress),
                starter(1).1,
            )],
        )
    };
    let a = next();
    let b = next();
    assert_eq!(a.checkpoint(0), b.checkpoint(0));
    assert_ne!(a.comparison_key().unwrap(), b.comparison_key().unwrap());
}

#[test]
fn перестановка_участников_должна_исключать_прежний_итог() {
    let team = vec![cover(1, 6), cover(2, 1)];
    let mut reversed = team.clone();
    reversed.reverse();
    let a = example(1, team);
    let b = example(1, reversed);
    assert_ne!(a.comparison_key().unwrap(), b.comparison_key().unwrap());
}

#[test]
fn смена_резерва_должна_исключать_прежний_итог_при_равном_залпе() {
    let a = example(1, vec![preview_tests::early(1, true)]);
    let b = a
        .clone()
        .with_reserves(vec![(FOUNDER, Secondary::BraceHit)])
        .unwrap();
    assert_eq!(
        a.comparison(FOUNDER).unwrap().opening,
        b.comparison(FOUNDER).unwrap().opening
    );
    assert_ne!(a.comparison_key().unwrap(), b.comparison_key().unwrap());
}

#[test]
fn ранний_исход_должен_дать_одну_длительность_на_группу_без_личного_прикрытия() {
    let p = example(1, vec![cover(1, 6), cover(2, 1), cover(3, 2)]);
    assert_eq!(p.comparison(FOUNDER).unwrap().early_win, Some(true));
    let mut a = p.start().unwrap();
    let run = scheduler::batch::Run::live(
        1,
        1,
        &mut a,
        7,
        Playback {
            speed: Speed::Quad,
            paused: false,
        },
    )
    .unwrap();
    let row = scheduler::batch::advance(vec![run], None)
        .unwrap()
        .remove(0);
    assert_eq!(
        (row.tick, row.used, row.remaining_budget.remaining()),
        (25, 25, 3)
    );
    assert_eq!(row.member_reports.len(), 3);
    assert!(
        row.member_reports
            .iter()
            .all(|h| h.steps == 25 && h.school_mastery[0] == 0)
    );
}

#[test]
fn расход_одного_прикрытия_не_должен_удвоить_личный_зачёт() {
    let p = example(1, vec![cover(1, 6)]);
    let mut a = p.start().unwrap();
    a.run(87, None);
    let h = &a.visible.heroes[0];
    assert_eq!((h.blocked, h.school_uses[0]), (4, 1));
    assert!(a.member_reports().is_empty());
}

#[test]
fn пауза_должна_занять_часть_общего_окна_без_боевых_шагов() {
    use scheduler::batch::{Run, advance};
    let p = example(1, vec![cover(1, 6)]);
    let mut a = p.start().unwrap();
    let mut elapsed = 0;
    let mut active = 0;
    for (frames, speed, paused) in [
        (3, Speed::Quad, false),
        (6, Speed::Double, true),
        (2, Speed::Double, false),
    ] {
        let r = Run::live(1, 1, &mut a, frames, Playback { speed, paused }).unwrap();
        let row = advance(vec![r], None).unwrap().remove(0);
        elapsed += 4 * frames;
        let rate = row.remaining_budget.parts().1;
        if rate != 0 {
            active += row.used * 4 / u64::from(rate);
        } else {
            assert_eq!(row.used, 0);
        }
    }
    assert_eq!((elapsed, active, a.tick()), (44, 20, 16));
}

#[test]
fn отменённое_прикрытие_второго_участника_не_должно_попасть_в_зачёт() {
    let p = example(1, vec![cover(1, 6), cover(2, 1)]);
    let a = advance(&p, p.start().unwrap(), 85).unwrap();
    assert!(a.events.iter().any(|e| e["kind"] == "interrupted"
        && e["actor_id"] == 101
        && e["attack"] == "cover"
        && e["reason"] == "target_unavailable"));
    assert_eq!(
        a.state
            .visible
            .heroes
            .iter()
            .map(|h| h.school_uses[0])
            .collect::<Vec<_>>(),
        [1, 0]
    );
}

#[test]
fn одинаковые_свойства_не_должны_скрывать_смену_предмета_в_каждом_месте() {
    use ItemDef::*;
    use guild_systems::inventory::Slot;
    let items = [
        Blade, Chest, Gloves, Boots, Helm, Belt, Cloak, Amulet, Offhand, Bracers, Shoulders,
        Brooch, Ring, Ring, Seal, Relic,
    ];
    assert_eq!(items.len(), Slot::COUNT);
    for (slot, def) in Slot::ALL.into_iter().zip(items) {
        let mut s = state(1);
        let mut plan = || {
            let i = s
                .inventory
                .issue(ItemSpec {
                    def,
                    quality: Quality::Blue,
                    base: 8,
                    property: None,
                })
                .unwrap();
            s.inventory.equip_at(FOUNDER, i.id, slot).unwrap();
            example(
                1,
                vec![(
                    stats(s.inventory.equipped(FOUNDER).unwrap(), &s.progress),
                    starter(1).1,
                )],
            )
        };
        let a = plan();
        let b = plan();
        assert_eq!(a.checkpoint(0), b.checkpoint(0));
        assert_ne!(
            a.comparison_key().unwrap(),
            b.comparison_key().unwrap(),
            "{slot:?}"
        );
    }
}
