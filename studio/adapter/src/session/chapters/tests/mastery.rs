use super::*;
use guild_systems::skills::{Secondary, Selection};
use std::collections::BTreeSet;

fn select(s: &mut State, hero: HeroId, skill: Secondary) {
    s.skills.training = true;
    s.loadouts
        .iter_mut()
        .find(|p| p.owner() == hero)
        .unwrap()
        .set_selection(Selection {
            secondary: Some(skill),
            ..Default::default()
        });
}

// Независимая сверка с записью. Несколько целей одного замаха дают один action_id.
fn hits(replay: &Value, hero: HeroId, attack: &str) -> Vec<u64> {
    let actor = &replay["heroes"]
        .as_array()
        .unwrap()
        .iter()
        .find(|h| h["hero_id"] == hero.get().to_string())
        .unwrap()["actor_id"];
    replay["events"]
        .as_array()
        .unwrap()
        .iter()
        .filter(|e| {
            e["actor_id"] == *actor
                && e["attack"] == attack
                && ((e["kind"] == "contact"
                    && (e["damage"].as_u64().unwrap() > 0
                        || e["shield_loss"].as_u64().unwrap() > 0))
                    || (e["kind"] == "heal" && e["restored"].as_u64().unwrap() > 0))
        })
        .map(|e| e["action_id"].as_u64().unwrap())
        .collect()
}

fn gain(replay: &Value, hero: HeroId, attack: &str) -> u64 {
    hits(replay, hero, attack)
        .into_iter()
        .collect::<BTreeSet<_>>()
        .len()
        .min(3) as u64
}

#[test]
fn каждый_первый_бой_должен_учесть_групповое_действие_один_раз_на_всех_целях() {
    let mut before = initial();
    select(&mut before, FOUNDER, Secondary::Sweep);
    let (_dir, mut single) = open(&before);
    let mut expected = [0; 4];
    for stage in 1..=9 {
        let receipt = order(&mut single, json!({"kind":"fight","stage":stage}));
        let replay = &receipt["last"];
        assert_eq!(receipt["ticks"], replay["ticks"]);
        if stage == 4 {
            let ids = hits(replay, FOUNDER, "sweep");
            assert!(ids.len() >= 2 && ids[0] == ids[1]);
        }
        for (total, attack) in
            expected
                .iter_mut()
                .zip(["basic", "power_strike", "sweep", "brace_hit"])
        {
            *total += gain(replay, FOUNDER, attack);
        }
        assert_eq!(single.state.skills.record(FOUNDER).mastery, expected);
    }
}

#[test]
fn пять_повторов_должны_дать_то_же_время_и_владение_что_пять_отдельных_боёв() {
    let mut before = ready();
    select(&mut before, FOUNDER, Secondary::Sweep);
    let (_dir, mut batch) = open(&before);
    let (_other, mut single) = open(&before);
    let mut ticks = 0;
    for _ in 0..5 {
        let receipt = order(&mut single, json!({"kind":"repeat","stage":4,"count":1}));
        assert_eq!(receipt["wins"], 1);
        ticks += receipt["last"]["ticks"].as_u64().unwrap();
    }
    let receipt = order(&mut batch, json!({"kind":"repeat","stage":4,"count":5}));
    assert_eq!(receipt["wins"], 5);
    assert_eq!(receipt["ticks"], ticks);
    assert_eq!(batch.state.skills, single.state.skills);
}

fn group() -> (State, HeroId) {
    let mut s = initial();
    for n in 1..=123 {
        s.earn_road(Stage::new(n).unwrap()).unwrap();
        if n % 40 == 0 {
            s.trails.chapters.advance().unwrap();
        }
    }
    for _ in 0..10 {
        s.train_road(0).unwrap();
    }
    let ally = HeroId::new(2).unwrap();
    s = s
        .apply(s.revision, Command::Company(Change::Join(ally)))
        .unwrap()
        .unwrap();
    s.trails.chapters.line.insert(0, ally);
    s.skills.schools.nodes[0] = true;
    select(&mut s, ally, Secondary::Cover);
    select(&mut s, FOUNDER, Secondary::Sweep);
    s.finish_road_change().unwrap();
    (s, ally)
}

#[test]
fn счётчики_участников_должны_сохраниться_после_чтения_и_одиночного_повтора() {
    let (before, ally) = group();
    let (dir, mut s) = open(&before);
    let stage = Stage::new(124).unwrap();
    let preview = fight(&before, stage, false).unwrap();
    let recorded = fight(&before, stage, true).unwrap();
    assert!(preview.won);
    assert_eq!(preview.ticks, recorded.ticks);
    assert_eq!(preview.reports, recorded.reports);
    assert_eq!(s.store.read().unwrap().unwrap(), before);
    let receipt = order(&mut s, json!({"kind":"fight","stage":124}));
    let replay = &receipt["last"];
    assert_eq!(*replay, recorded.replay);
    let cover = gain(replay, ally, "cover");
    let sweep = gain(replay, FOUNDER, "sweep");
    assert!(cover > 0 && sweep > 0);
    let saved = s.state.clone();
    assert_eq!(saved.skills.schools.uses(ally), [cover, 0]);
    assert_eq!(saved.skills.schools.uses(FOUNDER), [0; 2]);
    assert_eq!(saved.skills.record(FOUNDER).mastery[2], sweep);
    assert_eq!(saved.skills.record(ally).mastery[2], 0);
    drop(s);
    let mut back = Session::open(dir.path()).unwrap();
    for _ in 0..2 {
        assert!(chapters_view(&mut back)["receipt"].is_null());
        assert_eq!(back.state, saved);
    }
    let solo = order(&mut back, json!({"kind":"repeat","stage":4,"count":1}));
    assert_eq!(solo["wins"], 1);
    let reloaded = Session::open(dir.path()).unwrap().state;
    assert_eq!(reloaded, back.state);
    assert_eq!(reloaded.skills.record(ally), saved.skills.record(ally));
    assert_eq!(reloaded.skills.schools.uses(ally), [cover, 0]);
    assert_eq!(reloaded.skills.chapter_battles[&ally], 1);
    assert_eq!(reloaded.skills.chapter_battles[&FOUNDER], 2);
}

#[test]
fn лечение_должно_учесть_только_восстановленное_здоровье() {
    let mut s = ready();
    s.earn_road(Stage::new(10).unwrap()).unwrap();
    for _ in 0..10 {
        s.earn_road(Stage::new(9).unwrap()).unwrap();
    }
    s.train_road(0).unwrap();
    select(&mut s, FOUNDER, Secondary::Mend);
    s.skills.support.infirmary = true;
    let (_dir, mut session) = open(&s);
    let receipt = repeat(&mut session, 1);
    assert_eq!(receipt["wins"], 1);
    let replay = &receipt["last"];
    let healed = gain(replay, FOUNDER, "mend");
    assert!(healed > 0);
    let saved = session.store.read().unwrap().unwrap();
    let h = saved.skills.support.healing(FOUNDER);
    assert_eq!(h.mastery, healed);
    assert_eq!(h.given, h.received);
    assert_eq!(saved.skills.record(FOUNDER).last, None);
}

#[test]
fn поражение_с_полезным_действием_не_должно_менять_книгу() {
    let mut before = ready();
    select(&mut before, FOUNDER, Secondary::Mend);
    before.skills.support.infirmary = true;
    let (_dir, mut s) = open(&before);
    let receipt = first(&mut s);
    assert_eq!(receipt["wins"], 0);
    assert!(gain(&receipt["last"], FOUNDER, "mend") > 0);
    assert_eq!(s.state, before);
    assert_eq!(s.store.read().unwrap().unwrap(), before);
}

#[test]
fn старые_победы_не_должны_разрешать_лишнее_владение() {
    let mut old = ready();
    let bytes = crate::wire::encode(&old).unwrap();
    assert!(
        serde_json::from_slice::<Value>(&bytes).unwrap()["body"]
            .get("chapter_battles")
            .is_none()
    );
    assert_eq!(
        crate::wire::encode(&crate::wire::decode(&bytes).unwrap()).unwrap(),
        bytes
    );
    old.skills.heroes.entry(FOUNDER).or_default().mastery[0] = 1;
    assert!(crate::wire::encode(&old).is_err());
}

#[test]
fn одиночные_победы_не_должны_давать_место_спутнику() {
    let (mut s, ally) = group();
    // У спутника хватает опыта, но только три победы допускают второе место.
    s.trails.company.companions[0]
        .progress
        .gain_experience(24)
        .unwrap();
    s.skills.heroes.entry(ally).or_default().mastery[0] = 4;
    s.skills.chapter_battles.insert(ally, 3);
    s.validate().unwrap();
    s.skills.chapter_battles.insert(ally, 4);
    assert!(crate::wire::encode(&s).is_err());
}

#[test]
fn один_бой_не_должен_давать_четвёртый_зачёт_удара() {
    let (_dir, mut s) = open(&ready());
    first(&mut s);
    let mut saved = s.store.read().unwrap().unwrap();
    saved.skills.heroes.get_mut(&FOUNDER).unwrap().mastery[0] = 4;
    assert!(crate::wire::encode(&saved).is_err());
}

#[test]
fn повтор_должен_ограничить_зачёт_каждой_победы_отдельно() {
    let mut state = ready();
    select(&mut state, FOUNDER, Secondary::Sunder);
    state.skills.schools.nodes[1] = true;
    let (_dir, mut s) = open(&state);
    let first = first(&mut s);
    let n = gain(&first["last"], FOUNDER, "sunder");
    assert_eq!(n, 3);
    assert_eq!(s.state.skills.schools.uses(FOUNDER), [0, n]);
    let batch = repeat(&mut s, 5);
    assert_eq!(batch["wins"], 5);
    assert_eq!(s.state.skills.schools.uses(FOUNDER), [0, n * 6]);
}

#[test]
fn должен_засчитать_резерв_вместо_неиспользованного_приёма() {
    let mut state = ready();
    for _ in 0..10 {
        state.earn_road(Stage::new(9).unwrap()).unwrap();
    }
    select(&mut state, FOUNDER, Secondary::Sweep);
    state.loadouts[0].restore_reserves([2, 0, 0]).unwrap();
    let (_dir, mut s) = open(&state);
    let receipt = first(&mut s);
    assert_eq!(receipt["wins"], 1);
    let observed = gain(&receipt["last"], FOUNDER, "brace_hit");
    assert_eq!(observed, 1);
    assert_eq!(s.state.skills.record(FOUNDER).mastery[2..], [0, observed]);
}

fn expedition(mut s: State) -> State {
    use crate::session::room;
    use guild_systems::room::Summary;
    s = s.apply(s.revision, Command::Begin).unwrap().unwrap();
    while let Some(point) = s.active {
        let mut arena = room::open(&s).unwrap();
        while arena.result().is_none() {
            arena.pulse(4).unwrap();
        }
        let r = arena.report().unwrap();
        let before = s.skills.record(FOUNDER);
        let command = Command::Report {
            point,
            won: r.won,
            steps: r.steps,
            summary: Summary {
                hero_hp: r.hero_hp,
                damage_taken: r.damage_taken,
                blocked: r.blocked,
                brace_blocked: r.brace_blocked,
                interrupted: r.interrupted,
                useful: r.useful.counts(),
            },
        };
        s = s.apply(s.revision, command).unwrap().unwrap();
        let after = s.skills.record(FOUNDER);
        assert_eq!(after.last, Some((point.attempt, point.encounter)));
        for ((new, old), gain) in after
            .mastery
            .into_iter()
            .zip(before.mastery)
            .zip(r.mastery.counts())
        {
            assert_eq!(new - old, u64::from(gain));
        }
    }
    s
}

#[test]
fn победа_между_походами_должна_сохранить_защиту_последнего_зала() {
    let before = expedition(initial());
    let last = before.skills.record(FOUNDER);
    let (dir, mut s) = open(&before);
    let receipt = order(&mut s, json!({"kind":"fight","stage":1}));
    assert_eq!(receipt["wins"], 1);
    let mut saved = Session::open(dir.path()).unwrap().state;
    let now = saved.skills.record(FOUNDER);
    assert_eq!(now.last, last.last);
    assert_eq!(
        now.mastery[0] - last.mastery[0],
        gain(&receipt["last"], FOUNDER, "basic")
    );
    assert!(now.mastery[1] > last.mastery[1]);
    let (attempt, room) = last.last.unwrap();
    assert!(
        !saved
            .skills
            .credit(FOUNDER, attempt, room, [1, 0, 0, 0], Selection::default())
            .unwrap()
    );
    assert_eq!(saved, s.state);
    let next = expedition(saved);
    assert_eq!(next.skills.record(FOUNDER).last.unwrap().0, attempt + 1);
}
