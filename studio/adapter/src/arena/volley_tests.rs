use super::*;
use guild_systems::{drops::atlas_data, grants::Key};
use scenario_tests::{plan_for, starter};

fn grove() -> Scenario {
    Scenario::for_departure(atlas_data::Departure {
        key: Key {
            route: 2,
            difficulty: 0,
            version: 1,
        },
        completed: 0,
        goal: None,
    })
    .unwrap()
    .with_tactics()
}

fn blade(id: u64, group: bool, gloves: bool) -> (Stats, Build) {
    let mut s = state(1);
    equip(
        &mut s,
        ItemDef::Blade,
        8,
        Some(if group {
            Property::Group(3)
        } else {
            Property::Shield(4)
        }),
    );
    if gloves {
        equip(&mut s, ItemDef::Gloves, 1, None);
    }
    let b = Build::from_ids(
        starter(id).1.hero_id,
        if group { [1, 1, 0] } else { [4, 4, 0] },
    );
    (
        stats(s.inventory.equipped(FOUNDER).unwrap(), &s.progress),
        b,
    )
}

#[test]
fn остатки_пяти_целей_должны_совпасть_с_фактическим_уроном_одного_действия() {
    for (gloves, expected) in [(false, [2, 3, 0, 1, 2]), (true, [0, 1, 0, 0, 0])] {
        let team = vec![blade(1, true, gloves)];
        let opening = grove().opening(&team).unwrap()[1];
        let p = plan_for(grove(), 2, team);
        let mut a = p.restore(&p.checkpoint(15)).unwrap();
        assert!(a.volley_hits().is_empty());
        let frame = a.pulse(4).unwrap();
        let hits = a.volley_hits();
        assert_eq!(hits.len(), 5);
        assert!(
            hits.iter()
                .all(|h| h.tick == 16 && h.action_id == hits[0].action_id)
        );
        let wire = json!(opening);
        for (i, hp) in expected.into_iter().enumerate() {
            let id = i as u32 + 1;
            let h = hits.iter().find(|h| h.victim_id == id).unwrap();
            assert_eq!(wire["remaining"][i], json!({"id":id,"hp":hp,"shield":0}));
            assert_eq!((h.hp, h.damage), (hp, [18, 19, 16, 17, 18][i] - hp));
            let e = frame["events"]
                .as_array()
                .unwrap()
                .iter()
                .find(|e| {
                    e["kind"] == "contact" && e["action_id"] == h.action_id && e["victim_id"] == id
                })
                .unwrap();
            assert_eq!(e["damage"], h.damage);
        }
        assert_eq!(a.useful_actions().power_strike, 1);
        assert_eq!(
            a.volley_hits(),
            p.restore(&a.checkpoint()).unwrap().volley_hits()
        );
        assert!(json!(a.checkpoint()).get("volley").is_none());
    }
}

#[test]
fn первый_размах_должен_сохранить_сводку_залпа_и_один_зачёт() {
    let p = plan_for(grove(), 1, vec![blade(1, true, false)]);
    let a = advance(&p, p.start().unwrap(), 77).unwrap();
    let hits = a
        .events
        .iter()
        .filter(|e| e["kind"] == "contact" && e["attack"] == "sweep")
        .map(|e| e["damage"].as_u64().unwrap())
        .collect::<Vec<_>>();
    assert_eq!(hits, [12, 6]);
    assert_eq!(a.state.volley_hits().len(), 2);
    assert_eq!(a.state.useful_actions().sweep, 1);
}

#[test]
fn пробой_должен_учитывать_только_остаток_после_залпа() {
    for group in [true, false] {
        let p = plan_for(grove(), 3, vec![blade(1, group, false)]);
        let mut a = p.start().unwrap();
        a.run(77, None);
        let hit = a.volley_hits()[0];
        assert_eq!((hit.damage, hit.shield_loss, hit.shield), (0, 16, 32));
        assert_eq!(
            a.visible.targets[0].health.shield,
            if group { 24 } else { 12 }
        );
    }
}
