use super::super::{Request, room, views};
use crate::wire::{decode, encode};
use guild_systems::{
    campaign::{Command, FOUNDER, State},
    ids::HeroId,
    room::Summary,
    roster::company::Change,
};
use serde_json::json;
use std::num::NonZeroU128;

fn step(s: &State, command: Command) -> State {
    s.apply(s.revision, command).unwrap().unwrap()
}
fn id(n: u64) -> HeroId {
    HeroId::new(n).unwrap()
}
fn party(slots: [u64; 5]) -> State {
    let mut s = State::new(NonZeroU128::MIN, "test", "А", "Б").unwrap();
    for n in [2, 3] {
        s = step(&s, Command::Company(Change::Join(id(n))));
    }
    step(&s, Command::SendParty(0, slots.map(HeroId::new)))
}
fn report(s: &State, won: bool) -> Command {
    let reports: Vec<_> = s
        .run()
        .unwrap()
        .formation
        .participants()
        .enumerate()
        .map(|(i, id)| {
            let hero_hp = if won && i == 1 { 10 } else { 0 };
            (
                id,
                Summary {
                    hero_hp,
                    damage_taken: 30 - hero_hp,
                    blocked: 1,
                    brace_blocked: 0,
                    interrupted: 1,
                    useful: [4, 1, 0, 0],
                },
            )
        })
        .collect();
    Command::TeamReport {
        healing: vec![[0; 4]; reports.len()],
        school_uses: vec![[0; 2]; reports.len()],
        threats: Vec::new(),
        point: s.active.unwrap(),
        won,
        steps: 240,
        reports,
    }
}
fn reopen(s: &State) -> State {
    decode(&encode(s).unwrap()).unwrap()
}

#[test]
fn группа_должна_восстановить_замахи_и_места() {
    let s = party([3, 0, 1, 0, 2]);
    let mut arena = room::open(&s).unwrap();
    arena.pulse(4).unwrap();
    let next = step(
        &s,
        Command::SaveRoom {
            point: s.active.unwrap(),
            tick: arena.tick(),
            playback: s.playback().unwrap(),
        },
    );
    let copy = reopen(&next);
    let view = room::open(&copy).unwrap().view();
    assert_eq!(view, arena.view());
    assert_eq!(view["rules_version"], 4);
    assert_eq!(view["heroes"][0]["hero_id"], "3");
    assert_eq!(
        views::run(&copy).unwrap()["slots"],
        json!(["3", "", "1", "", "2"])
    );
}

#[test]
fn победа_должна_начислить_общий_приз_один_раз_и_опыт_только_участникам() {
    let mut s = party([2, 0, 0, 3, 0]);
    let before = s.inventory.last_item_id().get();
    for _ in 0..2 {
        s = reopen(&step(&s, report(&s, true)));
    }
    let command = report(&s, true);
    let copy = reopen(&step(&s, command.clone()));
    assert_eq!(copy.treasury.wins(), 1);
    assert_eq!(copy.inventory.last_item_id().get(), before + 1);
    assert_eq!(copy.progress.total_experience(), 0);
    for n in [2, 3] {
        assert_eq!(
            copy.roster()
                .unwrap()
                .hero(id(n))
                .unwrap()
                .progress
                .total_experience(),
            25
        );
        assert_eq!(copy.skills.record(id(n)).mastery, [9, 3, 0, 0]);
    }
    assert!(copy.apply(copy.revision, command).is_err());
    let receipt = views::receipt(&copy).unwrap();
    assert_eq!(receipt["members"][0]["xp"], 25);
    assert_eq!(receipt["members"][0]["hero_hp"], 0);
    assert_eq!(receipt["battle"]["mastery"]["basic"], 6);
    assert!(copy.locks().unwrap().busy().heroes.is_empty());
}

#[test]
fn поражение_должно_освободить_отряд_без_выдачи() {
    let s = party([1, 0, 0, 0, 3]);
    let copy = reopen(&step(&s, report(&s, false)));
    assert_eq!(copy.treasury, s.treasury);
    assert_eq!(copy.inventory, s.inventory);
    assert!(copy.locks().unwrap().busy().heroes.is_empty());
    assert_eq!(views::receipt(&copy).unwrap()["members"][1]["xp"], 0);
}
#[test]
fn занятость_должна_защищать_вещи_только_участников() {
    let s = reopen(&party([2, 0, 0, 0, 3]));
    let item = |hero| {
        s.inventory
            .equipped(hero)
            .unwrap()
            .items()
            .next()
            .unwrap()
            .id()
    };
    assert!(
        s.apply(s.revision, Command::Pin(item(id(2)), true))
            .is_err()
    );
    assert!(
        s.apply(s.revision, Command::Pin(item(FOUNDER), true))
            .is_ok()
    );
}
#[test]
fn загрузка_должна_отвергнуть_подменённую_бронь_вещи() {
    let mut s = party([1, 2, 0, 0, 0]);
    s.trails.company.runs.get_mut(&1).unwrap().item_ids.pop();
    assert!(s.validate().is_err());
}
#[test]
fn повтор_не_должен_изменить_строй_в_пути() {
    let s = party([1, 2, 0, 0, 0]);
    assert!(
        s.apply(
            s.revision,
            Command::SendParty(0, [2, 1, 0, 0, 0].map(HeroId::new))
        )
        .is_err()
    );
}
#[test]
fn запрос_карты_должен_различать_продолжение_и_отправку() {
    for request in [
        json!({"op":"depart","key":"a"}),
        json!({"op":"depart","key":"a","slots":["1","","2","",""]}),
        json!({"op":"company_preview","key":"b"}),
        json!({"op":"company","key":"c"}),
    ] {
        assert!(serde_json::from_value::<Request>(request).is_ok());
    }
}

#[test]
fn назначенный_основатель_должен_видеть_причину_блокировки_бонуса() {
    let mut state = party([1, 0, 0, 0, 0]);
    state.progress = guild_systems::growth::PersonalProgress::from_legacy(400);
    let view = crate::progress::view(&state, "p");
    assert_eq!(view["options"][0]["enabled"], false);
    assert_eq!(view["options"][1]["enabled"], false);
    assert!(view["hint"].as_str().unwrap().contains("в походе"));
    assert!(
        state
            .apply(
                state.revision,
                Command::Choose(guild_systems::growth::PersonalChoice::Health)
            )
            .is_err()
    );
}
#[test]
fn потеря_ответа_не_должна_повторить_общую_выдачу() {
    let mut s = party([1, 0, 2, 0, 0]);
    for _ in 0..2 {
        s = step(&s, report(&s, true));
    }
    let command = report(&s, true);
    let next = step(&s, command.clone());
    super::super::recover_write(&mut s, &next, reopen(&next));
    assert_eq!(s.progress.total_experience(), 25);
    assert_eq!(s.treasury.balance().gold, 5);
    assert!(s.apply(s.revision, command).is_err());
}

#[test]
fn двор_должен_показать_свободных_и_занятых_с_их_экипировкой() {
    let mut s = party([2, 0, 3, 0, 0]);
    s.skills.training = true;
    let home = views::home(&reopen(&s));
    let heroes = &home["yard"]["heroes"];
    assert_eq!(heroes.as_array().unwrap().len(), 3);
    assert_eq!(heroes[0]["equipment"], home["equipment"]);
    assert_eq!(heroes[0]["free"], true);
    assert_eq!(heroes[1]["hero_id"], "2");
    assert_eq!(heroes[1]["free"], false);
    assert_eq!(heroes[2]["free"], false);
    assert_eq!(home["yard"]["training"], true);
    assert_eq!(home["yard"]["guild_drill"], false);
}

#[test]
fn личная_строка_должна_получить_текущий_путь_своего_героя() {
    let s = party([3, 0, 2, 0, 0]);
    let end = step(&s, report(&s, false));
    let before = encode(&end).unwrap();
    let v = views::archived(&end, end.last.unwrap().attempt).unwrap();
    for (i, n) in [3, 2].into_iter().enumerate() {
        assert_eq!(
            v["members"][i]["path"],
            crate::company::milestones::view(&end, id(n)).unwrap()
        );
    }
    assert_eq!(before, encode(&end).unwrap());
}

#[test]
fn пустой_фильтр_не_должен_становиться_командой_на_всю_сумку() {
    let v = json!({"op":"surplus_preview","keep":1,"scope_key":null,"ids":null});
    assert!(serde_json::from_value::<Request>(v).is_err());
    let v = json!({"op":"surplus_preview","keep":1,"scope_key":"p","ids":["9007199254740993"]});
    assert!(
        matches!(serde_json::from_value::<Request>(v), Ok(Request::SurplusPreview{scope_key:Some(_),ids:Some(ids),..}) if ids==["9007199254740993"])
    );
}

#[test]
fn неполный_фильтр_не_должен_допускать_разбор_всего_склада() {
    use super::super::surplus_scope;
    assert!(surplus_scope(None, Some(vec!["1".into()])).is_err());
    assert!(surplus_scope(Some("p".into()), None).is_err());
    assert_eq!(surplus_scope(None, None), Ok(None));
    assert_eq!(
        surplus_scope(Some("p".into()), Some(vec![])),
        Ok(Some(("p".into(), vec![])))
    );
}

#[test]
fn отмена_просмотра_на_карте_должна_оставить_набор_и_закрыть_старый_ключ() {
    use crate::company;
    use guild_systems::loadouts::Preset;
    let s = party([1, 0, 0, 0, 0]);
    let before = s.clone();
    let data = company::view(
        &s.roster().unwrap(),
        &s.inventory,
        &s.loadouts,
        &s.locks().unwrap(),
        "map",
    )
    .unwrap();
    let heroes = &data["heroes"];
    assert_eq!(heroes[0]["sets"][1]["save_key"], "");
    assert!(super::set_plan(&s, Change::Capture(FOUNDER, Preset::Second)).is_err());
    let key = heroes[1]["sets"][1]["save_key"].as_str().unwrap();
    let plan = super::set_plan(&s, company::command("map", key).unwrap()).unwrap();
    let impact = company::impact::loadout(&s, &plan).unwrap();
    assert_eq!(impact["hero_id"], "2");
    assert_eq!(impact["preset"], "second");
    assert_eq!(
        impact["items"][0]["sets_after"].as_array().unwrap().len(),
        2
    );
    drop(plan);
    assert!(company::command("refreshed", key).is_err());
    assert_eq!(s, before);
}

fn confirmation_key(token: &str) -> String {
    let request = serde_json::from_value(json!({"op":"confirm","key":token})).unwrap();
    let Request::Confirm { key } = request else {
        panic!()
    };
    key
}

#[test]
fn переход_главы_должен_отличаться_от_повтора_и_обновления_карты() {
    for (data, explicit) in [
        (json!({"op":"map"}), false),
        (json!({"op":"map","chapter":true}), true),
    ] {
        let Request::Map { chapter, refresh } = serde_json::from_value(data).unwrap() else {
            panic!()
        };
        assert_eq!(chapter, explicit);
        assert!(!refresh);
    }
}

#[test]
fn обновление_карты_без_записи_должно_отклонить_даже_удержавшийся_ключ_набора() {
    use guild_systems::loadouts::Preset;
    let s = party([1, 0, 0, 0, 0]);
    let old = format!("11:{}", s.revision);
    let key = confirmation_key(&format!("{old}:outfit"));
    let plan = super::set_plan(&s, Change::Capture(id(2), Preset::Second)).unwrap();
    let mut pending = Some((key.clone(), plan));
    let refresh = serde_json::from_value(json!({"op":"map","refresh":true})).unwrap();
    assert!(matches!(
        refresh,
        Request::Map {
            refresh: true,
            chapter: false
        }
    ));
    // open_page выдаёт новый префикс и очищает предложение. Проверяем
    // более строгий случай: старая пара ключа и плана ещё на руках.
    let fresh = format!("12:{}", s.revision);
    assert!(super::take_confirmation(&fresh, s.revision, &key, &mut pending, &mut None).is_err());
    assert!(pending.is_none());
    assert!(super::take_confirmation(&old, s.revision, &key, &mut pending, &mut None).is_err());
}

#[test]
fn подтверждение_после_передачи_третьему_герою_не_должно_забрать_клинок() {
    use guild_systems::{inventory::Slot, roster::company::Exchange};
    let mut s = State::new(NonZeroU128::MIN, "test", "А", "Б").unwrap();
    for n in [2, 3] {
        s = step(&s, Command::Company(Change::Join(id(n))));
    }
    let blade = s
        .inventory
        .equipped(FOUNDER)
        .unwrap()
        .get(Slot::Blade)
        .unwrap()
        .id();
    let preview = |to| {
        Exchange::new(
            &s.roster().unwrap(),
            &s.inventory,
            &s.locks().unwrap(),
            s.revision,
            to,
            blade,
        )
        .unwrap()
    };
    let planned = preview(id(2));
    let changed = step(&s, Command::Company(Change::Exchange(preview(id(3)))));
    let prefix = format!("7:{}", s.revision);
    let key = confirmation_key(&format!("{prefix}:exchange"));
    let mut pending = Some((key.clone(), planned));
    let mut held = pending.clone();
    assert!(
        super::take_confirmation(&prefix, changed.revision, &key, &mut None, &mut pending).is_err()
    );
    assert!(pending.is_none());
    // Даже если команда подготовлена до передачи, модель заново сверяет владельца.
    let cmd = super::take_confirmation(&prefix, s.revision, &key, &mut None, &mut held).unwrap();
    assert!(changed.apply(changed.revision, cmd).is_err());
    assert_eq!(
        changed
            .inventory
            .equipped(id(3))
            .unwrap()
            .get(Slot::Blade)
            .unwrap()
            .id(),
        blade
    );
    assert_eq!(
        changed
            .inventory
            .items()
            .filter(|item| item.id() == blade)
            .count(),
        1
    );
    assert_eq!(changed.loadouts, s.loadouts);
}

#[test]
fn действующий_ключ_карты_должен_сохранить_ссылку_один_раз_без_новой_вещи() {
    use guild_systems::loadouts::Preset;
    let s = party([1, 0, 0, 0, 0]);
    let prefix = format!("14:{}", s.revision);
    let key = confirmation_key(&format!("{prefix}:outfit"));
    let plan = super::set_plan(&s, Change::Capture(id(2), Preset::Second)).unwrap();
    let expected = plan.after().clone();
    let mut pending = Some((key.clone(), plan));
    let cmd = super::take_confirmation(&prefix, s.revision, &key, &mut pending, &mut None).unwrap();
    let saved = step(&s, cmd);
    assert_eq!(saved.revision, s.revision + 1);
    assert_eq!(saved.inventory, s.inventory);
    let pair = saved.loadouts.iter().find(|p| p.owner() == id(2)).unwrap();
    assert_eq!(pair.get(Preset::Second), &expected);
    assert!(
        super::take_confirmation(&prefix, saved.revision, &key, &mut pending, &mut None).is_err()
    );
}
