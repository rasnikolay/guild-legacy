use super::*;
use guild_systems::{
    campaign::{Command, mission::Mission},
    room::{Summary, ThreatReport},
};
use std::num::NonZeroU128;

fn start() -> State {
    State::new(NonZeroU128::MIN, "test", "Г", "А").unwrap()
}
fn run(before: &State, key: Key, goal: Option<ItemSpec>) -> State {
    let d = Departure {
        key,
        completed: before.trails.completed(key.route, key.difficulty).unwrap(),
        goal,
    };
    let cmd = Command::Dispatch(
        Mission::new(d).unwrap(),
        [Some(FOUNDER), None, None, None, None],
    );
    let mut s = before.apply(before.revision, cmd).unwrap().unwrap();
    for _ in 0..ENCOUNTERS {
        let cmd = Command::TeamReport {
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
                    useful: [1, 0, 0, 0],
                },
            )],
            threats: vec![ThreatReport {
                pressure: Default::default(),
                flank: Default::default(),
                heavy: Default::default(),
                fatal: None,
            }],
        };
        s = s.apply(s.revision, cmd).unwrap().unwrap();
    }
    crate::session::update_journal(before, &mut s);
    s
}
fn copy(s: &State) -> State {
    crate::wire::decode(&crate::wire::encode(s).unwrap()).unwrap()
}
fn shown(s: &State) -> Option<Value> {
    view(s)
        .as_array()?
        .iter()
        .find(|row| row["id"] == ID)
        .cloned()
}

#[test]
fn подсказка_должна_требовать_выдачу_и_два_открытых_пути() {
    let s = start();
    assert!(note(&s).is_none());
    let mut won = run(&s, START, None);
    assert_eq!(note(&won).unwrap()["text"], INTRO);
    assert!(shown(&won).is_none());
    won.trails.history.last_grant = None;
    assert!(note(&won).is_none());
}
#[test]
fn ссылка_должна_вести_к_фактической_вещи_при_расхождении_с_целью() {
    let s = run(&run(&start(), START, None), A, Some(SAMPLES[1].spec));
    let before = s.clone();
    let link = receipt_link(&s).unwrap();
    let issued = s.last.unwrap().reward.unwrap();
    assert_eq!(issued.spec, SAMPLES[0].spec);
    assert_eq!(link["text"], MISSED);
    assert_eq!(link["tasks"], true);
    assert_eq!(link["index"], 0);
    assert_eq!(link["route_id"], A.route);
    assert_eq!(link["color"], crate::gear::color(issued.spec.quality));
    assert_eq!(receipt_entry(&s), Some(ID));
    assert_eq!(shown(&s).unwrap()["compare"][0]["index"], link["index"]);
    assert_eq!(s, before);
}
#[test]
fn журнал_должен_объединить_источники_один_раз_в_любом_порядке() {
    for (a, b) in [(A, B), (B, A)] {
        let first = run(&run(&start(), START, None), a, None);
        let mut both = run(&first, b, None);
        let expected = shown(&both).unwrap();
        assert_eq!(expected["sources"], json!([BOTH]));
        assert_eq!(expected["compare"].as_array().unwrap().len(), 2);
        let attempt = both.last.unwrap().attempt;
        stage_cycle(&mut both, attempt);
        stage_cycle(&mut both, attempt);
        let next = copy(&both);
        assert_eq!(shown(&next).unwrap(), expected);
        assert_eq!(note(&next).unwrap()["text"], BOTH);
        assert_eq!(next.treasury, both.treasury);
        assert_eq!(next.inventory, both.inventory);
    }
}
#[test]
fn совместимая_запись_должна_оставить_доступными_лишь_свежие_подтверждения() {
    let old = run(&start(), START, None);
    let mut draft = run(&old, A, None);
    let before = shown(&draft).unwrap();
    let mut saved = draft.journal.clone().unwrap();
    saved.rows.retain(|r| r.entry != SHIFT);
    retain_legacy(&mut draft);
    assert_eq!(draft.journal, Some(saved));
    assert_eq!(shown(&copy(&draft)).unwrap(), before);
    assert!(shown(&copy(&old)).is_none());
    let mut other = start();
    other.campaign = NonZeroU128::new(2).unwrap();
    other.journal = run(&old, A, None).journal;
    assert!(
        restore(&other, other.journal.clone())
            .snapshot()
            .rows
            .is_empty()
    );
}
#[test]
fn неверная_квитанция_не_должна_открывать_строку() {
    let mut s = run(&run(&start(), START, None), A, None);
    retain_legacy(&mut s);
    let grant = s.trails.history.last_grant.unwrap();
    let mut invalid = grant;
    invalid.item_id = s.inventory.issue(SAMPLES[0].spec).unwrap().id;
    s.trails.history.last_grant = Some(invalid);
    assert!(shown(&s).is_none());
    s.trails.history.last_grant = Some(Grant {
        key: Key { version: 1, ..A },
        ..grant
    });
    assert!(receipt_entry(&s).is_none());
    s.trails.history.last_grant = Some(grant);
    s.last.as_mut().unwrap().reward.as_mut().unwrap().spec.base += 1;
    assert!(receipt_link(&s).is_none());
    s.last.as_mut().unwrap().reward = None;
    assert!(shown(&s).is_none());
}

#[test]
fn отказ_записи_должен_вернуть_журнал_без_нового_источника() {
    let mut current = run(&run(&start(), START, None), A, None);
    let saved = copy(&current);
    let draft = run(&current, B, None);
    assert_eq!(note(&draft).unwrap()["text"], BOTH);
    crate::session::recover_write(&mut current, &draft, saved.clone());
    assert_eq!(current, saved);
    assert_eq!(
        shown(&current).unwrap()["compare"]
            .as_array()
            .unwrap()
            .len(),
        1
    );
}

#[test]
fn промежуточный_цикл_должен_учесть_только_свою_попытку() {
    let mut s = run(&run(&run(&start(), START, None), A, None), B, None);
    retain_legacy(&mut s);
    let attempt = s.last.unwrap().attempt;
    let before = s.clone();
    stage_cycle(&mut s, attempt - 1);
    assert_eq!(s, before);
    stage_cycle(&mut s, attempt);
    let seen = known(&s, &restore(&s, s.journal.clone()));
    assert_eq!(seen.len(), 1);
    assert_eq!(seen[0].key, B);
}
