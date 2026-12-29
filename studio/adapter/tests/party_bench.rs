#![cfg(feature = "prototypes")]

use guild_studio::bench::Bench;
use guild_systems::campaign::EXPERIENCE;
use serde_json::{Value, json};

struct Session {
    bench: Bench,
    ticket: String,
}

impl Session {
    fn invited() -> Self {
        let mut session = Self {
            bench: Bench::default(),
            ticket: String::new(),
        };
        session.request(json!({"op":"open", "code":"squad"}), "home");
        session.apply(json!({"invite":true}), "home");
        session
    }

    fn request(&mut self, command: Value, page: &str) -> Value {
        let reply = self.bench.request(&command);
        assert_eq!(reply["ok"], true, "{}", reply["error"]);
        assert_eq!(reply["view"]["page"], page);
        self.ticket = reply["ticket"].as_str().unwrap().to_owned();
        assert!(!self.ticket.is_empty());
        reply["view"]["body"].clone()
    }

    fn command(&self, action: Value) -> Value {
        json!({"op":"apply", "ticket":self.ticket, "action":action})
    }

    fn apply(&mut self, action: Value, page: &str) -> Value {
        self.request(self.command(action), page)
    }

    fn reject(&mut self, command: Value) {
        let reply = self.bench.request(&command);
        assert_eq!(reply["ok"], false);
        assert!(reply["error"].as_str().is_some_and(|s| !s.is_empty()));
    }

    fn back(&mut self) -> Value {
        self.apply(json!({"back":true}), "home")
    }

    fn reopen(&mut self) -> Value {
        self.apply(json!({"reopen":true}), "home")
    }

    fn positions(&mut self, founder: Option<usize>, companion: usize) -> Value {
        let lineup = self.apply(json!({"open":"lineup"}), "lineup");
        let mut slots = json!([null, null, null, null, null]);
        if let Some(i) = founder {
            slots[i] = by_role(&lineup["available"], "Основатель")["key"].clone();
        }
        slots[companion] = by_role(&lineup["available"], "Спутник")["key"].clone();
        json!({"positions":slots})
    }

    fn pair(&mut self) -> Value {
        let positions = self.positions(Some(4), 1);
        self.apply(positions, "home")
    }

    fn preview_blade(&mut self) -> Value {
        let gear = self.apply(json!({"open":"exchange"}), "exchange");
        let blade = gear["rows"]
            .as_array()
            .unwrap()
            .iter()
            .find(|row| row["equipped"] == false && row["slot"] == "Клинок")
            .unwrap();
        let preview = self.apply(json!({"exchange":{"item":blade["key"]}}), "exchange");
        json!({"exchange":{"confirm":preview["preview"]["token"].as_str().unwrap()}})
    }

    fn start(&mut self) -> Value {
        let frame = self.apply(json!({"open":"battle"}), "battle");
        assert_eq!(frame["status"], "live");
        assert_eq!(frame["turn"], 0);
        frame
    }

    fn turn(&mut self) -> Value {
        self.apply(json!({"turn":true}), "battle")
    }

    // Возвращаем именно запрос последнего обмена, чтобы проверить повтор доставки.
    fn finish(&mut self, expected: &str) -> Value {
        for _ in 0..16 {
            let command = self.command(json!({"turn":true}));
            let frame = self.request(command.clone(), "battle");
            if frame["status"] != "live" {
                assert_eq!(frame["status"], expected);
                return command;
            }
        }
        panic!("Встреча не завершилась за отведённые обмены");
    }
}

fn by_role<'a>(rows: &'a Value, role: &str) -> &'a Value {
    rows.as_array()
        .unwrap()
        .iter()
        .find(|row| row["role"] == role)
        .unwrap()
}

fn number(value: &Value) -> u64 {
    value.as_str().unwrap().parse().unwrap()
}

fn xp(home: &Value) -> [u64; 2] {
    ["a", "b"].map(|role| number(&by_role(&home["roster"], role)["xp"]))
}

#[test]
fn строй_не_должен_принимать_старые_ключи_с_новым_билетом_после_загрузки() {
    let mut s = Session::invited();
    let old = s.positions(Some(4), 1);
    let before = s.back();
    let loaded = s.reopen();
    assert_eq!(loaded["revision"], before["revision"]);
    let fresh = s.positions(Some(4), 1);
    s.reject(s.command(old));
    let home = s.apply(fresh, "home");
    assert_eq!(number(&home["revision"]), number(&before["revision"]) + 1);
}

#[test]
fn передача_не_должна_принимать_старое_подтверждение_после_загрузки() {
    let mut s = Session::invited();
    let old = s.preview_blade();
    let before = s.back();
    s.reopen();
    let fresh = s.preview_blade();
    s.reject(s.command(old));
    s.apply(fresh, "exchange");
    let home = s.back();
    assert_eq!(number(&home["revision"]), number(&before["revision"]) + 1);
    assert_ne!(
        by_role(&home["roster"], "a")["gear"],
        by_role(&before["roster"], "a")["gear"]
    );
}

#[test]
fn перестановка_должна_менять_первую_цель_сохраняя_обоих_участников() {
    let mut s = Session::invited();
    for (a, b, front, rear) in [(0, 4, "a", "b"), (4, 1, "b", "a")] {
        let target = usize::min(a, b);
        let positions = s.positions(Some(a), b);
        s.apply(positions, "home");
        let home = s.reopen();
        assert_eq!(by_role(&home["roster"], front)["slot"], target);
        assert_eq!(by_role(&home["roster"], rear)["slot"], 4);
        let frame = s.start();
        let heroes = frame["heroes"].as_array().unwrap();
        assert_eq!(heroes.len(), 2);
        assert_eq!(heroes[0]["role"], front);
        assert_eq!(heroes[0]["slot"], target);
        assert_eq!(heroes[1]["role"], rear);
        assert_eq!(heroes[1]["slot"], 4);
        assert_eq!(frame["target"], target);
        let next = s.turn();
        assert_eq!(next["previous"], target);
        assert!(by_role(&next["heroes"], front)["hit"].as_u64().unwrap() > 0);
        assert_eq!(by_role(&next["heroes"], rear)["hit"], 0);
        s.finish("won");
        s.back();
    }
}

#[test]
fn победа_должна_прибавить_опыт_к_личному_счёту_каждого_участника() {
    let mut s = Session::invited();
    let before = xp(&s.pair());
    s.start();
    s.finish("won");
    let home = s.back();
    assert_eq!(xp(&home), before.map(|n| n + EXPERIENCE));
    assert_eq!(xp(&s.reopen()), xp(&home));
}

#[test]
fn победа_одного_не_должна_давать_опыт_оставшемуся_дома() {
    let mut s = Session::invited();
    let confirm = s.preview_blade();
    s.apply(confirm, "exchange");
    let [a, b] = xp(&s.back());
    let frame = s.start();
    assert_eq!(frame["heroes"].as_array().unwrap().len(), 1);
    assert_eq!(frame["heroes"][0]["role"], "a");
    s.finish("won");
    assert_eq!(xp(&s.back()), [a + EXPERIENCE, b]);
}

#[test]
fn поражение_спутника_должно_закрыть_попытку_без_начислений() {
    let mut s = Session::invited();
    let positions = s.positions(None, 4);
    let before = s.apply(positions, "home");
    let frame = s.start();
    assert_eq!(frame["heroes"].as_array().unwrap().len(), 1);
    assert_eq!(frame["heroes"][0]["role"], "b");
    assert_eq!(frame["target"], 4);
    s.finish("lost");
    let home = s.back();
    assert_eq!(home["locked"], false);
    assert_eq!(xp(&home), xp(&before));
    assert_eq!(number(&home["revision"]), number(&before["revision"]) + 2);
}

#[test]
fn повтор_последнего_обмена_не_должен_начислять_опыт_снова() {
    let mut s = Session::invited();
    let before = s.pair();
    s.start();
    let last = s.finish("won");
    s.reject(last);
    s.reject(s.command(json!({"turn":true})));
    s.back();
    let saved = s.reopen();
    assert_eq!(xp(&saved), xp(&before).map(|n| n + EXPERIENCE));
    assert_eq!(number(&saved["revision"]), number(&before["revision"]) + 2);
    assert_eq!(saved["locked"], false);
}

#[test]
fn выход_между_обменами_должен_оставить_попытку_без_результата() {
    let mut s = Session::invited();
    let before = s.pair();
    let first = s.start();
    let next = s.turn();
    assert_eq!(next["turn"], 1);
    assert_eq!(next["status"], "live");
    let paused = s.back();
    assert_eq!(paused["locked"], true);
    assert_eq!(paused["roster"], before["roster"]);
    assert_eq!(number(&paused["revision"]), number(&before["revision"]) + 1);
    assert_eq!(s.start(), first);
    assert_eq!(s.back()["revision"], paused["revision"]);
}

#[test]
fn загрузка_должна_сохранить_назначение_до_единственного_итога() {
    let mut s = Session::invited();
    let before = s.pair();
    let first = s.start();
    s.turn();
    let old = s.command(json!({"turn":true}));
    let paused = s.back();
    let loaded = s.reopen();
    assert_eq!(loaded["locked"], true);
    assert_eq!(loaded["revision"], paused["revision"]);
    assert_eq!(loaded["roster"], before["roster"]);
    s.reject(s.command(json!({"open":"lineup"})));
    assert_eq!(s.start(), first);
    s.reject(old);
    s.finish("won");
    let home = s.back();
    assert_eq!(home["locked"], false);
    assert_eq!(number(&home["revision"]), number(&loaded["revision"]) + 1);
    assert_eq!(xp(&home), xp(&before).map(|n| n + EXPERIENCE));
}
