use super::super::Bench;
use super::*;
use guild_systems::{
    campaign::FOUNDER,
    formation::{Actor, Selection},
};

fn pair(a: &str, b: &str) -> Campaign {
    let mut source = fixture().unwrap();
    source.founder = a.into();
    let mut c = Campaign::migrate(&source, 2).unwrap();
    c.party
        .join(
            c.party.snapshot().version,
            JoinFact::Confirmed {
                id: HeroId::new(2).unwrap(),
                name: b.into(),
            },
        )
        .unwrap();
    c
}

#[test]
fn портреты_должны_следовать_порядку_поля() {
    let mut c = pair("А", "Б");
    let formation = Selection {
        actor: Actor::Player,
        expected: c.party.snapshot().formation.slots(),
        proposed: [None, HeroId::new(2), None, None, Some(FOUNDER)],
    };
    c.party
        .select(c.party.snapshot().version, formation)
        .unwrap();
    let mut scene = Demo::from_copy(c).unwrap();
    scene.reopen().unwrap();
    let roster = scene.view("t1").unwrap()["body"]["roster"].clone();
    assert_eq!(roster[0]["role"], "b");
    assert_eq!(roster[1]["role"], "a");
    scene.start().unwrap();
    let field = scene.view("t2").unwrap();
    for i in [0, 1] {
        assert_eq!(roster[i]["slot"], field["body"]["heroes"][i]["slot"]);
        assert_eq!(roster[i]["name"], field["body"]["heroes"][i]["name"]);
    }
}

fn owners(a: &str, b: &str) -> (Value, Value) {
    let mut scene = Demo::from_copy(pair(a, b)).unwrap();
    let roster = scene.view("a").unwrap()["body"]["roster"].clone();
    scene.apply("a", &json!({"open":"exchange"})).unwrap();
    let item = scene.view("b").unwrap()["body"]["rows"][0]["key"].clone();
    scene
        .apply("b", &json!({"exchange":{"item":item}}))
        .unwrap();
    let confirmation = scene.view("c").unwrap()["body"]["preview"].clone();
    (roster, confirmation)
}

#[test]
fn участник_с_именем_из_примера_не_должен_стать_другим_владельцем() {
    let (roster, p) = owners("Участник 2", "Б");
    assert_eq!(p["from"], roster[1]["name"]);
    assert_eq!(p["to"], roster[0]["name"]);
}

#[test]
fn совпадающие_имена_должны_различаться_во_всех_представлениях() {
    let (roster, p) = owners("Общее", "Общее");
    assert_ne!(roster[0]["name"], roster[1]["name"]);
    assert_eq!(p["from"], roster[1]["name"]);
    assert_eq!(p["to"], roster[0]["name"]);
}

#[test]
fn отказ_при_записи_должен_допускать_возврат_в_дом() {
    let mut source = fixture().unwrap();
    source.revision = u64::MAX;
    let mut scene = Demo::from_copy(Campaign::migrate(&source, 2).unwrap()).unwrap();
    scene.page = Page::Gear(Box::default());
    let item = scene.view("p0").unwrap()["body"]["rows"][0]["key"].clone();
    let mut bench = Bench {
        scene: Some(Box::new(scene)),
        ticket: "p0".into(),
    };
    let selected =
        bench.request(&json!({"op":"apply","ticket":"p0","action":{"exchange":{"item":item}}}));
    let ticket = selected["ticket"].clone();
    let token = &selected["view"]["body"]["preview"]["token"];
    assert!(token.is_string());
    let denied = bench
        .request(&json!({"op":"apply","ticket":ticket,"action":{"exchange":{"confirm":token}}}));
    assert_eq!(denied["ok"], false);
    let restored = bench.request(&json!({"op":"refresh","ticket":ticket}));
    assert_eq!(restored["ok"], true);
    assert_eq!(restored["view"]["body"]["preview"], json!({}));
    let back =
        bench.request(&json!({"op":"apply","ticket":restored["ticket"],"action":{"back":true}}));
    assert_eq!(back["view"]["page"], "home");
    assert_eq!(back["view"]["body"]["revision"], u64::MAX.to_string());
}
