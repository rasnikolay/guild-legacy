use super::*;
use scenario_tests::{plan_for, rules, starter};

// Два условных снимка, подготовленных владельцем экипировки до и после выбора.
// Проверяем именно вход арены, без изменения вещи и без списаний.
fn set(property: Property) -> (Stats, Build) {
    let mut s = state(1);
    equip(&mut s, ItemDef::Blade, 9, Some(property));
    (
        stats(s.inventory.equipped(FOUNDER).unwrap(), &s.progress),
        starter(1).1,
    )
}

#[test]
fn сравнение_должно_совпасть_с_контактом_на_паре_и_щите() {
    for (property, group, shielded) in [(Property::Group(3), 12, 9), (Property::Shield(4), 9, 13)] {
        let gear = set(property);
        let preview = strike_preview(&gear.0, gear.1);
        assert_eq!(preview, StrikePreview { group, shielded });
        for (room, expected) in [(1, preview.group), (3, preview.shielded)] {
            let p = plan_for(rules(5, 0).with_tactics(), room, vec![gear.clone()]);
            let a = advance(&p, p.start().unwrap(), 77).unwrap();
            let hit = a
                .events
                .iter()
                .find(|e| e["attack"] == "basic" && e["kind"] == "contact")
                .unwrap();
            assert_eq!(
                hit["damage"].as_u64().unwrap() + hit["shield_loss"].as_u64().unwrap(),
                u64::from(expected)
            );
        }
    }
}

#[test]
fn смена_свойства_союзника_не_должна_подменять_начатую_добавку() {
    let make = |property| {
        plan_for(
            rules(4, 0).with_tactics(),
            3,
            vec![starter(2), set(property)],
        )
        .with_order(Order::Blueprint)
        .unwrap()
        .bonus()
        .unwrap()
    };
    let old = make(Property::Group(3));
    let next = make(Property::Shield(4));
    let mut a = old.start().unwrap();
    a.run(12, None);
    let point = a.checkpoint();
    assert!(next.restore(&point).is_err());
    assert_eq!(old.restore(&point).unwrap().view(), a.view());
}

pub(super) fn early(id: u64, sweep: bool) -> (Stats, Build) {
    let mut s = state(1);
    equip(&mut s, ItemDef::Blade, 8, Some(Property::Group(3)));
    let mut b = starter(id).1;
    (b.secondary, b.passive) = if sweep {
        (Some(Secondary::Sweep), Some(Passive::Momentum))
    } else {
        (Some(Secondary::BraceHit), Some(Passive::Vigor))
    };
    (
        stats(s.inventory.equipped(FOUNDER).unwrap(), &s.progress),
        b,
    )
}

pub(super) fn example(room: u8, members: Vec<(Stats, Build)>) -> Plan {
    let key = guild_systems::grants::Key {
        route: 6,
        difficulty: 0,
        version: 3,
    };
    plan_for(
        Scenario::new(key, 12, 6, 6, "Пример").unwrap(),
        room,
        members,
    )
}

#[test]
fn сравнение_двух_наборов_должно_совпасть_с_контактами_до_86() {
    for (sweep, damage, hp, max_hp, blocked) in
        [(true, [12, 6], 27, 30, 1), (false, [11, 0], 34, 35, 3)]
    {
        let p = example(1, vec![early(1, sweep)]);
        let preview = p.comparison(FOUNDER).unwrap();
        let exchange = preview.exchange.unwrap();
        assert_eq!(
            (
                exchange.hp_after_volley,
                exchange.damage,
                exchange.hp_after_pair,
                preview.max_hp,
                exchange.blocked
            ),
            (24, damage, hp, max_hp, blocked)
        );
        let mut a = p.start().unwrap();
        a.run(87, None);
        let h = &a.visible.heroes[0];
        assert_eq!((h.hero.hp, h.hero_max, h.blocked), (hp, max_hp, blocked));
        assert_eq!(
            a.visible
                .targets
                .iter()
                .map(|f| 24 - f.health.hp)
                .collect::<Vec<_>>(),
            damage
        );
    }
}

#[test]
fn ранний_исход_не_должен_обещать_второй_приём() {
    let p = example(1, (1..=3).map(|i| early(i, i == 1)).collect());
    let preview = p.comparison(FOUNDER).unwrap();
    assert_eq!((preview.early_win, preview.exchange), (Some(true), None));
    let mut a = p.start().unwrap();
    a.run(25, None);
    assert_eq!(a.result(), Some((true, 25)));
    assert!(
        a.member_reports()
            .iter()
            .all(|r| r.useful.sweep == 0 && r.useful.brace_hit == 0)
    );
}

#[test]
fn смена_фазы_должна_исключать_прогноз_парного_контакта() {
    let p = example(1, vec![approach_tests::member(1, 12)]);
    let row = p.comparison(FOUNDER).unwrap();
    assert_eq!((row.early_win, row.exchange), (Some(false), None));
}

#[test]
#[ignore = "Только по сигналу после экспорта, два условных назначения без профиля и наград"]
fn два_отряда_должны_сохранить_личные_итоги_пути_при_наблюдении_и_перерыве() {
    use guild_systems::{
        elapsed::{Elapsed, Event},
        tempo::{Playback, Speed},
    };
    use scheduler::fleet::{Fleet, Interval, Meta};
    use std::collections::{BTreeMap, BTreeSet};

    let plan = |id, room| example(room, vec![early(id, id == 1)]);
    let path = |away: bool| {
        let mut fleet = Fleet::default();
        let mut inputs = BTreeMap::new();
        let mut totals = [0u64; 2];
        let mut reports = BTreeMap::new();
        let mut sweeps = BTreeSet::new();
        for id in [1, 2] {
            fleet.insert(id, plan(id, 1).start().unwrap()).unwrap();
            let speed = match (away, id) {
                (true, _) => Speed::Quad,
                (false, 1) => Speed::Normal,
                _ => Speed::Double,
            };
            inputs.insert(
                id,
                Meta {
                    cycle: 1,
                    playback: Playback {
                        speed,
                        paused: false,
                    },
                    clock: Elapsed::default().propose(10, Event::Enable).next,
                    budget: None,
                },
            );
        }
        // Минутный бюджет, без повторов. Останавливаемся после одного пути
        // каждой группы и показываем только фактически рассчитанные шаги.
        use std::time::{Duration, Instant};
        let mut interval = Interval::Live(1200);
        let mut elapsed = Duration::ZERO;
        let mut longest = Duration::ZERO;
        let mut calls = 0;
        // На каждую секунду одна порция плюс возможные досрочные границы.
        for _ in 0..60 + 2 * ENCOUNTERS {
            let rows = if away {
                let start = Instant::now();
                let slices = fleet.away_slice(70, &inputs, 60).unwrap();
                let duration = start.elapsed();
                calls += 1;
                elapsed += duration;
                longest = longest.max(duration);
                assert!(
                    longest <= Duration::from_millis(100) && elapsed <= Duration::from_secs(1),
                    "Остановка пробы: вызовов {calls}, всего {elapsed:?}, максимум {longest:?}"
                );
                slices
                    .into_iter()
                    .map(|s| {
                        assert!(s.stop.is_none());
                        assert_eq!(s.clock.confirmed_through(), 70);
                        assert_eq!(s.row.remaining_budget.parts().2, 14_400);
                        s.row
                    })
                    .collect::<Vec<_>>()
            } else {
                fleet.advance(interval, &inputs, Some(1)).unwrap()
            };
            assert!(rows.iter().any(|r| r.used > 0), "Нет продвижения");
            for row in rows {
                let id = row.run_id;
                let index = (id - 1) as usize;
                totals[index] += row.used;
                let m = inputs.get_mut(&id).unwrap();
                if let Some(proposal) = row.proposal {
                    m.clock = proposal.next;
                }
                m.budget = Some(row.remaining_budget);
                if away || id != 1 {
                    assert!(row.events.is_empty());
                }
                for e in row.events {
                    if e["kind"] == "contact"
                        && e["attack"] == "sweep"
                        && (e["damage"] != 0 || e["shield_loss"] != 0)
                    {
                        sweeps.insert((row.room, e["action_id"].as_u64().unwrap()));
                    }
                }
                if row.member_reports.is_empty() {
                    continue;
                }
                let [h] = row.member_reports.as_slice() else {
                    panic!("Ожидался один герой")
                };
                assert!(h.won);
                assert_eq!(h.hero_id.get(), id);
                assert_eq!(h.steps, row.tick);
                assert_eq!(h.hero_hp + h.damage_taken, if id == 1 { 30 } else { 35 });
                assert_eq!(h.mastery, h.useful.mastery());
                if !away && id == 1 {
                    assert_eq!(
                        h.useful.sweep as usize,
                        sweeps.iter().filter(|(room, _)| *room == row.room).count()
                    );
                }
                assert!(reports.insert((id, row.room), *h).is_none());
                fleet.remove(id).unwrap();
                if row.room == ENCOUNTERS {
                    assert_eq!(
                        totals[index] + row.remaining_budget.remaining(),
                        row.remaining_budget.parts().2
                    );
                    inputs.remove(&id);
                } else {
                    fleet
                        .insert(id, plan(id, row.room + 1).start().unwrap())
                        .unwrap();
                }
            }
            if inputs.is_empty() {
                break;
            }
            interval = Interval::Resume;
        }
        assert_eq!(reports.len(), 2 * usize::from(ENCOUNTERS));
        assert!(reports[&(1, 1)].useful.sweep > 0);
        assert!(reports[&(2, 1)].brace_blocked > 0);
        if away {
            println!(
                "Только Fleet::away_slice, без записи и выдачи: шаги {totals:?}, остатки {:?}, порций {calls}, исходов {}, всего {elapsed:?}, максимум {longest:?}",
                totals.map(|steps| 14_400 - steps),
                reports.len()
            );
        }
        (totals, reports)
    };
    let live = path(false);
    assert_eq!(live, path(true));
    println!("Шаги двух групп по трём залам: {:?}", live.0);
}

#[test]
fn заточка_первого_должна_снять_остаток_щита_залпом_а_смена_клинка_вернуть_его() {
    use guild_systems::drops::for_win;
    use std::num::NonZeroU64;

    let mut s = state(3);
    let ally = starter(2).1.hero_id;
    s.inventory.add_hero(ally).unwrap();
    let mut issue = |n| {
        s.inventory
            .issue(for_win(NonZeroU64::new(n).unwrap()))
            .unwrap()
            .id
    };
    let blade = issue(1);
    let spare = issue(2);
    let other = issue(6);
    s.inventory.equip(FOUNDER, blade).unwrap();
    s.inventory.equip(ally, other).unwrap();

    let plan = |inventory: &Inventory| {
        let team = [FOUNDER, ally].map(|id| {
            (
                stats(inventory.equipped(id).unwrap(), &s.progress),
                starter(id.get()).1,
            )
        });
        example(3, team.to_vec())
    };
    let before = plan(&s.inventory);
    let mut candidate = s.inventory.clone();
    candidate.sharpen(blade).unwrap();
    let after = plan(&candidate);
    assert_eq!(plan(&s.inventory), before);
    candidate.equip(FOUNDER, spare).unwrap();
    let swapped = plan(&candidate);

    for (p, left, basic, first_loss) in
        [(before, 2, 8, 16), (after, 0, 9, 18), (swapped, 2, 12, 16)]
    {
        let preview = p.comparison(FOUNDER).unwrap();
        let target = preview.opening.remaining[0].unwrap();
        assert_eq!(
            (preview.opening.shield, target.shield, target.hp),
            (left, left, 32)
        );
        assert_eq!(preview.shielded, basic);
        assert!(preview.early_win.is_none());
        // Сверяем только два контакта. Вызов comparison сам бой не запускает.
        let mut a = p.start().unwrap();
        a.run(21, None);
        let hits = a.volley_hits();
        assert_eq!(hits.len(), 2);
        assert_eq!((hits[0].tick, hits[0].shield_loss), (16, first_loss));
        assert_eq!(
            (
                hits[1].tick,
                hits[1].shield_loss,
                hits[1].shield,
                hits[1].hp
            ),
            (20, 18, left, 32)
        );
    }
}

#[test]
fn перестановка_должна_различать_смену_жертвы_и_фактическое_снижение_потерь() {
    use std::collections::BTreeMap;
    let mut s = state(3);
    equip(&mut s, ItemDef::Blade, 9, None);
    let gear = stats(s.inventory.equipped(FOUNDER).unwrap(), &s.progress);
    let a = starter(1).1;
    let mut b = starter(2).1;
    b.secondary = Some(Secondary::BraceHit);

    let compare = |order: [Build; 2]| {
        let plan = example(3, order.map(|build| (gear.clone(), build)).to_vec());
        let mut battle = plan.start().unwrap();
        let mut events = Vec::new();
        battle.run(149, Some(&mut events));
        let reports = battle.member_reports();
        assert_eq!(reports.len(), 2);
        let mut personal = BTreeMap::new();
        let mut total = 0;
        for row in reports {
            total += row.damage_taken;
            personal.insert(row.hero_id.get(), (row.damage_taken, row.brace_blocked));
        }
        let blocks: Vec<_> = events
            .iter()
            .filter(|e| e["kind"] == "contact" && e["brace_blocked"] != Value::Null)
            .collect();
        if order[0] == b {
            assert_eq!(blocks.len(), 1);
            let block = blocks[0];
            assert_eq!(block["victim_id"], HERO);
            assert_eq!(block["brace_blocked"], 2);
            assert!(events.iter().any(|e| e["kind"] == "contact"
                && e["attack"] == "brace_hit"
                && e["actor_id"] == HERO
                && e["action_id"] == block["brace_action_id"]));
        } else {
            assert!(blocks.is_empty());
        }
        (personal, total)
    };
    assert_eq!(
        compare([a, b]),
        (BTreeMap::from([(1, (8, 0)), (2, (0, 0))]), 8)
    );
    assert_eq!(
        compare([b, a]),
        (BTreeMap::from([(1, (0, 0)), (2, (6, 2))]), 6)
    );
}

pub(super) fn opening_pair(team: Vec<(Stats, Build)>) -> Plan {
    let key = guild_systems::grants::Key {
        route: 1,
        difficulty: 0,
        version: 1,
    };
    plan_for(
        Scenario::new(key, 1, 1, 1, "Пример")
            .unwrap()
            .with_tactics(),
        1,
        team,
    )
}

#[test]
fn первый_размах_должен_совпасть_с_потерями_обеих_целей_с_учётом_остатка() {
    for (ally, passive, branch, hp, before, loss, after) in [
        (false, Passive::Vigor, None, 35, [12, 15], [11, 5], [1, 10]),
        (
            false,
            Passive::Momentum,
            None,
            30,
            [12, 15],
            [12, 6],
            [0, 9],
        ),
        (true, Passive::Momentum, None, 30, [6, 9], [6, 6], [0, 3]),
        (
            true,
            Passive::Momentum,
            Some(Branch::Assault),
            30,
            [6, 9],
            [6, 9],
            [0, 0],
        ),
    ] {
        let mut lead = early(2, true);
        lead.1.passive = Some(passive);
        lead.1.branch = branch;
        let id = lead.1.hero_id;
        let mut team = vec![lead];
        if ally {
            team.push(starter(1));
        }
        let p = opening_pair(team);
        let row = p.comparison(id).unwrap();
        assert_eq!(row.max_hp, hp);
        assert_eq!([0, 1].map(|i| row.opening.remaining[i].unwrap().hp), before);
        let sweep = row.sweep.unwrap();
        assert_eq!(json!(sweep)["hero_id"], "2");
        assert_eq!(sweep.tick, 76);
        assert_eq!(sweep.hits.map(|h| h.damage), loss);
        assert_eq!(sweep.hits.map(|h| h.hp), after);
        let mut a = p.start().unwrap();
        let mut events = Vec::new();
        a.run(77, Some(&mut events));
        for hit in sweep.hits {
            assert!(events.iter().any(|e| e["kind"] == "contact"
                && e["attack"] == "sweep"
                && e["actor_id"] == HERO
                && e["tick"] == sweep.tick
                && e["victim_id"] == hit.victim_id
                && e["damage"] == hit.damage
                && e["hp"] == hit.hp));
        }
    }
}

#[test]
fn перестановка_должна_оставить_залп_без_обещания_чужого_размаха() {
    let lead = early(1, true);
    let p = opening_pair(vec![lead.clone(), starter(2)]);
    let swapped = opening_pair(vec![starter(2), lead]);
    let row = swapped.comparison(FOUNDER).unwrap();
    assert_eq!(row.opening, p.comparison(FOUNDER).unwrap().opening);
    assert!(json!(row).get("sweep").is_none());
    assert!(
        swapped
            .comparison(starter(2).1.hero_id)
            .unwrap()
            .sweep
            .is_none()
    );
}

#[test]
fn залп_по_паре_не_должен_обещать_размах_по_одной_или_нулю_целей() {
    for (team, left) in [
        (vec![early(1, true), starter(2), starter(3)], 1),
        (vec![early(1, true), early(2, true)], 0),
    ] {
        let p = opening_pair(team);
        let row = p.comparison(FOUNDER).unwrap();
        assert_eq!(row.opening.targets, left);
        assert_eq!(row.early_win, Some(left == 0));
        assert!(row.sweep.is_none());
        let mut a = p.start().unwrap();
        a.run(25, None);
        assert_eq!(a.visible.alive().count(), left);
        assert!(a.visible.heroes.iter().all(|h| h.useful.sweep == 0));
    }
}

fn repeat_member(skill: u8, echo: bool) -> (Stats, Build) {
    use guild_systems::{circle::Bonuses, skills::Selection};
    let (stats, _) = starter(1);
    let guild = Bonuses {
        attack: 2,
        echo,
        ..Default::default()
    };
    let selection = Selection::default()
        .with_slots([1, skill, 0, 0, 0])
        .unwrap();
    (
        stats.with_guild(guild),
        Build::from_selection(FOUNDER, selection),
    )
}

fn second_action(p: &Plan, expected: &str) -> u32 {
    let mut battle = p.start().unwrap();
    let mut events = Vec::new();
    battle.run(87, Some(&mut events));
    let second = events
        .iter()
        .filter(|e| e["actor_id"] == HERO && e["kind"] == "started")
        .nth(1)
        .unwrap();
    assert_eq!(second["attack"], expected);
    battle.visible.heroes[0].brace_blocked
}

#[test]
fn прогноз_не_должен_обещать_защиту_вместо_повтора() {
    for echo in [false, true] {
        let member = repeat_member(3, echo);
        assert_eq!(member.0.attack(), 5);
        let plan = example(1, vec![member]);
        let preview = plan.comparison(FOUNDER).unwrap();
        let blocked = second_action(&plan, if echo { "power_strike" } else { "brace_hit" });
        assert_eq!(blocked == 0, echo);
        assert_eq!(preview.exchange.is_none(), echo);
    }
}

#[test]
fn прогноз_не_должен_обещать_второй_приём_вместо_повтора() {
    for echo in [false, true] {
        let plan = opening_pair(vec![repeat_member(2, echo)]);
        let preview = plan.comparison(FOUNDER).unwrap();
        second_action(&plan, if echo { "power_strike" } else { "sweep" });
        assert_eq!(preview.sweep.is_none(), echo);
    }
}
