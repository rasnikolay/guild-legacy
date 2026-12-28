use super::super::{ACTIONS, tree};
use super::*;
use guild_systems::{
    campaign::{Command, FOUNDER},
    drops::atlas_data,
    roster::company::Change,
    skills::{Passive, Plan as Skill, Secondary, Selection},
    treasury::{Amount, Treasury},
};

fn apply(s: &State, cmd: Command) -> State {
    s.apply(s.revision, cmd).unwrap().unwrap()
}

fn first() -> State {
    let mut s = State::new(std::num::NonZeroU128::MIN, "test", "Г", "А").unwrap();
    s = apply(&s, Command::Begin);
    for _ in 0..3 {
        s = apply(
            &s,
            Command::Finish {
                point: s.active.unwrap(),
                won: true,
                steps: 30,
            },
        );
    }
    let id = s.last.unwrap().reward.unwrap().id;
    apply(&s, Command::Equip(id))
}

fn follow(s: &State, hero: HeroId, action: Action) -> Value {
    let source = tree::Sources::default();
    let rows = ACTIONS
        .into_iter()
        .map(|entry| source.row(s, hero, "fresh", entry).unwrap())
        .collect::<Vec<_>>();
    view(s, hero, action, &json!({"skills":{"actions":rows}}))
}

fn choose(s: &State, action: Action) -> State {
    let plan = Skill::new(s, &s.skills, FOUNDER, action).unwrap();
    apply(s, Command::Skill(Box::new(plan)))
}

#[test]
fn после_оплаты_должны_сравниваться_два_набора_с_одним_клинком() {
    let mut s = first();
    let stock = s.inventory.clone();
    s = choose(&s, Action::Training);
    let next = follow(&s, FOUNDER, Action::Training);
    assert_eq!(
        next["action_ids"],
        json!(["sweep", "brace_hit", "momentum", "vigor"])
    );
    assert_eq!(s.treasury.balance(), Amount::default());
    for (p, skill, passive) in [
        (Preset::First, Secondary::Sweep, Passive::Momentum),
        (Preset::Second, Secondary::BraceHit, Passive::Vigor),
    ] {
        s = choose(&s, Action::Secondary(skill));
        s = choose(&s, Action::Passive(passive));
        let before = s.clone();
        let hints = view(&s, FOUNDER, Action::Passive(passive), &Value::Null);
        let row = &hints["saves"][p as usize];
        assert_eq!(row["available"], true);
        assert!(row.get("key").is_none());
        let preview = || Plan::new(&s, FOUNDER, p, row["name"].as_str()).unwrap();
        let plan = preview();
        assert_eq!(row["same_items"], false);
        assert_ne!(row["before"], row["after"]);
        assert_eq!(
            row["after_skills"],
            crate::company::set_skills(plan.after())
        );
        let impact = crate::company::impact::loadout(&s, &plan).unwrap();
        assert_eq!(impact["hero_id"], "1");
        drop(plan);
        assert_eq!(s, before);
        let plan = preview();
        s = apply(&s, Command::Loadout(Box::new(plan)));
        assert_eq!(s.inventory, stock);
    }
    let offer = atlas_data::Offer::with_training(
        "new",
        &s.trails.history.wins,
        atlas_data::get(6, 0).unwrap(),
        false,
        false,
        true,
    )
    .unwrap();
    let result = crate::company::comparison::view(
        &s,
        &offer,
        [Some(FOUNDER), None, None, None, None],
        FOUNDER,
        1,
    )
    .unwrap();
    for (index, hp) in [(0, 27), (1, 34)] {
        assert_eq!(
            result["sets"][index]["preview"]["exchange"]["hp_after_pair"],
            hp
        );
    }
    let changed = choose(&s, Action::Passive(Passive::Momentum));
    let hints = view(
        &changed,
        FOUNDER,
        Action::Passive(Passive::Momentum),
        &Value::Null,
    );
    let second = &hints["saves"][1];
    assert_eq!(second["same_items"], true);
    assert_eq!(second["before"], second["after"]);
    assert_ne!(second["before_skills"], second["after_skills"]);
    let old = changed.loadouts[0].get(Preset::First).clone();
    let plan = Plan::new(&changed, FOUNDER, Preset::Second, second["name"].as_str()).unwrap();
    let updated = apply(&changed, Command::Loadout(Box::new(plan.clone())));
    assert_eq!(updated.loadouts[0].get(Preset::First), &old);
    assert_eq!(updated.inventory, stock);
    assert!(
        updated
            .apply(updated.revision, Command::Loadout(Box::new(plan)))
            .is_err()
    );
}

#[test]
fn учения_должны_учесть_личный_рубеж_только_своего_героя() {
    let mut s = first();
    let other = HeroId::new(2).unwrap();
    s = apply(&s, Command::Company(Change::Join(other)));
    s.skills.training = true;
    s.progress.gain_experience(400).unwrap();
    s.skills.heroes.entry(FOUNDER).or_default().mastery[2] = 12;
    s.treasury = Treasury::from_validated(Amount { gold: 60, metal: 6 }, 1);
    let plan = Skill::new(&s, &s.skills, FOUNDER, Action::GuildDrill).unwrap();
    assert!(plan.action_for(other).is_err());
    let action = plan.action_for(FOUNDER).unwrap();
    plan.apply(&mut s).unwrap();
    let mine = follow(&s, FOUNDER, action);
    assert_eq!(mine["action_ids"], json!(["assault"]));
    let theirs = follow(&s, other, action);
    assert_eq!(theirs["action_ids"], json!([]));
    assert!(!theirs["reason"].as_str().unwrap().is_empty());
    assert_eq!(theirs["hero_id"], "2");
    let paid = s.clone();
    assert!(plan.apply(&mut s).is_err());
    assert_eq!(s, paid);
}

#[test]
fn занятость_должна_отменить_старую_запись_без_отмены_умения() {
    let mut s = choose(&first(), Action::Training);
    let action = Action::Secondary(Secondary::Sweep);
    s = choose(&s, action);
    let plan = Plan::new(&s, FOUNDER, Preset::Second, Some("Второй")).unwrap();
    let mut busy = apply(
        &s,
        Command::SendParty(0, [Some(FOUNDER), None, None, None, None]),
    );
    let before = busy.clone();
    let hints = view(&busy, FOUNDER, action, &Value::Null);
    for row in hints["saves"].as_array().unwrap() {
        assert_eq!(row["available"], false);
        assert!(!row["reason"].as_str().unwrap().is_empty());
    }
    assert!(plan.apply(&mut busy).is_err());
    assert_eq!(busy, before);
    assert_eq!(
        busy.loadouts[0].selection(),
        Selection {
            secondary: Some(Secondary::Sweep),
            ..Default::default()
        }
    );
}

fn armor_set() -> State {
    use guild_systems::inventory::{ItemDef, ItemSpec, Quality};
    let mut s = first();
    s.skills.training = true;
    s.skills.guild_drill = true;
    s.skills.schools.nodes[0] = true;
    s.skills.studies[0] = true;
    s.progress.gain_experience(600).unwrap();
    s.treasury = Treasury::from_validated(
        Amount {
            gold: 90,
            metal: 10,
        },
        1,
    );
    for def in [ItemDef::Chest, ItemDef::Boots] {
        let item = s
            .inventory
            .issue(ItemSpec {
                def,
                base: 2,
                quality: Quality::Gray,
                property: None,
            })
            .unwrap();
        s.inventory.equip(FOUNDER, item.id).unwrap();
        s.inventory.sharpen(item.id).unwrap();
    }
    let mut set =
        s.loadouts[0].capture_current("Поддержка", s.inventory.equipped(FOUNDER).unwrap());
    set.selection.secondary = Some(Secondary::Cover);
    s.loadouts[0]
        .save(Preset::Second, set, &s.inventory)
        .unwrap();
    s
}

#[test]
fn совместное_исследование_должно_предлагать_только_доступный_режим_конкретного_набора() {
    let mut s = armor_set();
    let action = Research::Joint.action();
    for count in [23, 24] {
        s.skills.schools.uses_by_hero.insert(FOUNDER, [count, 0]);
        let mut paid = s.clone();
        Skill::new(&s, &s.skills, FOUNDER, action)
            .unwrap()
            .apply(&mut paid)
            .unwrap();
        assert_eq!(paid.treasury.balance(), Amount::default());
        let next = view(&paid, FOUNDER, action, &Value::Null);
        let rows = next["preset_actions"].as_array().unwrap();
        if count == 23 {
            assert!(rows.is_empty());
            assert_ne!(next["reason"], "");
        } else {
            assert_eq!(rows.len(), 1);
            assert_eq!(rows[0]["preset"], 1);
            assert_eq!(rows[0]["id"], "rally");
            assert!(rows[0].get("key").is_none());
        }
        assert_eq!(paid.loadouts, s.loadouts);
    }
}

#[test]
fn изучение_связки_должно_использовать_только_предложения_нового_экрана() {
    let mut s = armor_set();
    s.trails
        .history
        .wins
        .insert(atlas_data::latest(8, 0).unwrap(), 1);
    let action = Action::PairStudy;
    Skill::new(&s, &s.skills, FOUNDER, action)
        .unwrap()
        .apply(&mut s)
        .unwrap();
    let page = json!({"pairs":crate::company::pairs::view(&s,FOUNDER,"fresh").unwrap()});
    let next = view(&s, FOUNDER, action, &page);
    let rows = next["preset_actions"].as_array().unwrap();
    assert_eq!(rows.len(), 1);
    assert_eq!(rows[0]["preset"], 1);
    assert_eq!(rows[0]["id"], "guard");
    assert_eq!(rows[0]["kind"], "pair");
    assert!(rows[0].get("key").is_none());
}
