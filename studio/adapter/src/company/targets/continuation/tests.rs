use super::*;
use guild_systems::{
    campaign::{FOUNDER, series::Halt},
    formation::Slots,
    ids::HeroId,
    inventory::Slot,
    loadouts::Preset,
    room::{Impact, Summary, ThreatReport},
    roster::company::Change,
    skills::{Plan, Selection, focus::Research, milestones::Milestone},
    treasury::{Amount, Treasury},
};

const SLOTS: Slots = [Some(FOUNDER), None, None, None, None];
const GOAL: Goal = Goal {
    hero: FOUNDER,
    milestone: Milestone::Defense,
};

fn apply(s: &State, cmd: Command) -> State {
    s.apply(s.revision, cmd).unwrap().unwrap()
}
fn command(d: Departure) -> Command {
    Command::Dispatch(Mission::new(d).unwrap(), SLOTS)
}

// Только готовые итоги трёх залов. Один зачёт возможен в последнем.
fn finish(mut s: State, credit: bool) -> State {
    for room in 1..=3 {
        s = apply(
            &s,
            Command::TeamReport {
                point: s.active.unwrap(),
                won: true,
                steps: 100,
                healing: vec![[0; 4]],
                school_uses: vec![[0; 2]],
                reports: vec![(
                    FOUNDER,
                    Summary {
                        hero_hp: 30,
                        damage_taken: 0,
                        blocked: 0,
                        brace_blocked: 0,
                        interrupted: 0,
                        useful: [0, 0, 0, u32::from(credit && room == 3)],
                    },
                )],
                threats: vec![ThreatReport {
                    pressure: Impact {
                        contacts: 1,
                        ..Default::default()
                    },
                    flank: Default::default(),
                    heavy: Default::default(),
                    fatal: None,
                }],
            },
        );
    }
    s
}
fn start(s: &State, d: Departure, t: Option<Target>, personal: Option<Goal>) -> State {
    let mut next = apply(s, command(d));
    let n = next.sequence();
    if let Some(t) = t {
        next.trails.company.targets.insert(n, t);
    }
    next.enable_series(None).unwrap();
    let o = next.trails.company.series.orders.get_mut(&n).unwrap();
    o.until_focus = s.trails.company.focus;
    o.until_personal = personal;
    next
}
fn sample(hit: bool, credit: bool) -> State {
    let mut s = State::new(std::num::NonZeroU128::MIN, "test", "Г", "А").unwrap();
    s = apply(&s, Command::Company(Change::Join(HeroId::new(2).unwrap())));
    for route in [0].into_iter().chain(std::iter::repeat_n(4, 10)) {
        let d = Departure {
            key: atlas_data::latest(route, 0).unwrap(),
            completed: s.trails.completed(route, 0).unwrap(),
            goal: None,
        };
        s = finish(apply(&s, command(d)), false);
    }
    let old = s.last.unwrap().reward.unwrap().id;
    let mut set = s.loadouts[0].get(Preset::First).clone();
    set.slots[Slot::Gloves as usize] = Some(old);
    s.loadouts[0]
        .save(Preset::First, set, &s.inventory)
        .unwrap();
    s.skills.training = true;
    s.loadouts[0].set_selection(Selection::from_ids([2, 0, 0]).unwrap());
    s.skills.heroes.entry(FOUNDER).or_default().mastery[3] = 11;
    s.treasury = Treasury::from_validated(Amount { gold: 53, metal: 6 }, s.treasury.wins());
    s.trails.company.focus = Some(Research::GuildDrill);
    let mut d = Departure {
        key: atlas_data::latest(4, 0).unwrap(),
        completed: 10,
        goal: None,
    };
    let actual = d.draw(s.campaign, s.sequence() + 1).unwrap();
    d.goal = Some(
        d.pool()
            .unwrap()
            .entries()
            .iter()
            .find(|(spec, _)| (*spec == actual) == hit)
            .unwrap()
            .0,
    );
    let t = Target::new(&s, FOUNDER, Preset::First, d, true).unwrap();
    finish(start(&s, d, Some(t), Some(GOAL)), credit)
}

#[test]
fn оплата_должна_оставить_два_независимых_способа_продолжения() {
    let s = sample(false, false);
    let n = s.sequence();
    let original = continuation(&s, n);
    assert_eq!(original["focus"]["funded"], true);
    assert_eq!(original["personal"]["missing_uses"], 1);
    assert_eq!(s.trails.company.series.orders[&n].halt, Some(Halt::Funded));
    let plan = Plan::new(&s, &s.skills, FOUNDER, Research::GuildDrill.action()).unwrap();
    let s = apply(&s, Command::Skill(Box::new(plan)));
    let before = s.clone();
    let v = continuation(&s, n);
    assert_eq!(v["focus"]["selected"], true);
    assert_eq!(v["focus"]["available"], false);
    assert_eq!(v["loot"]["available"], true);
    assert_eq!(v["personal"]["available"], true);
    assert_eq!(v["personal"]["keep_target"], true);
    let d = Source::read(&s, n).unwrap().loot(&s).unwrap();
    let cmd = command(d);
    let loot = resume(&s, n, n, &cmd, None).unwrap().unwrap();
    let personal = resume(&s, n, n, &cmd, Some(GOAL)).unwrap().unwrap();
    assert!(loot.stop);
    assert_eq!(
        personal,
        Target {
            stop: false,
            ..loot
        }
    );
    assert_eq!(s, before);
    let next = finish(start(&s, d, Some(personal), Some(GOAL)), true);
    let attempt = next.sequence();
    assert_ne!(n, attempt);
    assert_eq!(
        next.trails.company.series.orders[&attempt].halt,
        Some(Halt::Personal)
    );
    assert_eq!(continuation(&next, attempt)["personal"]["missing_uses"], 0);
    assert_eq!(
        next.trails.company.series.orders[&n],
        before.trails.company.series.orders[&n]
    );
}

#[test]
fn одновременные_цели_должны_сохранить_номер_и_закрыть_повтор() {
    let s = sample(true, true);
    let n = s.sequence();
    let v = continuation(&s, n);
    assert_eq!(s.trails.company.series.orders[&n].halt, Some(Halt::Target));
    for field in ["loot", "personal", "focus"] {
        assert_eq!(v[field]["reached"], true);
        assert_eq!(v[field]["available"], false);
    }
    let id = s.last.unwrap().reward.unwrap().id;
    assert_eq!(v["loot"]["found_id"], id.get().to_string());
    assert!(s.inventory.item(id).unwrap().pinned());
    let mut d = s.target_departure(n).unwrap();
    d.completed += 1;
    assert!(resume(&s, n, n, &command(d), None).is_err());
    d.goal = None;
    assert!(resume(&s, n, n, &command(d), Some(GOAL)).is_err());
}

#[test]
fn подмена_источника_героя_или_вещи_должна_отменить_продолжение() {
    let mut s = sample(false, false);
    let n = s.sequence();
    let d = Source::read(&s, n).unwrap().loot(&s).unwrap();
    let other = HeroId::new(2).unwrap();
    let cmd = command(d);
    assert!(resume(&s, n, n - 1, &cmd, None).is_err());
    assert!(
        resume(
            &s,
            n,
            n,
            &cmd,
            Some(Goal {
                hero: other,
                ..GOAL
            })
        )
        .is_err()
    );
    let mut slots = SLOTS;
    slots.swap(0, 1);
    assert!(
        resume(
            &s,
            n,
            n,
            &Command::Dispatch(Mission::new(d).unwrap(), slots),
            None
        )
        .is_err()
    );
    let id = s.trails.company.targets[&n].previous.unwrap();
    s.inventory.equip(other, id).unwrap();
    assert_eq!(continuation(&s, n)["loot"]["available"], false);
    assert!(resume(&s, n, n, &cmd, Some(GOAL)).is_err());
    assert!(resume(&s, n, n, &cmd, None).is_err());
}
