use super::*;
use guild_systems::skills::Selection;
fn prepared() -> State {
    let mut s = recruited();
    for _ in 0..3 {
        s = cleared(route(s, 3, false));
    }
    s.skills.training = true;
    s.loadouts[0].set_selection(Selection::from_ids([1, 0, 0]).unwrap());
    s.loadouts[0].restore_reserves([2, 0, 0]).unwrap();
    copy(&s)
}

#[test]
fn резерв_должен_остаться_личным_после_отказа_и_перерыва() {
    let mut s = route(prepared(), 3, false);
    s.enable_series(Some(100)).unwrap();
    let first = s.active.unwrap().attempt;
    let mut s = settle(&settle(&s));
    let before = copy(&s);
    let next = settle(&s);
    crate::session::recover_write(&mut s, &next, before.clone());
    assert_eq!(s, before);
    crate::session::recover_write(&mut s, &next, copy(&next));
    let restored = part(&s, 101);
    let n = restored.attempt_for(first).unwrap();
    assert_ne!(n, first);
    assert_eq!(restored.treasury.wins(), before.treasury.wins() + 1);
    assert_eq!(restored.trails.company.series.orders[&n].income.cycles(), 1);
    assert_eq!(
        room::open(&restored).unwrap().view()["heroes"][0]["reserve"],
        "brace_hit"
    );
}
#[test]
fn подмена_выбора_занятого_героя_должна_отклонить_точку() {
    let mut s = copy(&route(prepared(), 3, true));
    room::check_start(&s).unwrap();
    assert!(room::open(&s).unwrap().view()["heroes"][1]["reserve"].is_null());
    s.loadouts[0].restore_reserves([0; 3]).unwrap();
    assert!(encode(&s).is_err());
}
#[test]
fn дополнительный_зал_должен_сохранить_снимок_без_повторной_выдачи() {
    let s = cleared(add(prepared(), 1, "blueprint", false));
    let n = s.last.unwrap().attempt;
    let mut after = copy(&s);
    orders::finish_bonus(&mut after, n, false).unwrap();
    assert_eq!(copy(&after).treasury, s.treasury);
    assert_eq!(after.skills, s.skills);
}

fn trained() -> State {
    use guild_systems::skills::{Action, Branch, Plan};
    let mut s = prepared();
    s.progress.gain_experience(400).unwrap();
    s.skills.guild_drill = true;
    for _ in 0..2 {
        s = route(s, 3, false);
        for _ in 0..3 {
            let mut live = results(&s);
            let r = &mut live.pending[0].member_reports[0];
            r.useful.sweep = 2;
            r.useful.brace_hit = 1;
            r.mastery = r.useful.mastery();
            s = copy(&live.settle(&s).unwrap());
        }
    }
    assert_eq!(&s.skills.record(FOUNDER).mastery[2..], &[12, 6]);
    let plan = Plan::new(&s, &s.skills, FOUNDER, Action::Branch(Branch::Assault)).unwrap();
    copy(
        &s.apply(s.revision, Command::Skill(Box::new(plan)))
            .unwrap()
            .unwrap(),
    )
}

fn choose(s: &State) -> Command {
    use guild_systems::skills::{Action, Branch, Plan};
    Command::Skill(Box::new(
        Plan::new(
            s,
            &s.skills,
            FOUNDER,
            Action::Reaction(Some(Branch::Assault)),
        )
        .unwrap(),
    ))
}

#[test]
fn ветвь_без_явного_решения_не_должна_включать_реакцию() {
    let s = trained();
    let cmd = choose(&s);
    let next = copy(&s.apply(s.revision, cmd.clone()).unwrap().unwrap());
    assert_eq!(next.treasury, s.treasury);
    assert!(next.apply(next.revision, cmd).is_err());
    let old = copy(&route(s, 3, false));
    assert!(room::open(&old).unwrap().view()["heroes"][0]["reaction"].is_null());
    let active = copy(&route(next, 3, true));
    room::check_start(&active).unwrap();
    let v = room::open(&active).unwrap().view();
    assert_eq!(v["heroes"][0]["reaction"], "assault");
    assert_eq!(v["heroes"][0]["reserve"], "brace_hit");
    assert!(v["heroes"][1]["reaction"].is_null());
}

#[test]
fn реакция_должна_сохраниться_в_наборе_при_смене_текущего_выбора() {
    use guild_systems::loadouts::{Plan, Preset};
    let s = trained();
    let mut s = s.apply(s.revision, choose(&s)).unwrap().unwrap();
    Plan::new(&s, FOUNDER, Preset::Second, Some("Б"))
        .unwrap()
        .apply(&mut s)
        .unwrap();
    s.loadouts[0].restore_reactions([0, 0, 1]).unwrap();
    let saved = copy(&s);
    assert_eq!(saved.loadouts[0].reaction_ids(), [0, 0, 1]);
    assert_eq!(saved.loadouts[0].reserve_ids(), [2, 0, 2]);
}
#[test]
fn реакция_должна_пережить_смену_цикла_и_перерыв() {
    let s = trained();
    let mut s = route(s.apply(s.revision, choose(&s)).unwrap().unwrap(), 3, false);
    s.enable_series(Some(100)).unwrap();
    let wins = s.treasury.wins();
    let mut s = part(&cleared(s), 101);
    assert_eq!(s.treasury.wins(), wins + 1);
    let n = s.active.unwrap().attempt;
    assert_eq!(
        room::open(&s).unwrap().view()["heroes"][0]["reaction"],
        "assault"
    );
    s.trails.company.reactions.remove(&(n, FOUNDER));
    assert!(encode(&s).is_err());
}

#[test]
fn занятый_герой_не_должен_менять_реакцию_в_дополнительном_зале() {
    let s = trained();
    let mut s = cleared(add(
        s.apply(s.revision, choose(&s)).unwrap().unwrap(),
        1,
        "blueprint",
        false,
    ));
    let before = copy(&s);
    s.loadouts[0].restore_reactions([0; 3]).unwrap();
    assert!(encode(&s).is_err());
    assert_eq!(copy(&before), before);
}
