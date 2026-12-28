use super::*;
use guild_systems::{
    elapsed::{Elapsed, Event},
    tempo::{Playback, Speed},
};
use scheduler::batch::{self, Run};

#[test]
fn при_совпадении_должен_остаться_контакт_снявший_последнее_здоровье() {
    let mut a = fixture(&state(1), 5, &[(1, 5), (1, 3)], 0);
    let mut events = Vec::new();
    a.run(17, Some(&mut events));
    let fact = a.moment().unwrap();
    assert!(fact.valid());
    assert_eq!(
        (
            fact.tick,
            fact.actor_id,
            fact.victim_id,
            fact.damage,
            fact.hp
        ),
        (16, 2, HERO, 1, 0)
    );
    let contact = events
        .iter()
        .find(|e| {
            e["kind"] == "contact"
                && e["action_id"] == fact.action_id
                && e["victim_id"] == fact.victim_id
        })
        .unwrap();
    let value = json!(fact);
    for key in [
        "actor_id",
        "tick",
        "attack",
        "damage",
        "blocked",
        "hp",
        "shield_loss",
        "shield",
    ] {
        assert_eq!(contact[key], value[key], "{key}");
    }
    let bytes = serde_json::to_vec(&fact).unwrap();
    assert!(bytes.len() < 300);
    let mut saved: Moment = serde_json::from_slice(&bytes).unwrap();
    assert_eq!(saved, fact);
    saved.victim_id = 1;
    assert!(!saved.valid());
}

#[test]
fn ранний_исход_должен_сохранить_первый_равный_удар_после_переноса_и_перерыва() {
    let plan = preview_tests::example(
        1,
        [3, 1, 2]
            .into_iter()
            .map(|id| preview_tests::early(id, true))
            .collect(),
    );
    let mut a = plan.start().unwrap();
    a.run(17, None);
    assert!(a.moment().is_none());
    let point = a.checkpoint();
    let mut away = plan.restore(&point).unwrap();
    let clock = Elapsed::default().propose(9, Event::Enable).next;
    let run = Run::away(
        1,
        1,
        &mut away,
        clock,
        10,
        Event::Continue,
        Playback {
            speed: Speed::Quad,
            paused: false,
        },
    );
    let row = batch::advance(vec![run], None).unwrap().pop().unwrap();
    assert!(row.events.is_empty());
    let fact = away.moment().unwrap();
    assert!(fact.valid());
    assert_eq!(
        (
            fact.hero_id.as_str(),
            fact.tick,
            fact.actor_id,
            fact.damage,
            fact.hp
        ),
        ("3", 16, HERO, 16, 24)
    );
    assert_eq!(fact.attack, "power_strike");
    for speed in [1, 2, 4] {
        let mut observed = plan.start().unwrap();
        observed.pulse(0).unwrap();
        for _ in 0..25_u8.div_ceil(speed) {
            observed.pulse(speed).unwrap();
        }
        assert_eq!(observed.moment().as_ref(), Some(&fact));
        assert_eq!(observed.member_reports(), row.member_reports);
    }
}
