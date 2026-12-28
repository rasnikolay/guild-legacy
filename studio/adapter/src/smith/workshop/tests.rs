use super::*;
use guild_systems::{
    campaign::{Command, ENCOUNTERS, FOUNDER, company::Run, mission::Mission},
    drops::atlas_data::{CROSSFIRE, Departure, Wins},
    inventory::{ItemDef, ItemSpec},
    room::Summary,
    roster::company::{
        Change,
        payout::{Cycle, Reports, apply_cycle},
    },
    treasury::{Amount, Treasury},
};
use std::num::NonZeroU128;

fn state() -> State {
    State::new(NonZeroU128::MIN, "test", "Г", "А").unwrap()
}
fn mining() -> Offer {
    let wins = Wins::from([
        (atlas_data::latest(0, 0).unwrap(), 1),
        (atlas_data::latest(4, 0).unwrap(), 1),
    ]);
    Offer::new("map", &wins, atlas_data::get(4, 0).unwrap(), false, false).unwrap()
}

fn assign(s: &mut State, id: u64, hero: HeroId, escort: bool) {
    let o = if escort {
        Offer::new(
            "map",
            &Wins::from([(atlas_data::latest(1, 0).unwrap(), 1)]),
            CROSSFIRE,
            false,
            false,
        )
        .unwrap()
    } else {
        mining()
    };
    let departure = Departure {
        key: o.grant,
        completed: o.wins,
        goal: None,
    };
    let mission = Mission {
        departure,
        location: o.variant.location_id,
        scene: o.variant.scene_id,
        battle: o.variant.battle_id,
        title: o.variant.title.into(),
    };
    let (formation, item_ids) = s
        .locks()
        .unwrap()
        .prepare(
            &s.roster().unwrap(),
            &s.inventory,
            [Some(hero), None, None, None, None],
        )
        .unwrap();
    s.trails.company.runs.insert(
        id,
        Run {
            focused_power: true,
            mission: Some(mission),
            formation,
            item_ids,
            room: ENCOUNTERS,
            route: o.grant.route,
            paid_cycle: 0,
            tick: 0,
        },
    );
}

fn win(s: &mut State, id: u64) -> Cycle {
    let run = &s.trails.company.runs[&id];
    let f = run.formation.clone();
    let d = run.mission.as_ref().unwrap().departure;
    let members = f
        .participants()
        .map(|h| {
            (
                h,
                Summary {
                    hero_hp: 10,
                    damage_taken: 10,
                    blocked: 0,
                    brace_blocked: 0,
                    interrupted: 0,
                    useful: [0; 4],
                },
            )
        })
        .collect::<Vec<_>>();
    apply_cycle(
        s,
        id,
        1,
        id,
        d,
        &f,
        Reports {
            won: true,
            steps: 90,
            members: &members,
        },
    )
    .unwrap()
    .unwrap()
}

#[test]
fn сравнение_должно_учитывать_изменение_удара_до_оплаты() {
    let mut s = state();
    s.treasury = Treasury::from_validated(Amount { gold: 8, metal: 1 }, 1);
    let id = s
        .inventory
        .issue(ItemSpec {
            def: ItemDef::Blade,
            quality: Quality::Blue,
            base: 9,
            property: Some(Property::Group(3)),
        })
        .unwrap()
        .id;
    let w = Workshop {
        alloy: 3,
        plan_escort: true,
        plan_mining: true,
    };
    let original = s.clone();
    let mut view = super::super::view(&s, id, "one").unwrap();
    attach(&mut view, &s, w, FOUNDER, id, "one");
    let key = view["reforge"]["key"].as_str().unwrap();
    let (_, row) = preview(&s, w, FOUNDER, id, "one", key).unwrap();
    assert_eq!(row["before"]["group"], 12);
    assert_eq!(row["after"]["group"], 9);
    assert_eq!(row["before"]["shielded"], 9);
    assert_eq!(row["after"]["shielded"], 13);
    assert!(preview(&s, w, FOUNDER, id, "two", key).is_err());
    assert_eq!(s, original);
}

#[test]
fn источник_должен_раскрывать_реальную_таблицу_только_после_открытия() {
    let mut s = state();
    let source = |s: &State| {
        sources(s, "test")
            .into_iter()
            .find(|r| r["route_id"] == 4)
            .unwrap()
    };
    assert_eq!(source(&s)["loot"], json!([]));
    s.trails
        .history
        .wins
        .insert(atlas_data::latest(0, 0).unwrap(), 1);
    let r = source(&s);
    assert_eq!(r["loot"][1]["percent"], 35);
    assert_eq!(r["blue_three_tenths"], 725);
    assert_eq!(
        (
            r["gold"].as_u64().unwrap() * 3,
            r["xp"].as_u64().unwrap() * 3
        ),
        (21, 120)
    );
}

#[test]
fn заказ_должен_требовать_тот_же_строй() {
    let mut s = state();
    assign(&mut s, 1, FOUNDER, false);
    let f = &s.trails.company.runs[&1].formation;
    let o = mining();
    let rows = orders(&o, f, false, false);
    let key = rows[0]["key"].as_str().unwrap();
    assert_eq!(order(&o, f, false, false, key).unwrap(), Order::Mining);
    let moved = Formation::restore(
        [None, Some(FOUNDER), None, None, None],
        guild_systems::formation::Roster {
            available: &[FOUNDER],
            limit: 1,
        },
    )
    .unwrap();
    assert!(order(&o, &moved, false, false, key).is_err());
}

#[test]
fn добавка_не_должна_разрешать_серию_или_афк() {
    let mut s = state();
    assign(&mut s, 1, FOUNDER, false);
    let f = &s.trails.company.runs[&1].formation;
    let o = mining();
    let rows = orders(&o, f, false, false);
    let key = rows[1]["key"].as_str().unwrap();
    assert_eq!(order(&o, f, false, false, key).unwrap(), Order::Blueprint);
    for (repeat, away) in [(true, false), (false, true)] {
        assert_eq!(orders(&o, f, repeat, away)[1]["key"], "");
        assert!(order(&o, f, repeat, away, key).is_err());
    }
}

#[test]
fn два_отряда_должны_получить_по_одному_сплаву_при_обратном_порядке() {
    let other = HeroId::new(2).unwrap();
    let mut s = state();
    s = s
        .apply(s.revision, Command::Company(Change::Join(other)))
        .unwrap()
        .unwrap();
    assign(&mut s, 1, FOUNDER, false);
    assign(&mut s, 2, other, false);
    let b = win(&mut s, 2);
    let a = win(&mut s, 1);
    let mut first = Stage::start(1, 1, Order::Mining).unwrap();
    let mut second = Stage::start(2, 1, Order::Mining).unwrap();
    let mut w = Workshop::default();
    assert!(first.secure(&mut w, &s, &b, None).is_err());
    second.secure(&mut w, &s, &b, None).unwrap().unwrap();
    first.secure(&mut w, &s, &a, None).unwrap().unwrap();
    assert!(second.secure(&mut w, &s, &b, None).unwrap().is_none());
    assert_eq!(w.alloy, 2);
}

#[test]
fn переполнение_должно_оставлять_этап_до_оплаты() {
    let mut s = state();
    assign(&mut s, 1, FOUNDER, false);
    let win = win(&mut s, 1);
    let mut stage = Stage::start(1, 1, Order::Mining).unwrap();
    let mut w = Workshop {
        alloy: u64::MAX,
        ..Default::default()
    };
    assert!(stage.secure(&mut w, &s, &win, None).is_err());
    assert_eq!(stage.result(), None);
    assert_eq!(w.alloy, u64::MAX);
}

#[test]
fn прежнее_выбытие_должно_отменить_только_бонус() {
    let mut s = state();
    assign(&mut s, 1, FOUNDER, true);
    let win = win(&mut s, 1);
    let mut stage = Stage::start(
        1,
        1,
        Order::Escort {
            hero: FOUNDER,
            failed: false,
        },
    )
    .unwrap();
    let mut w = Workshop::default();
    let result = stage.secure(&mut w, &s, &win, Some(true)).unwrap().unwrap();
    assert!(result.secured && !result.stop_reason().is_empty());
    assert_eq!(w, Workshop::default());
    assert_eq!(s.treasury.balance().gold, 8);
    assert_eq!(s.inventory.storage().len(), 1);
}

#[test]
fn охрана_не_должна_повторно_выдавать_чертёж() {
    let mut w = Workshop::default();
    for id in [1, 2] {
        let mut s = state();
        assign(&mut s, id, FOUNDER, true);
        let win = win(&mut s, id);
        let mut stage = Stage::start(
            id,
            1,
            Order::Escort {
                hero: FOUNDER,
                failed: false,
            },
        )
        .unwrap();
        let result = stage
            .secure(&mut w, &s, &win, Some(false))
            .unwrap()
            .unwrap();
        assert_eq!(result.plan_escort, id == 1);
    }
    assert!(w.plan_escort && !w.unlocked());
    assert_eq!(w.alloy, 2);
}

#[test]
fn загрузка_между_этапами_должна_исключать_повтор_основной_выдачи() {
    let mut s = state();
    assign(&mut s, 1, FOUNDER, false);
    let win = win(&mut s, 1);
    let mut stage = Stage::start(1, 1, Order::Blueprint).unwrap();
    let mut w = Workshop {
        plan_escort: true,
        ..Default::default()
    };
    assert!(
        stage
            .secure(&mut w, &s, &win, None)
            .unwrap()
            .unwrap()
            .bonus_pending
    );
    let saved = serde_json::to_value(stage).unwrap();
    for won in [false, true] {
        let mut loaded: Stage = serde_json::from_value(saved.clone()).unwrap();
        loaded.validate(1, 1, Order::Blueprint).unwrap();
        let mut draft = w;
        assert!(loaded.secure(&mut draft, &s, &win, None).unwrap().is_none());
        assert!(loaded.bonus(2, 1, true, &mut draft).is_err());
        assert_eq!(
            loaded
                .bonus(1, 1, won, &mut draft)
                .unwrap()
                .unwrap()
                .plan_mining,
            won
        );
        assert!(loaded.bonus(1, 1, true, &mut draft).unwrap().is_none());
        assert_eq!(loaded.result().unwrap().bonus_won, Some(won));
        assert_eq!(draft.unlocked(), won);
        assert_eq!(draft.alloy, 1);
    }
}

#[test]
fn место_должно_учитывать_все_неоплаченные_назначения() {
    let w = Workshop {
        alloy: u64::MAX - 1,
        ..Default::default()
    };
    assert!(w.check_capacity(1).is_ok());
    assert!(w.check_capacity(2).is_err());
}

#[test]
fn отправление_после_просмотра_должно_защитить_надетую_вещь() {
    let mut s = state();
    s.treasury = Treasury::from_validated(Amount { gold: 3, metal: 1 }, 1);
    let id = s
        .inventory
        .equipped(FOUNDER)
        .unwrap()
        .get(guild_systems::inventory::Slot::Blade)
        .unwrap()
        .id();
    let mut w = Workshop {
        alloy: 1,
        ..Default::default()
    };
    let review = Review::new(&s, w, id, Action::Alloy).unwrap();
    assign(&mut s, 1, FOUNDER, false);
    let saved = (s.clone(), w);
    assert!(review.confirm(&mut s, &mut w).is_err());
    assert_eq!((s, w), saved);
}
