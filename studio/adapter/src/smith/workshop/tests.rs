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

fn one_short() -> (State, ItemId) {
    let mut s = state();
    s.trails
        .history
        .wins
        .insert(atlas_data::latest(0, 0).unwrap(), 1);
    s.treasury = Treasury::from_validated(Amount { gold: 0, metal: 1 }, 1);
    let id = s
        .inventory
        .issue(guild_systems::drops::for_win(std::num::NonZeroU64::MIN))
        .unwrap()
        .id;
    (s, id)
}

#[test]
fn сравнение_заточки_должно_показать_два_условных_остатка_без_выдачи() {
    let (mut s, id) = one_short();
    s.inventory.equip(FOUNDER, id).unwrap();
    let before = s.clone();
    let quote = trip(&s, FOUNDER, id, "forge").unwrap();
    assert_eq!(quote, trip(&s, FOUNDER, id, "map").unwrap());
    assert_eq!(quote["owner_id"], FOUNDER.get().to_string());
    assert_eq!(quote["item_id"], id.get().to_string());
    assert_eq!(quote["rank"], "+0");
    for (row, (r, order, chance, three, metal, alloy, gold)) in
        quote["routes"].as_array().unwrap().iter().zip([
            (3, "", 70, 973, 2, 0, "3"),
            (4, "mining", 35, 725, 1, 1, "4"),
        ])
    {
        assert_eq!(
            *row,
            json!({"route_id":r,"difficulty":0,"grant_version":2,"order":order,
            "percent":chance,"three_tenths":three,"gold_cost":3,"metal_cost":metal,"alloy_cost":alloy,
            "gold_after":gold,"metal_after":"0","alloy_after":"0"})
        );
    }
    assert_eq!(quote["routes"].as_array().unwrap().len(), 2);
    assert_eq!(s, before);
}

#[test]
fn сравнение_заточки_должно_различать_выдачу_заказа_и_отдельную_оплату() {
    let (mut s, id) = one_short();
    assign(&mut s, 1, FOUNDER, false);
    let result = win(&mut s, 1);
    let mut stage = Stage::start(1, 1, Order::Mining).unwrap();
    let mut wallet = Workshop::default();
    stage
        .secure(&mut wallet, &s, &result, None)
        .unwrap()
        .unwrap();
    let mut loaded: Stage = serde_json::from_value(serde_json::to_value(stage).unwrap()).unwrap();
    assert!(
        loaded
            .secure(&mut wallet, &s, &result, None)
            .unwrap()
            .is_none()
    );
    assert_eq!(wallet.alloy, 1);
    assert_eq!(s.treasury.balance(), Amount { gold: 7, metal: 1 });
    assert_eq!(s.progress.total_experience(), 40);
    assert_eq!(s.inventory.item(id).unwrap().level(), 0);
    let loot = s.inventory.last_item_id();
    assert_ne!(loot, id);
    let plan = Review::new(&s, wallet, id, Action::Alloy).unwrap();
    plan.confirm(&mut s, &mut wallet).unwrap();
    assert!(plan.confirm(&mut s, &mut wallet).is_err());
    assert_eq!(s.treasury.balance(), Amount { gold: 4, metal: 0 });
    assert_eq!(wallet.alloy, 0);
    assert_eq!(s.inventory.item(id).unwrap().level(), 1);
    assert!(s.inventory.item(loot).is_some());
}

#[test]
fn сравнение_заточки_должно_отклонить_перенос_вещи_со_склада() {
    let (mut s, id) = one_short();
    let old = trip(&s, FOUNDER, id, "forge").unwrap();
    s.inventory.equip(FOUNDER, id).unwrap();
    let fresh = trip(&s, FOUNDER, id, "map").unwrap();
    assert_eq!(old["owner_id"], "");
    assert_ne!(fresh, old);
    assert_eq!(fresh["owner_id"], FOUNDER.get().to_string());
}

#[test]
fn сравнение_заточки_не_должно_предлагать_заказ_по_старой_версии() {
    let (mut s, id) = one_short();
    s.trails.history.wins.clear();
    assert!(trip(&s, FOUNDER, id, "forge").is_none());
    let mut o = mining();
    assign(&mut s, 1, FOUNDER, false);
    let f = &s.trails.company.runs[&1].formation;
    let key = orders(&o, f, false, false)[0]["key"]
        .as_str()
        .unwrap()
        .to_owned();
    o.grant.version = 1;
    assert!(order(&o, f, false, false, &key).is_err());
}

#[test]
fn сравнение_заточки_должно_требовать_отдельного_разбора_свободной_находки() {
    use guild_systems::{forge, salvage};
    let (mut s, id) = one_short();
    let o = route(&s, "map", 3).unwrap();
    // Условный исход из действующей таблицы, без подбора розыгрыша.
    let gray = o
        .loot
        .iter()
        .find(|r| r.spec.quality == Quality::Gray)
        .unwrap();
    s.treasury = s.treasury.after_victory(o.reward.gold).unwrap();
    let find = s.inventory.issue(gray.spec).unwrap();
    assert_eq!(s.treasury.balance(), Amount { gold: 6, metal: 1 });
    let review = salvage::Review::new(&s, &[find.id]).unwrap();
    assert_eq!(review.metal(), 1);
    let mut equipped = s.clone();
    equipped.inventory.equip(FOUNDER, find.id).unwrap();
    assert!(review.apply(&mut equipped).is_err());
    assert_eq!(equipped.treasury, s.treasury);
    review.apply(&mut s).unwrap();
    assert!(review.apply(&mut s).is_err());
    assert_eq!(s.treasury.balance(), Amount { gold: 6, metal: 2 });
    let offer = forge::preview(
        &s.inventory,
        &s.treasury,
        s.revision,
        id,
        forge::Action::Sharpen,
    )
    .unwrap();
    forge::confirm(&mut s.inventory, &mut s.treasury, s.revision, &offer).unwrap();
    assert_eq!(s.treasury.balance(), Amount { gold: 3, metal: 0 });
    assert_eq!(s.inventory.item(id).unwrap().level(), 1);
}

#[test]
fn замена_металла_должна_показать_фактический_остаток_по_этому_экземпляру() {
    let (mut s, id) = one_short();
    s.inventory.equip(FOUNDER, id).unwrap();
    s.treasury = Treasury::from_validated(Amount { gold: 5, metal: 1 }, 1);
    let mut wallet = Workshop {
        alloy: 1,
        ..Default::default()
    };
    let before = s.clone();
    let mut page = super::super::view(&s, id, "a").unwrap();
    attach(&mut page, &s, wallet, FOUNDER, id, "a");
    assert_eq!(page["sharpen"]["shortages"], json!([false, true]));
    let row = &page["alloy_sharpen"];
    let (review, confirm) =
        preview(&s, wallet, FOUNDER, id, "a", row["key"].as_str().unwrap()).unwrap();
    assert_eq!(row, &confirm);
    assert_eq!(
        row["remaining"],
        json!({"gold":"2","metal":"0","alloy":"0"})
    );
    assert_eq!(row["hero_id"], page["owner_id"]);
    assert_eq!(s, before);
    review.confirm(&mut s, &mut wallet).unwrap();
    assert_eq!(s.treasury.balance(), Amount { gold: 2, metal: 0 });
    assert_eq!(wallet.alloy, 0);
    assert_eq!(s.inventory.item(id).unwrap().level(), 1);
    assert!(review.confirm(&mut s, &mut wallet).is_err());
    let (_, new) = offer(&s, wallet, FOUNDER, id, "b", Action::Alloy, None).unwrap();
    assert!(new["remaining"].is_null());
    assert_eq!(new["key"], "");
}

fn linked_twins() -> (State, Workshop, ItemId, ItemId) {
    use guild_systems::loadouts::Preset;
    let mut s = state();
    s.treasury = Treasury::from_validated(Amount { gold: 3, metal: 1 }, 1);
    let spec = ItemSpec {
        def: ItemDef::Blade,
        quality: Quality::Blue,
        base: 9,
        property: Some(Property::Group(3)),
    };
    let id = s.inventory.issue(spec).unwrap().id;
    let twin = s.inventory.issue(spec).unwrap().id;
    s.inventory.equip(FOUNDER, id).unwrap();
    for (p, name) in [(Preset::First, "Один"), (Preset::Second, "Два")] {
        let set = s.loadouts[0].capture_current(name, s.inventory.equipped(FOUNDER).unwrap());
        s.loadouts[0].save(p, set, &s.inventory).unwrap();
    }
    (
        s,
        Workshop {
            alloy: 3,
            plan_escort: true,
            plan_mining: true,
        },
        id,
        twin,
    )
}

#[test]
fn ссылки_мастерской_должны_различать_одинаковые_экземпляры_при_просмотре_и_оплате() {
    let (s, w, id, twin) = linked_twins();
    let original = s.clone();
    let mut view = super::super::view(&s, id, "one").unwrap();
    attach(&mut view, &s, w, FOUNDER, id, "one");
    assert_eq!(view["protected_by"], json!(["А · 1 · Один", "А · 2 · Два"]));
    assert_eq!(view["current_sets"], "Сейчас у №1 · 1 · Один / 2 · Два");
    assert_eq!(
        super::super::view(&s, twin, "twin").unwrap()["protected_by"],
        json!([])
    );
    for action in ["alloy_sharpen", "reforge"] {
        let key = view[action]["key"].as_str().unwrap();
        let (review, _) = preview(&s, w, FOUNDER, id, "one", key).unwrap();
        assert_eq!(s, original);
        let (mut draft, mut funds) = (s.clone(), w);
        review.confirm(&mut draft, &mut funds).unwrap();
        assert_eq!(draft.inventory.item(id), Some(&review.after()));
        assert_eq!(draft.inventory.item(twin), s.inventory.item(twin));
        assert_eq!(draft.inventory.location(id), s.inventory.location(id));
        assert_eq!(draft.loadouts, s.loadouts);
    }
}

#[test]
fn ссылки_мастерской_должны_отклонять_оплату_после_замены_экземпляра_в_наборе() {
    use guild_systems::{inventory::Slot, loadouts::Preset};
    let (mut s, mut w, id, twin) = linked_twins();
    let reviews = [Action::Alloy, Action::Reforge].map(|a| Review::new(&s, w, id, a).unwrap());
    let mut second = s.loadouts[0].get(Preset::Second).clone();
    second.slots[Slot::Blade as usize] = Some(twin);
    s.loadouts[0]
        .save(Preset::Second, second, &s.inventory)
        .unwrap();
    let before = (s.clone(), w);
    for review in reviews {
        assert!(review.confirm(&mut s, &mut w).is_err());
        assert_eq!((&s, w), (&before.0, before.1));
    }
    let fresh = super::super::view(&s, twin, "fresh").unwrap();
    assert_eq!(fresh["protected_by"], json!(["А · 2 · Два"]));
    assert_eq!(fresh["current_sets"], "Сейчас у №1 · 1 · Один");
}

#[test]
fn поиск_клинка_должен_сравнивать_открытые_источники_без_расхода() {
    let (mut s, w, id, twin) = linked_twins();
    s.trails.company.workshop = w;
    assert!(reforge_search(&s, FOUNDER, id, "map").is_none());
    for r in [0, 1, 2, 4] {
        s.trails
            .history
            .wins
            .insert(atlas_data::latest(r, 0).unwrap(), 1);
    }
    let first = reforge_search(&s, FOUNDER, id, "forge").unwrap();
    assert_eq!(
        (
            first["route_id"].as_u64(),
            first["difficulty"].as_u64(),
            first["percent"].as_u64()
        ),
        (Some(2), Some(1), Some(30))
    );
    s.trails
        .history
        .wins
        .insert(atlas_data::latest(7, 0).unwrap(), 1);
    let unchanged = s.clone();
    let mut view = super::super::view(&s, id, "forge").unwrap();
    attach(&mut view, &s, w, FOUNDER, id, "forge");
    attach_search(&mut view, &s, FOUNDER, id, "forge", true);
    let search = &view["reforge_search"];
    assert_eq!(search, &reforge_search(&s, FOUNDER, id, "map").unwrap());
    assert_eq!(search["item_id"], id.get().to_string());
    assert_ne!(search["item_id"], twin.get().to_string());
    assert_eq!(search["route_id"], 9);
    assert_eq!(search["difficulty"], 0);
    assert_eq!(search["grant_version"], 5);
    assert_eq!(search["index"], 0);
    assert_eq!(search["percent"], 50);
    assert_eq!(search["wanted_trait"], "shield");
    assert_eq!(search["base"], 9);
    assert!(search.get("goal_key").is_none());
    assert_eq!(s, unchanged);
}

#[test]
fn поиск_клинка_должен_учитывать_смену_свойства_и_доступность_оплаты() {
    let (mut s, mut w, id, _) = linked_twins();
    for r in [0, 1, 2] {
        s.trails
            .history
            .wins
            .insert(atlas_data::latest(r, 0).unwrap(), 1);
    }
    Review::new(&s, w, id, Action::Reforge)
        .unwrap()
        .confirm(&mut s, &mut w)
        .unwrap();
    s.trails.company.workshop = w;
    assert!(reforge_search(&s, FOUNDER, id, "forge").is_none());
    s.trails.company.workshop.alloy = 3;
    let search = reforge_search(&s, FOUNDER, id, "forge").unwrap();
    assert_eq!(search["issued_trait"], "group");
    assert_eq!(search["effective_trait"], "shield");
    assert_eq!(search["wanted_trait"], "group");
    assert_eq!(search["route_id"], 2);
    assert_eq!(search["difficulty"], 1);
    assert_eq!(search["index"], 0);
    assert_eq!(search["percent"], 30);
    let smaller = s
        .inventory
        .issue(ItemSpec {
            base: 8,
            property: Some(Property::Shield(4)),
            ..s.inventory.item(id).unwrap().issued().spec
        })
        .unwrap()
        .id;
    assert!(reforge_search(&s, FOUNDER, smaller, "forge").is_none());
}

#[test]
fn связанный_поход_не_должен_предлагать_поиск_другого_клинка() {
    let (mut s, w, id, _) = linked_twins();
    s.trails.company.workshop = w;
    for r in [0, 1, 2] {
        s.trails
            .history
            .wins
            .insert(atlas_data::latest(r, 0).unwrap(), 1);
    }
    let mut view = json!({});
    attach_search(&mut view, &s, FOUNDER, id, "forge", false);
    assert!(view.get("reforge_search").is_none());
    attach_search(&mut view, &s, FOUNDER, id, "forge", true);
    assert!(view["reforge_search"].is_object());
}

#[test]
fn поиск_должен_обойти_занятую_строку_карты() {
    let mut s = state();
    let other = HeroId::new(2).unwrap();
    s = s
        .apply(s.revision, Command::Company(Change::Join(other)))
        .unwrap()
        .unwrap();
    let (sample, w, blade, _) = linked_twins();
    s.treasury = sample.treasury;
    let id = s
        .inventory
        .issue(sample.inventory.item(blade).unwrap().issued().spec)
        .unwrap()
        .id;
    s.trails.company.workshop = w;
    for r in [0, 1, 2, 4, 7] {
        s.trails
            .history
            .wins
            .insert(atlas_data::latest(r, 0).unwrap(), 1);
    }
    let o = route(&s, "map", 9).unwrap();
    let mission = Mission::new(o.select(&o.key).unwrap()).unwrap();
    // Снимок для чтения карты, без отправки и расчёта боя.
    assign(&mut s, 6, other, false);
    let run = s.trails.company.runs.get_mut(&6).unwrap();
    run.route = o.grant.route;
    run.mission = Some(mission);
    s.active = Some(guild_systems::campaign::Checkpoint {
        attempt: 6,
        encounter: ENCOUNTERS,
        completed_steps: 0,
    });
    s.trails.history.started = Some(o.grant);
    let search = reforge_search(&s, FOUNDER, id, "forge").unwrap();
    assert_eq!(search["route_id"], 2);
    assert_eq!(search["difficulty"], 1);
    assert_eq!(search["percent"], 30);
}

fn alloy_choice(unbound: bool) -> Value {
    let (mut s, id) = one_short();
    s.treasury = Treasury::from_validated(Amount { gold: 3, metal: 1 }, 1);
    let before = s.clone();
    let mut view = super::super::view(&s, id, "forge").unwrap();
    attach(
        &mut view,
        &s,
        s.trails.company.workshop,
        FOUNDER,
        id,
        "forge",
    );
    attach_search(&mut view, &s, FOUNDER, id, "forge", unbound);
    assert_eq!(s, before);
    view
}

#[test]
fn выбор_до_разбора_должен_показать_заказ_без_оплаты() {
    let view = alloy_choice(true);
    assert_eq!(view["sharpen"]["shortages"], json!([false, true]));
    assert_eq!(view["salvage"]["allowed"], true);
    assert_eq!(view["alloy_sharpen"]["key"], "");
    let trip = &view["workshop_trip"];
    assert_eq!(trip["item_id"], view["id"]);
    let order = &trip["routes"][1];
    assert_eq!(order["order"], "mining");
    assert_eq!(order["gold_cost"], 3);
    assert_eq!(order["metal_cost"], 1);
    assert_eq!(order["alloy_cost"], 1);
    assert_eq!(order["gold_after"], "7");
    assert_eq!(order["metal_after"], "0");
    assert_eq!(order["alloy_after"], "0");
}

#[test]
fn выбор_до_разбора_не_должен_заменять_подготовленное_назначение() {
    let view = alloy_choice(false);
    assert!(view.get("workshop_trip").is_none());
    assert_eq!(view["salvage"]["allowed"], true);
}

#[test]
fn запас_мастерской_должен_сохранить_точность_даже_на_пределе_заточки() {
    let (mut s, id) = one_short();
    while s.inventory.item(id).unwrap().sharpened().is_ok() {
        s.inventory.sharpen(id).unwrap();
    }
    s.treasury = Treasury::from_validated(
        Amount {
            gold: u64::MAX,
            metal: 1,
        },
        1,
    );
    let mut view = super::super::view(&s, id, "forge").unwrap();
    attach(
        &mut view,
        &s,
        s.trails.company.workshop,
        FOUNDER,
        id,
        "forge",
    );
    assert_eq!(
        view["workshop_stock"],
        json!({"gold":u64::MAX.to_string(),"metal":"1"})
    );
    assert!(view["sharpen"].get("resources").is_none());
}

fn paid_find() -> (State, guild_systems::campaign::Outcome, Value) {
    let (mut s, _) = one_short();
    s.treasury = Treasury::from_validated(Amount { gold: 3, metal: 1 }, 1);
    assign(&mut s, 1, FOUNDER, false);
    let payout = win(&mut s, 1);
    let mut wallet = Workshop::default();
    let settlement = Stage::start(1, 1, Order::Mining)
        .unwrap()
        .secure(&mut wallet, &s, &payout, None)
        .unwrap()
        .unwrap();
    s.trails.company.workshop = wallet;
    s.trails.company.runs.remove(&1);
    let Cycle::Won(paid) = payout else {
        unreachable!()
    };
    let end = guild_systems::campaign::Outcome {
        attempt: 1,
        encounter: ENCOUNTERS,
        steps: 90,
        reward: Some(paid.issued),
        salvaged: false,
    };
    let view = json!({"run_id":"1","attempt_id":"1","find_id":paid.issued.id.get().to_string(),"has_find":true,
        "secured":settlement.secured,"alloy":settlement.alloy.to_string(),"bonus_pending":settlement.bonus_pending});
    (s, end, view)
}

#[test]
fn вход_из_заказа_должен_вести_к_проверке_заточки_именно_находки() {
    let (s, end, mut view) = paid_find();
    let before = s.clone();
    attach_find(&mut view, &s, FOUNDER, Some(&end));
    let id = end.reward.unwrap().id;
    let address = &view["workshop_find"];
    assert_eq!(address["item_id"], id.get().to_string());
    assert_eq!(address["owner_id"], "");
    assert_eq!(address["hero_id"], FOUNDER.get().to_string());
    assert_eq!(address["mode"], 0);
    let w = s.trails.company.workshop;
    let mut page = super::super::view(&s, id, "forge").unwrap();
    attach(&mut page, &s, w, FOUNDER, id, "forge");
    assert_eq!(page["workshop_stock"], json!({"gold":"10","metal":"1"}));
    let (_, quote) = preview(
        &s,
        w,
        FOUNDER,
        id,
        "forge",
        page["alloy_sharpen"]["key"].as_str().unwrap(),
    )
    .unwrap();
    assert_eq!(
        quote["remaining"],
        json!({"gold":"7","metal":"0","alloy":"0"})
    );
    assert_eq!(s, before);
}

#[test]
fn вход_из_заказа_не_должен_переноситься_на_другую_попытку() {
    let (s, end, mut view) = paid_find();
    view["attempt_id"] = "2".into();
    attach_find(&mut view, &s, FOUNDER, Some(&end));
    assert!(view.get("workshop_find").is_none());
}

#[test]
fn вход_из_заказа_не_должен_обещать_уже_потраченный_сплав() {
    let (mut s, end, mut view) = paid_find();
    s.trails.company.workshop.alloy = 0;
    attach_find(&mut view, &s, FOUNDER, Some(&end));
    assert!(view.get("workshop_find").is_none());
}

#[test]
fn заказ_к_смене_свойства_должен_требовать_открытого_пути_и_обоих_чертежей() {
    let (mut s, mut w, id, _) = linked_twins();
    w.alloy = 2;
    s.trails.company.workshop = w;
    let show = |s: &State, unbound| {
        let mut v = super::super::view(s, id, "forge").unwrap();
        attach(&mut v, s, s.trails.company.workshop, FOUNDER, id, "forge");
        attach_search(&mut v, s, FOUNDER, id, "forge", unbound);
        v["sources"]
            .as_array()
            .unwrap()
            .iter()
            .find(|r| r["order"] == "mining")
            .is_some_and(|r| r["can_order"] == true)
    };
    assert!(!show(&s, true));
    s.trails
        .history
        .wins
        .insert(atlas_data::latest(0, 0).unwrap(), 1);
    assert!(show(&s, true));
    assert!(!show(&s, false));
    s.trails.company.workshop.plan_escort = false;
    assert!(!show(&s, true));
}
