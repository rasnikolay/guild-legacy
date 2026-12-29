//! Один запрос заменяет все пять мест у героя открытой страницы.
use super::{ACTIONS, Action, Command, Plan, STALE, Session, Value, json};
use guild_systems::loadouts::Loadouts;

const IDS: [&str; 11] = [
    "",
    "power_strike",
    "sweep",
    "brace_hit",
    "cover",
    "sunder",
    "mend",
    "momentum",
    "vigor",
    "formation_guard",
    "focus",
];

fn description(id: &str) -> (&'static str, &'static str) {
    match id {
        "power_strike" => ("Когда удар готов", "В вылазке бьёт по выбранной цели."),
        "sweep" => (
            "Два врага или больше",
            "Бьёт основную и вторую цель. Ветвь «Натиск» усиливает второй удар.",
        ),
        "brace_hit" => (
            "Есть живая цель",
            "Бьёт врага и ослабляет следующий входящий удар на 2. С «Обороной» защищает дважды.",
        ),
        "cover" => (
            "Два врага или больше",
            "Бьёт основную цель и прикрывает союзника. С ветвью «Страж» прикрывает двоих.",
        ),
        "sunder" => (
            "Остался один враг",
            "Снимает до 6 единиц щита перед ударом. С ветвью «Пробойник» — до 10.",
        ),
        "mend" => (
            "Потеряно хотя бы 3 здоровья",
            "Вместо удара восстанавливает до 5 здоровья самому раненому по доле здоровья. Может лечить себя.",
        ),
        "momentum" => ("Против группы", "Обычный урон +1 до деления между целями."),
        "vigor" => ("С начала боя", "Начальное здоровье +5."),
        "formation_guard" => (
            "Одновременно атакуют хотя бы двое",
            "Каждый входящий удар после блоков слабее на 1.",
        ),
        "focus" => ("Остался один враг", "Обычный урон +2."),
        _ => unreachable!("неизвестная запись книги"),
    }
}

impl Session {
    fn battle_key(&self) -> String {
        format!(
            "{}:battle:{}:{}",
            self.prefix,
            self.selected_hero.get(),
            self.state.revision
        )
    }

    pub(in crate::session) fn add_battle_set(
        &self,
        view: &mut Value,
        sets: &Loadouts,
    ) -> Result<(), String> {
        let hero = self.selected_hero;
        let s = &self.state;
        let slots = sets.selection().slots();
        let mut skills = Vec::new();
        for (code, &id) in IDS.iter().enumerate().skip(1) {
            if !s.skills.available(hero, code as u8) {
                continue;
            }
            let title = if code == 1 {
                "Мощный удар"
            } else {
                let (_, title, action) = ACTIONS.iter().find(|row| row.0 == id).ok_or(STALE)?;
                if super::unavailable(*action).is_some() {
                    continue;
                }
                title
            };
            let (condition, effect) = description(id);
            skills.push(json!({"id":id, "title":title, "passive":code>=7,
                               "condition":condition, "effect":effect}));
        }
        let busy = s
            .locks()?
            .guard(&s.inventory, Some(hero), &[])
            .err()
            .unwrap_or("");
        view["battle_set"] = json!({
            "hero":hero.get().to_string(), "name":view["hero_name"],
            "key":self.battle_key(), "slots":slots.map(|id|IDS[usize::from(id)]),
            "skills":skills, "locked":busy,
            "reserve":sets.reserve().map_or("",|skill|IDS[skill as usize + 2]),
            "reaction":sets.reaction().is_some()
        });
        Ok(())
    }

    pub(in crate::session) fn save_battle_set(
        &mut self,
        key: &str,
        ids: [String; 5],
    ) -> Result<Value, String> {
        if self.skill_offer.is_some() || key != self.battle_key() {
            return Err(STALE.into());
        }
        let mut slots = [0; 5];
        for (slot, id) in slots.iter_mut().zip(ids) {
            let code = IDS.iter().position(|&s| s == id).ok_or(STALE)? as u8;
            if code != 0 && !self.state.skills.available(self.selected_hero, code)
                || code == 6 && !crate::company::support::ENABLED
            {
                return Err(STALE.into());
            }
            *slot = code;
        }
        let plan = Plan::new(
            &self.state,
            &self.state.skills,
            self.selected_hero,
            Action::Belt(slots),
        )?;
        if let Some(reason) = plan.reason() {
            return Err(reason.into());
        }
        self.commit(Command::Skill(Box::new(plan)))?;
        self.development("Боевой набор сохранён.")
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{library::Library, wire};
    use guild_systems::campaign::State;
    use tempfile::TempDir;

    fn setup(legacy: bool) -> (TempDir, Session) {
        let s = State::new(1.try_into().unwrap(), "test", "Гильдия", "Арина").unwrap();
        let dir = tempfile::tempdir().unwrap();
        let library = Library::open(dir.path()).unwrap();
        if legacy {
            let id = library.insert(&s).unwrap();
            library.select(&id).unwrap();
        } else {
            library.insert_next("next-1", &s).unwrap();
            library.select("next-1").unwrap();
        }
        let game = Session::open(dir.path()).unwrap();
        (dir, game)
    }

    fn read(game: &mut Session) -> Value {
        let mut reply = game.request(json!({"op":"progress"}));
        assert_eq!(reply["ok"], true, "{}", reply["error"]);
        reply["view"]["battle_set"].take()
    }

    fn write(game: &mut Session, key: &Value, slots: Value) -> Value {
        game.request(json!({"op":"battle_set", "key":key, "slots":slots}))
    }

    #[test]
    fn при_первом_открытии_должны_быть_доступны_пять_мест_и_известный_приём() {
        let (_dir, mut game) = setup(false);
        let book = read(&mut game);
        assert_eq!(book["slots"], json!(["power_strike", "", "", "", ""]));
        assert_eq!(book["name"], "Арина");
        assert_eq!(book["skills"].as_array().unwrap().len(), 1);
        assert_eq!(book["skills"][0]["id"], "power_strike");
    }

    #[test]
    fn пустые_места_должны_сохраняться_после_перезапуска() {
        let (dir, mut game) = setup(false);
        let key = read(&mut game)["key"].take();
        let empty = json!(["", "", "", "", ""]);
        let reply = write(&mut game, &key, empty.clone());
        assert_eq!(reply["ok"], true, "{}", reply["error"]);
        drop(game);
        let mut again = Session::open(dir.path()).unwrap();
        assert_eq!(read(&mut again)["slots"], empty);
    }

    #[test]
    fn старый_ключ_не_должен_затирать_новый_выбор() {
        let (_dir, mut game) = setup(false);
        let key = read(&mut game)["key"].take();
        let moved = json!(["", "", "", "", "power_strike"]);
        assert_eq!(write(&mut game, &key, moved.clone())["ok"], true);
        assert_eq!(
            write(&mut game, &key, json!(["", "", "", "", ""]))["ok"],
            false
        );
        assert_eq!(read(&mut game)["slots"], moved);
    }

    fn reject(slots: Value) {
        let (dir, mut game) = setup(false);
        let before = read(&mut game);
        let old = wire::encode(&game.state).unwrap();
        let reply = write(&mut game, &before["key"], slots);
        assert_eq!(reply["ok"], false);
        assert_eq!(old, wire::encode(&game.state).unwrap());
        assert_eq!(
            old,
            wire::encode(&Session::open(dir.path()).unwrap().state).unwrap()
        );
    }

    #[test]
    fn недоступный_приём_не_должен_попадать_в_последнее_место() {
        reject(json!(["power_strike", "", "", "", "brace_hit"]));
    }

    #[test]
    fn повтор_приёма_не_должен_менять_профиль() {
        reject(json!(["power_strike", "", "", "", "power_strike"]));
    }

    #[test]
    fn неизвестный_код_не_должен_считаться_пустым_местом() {
        reject(json!(["", "", "", "unknown", ""]));
    }

    #[test]
    fn запрос_не_должен_принимать_шестое_место() {
        reject(json!(["", "", "", "", "", "power_strike"]));
    }

    #[test]
    fn смена_порядка_должна_сохранить_первую_совместимую_копию() {
        let (dir, mut game) = setup(false);
        let slot = dir.path().join("next-1");
        let original = std::fs::read(slot.join("studio-current.bin")).unwrap();
        let backup = slot.join("studio-before-battle-sets.glstudio");
        for slots in [
            json!(["", "", "", "", "power_strike"]),
            json!(["power_strike", "", "", "", ""]),
            json!(["", "", "", "", ""]),
        ] {
            let key = read(&mut game)["key"].take();
            let result = write(&mut game, &key, slots);
            assert_eq!(result["ok"], true, "{}", result["error"]);
            assert_eq!(std::fs::read(&backup).unwrap(), original);
        }
    }

    #[test]
    fn прежний_слот_должен_сохраниться_без_перезаписи_при_переходе() {
        let (dir, mut game) = setup(true);
        let library = Library::open(dir.path()).unwrap();
        let id = library.selected().unwrap();
        assert!(id.starts_with("slot-"));
        let original = dir.path().join(&id).join("studio-current.bin");
        let bytes = std::fs::read(&original).unwrap();
        let key = read(&mut game)["key"].take();
        let result = write(&mut game, &key, json!(["", "", "", "", "power_strike"]));
        assert_eq!(std::fs::read(&original).unwrap(), bytes);
        assert_eq!(result["page"], "saves");
        assert_eq!(library.selected().unwrap(), id);
        let token = &result["view"]["preview"]["key"];
        assert_eq!(
            game.request(json!({"op":"confirm_copy","key":token}))["page"],
            "home"
        );
        assert!(library.selected().unwrap().starts_with("next-"));
        let key = read(&mut game)["key"].take();
        let moved = json!(["", "", "", "", "power_strike"]);
        let result = write(&mut game, &key, moved.clone());
        assert_eq!(result["view"]["battle_set"]["slots"], moved);
        assert_eq!(std::fs::read(&original).unwrap(), bytes);
    }
}
