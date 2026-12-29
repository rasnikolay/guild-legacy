//! Школа задаёт только порядок ссылок. Цены, ключи и выбор героя
//! остаются в actions, в том числе у ещё не оплаченных школ.
use super::{Value, json};

pub(super) fn view(actions: &[Value]) -> Vec<Value> {
    let groups: [(&str, &str, &[&str]); 5] = [
        (
            "basic",
            "training",
            &["sweep", "brace_hit", "momentum", "vigor"],
        ),
        ("watch", "watch", &["cover", "formation_guard", "warden"]),
        ("breach", "breach", &["sunder", "focus", "breaker"]),
        ("infirmary", "infirmary", &["mend", "medic"]),
        ("guild_drill", "guild_drill", &["assault", "defense"]),
    ];
    let shown = |id: &str| actions.iter().find(|row| row["id"] == id);
    groups
        .into_iter()
        .filter_map(|(id, study, items)| {
            if study == "infirmary" && !crate::company::support::ENABLED {
                return None;
            }
            let opening = shown(study)?;
            let title = if id == "basic" {
                "Первые умения"
            } else {
                opening["title"].as_str()?
            };
            let items: Vec<_> = items
                .iter()
                .copied()
                .filter(|item| shown(item).is_some())
                .collect();
            (!items.is_empty()).then(|| json!({"id":id,"title":title,"study":study,"items":items}))
        })
        .collect()
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{library::Library, session::Session};
    use guild_systems::{
        campaign::{Command, State},
        ids::HeroId,
        roster::company::Change,
    };
    use tempfile::TempDir;

    fn start() -> State {
        State::new(1.try_into().unwrap(), "test", "Гильдия", "Основатель").unwrap()
    }

    fn open(s: &State) -> (TempDir, Session) {
        let dir = tempfile::tempdir().unwrap();
        let library = Library::open(dir.path()).unwrap();
        library.insert_next("next-1", s).unwrap();
        library.select("next-1").unwrap();
        let game = Session::open(dir.path()).unwrap();
        (dir, game)
    }

    fn progress(game: &mut Session, command: Value) -> Value {
        let mut reply = game.request(command);
        assert_eq!(reply["ok"], true, "{}", reply["error"]);
        assert_eq!(reply["page"], "progress");
        reply["view"].take()
    }

    fn action<'a>(v: &'a Value, id: &str) -> &'a Value {
        v["skills"]["actions"]
            .as_array()
            .unwrap()
            .iter()
            .find(|row| row["id"] == id)
            .unwrap()
    }

    #[test]
    fn школы_должны_ссылаться_на_показанные_действия_в_порядке_выбора() {
        let (_dir, mut game) = open(&start());
        let v = progress(&mut game, json!({"op":"progress"}));
        let schools = v["skills"]["schools"].as_array().unwrap();
        assert_eq!(
            schools
                .iter()
                .map(|row| row["id"].as_str().unwrap())
                .collect::<Vec<_>>(),
            ["basic", "watch", "breach", "infirmary", "guild_drill"]
        );
        let mut ids = std::collections::BTreeSet::new();
        for school in schools {
            let study = school["study"].as_str().unwrap();
            assert_eq!(action(&v, study)["category"], "guild");
            assert!(ids.insert(study));
            for item in school["items"].as_array().unwrap() {
                let id = item.as_str().unwrap();
                assert!(ids.insert(id));
                assert_ne!(action(&v, id)["category"], "guild");
            }
        }
        assert_eq!(
            schools[0],
            json!({"id":"basic","title":"Первые умения","study":"training",
            "items":["sweep","brace_hit","momentum","vigor"]})
        );
    }

    #[test]
    fn до_первой_победы_школа_должна_указывать_условие_без_ключа_оплаты() {
        let (_dir, mut game) = open(&start());
        let v = progress(&mut game, json!({"op":"progress"}));
        assert_eq!(action(&v, "training")["key"], "");
        assert_eq!(
            action(&v, "watch")["reason"],
            crate::progress::TRAINING_REQUIRED
        );
        assert_eq!(
            action(&v, "watch")["source"],
            crate::progress::TRAINING_REQUIRED
        );
    }

    #[test]
    fn школа_не_должна_раскрывать_отсутствующее_действие_или_название() {
        let actions = [
            json!({"id":"training"}),
            json!({"id":"vigor"}),
            json!({"id":"cover"}),
        ];
        assert_eq!(
            view(&actions),
            vec![json!({"id":"basic","title":"Первые умения",
            "study":"training","items":["vigor"]})]
        );
    }

    fn first_return() -> State {
        let mut s = start();
        s = s.apply(s.revision, Command::Begin).unwrap().unwrap();
        for _ in 0..3 {
            s = s
                .apply(
                    s.revision,
                    Command::Finish {
                        point: s.active.unwrap(),
                        won: true,
                        steps: 30,
                    },
                )
                .unwrap()
                .unwrap();
        }
        s
    }

    #[test]
    fn подтверждение_должно_повторить_название_эффект_и_цену_открытия() {
        let s = first_return();
        let (_dir, mut game) = open(&s);
        let v = progress(&mut game, json!({"op":"progress"}));
        let row = action(&v, "training");
        assert_eq!(row["title"], "Открыть первые умения");
        assert!(row["condition"].as_str().unwrap().contains("один раз"));
        assert!(!row["effect"].as_str().unwrap().contains("заточ"));
        let preview = progress(&mut game, json!({"op":"skill_preview","key":row["key"]}));
        for field in ["title", "effect", "gold", "metal"] {
            assert_eq!(preview["skill_offer"][field], row[field]);
        }
        assert_eq!(game.state, s);
    }

    #[test]
    fn кузница_должна_показывать_то_же_открытие_при_проверке_цены() {
        let s = first_return();
        let (_dir, mut game) = open(&s);
        let v = progress(&mut game, json!({"op":"progress"}));
        let row = action(&v, "training");
        let item = s.last.unwrap().reward.unwrap().id;
        let forge = game.workshop(item, None).unwrap();
        let choice = &forge["view"]["sharpen"]["training"];
        assert_eq!(choice["title"], row["title"]);
        assert_eq!(choice["effect"], row["effect"]);
        assert!(
            choice["summary"]
                .as_str()
                .unwrap()
                .starts_with("Открыть первые умения")
        );
        let preview = game.request(json!({"op":"skill_preview","key":choice["key"]}));
        assert_eq!(preview["view"]["skill_offer"]["title"], choice["title"]);
        assert_eq!(game.state, s);
    }

    #[test]
    fn открытие_должно_дать_обоим_героям_свободный_выбор_без_повторной_оплаты() {
        let s = first_return();
        let s = s
            .apply(
                s.revision,
                Command::Company(Change::Join(HeroId::new(2).unwrap())),
            )
            .unwrap()
            .unwrap();
        let (_dir, mut game) = open(&s);
        let v = progress(&mut game, json!({"op":"progress"}));
        let preview = progress(
            &mut game,
            json!({"op":"skill_preview","key":action(&v,"training")["key"]}),
        );
        let confirm = json!({"op":"confirm","key":preview["skill_offer"]["key"]});
        let founder = progress(&mut game, confirm.clone());
        assert_eq!(game.request(confirm)["ok"], false);
        let other = progress(
            &mut game,
            json!({"op":"select_hero","id":"2","page":"progress"}),
        );
        for (id, view) in [("1", founder), ("2", other)] {
            assert_eq!(view["hero_id"], id);
            assert_eq!(action(&view, "training")["selected"], true);
            assert_eq!(action(&view, "training")["key"], "");
            assert_eq!(action(&view, "sweep")["available"], true);
            assert_eq!(action(&view, "sweep")["gold"], 0);
            assert_eq!(action(&view, "sweep")["metal"], 0);
        }
    }
}
