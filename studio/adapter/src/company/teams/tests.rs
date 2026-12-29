use super::*;
use guild_systems::{campaign::FOUNDER, inventory::Slot, roster::company::Change};

fn apply(s: &State, command: Command) -> State {
    s.apply(s.revision, command).unwrap().unwrap()
}
fn sample(wins: u64) -> (State, Offer, [Slots; 2]) {
    let mut s = State::new(NonZeroU128::MIN, "test", "Г", "А").unwrap();
    for _ in 0..wins {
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
    }
    let b = HeroId::new(2).unwrap();
    s = apply(&s, Command::Company(Change::Join(b)));
    let offer = super::super::targets::offer(&s, "map", atlas_data::get(0, 0).unwrap()).unwrap();
    (
        s,
        offer,
        [
            [None, Some(FOUNDER), None, None, None],
            [None, None, None, None, Some(b)],
        ],
    )
}

#[test]
fn одинаковые_клинки_должны_сохранить_свои_номера_и_места() {
    let (s, o, slots) = sample(6);
    let r = Review::new(&s, &o, slots).unwrap();
    let v = r.view();
    assert_eq!(v["allowed"], true, "{v}");
    let ids = [0, 1].map(|i| v["teams"][i]["heroes"][0]["item_ids"][0].clone());
    assert_ne!(ids[0], ids[1]);
    let [a, b] = r.commands(&s).unwrap();
    let draft = apply(&apply(&s, a), b);
    for (i, run) in draft.trails.company.runs.values().enumerate() {
        assert_eq!(run.formation.slots(), slots[i]);
        assert_eq!(run.item_ids[0].get().to_string(), ids[i]);
    }
    assert_eq!(draft.trails.company.runs.len(), 2);
    assert!(draft.trails.company.series.orders.is_empty());
    assert!(s.active.is_none());
}

#[test]
fn общий_герой_должен_мешать_только_совместной_отправке() {
    let (s, o, [a, _]) = sample(6);
    let r = Review::new(&s, &o, [a, a]).unwrap();
    let v = r.view();
    for i in 0..2 {
        assert_eq!(v["teams"][i]["reason"], "");
    }
    assert!(r.commands(&s).unwrap_err().contains(&s.founder));
}

#[test]
fn пустой_второй_отряд_должен_оставить_первую_примерку() {
    let (s, o, [a, _]) = sample(6);
    let r = Review::new(&s, &o, [a, Slots::default()]).unwrap();
    let v = r.view();
    assert_eq!(v["teams"][0]["reason"], "");
    assert_ne!(v["teams"][1]["reason"], "");
    assert!(r.commands(&s).is_err());
}

#[test]
fn обмен_между_владельцами_не_должен_сохранить_подтверждение() {
    let (mut s, o, slots) = sample(6);
    let r = Review::new(&s, &o, slots).unwrap();
    let b = HeroId::new(2).unwrap();
    let blade = |hero| {
        s.inventory
            .equipped(hero)
            .unwrap()
            .get(Slot::Blade)
            .unwrap()
            .id()
    };
    let (left, right) = (blade(FOUNDER), blade(b));
    s.inventory.exchange(FOUNDER, b, left, Some(right)).unwrap();
    let before = s.clone();
    let message = r.commands(&s).unwrap_err();
    assert!(message.contains(&format!("№{}", left.get())), "{message}");
    assert_eq!(s, before);
}

#[test]
fn занятость_второго_должна_отменить_старое_назначение() {
    let (s, o, slots) = sample(6);
    let r = Review::new(&s, &o, slots).unwrap();
    let [_, second] = r.commands(&s).unwrap();
    let busy = apply(&s, second);
    let before = busy.clone();
    let message = r.commands(&busy).unwrap_err();
    assert!(
        message.contains("Отряд 2") && message.contains("походе"),
        "{message}"
    );
    assert_eq!(busy, before);
}

#[test]
fn отказ_второй_отправки_не_должен_создать_первый_поход() {
    let (s, o, slots) = sample(1);
    let before = s.clone();
    let r = Review::new(&s, &o, slots).unwrap();
    assert!(r.commands(&s).unwrap_err().contains("по очереди"));
    assert_eq!(s, before);
}

#[test]
fn победа_на_другом_пути_не_должна_открыть_двойную_отправку() {
    let (s, _, slots) = sample(6);
    let o = super::super::targets::offer(&s, "map", atlas_data::get(1, 0).unwrap()).unwrap();
    assert!(
        Review::new(&s, &o, slots)
            .unwrap()
            .commands(&s)
            .unwrap_err()
            .contains("победите")
    );
}

#[test]
fn две_примерки_должны_различать_личный_опыт_при_одинаковой_награде() {
    use guild_systems::{
        skills::focus::Research,
        treasury::{Amount, Treasury},
    };
    let (mut s, o, [a, mut b]) = sample(3);
    b[1] = a[1];
    s.skills.training = true;
    s.trails.company.focus = Some(Research::Infirmary);
    s.treasury = Treasury::from_validated(Amount { gold: 15, metal: 2 }, 3);
    s.trails.company.companions[0]
        .progress
        .gain_experience(75)
        .unwrap();
    let before = s.clone();
    let result = Review::new(&s, &o, [a, b]).unwrap().view();
    assert_eq!(result["allowed"], false);
    for team in result["teams"].as_array().unwrap() {
        let win = &team["if_won"];
        assert_eq!(win["have_after"], json!({"gold":20,"metal":2}));
        assert_eq!(
            win["focus"],
            json!({"id":"infirmary","missing_after":{"gold":0,"metal":0}})
        );
        assert!(win.get("contribution").is_none());
    }
    assert_eq!(
        result["teams"][0]["if_won"]["members"]
            .as_array()
            .unwrap()
            .len(),
        1
    );
    assert_eq!(
        result["teams"][1]["if_won"]["members"][1],
        json!({"hero_id":"2","xp_before":"75","xp":"25","xp_after":"100"})
    );
    assert_eq!(s, before);
}

#[test]
fn смена_цели_должна_пересчитать_остаток_и_отменить_старое_сравнение() {
    use guild_systems::skills::focus::Research;
    let (mut s, o, slots) = sample(6);
    s.skills.training = true;
    s.trails.company.focus = Some(Research::Infirmary);
    let old = Review::new(&s, &o, slots).unwrap();
    assert!(old.commands(&s).is_ok());
    s.trails.company.focus = Some(Research::GuildDrill);
    assert!(old.commands(&s).is_err());
    let current = Review::new(&s, &o, slots).unwrap().view();
    assert_eq!(
        current["teams"][0]["if_won"]["focus"],
        json!({"id":"guild_drill","missing_after":{"gold":25,"metal":4}})
    );
}

#[test]
fn отсутствие_цели_и_пустой_строй_не_должны_давать_ложный_остаток() {
    let (s, o, [_, b]) = sample(6);
    let v = Review::new(&s, &o, [b, Slots::default()]).unwrap().view();
    let projection = &v["teams"][0]["if_won"];
    assert_eq!(projection["members"][0]["hero_id"], "2");
    assert_eq!(projection["focus"], Value::Null);
    assert_eq!(v["teams"][1]["if_won"], Value::Null);
}

#[test]
fn предупреждение_должно_остаться_в_примерке_с_нужным_героем_и_строем() {
    use guild_systems::{drops, skills::Selection};
    let (mut s, _, _) = sample(3);
    s = apply(&s, Command::Company(Change::Join(HeroId::new(3).unwrap())));
    s.skills.training = true;
    for n in 1..=3 {
        let blade = s
            .inventory
            .issue(drops::for_win(std::num::NonZeroU64::MIN))
            .unwrap();
        s.inventory
            .equip(HeroId::new(n).unwrap(), blade.id)
            .unwrap();
    }
    s.loadouts[1].set_selection(Selection::from_ids([1, 0, 0]).unwrap());
    s.trails
        .history
        .wins
        .insert(atlas_data::latest(1, 0).unwrap(), 1);
    let o = super::super::targets::offer(&s, "map", atlas_data::get(7, 0).unwrap()).unwrap();
    let trio = [1, 0, 2, 0, 3].map(HeroId::new);
    let pair = [1, 0, 2, 0, 0].map(HeroId::new);
    let v = Review::new(&s, &o, [trio, pair]).unwrap().view();
    let rows = &v["teams"][0]["personal_warnings"];
    assert_eq!(rows.as_array().unwrap().len(), 1);
    assert_eq!(rows[0]["hero_id"], "2");
    assert_eq!(rows[0]["id"], "assault");
    assert_eq!(v["teams"][1]["personal_warnings"], json!([]));
}

#[test]
fn проверка_отрядов_должна_назвать_участок_и_запретить_отправку_караула() {
    let (s, o, slots) = sample(0);
    let s = s
        .apply_land(
            s.revision,
            100,
            guild_systems::lands::Action::Assign(2, HeroId::new(2).unwrap()),
        )
        .unwrap()
        .unwrap();
    let review = Review::new(&s, &o, slots).unwrap();
    let view = review.view();
    assert_eq!(view["allowed"], false);
    assert!(
        view["teams"][1]["reason"]
            .as_str()
            .unwrap()
            .contains("Караул · Поля")
    );
    assert!(review.commands(&s).is_err());
}
