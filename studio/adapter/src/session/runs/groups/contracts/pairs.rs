use super::*;
use guild_systems::{
    inventory::{ItemDef, ItemSpec, Quality, Slot},
    loadouts::{self, Loadout, Preset},
    skills::{Action, Plan},
};
fn eligible() -> State {
    let mut s = recruited();
    for r in [1, 4, 7, 8] {
        s = cleared(route(s, r, false));
    }
    s.treasury = s.treasury.after_salvage(1).unwrap();
    s
}
fn research(s: &State) -> Command {
    Command::Skill(Box::new(
        Plan::new(s, &s.skills, FOUNDER, Action::PairStudy).unwrap(),
    ))
}
fn configured() -> State {
    let s = eligible();
    let mut s = s.apply(s.revision, research(&s)).unwrap().unwrap();
    for def in [ItemDef::Chest, ItemDef::Boots] {
        let id = s
            .inventory
            .issue(ItemSpec {
                def,
                quality: Quality::Blue,
                base: 5,
                property: None,
            })
            .unwrap()
            .id;
        s.inventory.equip(FOUNDER, id).unwrap();
        s.inventory.sharpen(id).unwrap();
    }
    let set = Loadout::capture("Один", s.inventory.equipped(FOUNDER).unwrap());
    s.loadouts[0]
        .save(Preset::First, set, &s.inventory)
        .unwrap();
    let view = crate::company::pairs::view(&s, FOUNDER, "p").unwrap();
    let key = view[0]["choices"][1]["key"].as_str().unwrap();
    let (plan, _, _) = crate::company::pairs::preview(&s, FOUNDER, "p", key).unwrap();
    let s = copy(
        &s.apply(s.revision, Command::Skill(Box::new(plan)))
            .unwrap()
            .unwrap(),
    );
    assert_eq!(s.loadouts[0].pair_ids(), [0, 1, 0]);
    let plan = loadouts::Plan::new(&s, FOUNDER, Preset::First, None).unwrap();
    copy(
        &s.apply(s.revision, Command::Loadout(Box::new(plan)))
            .unwrap()
            .unwrap(),
    )
}
#[test]
fn отказ_и_повтор_не_должны_удвоить_цену_исследования() {
    let mut old = recruited();
    old.skills.pair_study = true;
    assert!(encode(&old).is_err());
    let mut s = eligible();
    let cmd = research(&s);
    let next = s.apply(s.revision, cmd.clone()).unwrap().unwrap();
    let before = copy(&s);
    crate::session::recover_write(&mut s, &next, before.clone());
    assert_eq!(s, before);
    crate::session::recover_write(&mut s, &next, copy(&next));
    assert!(s.skills.pair_study);
    assert_eq!(
        s.treasury.balance().gold + 24,
        before.treasury.balance().gold
    );
    assert_eq!(
        s.treasury.balance().metal + 3,
        before.treasury.balance().metal
    );
    assert!(s.apply(s.revision, cmd).is_err());
}
#[test]
fn назначение_должно_сверять_номера_частей_и_владельца() {
    let mut s = copy(&route(configured(), 8, true));
    room::check_start(&s).unwrap();
    let n = s.active.unwrap().attempt;
    let items = s.trails.company.pairs[&n][0].items;
    assert!(s.apply(s.revision, Command::Unequip(items[0])).is_err());
    let view = room::open(&s).unwrap().view();
    assert_eq!(view["heroes"][0]["pair"], "guard");
    assert!(view["heroes"][1]["pair"].is_null());
    s.trails.company.pairs.get_mut(&n).unwrap()[0]
        .items
        .swap(0, 1);
    assert!(encode(&s).is_err());
}
#[test]
fn снятие_части_должно_оставить_выбор_без_эффекта() {
    let s = configured();
    let id = s
        .inventory
        .equipped(FOUNDER)
        .unwrap()
        .get(Slot::Boots)
        .unwrap()
        .id();
    let s = copy(&s.apply(s.revision, Command::Unequip(id)).unwrap().unwrap());
    assert_eq!(s.loadouts[0].pair_ids(), [1, 1, 0]);
    let active = copy(&route(s, 9, false));
    assert!(active.trails.company.pairs.is_empty());
    assert!(room::open(&active).unwrap().view()["heroes"][0]["pair"].is_null());
}
#[test]
fn итог_должен_показать_нулевой_расход_и_не_повторять_выдачу() {
    let before = settle(&settle(&route(configured(), 8, false)));
    let mut duplicate = results(&before);
    let after = settle(&before);
    let n = after.last.unwrap().attempt;
    let v = views::archived(&after, n).unwrap();
    assert_eq!(v["members"][0]["pair"], "guard");
    assert_eq!(v["members"][0]["pair_spent"], false);
    assert_eq!(v["members"][0]["pair_blocked"], 0);
    assert!(duplicate.settle(&after).is_err());
    assert_eq!(copy(&after).treasury.wins(), before.treasury.wins() + 1);
}

#[test]
fn следующий_цикл_должен_сохранить_состав_и_одну_выдачу_после_перерыва() {
    let mut s = route(configured(), 8, false);
    s.enable_series(Some(100)).unwrap();
    let first = s.active.unwrap().attempt;
    let original = s.trails.company.pairs[&first].clone();
    let next = cleared(s);
    let id = next.attempt_for(first).unwrap();
    assert_ne!(id, first);
    assert_eq!(next.trails.company.pairs[&id], original);
    let restored = part(&next, 101);
    assert_eq!(
        restored.trails.company.series.orders[&id].income.cycles(),
        1
    );
    assert_eq!(restored.treasury, next.treasury);
    assert_eq!(restored.inventory, next.inventory);
    assert_eq!(
        room::open(&restored).unwrap().view()["heroes"][0]["pair"],
        "guard"
    );
}

#[test]
fn истёкшая_попытка_должна_оставить_свой_результат_при_смене_вещи() {
    let s = cleared(route(configured(), 8, false));
    let n = s.last.unwrap().attempt;
    let id = s
        .inventory
        .equipped(FOUNDER)
        .unwrap()
        .get(Slot::Boots)
        .unwrap()
        .id();
    let s = s.apply(s.revision, Command::Unequip(id)).unwrap().unwrap();
    let next = cleared(route(s, 8, false));
    let receipt = views::archived(&next, n).unwrap();
    assert_eq!(receipt["members"][0]["pair"], "guard");
    assert!(
        views::archived(&next, next.last.unwrap().attempt).unwrap()["members"][0]["pair"].is_null()
    );
}

#[test]
fn несовместимый_выбор_не_должен_менять_запущенное_назначение() {
    let mut s = route(configured(), 8, false);
    let n = s.active.unwrap().attempt;
    s.trails.company.pairs.get_mut(&n).unwrap()[0].pair = guild_systems::skills::Pair::Tempo;
    assert!(encode(&s).is_err());
}
