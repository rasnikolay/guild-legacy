use guild_studio::{
    domain::{
        campaign::{FOUNDER, State},
        chapters::{Road, Stage, capacity},
        ids::HeroId,
    },
    store::Store,
    wire,
};
fn initial() -> State {
    State::new(1.try_into().unwrap(), "r02", "Гильдия", "Основатель").unwrap()
}
#[test]
fn вместимость_должна_включать_основателя() {
    let ids: Vec<_> = (1..=8).map(|id| HeroId::new(id).unwrap()).collect();
    for (i, n) in [1, 1, 1, 2, 3, 4, 5, 6, 7, 7].into_iter().enumerate() {
        let chapter = i as u8 + 1;
        assert_eq!(capacity(chapter), n);
        for len in 1..=8 {
            assert_eq!(Road::check_line(chapter, &ids[..len]).is_ok(), len <= n)
        }
    }
}
#[test]
fn глава_не_должна_принимать_отряд_без_основателя() {
    assert!(Road::check_line(5, &[HeroId::new(2).unwrap()]).is_err());
}
#[test]
fn глава_не_должна_учитывать_две_копии_героя() {
    assert!(Road::check_line(4, &[FOUNDER, FOUNDER]).is_err());
}
#[test]
fn незавершённый_этап_должен_блокировать_следующий() {
    let mut s = initial();
    assert!(s.earn_road(Stage::new(2).unwrap()).is_err());
    assert_eq!(s, initial());
}
#[test]
fn повтор_должен_начислить_только_обычную_добычу() {
    let mut s = initial();
    let one = Stage::new(1).unwrap();
    let (a, b) = s.earn_road(one).unwrap();
    s.finish_road_change().unwrap();
    let mut loaded = wire::decode(&wire::encode(&s).unwrap()).unwrap();
    let (c, d) = loaded.earn_road(one).unwrap();
    loaded.finish_road_change().unwrap();
    assert_eq!((c, d), one.prize(false));
    assert!(c < a);
    assert_eq!(
        (
            loaded.treasury.balance().gold,
            loaded.progress.total_experience()
        ),
        (a + c, b + d)
    );
    assert_eq!(loaded.trails.chapters.cleared(), 1);
    assert_eq!(loaded.treasury.wins(), 0);
}
#[test]
fn первая_запись_глав_должна_сохранить_прежние_байты() {
    let dir = tempfile::tempdir().unwrap();
    let store = Store::open(dir.path()).unwrap();
    let before = initial();
    let bytes = wire::encode(&before).unwrap();
    assert!(
        serde_json::from_slice::<serde_json::Value>(&bytes).unwrap()["body"]
            .get("chapters")
            .is_none()
    );
    store.initialize(&before).unwrap();
    let mut after = before.clone();
    after.earn_road(Stage::new(1).unwrap()).unwrap();
    after.finish_road_change().unwrap();
    store.commit(&before, &after).unwrap();
    assert_eq!(
        std::fs::read(dir.path().join("studio-before-chapters.glstudio")).unwrap(),
        bytes
    );
    assert_eq!(store.read().unwrap(), Some(after));
}

use guild_studio::session::Session;
use serde_json::{Value, json};

struct Trip {
    dir: tempfile::TempDir,
    session: Session,
    view: Value,
}
impl Trip {
    fn new() -> Self {
        let dir = tempfile::tempdir().unwrap();
        let mut session = Session::open(dir.path()).unwrap();
        assert_eq!(session.request(json!({"op":"saves"}))["page"], "saves");
        assert_eq!(
            session.request(json!({"op":"create","guild":"Гильдия","founder":"Основатель"}))["page"],
            "home"
        );
        let mut x = Self {
            dir,
            session,
            view: Value::Null,
        };
        x.open();
        if x.view["copy"] == true {
            let preview = x.send(json!({"kind":"continue"}));
            assert_eq!(preview["page"], "saves");
            let request = json!({"op":"confirm_copy","key":preview["view"]["preview"]["key"]});
            assert_eq!(x.session.request(request)["page"], "home");
            x.open()
        }
        x
    }
    fn open(&mut self) {
        let reply = self.session.request(json!({"op":"chapters"}));
        assert_eq!(reply["page"], "chapters", "{}", reply["error"]);
        self.view = reply["view"].clone()
    }
    fn send(&mut self, order: Value) -> Value {
        self.session
            .request(json!({"op":"chapter","key":self.view["key"],"order":order}))
    }
    fn act(&mut self, order: Value) {
        let mut r = self.send(order);
        assert_eq!(r["page"], "chapters", "{}", r["error"]);
        self.view = r["view"].take();
    }
    fn fight_to_boss(&mut self, boss: u8) {
        for stage in boss - 9..boss {
            assert_eq!(self.view["goal"], stage);
            self.act(json!({"kind":"fight","stage":stage}));
            assert_eq!(self.view["receipt"]["wins"], 1);
            assert_eq!(self.view["receipt"]["last"]["stage"], stage);
            assert_eq!(self.view["cleared"], stage);
        }
        assert_eq!(self.view["goal"], boss);
    }
    fn train(&mut self, n: u8, index: usize) {
        for _ in 0..6 {
            let cost = self.view["prices"][index].as_u64().unwrap();
            if self.view["gold"].as_str().unwrap().parse::<u64>().unwrap() >= cost {
                self.act(json!({"kind":"train","index":index}));
                return;
            }
            for _ in 0..5 {
                self.act(json!({"kind":"repeat","stage":n-1,"count":1}));
                assert_eq!(self.view["receipt"]["wins"], 1);
            }
        }
        panic!("этап {n}")
    }
    fn win(&mut self, n: u8) {
        self.train(n, 0);
        self.train(n, 1);
        self.act(json!({"kind":"fight","stage":n}));
        assert_eq!(self.view["cleared"], n, "этап {n}");
    }
    fn reopen(&mut self) {
        self.session = Session::open(self.dir.path()).unwrap();
        self.open()
    }
}

#[test]
fn первый_бой_должен_открыть_только_следующую_цель_и_выдать_одну_награду() {
    let mut x = Trip::new();
    assert_eq!(x.view["cleared"], 0);
    assert_eq!(x.view["goal"], 1);
    x.act(json!({"kind":"fight","stage":1}));
    let receipt = &x.view["receipt"];
    let (gold, xp) = Stage::new(1).unwrap().prize(true);
    assert_eq!(receipt["from"], 1);
    assert_eq!(receipt["first"], true);
    assert_eq!(receipt["wins"], 1);
    assert_eq!(receipt["gold"], gold);
    assert_eq!(receipt["xp"], xp);
    assert_eq!(receipt["last"]["stage"], 1);
    assert_eq!(receipt["ticks"], receipt["last"]["ticks"]);
    assert_eq!(x.view["cleared"], 1);
    assert_eq!(x.view["goal"], 2);
    x.reopen();
    assert_eq!(x.view["cleared"], 1);
    assert_eq!(x.view["goal"], 2);
    assert_eq!(x.view["gold"], gold.to_string());
}

#[test]
fn ручной_повтор_должен_проводить_один_бой() {
    let mut x = Trip::new();
    x.act(json!({"kind":"fight","stage":1}));
    assert_eq!(x.send(json!({"kind":"fight","stage":1}))["ok"], false);
    for count in [0, 2, 4, 5, 6, 255] {
        assert_eq!(
            x.send(json!({"kind":"repeat","stage":1,"count":count}))["ok"],
            false
        );
    }
    let stage = Stage::new(1).unwrap();
    let mut balance = stage.prize(true).0;
    let (gold, xp) = stage.prize(false);
    for _ in 0..2 {
        let count = 1_u64;
        x.act(json!({"kind":"repeat","stage":1,"count":count}));
        let receipt = &x.view["receipt"];
        assert_eq!(receipt["first"], false);
        assert_eq!(receipt["wins"], count);
        assert_eq!(receipt["gold"], count * gold);
        assert_eq!(receipt["xp"], count * xp);
        assert_eq!(receipt["last"]["stage"], 1);
        balance += count * gold;
        assert_eq!(x.view["gold"], balance.to_string());
        assert_eq!(x.view["goal"], 2);
    }
}

#[test]
fn повтор_не_должен_запустить_первый_бой_на_текущем_или_закрытом_этапе() {
    let mut x = Trip::new();
    for stage in [1, 2] {
        for count in [0, 1, 5] {
            let refused = x.send(json!({"kind":"repeat","stage":stage,"count":count}));
            assert_eq!(refused["ok"], false);
        }
    }
    assert_eq!(x.send(json!({"kind":"fight","stage":2}))["ok"], false);
    assert_eq!(
        x.send(json!({"kind":"fight","stage":1,"count":5}))["ok"],
        false
    );
    x.reopen();
    assert_eq!(x.view["cleared"], 0);
    assert_eq!(x.view["goal"], 1);
    assert_eq!(x.view["gold"], "0");
}

#[test]
fn поход_должен_дойти_одним_основателем_до_последней_победы() {
    let mut x = Trip::new();
    for n in (10..=200).step_by(10) {
        x.fight_to_boss(n);
        x.win(n);
        if n % 40 == 0 {
            assert_eq!(x.view["goal"], 0);
            x.reopen();
            assert_eq!(x.view["cleared"], n);
            if n < 200 {
                x.act(json!({"kind":"advance"}));
                assert_eq!(x.view["goal"], n + 1);
            }
        }
    }
    assert_eq!(x.send(json!({"kind":"advance"}))["ok"], false)
}
#[test]
fn истечение_времени_не_должно_наградить_или_пропустить_рубеж() {
    let mut x = Trip::new();
    x.fight_to_boss(10);
    let balance = x.view["gold"].clone();
    x.act(json!({"kind":"fight","stage":10}));
    let r = &x.view["receipt"];
    assert_eq!(r["last"]["status"], "timeout");
    assert!(r["last"]["rest"].as_u64().unwrap() > 0);
    assert_eq!(r["gold"], 0);
    assert_eq!(x.view["gold"], balance);
    for order in [
        json!({"kind":"march","stage":10}),
        json!({"kind":"fight","stage":11}),
        json!({"kind":"advance"}),
        json!({"kind":"repeat","stage":10,"count":1}),
    ] {
        assert_eq!(x.send(order)["ok"], false);
    }
    x.reopen();
    assert_eq!(x.view["goal"], 10);
    assert_eq!(x.view["gold"], balance);
}
#[test]
fn второй_урок_атаки_должен_ускорить_победу_на_двадцатом_этапе() {
    let mut x = Trip::new();
    x.fight_to_boss(10);
    x.train(10, 0);
    x.act(json!({"kind":"fight","stage":10}));
    x.fight_to_boss(20);
    x.act(json!({"kind":"fight","stage":20}));
    assert_eq!(x.view["receipt"]["wins"], 1);
    assert_eq!(x.view["receipt"]["ticks"], 617);

    x.train(20, 0);
    x.act(json!({"kind":"repeat","stage":20,"count":1}));
    assert_eq!(x.view["receipt"]["wins"], 1);
    assert_eq!(x.view["receipt"]["ticks"], 497);
}

#[test]
fn поражение_от_удара_должно_показать_фактический_контакт() {
    let mut x = Trip::new();
    // Только атака, без прибавок здоровья.
    for (n, lessons) in [
        (10, 1),
        (20, 0),
        (30, 2),
        (40, 1),
        (50, 0),
        (60, 2),
        (70, 0),
    ] {
        x.fight_to_boss(n);
        for _ in 0..lessons {
            x.train(n, 0);
        }
        x.act(json!({"kind":"fight","stage":n}));
        if n == 40 {
            x.act(json!({"kind":"advance"}));
        }
    }
    let last = &x.view["receipt"]["last"];
    assert_eq!(last["status"], "fallen");
    assert_eq!(last["hit"]["hp"], 0);
    assert!(last["hit"]["damage"].as_u64().unwrap() > 0);
    assert!(last["hit"]["contact_tick"].as_u64().unwrap() < last["ticks"].as_u64().unwrap());
    assert_eq!(x.view["goal"], 70);
}
#[test]
fn старая_кнопка_не_должна_дублировать_первую_награду() {
    let mut x = Trip::new();
    let order = json!({"kind":"fight","stage":1});
    let key = x.view["key"].clone();
    x.act(order.clone());
    for stale in [
        order,
        json!({"kind":"fight","stage":2}),
        json!({"kind":"repeat","stage":1,"count":1}),
    ] {
        let reply = x
            .session
            .request(json!({"op":"chapter","key":key,"order":stale}));
        assert_eq!(reply["ok"], false);
    }
    x.reopen();
    for _ in 0..5 {
        x.act(json!({"kind":"repeat","stage":1,"count":1}));
    }
    let first = Stage::new(1).unwrap();
    assert_eq!(
        x.view["gold"],
        (first.prize(true).0 + 5 * first.prize(false).0).to_string()
    );
    assert_eq!(x.view["goal"], 2);
}
#[test]
fn выбор_спутников_должен_сохраниться_после_одиночного_повтора() {
    let mut x = Trip::new();
    for n in (10..=160).step_by(10) {
        x.fight_to_boss(n);
        if n == 120 {
            assert_eq!(x.send(json!({"kind":"recruit","id":2}))["ok"], false);
        }
        x.win(n);
        if n % 40 == 0 {
            x.act(json!({"kind":"advance"}));
        }
        if n == 120 {
            assert_eq!(x.view["line"], json!([1]));
            x.act(json!({"kind":"recruit","id":2}));
            assert_eq!(x.send(json!({"kind":"recruit","id":3}))["ok"], false);
            x.act(json!({"kind":"choose","ids":[2,1]}));
        }
        if n == 130 {
            assert_eq!(
                x.view["receipt"]["last"]["heroes"]
                    .as_array()
                    .unwrap()
                    .len(),
                2
            )
        }
    }
    x.act(json!({"kind":"recruit","id":3}));
    x.reopen();
    x.act(json!({"kind":"repeat","stage":1,"count":1}));
    let team = &x.view["receipt"]["last"]["heroes"];
    assert_eq!(team.as_array().unwrap().len(), 1);
    assert_eq!(team[0]["hero_id"], "1");
    assert_eq!(x.view["line"], json!([2, 1, 3]));
    x.act(json!({"kind":"fight","stage":161}));
    assert_eq!(
        x.view["receipt"]["last"]["heroes"]
            .as_array()
            .unwrap()
            .len(),
        3
    );
}

#[test]
fn занятый_основатель_не_должен_войти_во_второй_бой() {
    use guild_studio::domain::campaign::Command;
    let s = initial();
    let s = s.apply(s.revision, Command::Begin).unwrap().unwrap();
    assert!(s.road_formation(Stage::new(1).unwrap()).is_err());
}
#[test]
fn доступ_к_старым_режимам_должен_сохраниться_после_главы() {
    let mut x = Trip::new();
    x.fight_to_boss(10);
    let balance = x.view["gold"].clone();
    for page in ["home", "gear", "home", "progress", "home", "map", "home"] {
        let r = x.session.request(json!({"op":page}));
        assert_eq!(r["page"], page, "{}", r["error"]);
    }
    x.open();
    assert_eq!(x.view["goal"], 10);
    assert_eq!(x.view["gold"], balance);
}
#[test]
fn запись_не_должна_принимать_пропущенный_участок() {
    let mut s = initial();
    s.trails.chapters.entered = 2;
    assert!(wire::encode(&s).is_err());
}
#[test]
fn запись_не_должна_принимать_нулевую_победу() {
    let mut s = initial();
    s.trails.chapters.wins = vec![0];
    assert!(wire::encode(&s).is_err());
}

#[test]
fn награда_за_групповой_бой_должна_попасть_в_кошелёк_один_раз() {
    use guild_studio::domain::{campaign::Command, roster::company::Change};
    let mut s = initial();
    for n in 1..=160 {
        s.earn_road(Stage::new(n).unwrap()).unwrap();
        if n % 40 == 0 {
            s.trails.chapters.advance().unwrap();
        }
    }
    for id in [2, 3] {
        let id = HeroId::new(id).unwrap();
        s = s
            .apply(s.revision, Command::Company(Change::Join(id)))
            .unwrap()
            .unwrap();
        s.trails.chapters.line.push(id);
    }
    let stage = Stage::new(161).unwrap();
    let before = s.treasury.balance().gold;
    let (first, exp) = stage.prize(true);
    let (repeat, more) = stage.prize(false);
    s.earn_road(stage).unwrap();
    s.finish_road_change().unwrap();
    assert_eq!(s.treasury.balance().gold, before + first);
    let mut s = wire::decode(&wire::encode(&s).unwrap()).unwrap();
    s.earn_road(stage).unwrap();
    s.finish_road_change().unwrap();
    assert_eq!(s.treasury.balance().gold, before + first + repeat);
    assert!(
        s.trails
            .company
            .companions
            .iter()
            .all(|hero| hero.progress.total_experience() == exp + more)
    );
}

#[test]
fn стойка_должна_изменить_показанное_и_фактическое_здоровье() {
    let mut x = Trip::new();
    let before = x.view["health"].as_u64().unwrap();
    x.act(json!({"kind":"guard","on":true}));
    assert_eq!(x.view["health"], before + 10);
    x.act(json!({"kind":"fight","stage":1}));
    assert_eq!(
        x.view["health"],
        x.view["receipt"]["last"]["heroes"][0]["max_hp"]
    );
}

#[test]
fn пятый_урок_атаки_должен_ускорить_повтор_на_пятидесятом_этапе() {
    let mut x = Trip::new();
    for (n, lessons) in [(10, 1), (20, 0), (30, 2), (40, 1)] {
        x.fight_to_boss(n);
        for _ in 0..lessons {
            x.train(n, 0);
        }
        x.act(json!({"kind":"fight","stage":n}));
    }
    x.act(json!({"kind":"advance"}));
    x.fight_to_boss(50);
    assert_eq!(x.view["attack"], 9);
    x.act(json!({"kind":"fight","stage":50}));
    assert_eq!(x.view["receipt"]["wins"], 1);
    let ticks = x.view["receipt"]["ticks"].as_u64().unwrap();
    let health = x.view["health"].clone();

    x.reopen();
    x.train(50, 0);
    assert_eq!(x.view["attack"], 10);
    assert_eq!(x.view["health"], health);
    x.act(json!({"kind":"repeat","stage":50,"count":1}));
    assert_eq!(x.view["receipt"]["wins"], 1);
    assert!(x.view["receipt"]["ticks"].as_u64().unwrap() < ticks);
}

#[test]
fn усиление_атаки_в_защитной_стойке_должно_сохранить_победу_на_этапе_110() {
    let mut x = Trip::new();
    for (n, attack, health) in [
        (10, 1, 0),
        (20, 0, 0),
        (30, 2, 0),
        (40, 1, 0),
        (50, 0, 0),
        (60, 2, 0),
        (70, 1, 2),
        (80, 0, 4),
        (90, 1, 0),
        (100, 1, 0),
    ] {
        x.fight_to_boss(n);
        for _ in 0..attack {
            x.train(n, 0);
        }
        for _ in 0..health {
            x.train(n, 1);
        }
        x.act(json!({"kind":"fight","stage":n}));
        if n == 40 || n == 80 {
            x.act(json!({"kind":"advance"}));
        }
    }
    x.fight_to_boss(110);
    x.act(json!({"kind":"guard","on":true}));
    assert_eq!(x.view["attack"], 15);
    x.act(json!({"kind":"fight","stage":110}));
    assert_eq!(x.view["receipt"]["wins"], 1);

    x.train(110, 0);
    assert_eq!(x.view["attack"], 16);
    x.act(json!({"kind":"repeat","stage":110,"count":1}));
    assert_eq!(x.view["receipt"]["wins"], 1);
}
