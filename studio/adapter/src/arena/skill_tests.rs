use super::*;
use guild_systems::ids::HeroId;
use guild_systems::inventory::{ItemDef, Property};

fn prepared(secondary: Secondary, branch: Option<Branch>) -> Plan {
    let (room, property, passive) = match secondary {
        Secondary::Cover | Secondary::Sunder | Secondary::Mend => {
            unreachable!("отдельные проверки школ")
        }
        Secondary::Sweep => (1, Property::Group(3), Passive::Momentum),
        Secondary::BraceHit => (3, Property::Shield(4), Passive::Vigor),
    };
    let mut campaign = state(room);
    equip(&mut campaign, ItemDef::Blade, 8, Some(property));
    let gear = campaign.inventory.equipped(FOUNDER).unwrap();
    Plan::with_build(
        1,
        room,
        stats(gear, &campaign.progress),
        42,
        Build {
            hero_id: HeroId::new(7).unwrap(),
            belt: None,
            secondary: Some(secondary),
            passive: Some(passive),
            branch,
        },
    )
    .unwrap()
}

fn run(plan: &Plan, ticks: u64) -> Advance {
    advance(plan, plan.start().unwrap(), ticks).unwrap()
}

fn contacts<'a>(batch: &'a Advance, skill: &str) -> Vec<&'a Value> {
    batch
        .events
        .iter()
        .filter(|e| e["kind"] == "contact" && e["attack"] == skill)
        .collect()
}

#[test]
fn размах_должен_делить_урон_после_обеих_прибавок() {
    let batch = run(&prepared(Secondary::Sweep, None), 77);
    let hits = contacts(&batch, "sweep");
    assert_eq!(hits.len(), 2);
    assert_eq!(hits[0]["damage"], 12);
    assert_eq!(hits[1]["damage"], 6);
    assert_eq!(hits[0]["action_id"], hits[1]["action_id"]);
    assert_eq!(batch.state.useful_actions().sweep, 1);
}

#[test]
fn наступление_должно_дать_второй_цели_полный_урон() {
    let batch = run(&prepared(Secondary::Sweep, Some(Branch::Assault)), 77);
    assert_eq!(contacts(&batch, "sweep")[1]["damage"], 12);
}

#[test]
fn размах_не_должен_занимать_откат_против_одной_цели() {
    let mut plan = prepared(Secondary::Sweep, None);
    plan.room = 3;
    let batch = run(&plan, 77);
    assert_eq!(contacts(&batch, "basic")[0]["shield_loss"], 8);
    assert_eq!(batch.state.view()["secondary_ticks"], 0);
}

#[test]
fn стойка_должна_учесть_щит_и_последующий_блок_один_раз() {
    let batch = run(&prepared(Secondary::BraceHit, None), 180);
    let hit = contacts(&batch, "brace_hit")[0];
    assert_eq!(hit["damage"], 0);
    assert_eq!(hit["shield_loss"], 12);
    let incoming = contacts(&batch, "counter");
    assert_eq!(incoming[1]["brace_action_id"], hit["action_id"]);
    assert_eq!(incoming[1]["damage"], 2);
    assert_eq!(incoming[2]["damage"], 4);
    assert_eq!(batch.state.useful_actions().brace_hit, 1);
}

#[test]
fn оборона_должна_прикрыть_два_удара_без_двойного_зачёта() {
    let batch = run(&prepared(Secondary::BraceHit, Some(Branch::Defense)), 180);
    let incoming = contacts(&batch, "counter");
    assert_eq!(incoming[1]["damage"], 2);
    assert_eq!(incoming[2]["damage"], 2);
    assert_eq!(batch.state.view()["brace_remaining"], 0);
    assert_eq!(batch.state.view()["brace_blocked"], 4);
    assert_eq!(batch.state.useful_actions().brace_hit, 1);
}

#[test]
fn повторная_стойка_не_должна_складывать_заряды() {
    let mut brace = Brace::default();
    brace.start(1, true, false);
    brace.start(2, false, false);
    let mut uses = Uses::default();
    let mut event = json!({});
    assert_eq!(brace.absorb(1, &mut uses, &mut event), 1);
    assert_eq!(event["brace_action_id"], 2);
    assert_eq!(brace.absorb(4, &mut uses, &mut event), 0);
    assert_eq!(uses.brace_hit, 1);
}

#[test]
fn стойка_без_урона_должна_давать_зачёт_только_при_первом_реальном_блоке() {
    let mut brace = Brace::default();
    brace.start(7, true, false);
    let mut uses = Uses::default();
    let mut event = json!({});
    brace.absorb(0, &mut uses, &mut event);
    assert_eq!(uses.brace_hit, 0);
    brace.absorb(3, &mut uses, &mut event);
    brace.absorb(3, &mut uses, &mut event);
    assert_eq!(uses.brace_hit, 1);
}

#[test]
fn лечение_при_полном_здоровье_не_должно_давать_зачёт() {
    let full = Target { hp: 30, shield: 0 };
    assert!(!useful_change(full, full));
    assert!(useful_change(Target { hp: 29, ..full }, full));
}

#[test]
fn живучесть_должна_добавить_пять_здоровья_при_старте() {
    let view = prepared(Secondary::BraceHit, None).start().unwrap().view();
    assert_eq!(view["hero_max"], 35);
    assert_eq!(view["hero_hp"], 35);
}

#[test]
fn усиление_должно_иметь_приоритет_над_готовой_стойкой() {
    let batch = run(&prepared(Secondary::BraceHit, None), 241);
    let starts: Vec<_> = batch
        .events
        .iter()
        .filter(|e| e["kind"] == "started" && e["actor_id"] == 0)
        .map(|e| json!([e["tick"], e["attack"]]))
        .collect();
    assert_eq!(
        json!(starts),
        json!([
            [0, "power_strike"],
            [60, "brace_hit"],
            [120, "basic"],
            [180, "power_strike"],
            [240, "brace_hit"]
        ])
    );
}

#[test]
fn перенос_должен_сохранить_защиту_откат_и_личный_итог() {
    let plan = prepared(Secondary::BraceHit, Some(Branch::Defense));
    let first = run(&plan, 100);
    let encoded = serde_json::to_value(first.state.checkpoint()).unwrap();
    assert_eq!(
        encoded["build"],
        json!({"hero_id":7,"secondary":"brace_hit","passive":"vigor","branch":"defense"})
    );
    let point = serde_json::from_value(encoded).unwrap();
    let resumed = plan.restore(&point).unwrap();
    assert_eq!(resumed.view(), first.state.view());
    let tail = advance(&plan, resumed, 1000).unwrap();
    let report = tail.result.unwrap();
    assert_eq!(report.hero_id.get(), 7);
    assert_eq!(report.mastery.brace_hit, report.useful.brace_hit.min(3));
    assert_eq!(Some(report), run(&plan, 1000).result);
}

#[test]
fn подмена_ветви_не_должна_менять_начатую_попытку() {
    let point = run(&prepared(Secondary::BraceHit, None), 77)
        .state
        .checkpoint();
    assert!(
        prepared(Secondary::BraceHit, Some(Branch::Defense))
            .restore(&point)
            .is_err()
    );
}

#[test]
fn прежняя_версия_должна_продолжаться_без_новых_ячеек() {
    for old in [plan(1), groups(2)] {
        let start = run(&old, 70);
        let wire = serde_json::to_value(start.state.checkpoint()).unwrap();
        assert!(wire.get("build").is_none());
        let restored = old.restore(&serde_json::from_value(wire).unwrap()).unwrap();
        let next = advance(&old, restored, 7).unwrap();
        assert_eq!(contacts(&next, "basic").len(), 1);
    }
}

#[test]
fn размах_должен_округлять_нечётный_урон_вниз() {
    let mut plan = prepared(Secondary::Sweep, None);
    plan.build.as_mut().unwrap().passive = None;
    let batch = run(&plan, 77);
    let hits = contacts(&batch, "sweep");
    assert_eq!(hits[0]["damage"], 11);
    assert_eq!(hits[1]["damage"], 5);
}

#[test]
fn усиление_не_должно_получать_прибавку_размаха() {
    let batch = run(&prepared(Secondary::Sweep, None), 17);
    let hits = contacts(&batch, "power_strike");
    assert_eq!(hits.len(), 2);
    assert!(hits.iter().all(|e| e["damage"] == 16));
}

#[test]
fn предел_должен_применяться_отдельно_к_каждому_новому_приёму() {
    let uses = Uses {
        sweep: 4,
        brace_hit: 2,
        ..Uses::default()
    };
    assert_eq!(
        uses.mastery(),
        Uses {
            sweep: 3,
            brace_hit: 2,
            ..Uses::default()
        }
    );
}

#[test]
fn счётчики_должны_сохранять_порядок_приёмов_для_кампании() {
    let uses = Uses {
        basic: 7,
        power_strike: 4,
        sweep: 2,
        brace_hit: 1,
    };
    assert_eq!(uses.counts(), [7, 4, 2, 1]);
}

#[test]
fn восстановление_не_должно_подменять_владельца_набора() {
    let mut plan = prepared(Secondary::Sweep, None);
    let point = run(&plan, 77).state.checkpoint();
    let build = point.build().unwrap();
    assert_eq!(build.hero_id.get(), 7);
    plan.build.as_mut().unwrap().hero_id = FOUNDER;
    assert!(plan.restore(&point).is_err());
}

#[test]
fn выбор_из_набора_должен_сохранить_смешанные_ячейки() {
    use guild_systems::loadouts::skills as loadout;
    let selection = loadout::Selection {
        belt: None,
        secondary: Some(loadout::Secondary::Sweep),
        passive: Some(loadout::Passive::Vigor),
        branch: Some(loadout::Branch::Defense),
    };
    assert_eq!(
        Build::from_selection(FOUNDER, selection),
        Build {
            hero_id: FOUNDER,
            belt: None,
            secondary: Some(Secondary::Sweep),
            passive: Some(Passive::Vigor),
            branch: Some(Branch::Defense),
        }
    );
}
