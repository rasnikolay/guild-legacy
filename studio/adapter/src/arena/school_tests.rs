use super::*;
use guild_systems::tempo::{Playback, Speed};
use scenario_tests::{plan_for, rules, starter};
use scheduler::batch::{self, Run};

fn watch(id: u64, warden: bool) -> (Stats, Build) {
    let (stats, mut b) = starter(id);
    b.secondary = Some(Secondary::Cover);
    b.passive = Some(Passive::FormationGuard);
    b.branch = warden.then_some(Branch::Warden);
    (stats, b)
}

fn breach(attack: u32, breaker: bool) -> (Stats, Build) {
    let mut s = state(3);
    equip(&mut s, ItemDef::Blade, attack.min(9), None);
    if attack > 9 {
        equip(&mut s, ItemDef::Gloves, attack - 9, None);
    }
    let gear = s.inventory.equipped(FOUNDER).unwrap();
    let mut b = starter(1).1;
    b.secondary = Some(Secondary::Sunder);
    b.passive = Some(Passive::Focus);
    b.branch = breaker.then_some(Branch::Breaker);
    (stats(gear, &s.progress), b)
}

fn cover(actor: u32, id: u64) -> Action {
    Action {
        id,
        actor,
        skill: Move::Cover,
        victims: vec![1],
        contact: 76,
        intent: None,
        mark: Default::default(),
    }
}

fn counter(snapshot: &mut Snapshot, index: usize, damage: u32) -> Value {
    let mut event = json!({});
    let (_, source) =
        snapshot.heroes[index].receive(damage, &mut false, false, false, None, &mut event);
    if let Some(source) = source.credit() {
        snapshot.credit_cover(source);
    }
    event
}

#[test]
fn пробитие_должно_тратить_бонус_только_на_щит() {
    for (breaker, shield, expected) in [
        (false, 12, (12, 4, 6)),
        (false, 0, (0, 10, 0)),
        (true, 12, (12, 8, 10)),
        (true, 3, (3, 10, 3)),
    ] {
        let (stats, b) = breach(8, breaker);
        let mut target = Target { hp: 20, shield };
        let damage = b.damage(&stats, 1, shield > 0);
        let (hit, bonus) = schools::strike(&mut target, damage, Move::Sunder, Some(b), false);
        assert_eq!((hit.shield_loss, hit.hp_loss, bonus), expected);
        assert_eq!(b.damage(&stats, 2, false), 8);
    }
}

#[test]
fn контакт_должен_сообщить_фактический_раскол_и_один_зачёт() {
    let p = plan_for(rules(4, 0), 3, vec![breach(8, true)]);
    let row = advance(&p, p.start().unwrap(), 77).unwrap();
    let hit = row
        .events
        .iter()
        .find(|e| e["kind"] == "contact" && e["attack"] == "sunder")
        .unwrap();
    assert_eq!(hit["shield_bonus"], 10);
    assert_eq!(hit["shield_loss"], 16);
    assert_eq!(hit["damage"], 4);
    assert_eq!(row.state.view()["heroes"][0]["useful_actions"]["sunder"], 1);
    assert_eq!(row.state.useful_actions().counts(), [0, 1, 0, 0]);
}

#[test]
fn неподходящий_состав_не_должен_занимать_окно_приёма() {
    for (input, room) in [(watch(1, false), 3), (breach(8, false), 1)] {
        let mut a = plan_for(rules(4, 0), room, vec![input]).start().unwrap();
        let h = &mut a.visible.heroes[0];
        let targets = &a.visible.targets;
        assert!(h.prepare(targets, 0).0 == Move::Power);
        assert!(h.prepare(targets, 60).0 == Move::Basic);
        assert_eq!(h.secondary_until, 0);
    }
}

#[test]
fn повтор_должен_ждать_девяносто_шагов_и_уступать_усилению() {
    let mut a = plan_for(rules(4, 0), 1, vec![watch(1, false)])
        .start()
        .unwrap();
    let h = &mut a.visible.heroes[0];
    let targets = &a.visible.targets;
    assert!(h.prepare(targets, 0).0 == Move::Power);
    assert!(h.prepare(targets, 60).0 == Move::Cover);
    assert!(h.prepare(targets, 149).0 == Move::Basic);
    assert!(h.prepare(targets, 150).0 == Move::Cover);
    assert!(h.prepare(targets, 180).0 == Move::Power);
}

#[test]
fn защита_строя_должна_уменьшить_каждый_остаток_после_обычного_блока() {
    let p = plan_for(rules(3, 0), 1, vec![watch(1, false)]);
    let setup = Setup {
        hero_hp: 25,
        enemies: vec![
            Enemy {
                id: 1,
                hp: 30,
                damage: 4,
            },
            Enemy {
                id: 2,
                hp: 30,
                damage: 2,
            },
        ],
    };
    let frame = advance(&p, Arena::from_setup(p.clone(), setup, 0).unwrap(), 17).unwrap();
    let hits: Vec<_> = frame
        .events
        .iter()
        .filter(|e| e["attack"] == "counter" && e["kind"] == "contact")
        .map(|e| (e["damage"].clone(), e["formation_blocked"].clone()))
        .collect();
    assert_eq!(hits, [(json!(2), json!(1)), (json!(1), json!(1))]);
}

#[test]
fn одиночка_должен_прикрыть_лишь_себя_без_повторного_зачёта() {
    let p = plan_for(rules(3, 0), 1, vec![watch(1, true)]);
    let mut frame = advance(&p, p.start().unwrap(), 77).unwrap();
    let hit = frame
        .events
        .iter()
        .find(|e| e["attack"] == "cover" && e["kind"] == "contact")
        .unwrap();
    assert_eq!(hit["cover_ids"], json!([0]));
    let snapshot = &mut frame.state.visible;
    assert_eq!(counter(snapshot, 0, 1)["cover_action_id"], hit["action_id"]);
    assert_eq!(counter(snapshot, 0, 3)["cover_blocked"], 2);
    assert!(counter(snapshot, 0, 1).get("cover_blocked").is_none());
    assert_eq!(snapshot.heroes[0].school_uses, [1, 0]);
}

#[test]
fn два_получателя_должны_дать_один_зачёт_лишь_после_поглощения() {
    let mut snapshot = plan_for(rules(4, 0), 1, vec![starter(1), starter(2), watch(3, true)])
        .start()
        .unwrap()
        .visible;
    let mut event = json!({});
    snapshot.apply_cover(2, &cover(102, 7), false, Some(&mut event));
    assert_eq!(event["cover_ids"], json!([0, 101]));
    counter(&mut snapshot, 0, 0);
    assert_eq!(snapshot.heroes[2].school_uses, [0, 0]);
    assert_eq!(counter(&mut snapshot, 0, 2)["cover_blocked"], 2);
    assert_eq!(counter(&mut snapshot, 1, 3)["cover_actor_id"], 102);
    assert_eq!(snapshot.heroes[2].school_uses, [1, 0]);
}

#[test]
fn новое_прикрытие_должно_заменить_предыдущее_без_удвоения() {
    let mut snapshot = plan_for(
        rules(4, 0),
        1,
        vec![starter(1), watch(2, false), watch(3, false)],
    )
    .start()
    .unwrap()
    .visible;
    snapshot.apply_cover(1, &cover(101, 6), false, None);
    snapshot.apply_cover(2, &cover(102, 7), false, None);
    for _ in 0..2 {
        let hit = counter(&mut snapshot, 0, 5);
        assert_eq!(hit["cover_action_id"], 7);
        assert_eq!(hit["blocked"], 2);
    }
    assert_eq!(counter(&mut snapshot, 0, 5)["blocked"], 0);
    assert_eq!(snapshot.heroes[1].school_uses, [0, 0]);
    assert_eq!(snapshot.heroes[2].school_uses, [1, 0]);
}

#[test]
fn отчёт_должен_ограничить_зачёт_отдельно_от_сырого_счётчика() {
    let mut h = plan(1).start().unwrap().visible.heroes.remove(0);
    let old = serde_json::to_value(h.report(true, 1)).unwrap();
    assert!(old.get("school_uses").is_none() && old.get("school_mastery").is_none());
    h.school_uses = [5, 4];
    let report = h.report(true, 1);
    assert_eq!(report.school_mastery, [3, 3]);
    assert_eq!(report.school_uses, [5, 4]);
}

#[test]
fn возобновление_в_замахе_должно_сохранить_итог_на_обеих_скоростях_и_в_фоне() {
    let p = plan_for(rules(3, 0).with_tactics(), 3, vec![breach(15, true)]);
    let first = advance(&p, p.start().unwrap(), 69).unwrap();
    let bytes = serde_json::to_vec(&first.state.checkpoint()).unwrap();
    let point = serde_json::from_slice(&bytes).unwrap();
    let mut wrong = p.clone();
    wrong.build.as_mut().unwrap().branch = None;
    assert!(wrong.restore(&point).is_err());
    let control = advance(&p, first.state, 8).unwrap();
    assert_eq!(control.result.unwrap().school_mastery, [0, 1]);
    for (speed, frames, observed) in [
        (Speed::Normal, 8, Some(7)),
        (Speed::Quad, 2, Some(7)),
        (Speed::Double, 4, None),
    ] {
        let mut a = p.restore(&point).unwrap();
        let row = batch::advance(
            vec![
                Run::live(
                    7,
                    1,
                    &mut a,
                    frames,
                    Playback {
                        speed,
                        paused: false,
                    },
                )
                .unwrap(),
            ],
            observed,
        )
        .unwrap()
        .remove(0);
        assert_eq!(row.member_reports, control.state.member_reports());
        assert_eq!(a.view(), control.state.view());
        if observed.is_some() {
            assert_eq!(row.events, control.events)
        } else {
            assert!(row.events.is_empty())
        }
        let again = batch::advance(
            vec![Run::live(7, 1, &mut a, 1, Playback::BACKGROUND).unwrap()],
            None,
        )
        .unwrap();
        assert!(again[0].member_reports.is_empty());
    }
}

#[test]
fn прикрытие_союзника_должно_сохраниться_при_восстановлении_и_работе_без_событий() {
    let p = plan_for(rules(4, 0), 1, vec![starter(1), watch(2, true)]);
    let first = advance(&p, p.start().unwrap(), 72).unwrap();
    let mut hidden = p.restore(&first.state.checkpoint()).unwrap();
    let contact_tick = hidden
        .windups
        .iter()
        .find(|action| action.skill == Move::Cover)
        .unwrap()
        .contact;
    let ticks = contact_tick + 1 - hidden.tick();
    let watched = advance(&p, first.state, ticks).unwrap();
    hidden.run(ticks, None);
    assert_eq!(hidden.view(), watched.state.view());
    let contact = watched
        .events
        .iter()
        .find(|e| e["kind"] == "contact" && e["attack"] == "cover")
        .unwrap();
    assert_eq!(contact["cover_ids"], json!([0, 101]));
    let after = p.restore(&hidden.checkpoint()).unwrap();
    assert_eq!(after.view(), hidden.view());
    assert_eq!(
        after.view()["heroes"][0]["cover_action_id"],
        contact["action_id"]
    );
    assert_eq!(after.view()["heroes"][1]["mastery"]["cover"], 1);
    let mut changed = p.clone();
    changed.allies[0].build.passive = None;
    assert!(changed.restore(&hidden.checkpoint()).is_err());
}

#[test]
fn номера_новых_ячеек_должны_сохранять_порядок_независимых_категорий() {
    let owner = starter(1).1.hero_id;
    assert_eq!(Build::from_ids(owner, [3, 3, 3]), watch(1, true).1);
    assert_eq!(Build::from_ids(owner, [4, 4, 4]), breach(8, true).1);
    assert_eq!(Build::from_ids(owner, [0, 0, 0]), starter(1).1);
}
