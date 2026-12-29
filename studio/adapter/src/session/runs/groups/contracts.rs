use super::*;
use crate::{
    arena::Order,
    session::{atlas, orders},
};
fn copy(s: &State) -> State {
    decode(&encode(s).unwrap()).unwrap()
}
fn add(s: State, hero: u64, kind: &str, repeat: bool) -> State {
    add_party(s, &[hero], kind, repeat)
}
fn add_party(s: State, heroes: &[u64], kind: &str, repeat: bool) -> State {
    let route = if kind == "escort" { 7 } else { 4 };
    let map = atlas::view(&s, "map").unwrap();
    let row = map["routes"]
        .as_array()
        .unwrap()
        .iter()
        .find(|r| r["id"] == route && r["difficulty"] == 0)
        .unwrap();
    let slots = std::array::from_fn(|i| heroes.get(i).map(u64::to_string).unwrap_or_default());
    let cmd = atlas::depart(&s, "map", row["key"].as_str().unwrap(), Some(slots)).unwrap();
    let (o, f) = orders::options(&s, "map", &cmd).unwrap();
    let choices = orders::rows(&o, &f, repeat, false);
    let key = choices
        .as_array()
        .unwrap()
        .iter()
        .find(|v| v["id"] == kind)
        .unwrap()["key"]
        .as_str()
        .unwrap();
    let choice = orders::select(&s, "map", &cmd, repeat, false, key).unwrap();
    assert!(orders::select(&s, "map", &cmd, !repeat, false, key).is_err());
    let mut next = s.apply(s.revision, cmd).unwrap().unwrap();
    if repeat {
        next.enable_series(None).unwrap();
    }
    orders::begin(&mut next, choice).unwrap();
    copy(&next)
}
fn settle(s: &State) -> State {
    let mut live = results(s);
    for (&id, b) in &s.trails.company.bonuses {
        live.pending.push(Row {
            pause_window_units: 0,
            run_id: id,
            room: 4,
            cycle: 1,
            used: 0,
            tick: b.tick,
            at: 0,
            events: vec![],
            proposal: None,
            checkpoint: live.fleet.get(id).unwrap().checkpoint(),
            remaining_budget: Budget::live(0, b.playback).unwrap(),
            member_reports: vec![],
            threats: vec![],
        });
    }
    copy(&live.settle(s).unwrap())
}
#[test]
fn два_заказа_должны_сохранить_обе_выплаты_один_раз() {
    let s = add(add(recruited(), 1, "mining", false), 2, "mining", false);
    let mut s = settle(&settle(&s));
    let before = copy(&s);
    let mut stale = results(&s);
    let draft = settle(&s);
    crate::session::recover_write(&mut s, &draft, copy(&before));
    assert_eq!(s, before);
    crate::session::recover_write(&mut s, &draft, copy(&draft));
    assert_eq!(s.trails.company.workshop.alloy, 2);
    assert_eq!(s.treasury.wins(), before.treasury.wins() + 2);
    assert!(stale.settle(&s).is_err());
    assert!(reports(&s).iter().take(2).all(|r| r["alloy"] == "1"));
}
#[test]
fn повтор_должен_завести_новый_этап_и_сохранить_номер_назначения() {
    let s = add(recruited(), 1, "mining", false);
    let s = settle(&settle(&settle(&s)));
    let mut s = add(s, 1, "mining", true);
    let id = s.active.unwrap().attempt;
    for _ in 0..3 {
        s = settle(&s);
    }
    let n = s.attempt_for(id).unwrap();
    assert_ne!(id, n);
    assert_eq!(s.cycle(n), 2);
    assert_eq!(list(&s)[0]["income"]["alloy"], "1");
    assert_eq!(orders::choice(&s, n), Ok(Some(Order::Mining)));
    assert_eq!(s.trails.company.workshop.alloy, 2);
}
#[test]
fn свободное_место_должно_учитывать_все_ожидающие_заказы() {
    let mut s = add(add(recruited(), 1, "mining", false), 2, "mining", false);
    s.trails.company.workshop.alloy = u64::MAX - 1;
    assert!(encode(&s).is_err());
}
fn route(s: State, route: u8, pair: bool) -> State {
    let map = atlas::view(&s, "map").unwrap();
    let row = map["routes"]
        .as_array()
        .unwrap()
        .iter()
        .find(|r| r["id"] == route && r["difficulty"] == 0)
        .unwrap();
    let slots = ["1", if pair { "2" } else { "" }, "", "", ""].map(str::to_owned);
    let cmd = atlas::depart(&s, "map", row["key"].as_str().unwrap(), Some(slots)).unwrap();
    s.apply(s.revision, cmd).unwrap().unwrap()
}
fn cleared(s: State) -> State {
    settle(&settle(&settle(&s)))
}
#[test]
fn потеря_охраны_должна_остановить_серию_после_обычной_выдачи() {
    let s = cleared(route(recruited(), 1, false));
    let s = cleared(add(s, 1, "escort", false));
    assert!(s.trails.company.workshop.plan_escort);
    let wins = s.treasury.wins();
    let mut s = route(s, 7, true);
    s.enable_series(None).unwrap();
    orders::begin(
        &mut s,
        Order::Escort {
            hero: HeroId::new(2).unwrap(),
            failed: false,
        },
    )
    .unwrap();
    for i in 0..3 {
        let mut live = results(&s);
        let row = &mut live.pending[0];
        let mut other = row.member_reports[0].clone();
        other.hero_id = HeroId::new(2).unwrap();
        if i == 0 {
            other.hero_hp = 0;
            other.damage_taken = 25;
        }
        row.member_reports.push(other);
        row.threats.push(row.threats[0].clone());
        if i == 0 {
            row.threats[1].pressure.contacts = 1;
            row.threats[1].pressure.hp_loss = 25;
            row.threats[1].fatal = Some(guild_systems::room::Fatal {
                actor_id: 1,
                action_id: 1,
                tick: 14,
                threat: "pressure".into(),
                phase: "opening".into(),
            });
        }
        s = copy(&live.settle(&s).unwrap());
    }
    assert!(s.active.is_none());
    assert_eq!(s.treasury.wins(), wins + 1);
    assert_eq!(s.trails.company.workshop.alloy, 1);
    assert_eq!(reports(&s)[0]["escort_failed"], true);
}

fn pending() -> State {
    let mut s = add(recruited(), 1, "blueprint", false);
    s.trails.playback = Some(Playback {
        speed: Speed::Quad,
        paused: true,
    });
    cleared(s)
}
#[test]
fn выдача_перед_добавкой_должна_пережить_чтение_и_отказ() {
    let mut s = pending();
    let n = s.last.unwrap().attempt;
    let run = &list(&s)[0];
    assert_eq!(run["bonus"], true);
    assert_eq!(run["can_decline"], true);
    assert_eq!(run["room"], 4);
    assert_eq!(run["speed"], 4);
    assert_eq!(run["paused"], true);
    assert!(s.locks().unwrap().busy().heroes.contains(&FOUNDER));
    let before = copy(&s);
    let mut next = before.clone();
    orders::finish_bonus(&mut next, n, false).unwrap();
    next.revision += 1;
    crate::session::recover_write(&mut s, &next, copy(&before));
    assert_eq!(s, before);
    crate::session::recover_write(&mut s, &next, copy(&next));
    assert_eq!(s.last, before.last);
    assert_eq!(s.treasury, before.treasury);
    assert_eq!(s.trails.company.workshop.alloy, 1);
    assert!(!s.locks().unwrap().busy().heroes.contains(&FOUNDER));
    assert!(orders::finish_bonus(&mut s, n, true).is_err());
}
#[test]
fn добавка_не_должна_повторить_опыт_владение_вещь_и_рекорд() {
    let s = pending();
    let next = finish_extra(&s);
    assert_eq!(next.inventory, s.inventory);
    assert_eq!(next.treasury, s.treasury);
    assert_eq!(next.skills, s.skills);
    assert_eq!(next.progress, s.progress);
    assert_eq!(next.trails.records, s.trails.records);
    assert!(next.trails.company.workshop.plan_mining);
    assert_eq!(reports(&next)[0]["bonus_won"], true);
}
#[test]
fn другая_группа_не_должна_вытеснить_обеспеченную_квитанцию() {
    let mut s = pending();
    let n = s.last.unwrap().attempt;
    for _ in 0..3 {
        s = cleared(add(s, 2, "mining", false));
    }
    assert!(s.trails.company.previous.iter().any(|a| a.end.attempt == n));
    assert!(Live::restore(&s).is_ok());
    orders::finish_bonus(&mut s, n, false).unwrap();
    assert_eq!(copy(&s).trails.company.workshop.alloy, 4);
}
#[test]
fn перерыв_должен_продвинуть_только_другую_группу() {
    let mut s = pending();
    let n = s.last.unwrap().attempt;
    s.trails
        .company
        .bonuses
        .get_mut(&n)
        .unwrap()
        .playback
        .paused = false;
    let mut s = add(s, 2, "mining", true);
    let id = s.active.unwrap().attempt;
    let order = s.trails.company.series.orders.get_mut(&id).unwrap();
    order.clock = order
        .clock
        .propose(100, guild_systems::elapsed::Event::Enable)
        .next;
    let mut live = Live::recover(&s).unwrap();
    live.away_step(&mut s, 101, 1).unwrap();
    let next = copy(&live.snapshot(&s).unwrap());
    assert_eq!(next.trails.company.bonuses[&n].tick, 0);
    assert!(next.run().unwrap().tick > 0);
    let mut live = Live::recover(&next).unwrap();
    let mut next = next;
    live.away_step(&mut next, 101, 1).unwrap();
    assert_eq!(live.fleet.get(n).unwrap().tick(), 0);
}
#[test]
fn добавка_должна_восстановить_шаг_и_защитить_оружие_до_закрытия() {
    let mut s = pending();
    let n = s.last.unwrap().attempt;
    let b = s.trails.company.bonuses.get_mut(&n).unwrap();
    b.playback.paused = false;
    let id = b.item_ids[0];
    let mut live = Live::restore(&s).unwrap();
    live.observed = Some(n);
    live.pulse(&s, 1).unwrap();
    let next = copy(&live.snapshot(&s).unwrap());
    assert_eq!(next.trails.company.bonuses[&n].tick, 4);
    assert_eq!(
        Live::restore(&next).unwrap().fleet.get(n).unwrap().tick(),
        4
    );
    assert!(next.apply(next.revision, Command::Pin(id, true)).is_err());
    let mut broken = next;
    broken
        .trails
        .company
        .bonuses
        .get_mut(&n)
        .unwrap()
        .item_ids
        .clear();
    assert!(encode(&broken).is_err());
}
#[test]
fn запуск_должен_зарезервировать_запись_плана_и_награды() {
    let s = add(recruited(), 1, "blueprint", false);
    let next = cleared(s.clone());
    assert!(
        encode(&next).unwrap().len() + crate::store::outcome_reserve(&next)
            <= encode(&s).unwrap().len() + crate::store::outcome_reserve(&s)
    );
}

#[test]
fn счётчик_серии_должен_сохранить_три_зачисления_отдельно_от_общего_запаса() {
    let mut s = add(
        cleared(add(recruited(), 1, "mining", false)),
        1,
        "mining",
        true,
    );
    for total in 1..=3 {
        s = cleared(s);
        assert_eq!(list(&s)[0]["income"]["alloy"], total.to_string());
    }
    assert_eq!(s.trails.company.workshop.alloy, 4);
    // В старой записи нет счётчика серии. Из общей казны его восстановить нельзя.
    s.trails
        .company
        .series
        .orders
        .values_mut()
        .next()
        .unwrap()
        .alloy = 0;
    let old = copy(&s);
    assert_eq!(list(&old)[0]["income"]["alloy"], "0");
    assert_eq!(old.trails.company.workshop.alloy, 4);
}

mod options;
mod pairs;

fn with_items(count: usize, heroes: &[u64]) -> State {
    use guild_systems::inventory::{ItemDef::*, ItemSpec, Quality, Slot};
    let mut s = recruited();
    let defs = [
        Blade, Chest, Gloves, Boots, Helm, Belt, Cloak, Amulet, Offhand, Bracers, Shoulders,
        Brooch, Ring, Ring, Seal, Relic,
    ];
    for &id in heroes {
        let hero = HeroId::new(id).unwrap();
        for (slot, def) in Slot::ALL.into_iter().zip(defs).take(count) {
            if s.inventory.equipped(hero).unwrap().get(slot).is_some() {
                continue;
            }
            let row = s
                .inventory
                .issue(ItemSpec {
                    def,
                    quality: Quality::Blue,
                    base: 8,
                    property: None,
                })
                .unwrap();
            s.inventory.equip_at(hero, row.id, slot).unwrap();
        }
    }
    let mut s = add_party(s, heroes, "blueprint", false);
    s.trails.playback = Some(Playback {
        speed: Speed::Quad,
        paused: true,
    });
    for _ in 0..3 {
        let mut live = results(&s);
        let row = &mut live.pending[0];
        for &id in &heroes[1..] {
            let mut other = row.member_reports[0].clone();
            other.hero_id = HeroId::new(id).unwrap();
            row.member_reports.push(other);
            row.threats.push(row.threats[0].clone());
        }
        s = live.settle(&s).unwrap();
    }
    s
}

#[test]
fn полная_экипировка_должна_пережить_паузу_и_однократное_завершение() {
    for (count, heroes) in [(12, &[1][..]), (13, &[1]), (16, &[1]), (16, &[1, 2, 3])] {
        let s = with_items(count, heroes);
        let bytes = encode(&s).unwrap();
        let mut restored = decode(&bytes).unwrap();
        assert_eq!(encode(&restored).unwrap(), bytes);
        let n = s.last.unwrap().attempt;
        let b = &restored.trails.company.bonuses[&n];
        assert_eq!(b.item_ids.len(), count * heroes.len());
        assert!(b.playback.paused);
        assert!(
            b.item_ids
                .iter()
                .all(|id| restored.locks().unwrap().busy().items.contains(id))
        );
        Live::restore(&restored).unwrap();
        orders::finish_bonus(&mut restored, n, true).unwrap();
        assert!(orders::finish_bonus(&mut restored, n, true).is_err());
        assert_eq!(restored.treasury, s.treasury);
        assert_eq!(restored.inventory, s.inventory);
    }
}

#[test]
fn чужой_номер_в_точке_не_должен_проходить_проверку_занятости() {
    let mut s = with_items(13, &[1]);
    let other = s
        .inventory
        .equipped(HeroId::new(2).unwrap())
        .unwrap()
        .items()
        .next()
        .unwrap()
        .id();
    s.trails
        .company
        .bonuses
        .values_mut()
        .next()
        .unwrap()
        .item_ids[0] = other;
    assert!(s.locks().is_err());
    assert!(encode(&s).is_err());
}

#[test]
fn лишний_номер_в_полном_составе_не_должен_читаться() {
    let mut s = with_items(16, &[1, 2, 3]);
    let mut saved = serde_json::to_value(crate::bonus::capture(&s).unwrap()).unwrap();
    s.trails.company.bonuses.clear();
    saved[0][4].as_array_mut().unwrap().push(json!("1"));
    assert!(crate::bonus::restore(&mut s, serde_json::from_value(saved).unwrap()).is_err());
}

fn finish_extra(s: &State) -> State {
    let n = s.last.unwrap().attempt;
    let mut live = Live::restore(s).unwrap();
    let sample = add(recruited(), 1, "mining", false);
    let mut row = results(&sample).pending.pop().unwrap();
    row.room = 4;
    row.run_id = n;
    row.checkpoint = live.fleet.get(n).unwrap().checkpoint();
    live.pending.push(row);

    copy(&live.settle(s).unwrap())
}

#[test]
fn заказ_должен_оставить_место_для_дополнительной_записи() {
    let mut s = recruited();
    s.revision = u64::MAX - 4;
    let mut next = route(s, 4, false);
    assert!(orders::begin(&mut next, Order::Blueprint).is_err());
}

fn decline(s: &State) -> Result<State, String> {
    let dir = tempfile::tempdir().unwrap();
    let library = crate::library::Library::open(dir.path()).unwrap();
    library.insert_next("next-1", s).unwrap();
    library.select("next-1").unwrap();
    let mut session = Session::open(dir.path()).unwrap();
    session.decline_bonus(*s.trails.company.bonuses.keys().next().unwrap())?;
    Ok(Session::open(dir.path()).unwrap().state)
}

#[test]
fn пяти_ревизий_должно_хватить_на_завершение_или_отказ() {
    let mut s = recruited();
    s.revision = u64::MAX - 5;
    let s = cleared(add(s, 1, "blueprint", false));
    assert_eq!(s.revision, u64::MAX - 1);
    for end in [decline(&s).unwrap(), finish_extra(&s)] {
        assert_eq!(end.revision, u64::MAX);
        assert!(end.trails.company.bonuses.is_empty());
        assert_eq!(end.treasury, s.treasury);
    }
}

#[test]
fn отказ_не_должен_забирать_ревизию_другой_группы() {
    let mut s = pending();
    s.revision = u64::MAX - 4;
    assert!(s.apply(s.revision, assignment(&s, 2)).is_err());
    let mut old = assign(pending(), 2);
    old.revision = u64::MAX - 3;
    assert!(decline(&copy(&old)).is_err());
}
