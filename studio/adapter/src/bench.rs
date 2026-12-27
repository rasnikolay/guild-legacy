//! Временный стенд для проверки сценариев, которые ещё не входят в R02.
//! У каждой сцены своё состояние в памяти. Сохранения игрока не открываются.
mod estate;
mod groups;
mod hours;
mod party;
mod policy;
mod route;
mod series;
mod signals;
mod squad;
mod stock;

use serde_json::{Value, json};
use std::sync::atomic::{AtomicU64, Ordering};

static NEXT_SCREEN: AtomicU64 = AtomicU64::new(1);

trait Controller {
    fn present(&mut self, prefix: &str) -> Result<Value, String>;
    fn input(&mut self, prefix: &str, action: &Value) -> Result<(), String>;
}

macro_rules! controller {
    ($module:ident) => {
        impl Controller for $module::Demo {
            fn present(&mut self, prefix: &str) -> Result<Value, String> {
                self.view(prefix)
            }
            fn input(&mut self, prefix: &str, action: &Value) -> Result<(), String> {
                self.apply(prefix, action)
            }
        }
    };
}

controller!(estate);
controller!(groups);
controller!(hours);
controller!(party);
controller!(policy);
controller!(route);
controller!(series);
controller!(signals);
controller!(squad);
controller!(stock);

#[derive(Default)]
pub struct Bench {
    scene: Option<Box<dyn Controller>>,
    ticket: String,
}

impl Bench {
    fn new_screen(&mut self, code: &str) -> Result<(), String> {
        self.scene = Some(match code {
            "party" => Box::new(party::Demo::new()?),
            "route" => Box::new(route::Demo::new()?),
            "signals" => Box::new(signals::Demo::new()?),
            "squad" => Box::new(squad::Demo::new()?),
            "groups" => Box::new(groups::Demo::new()?),
            "hours" => Box::new(hours::Demo::new()?),
            "policy" => Box::new(policy::Demo::new()?),
            "series" => Box::new(series::Demo::new()?),
            "estate" => Box::new(estate::Demo::new()?),
            "stock" => Box::new(stock::Demo::new()?),
            _ => return Err("Неизвестный сценарий.".into()),
        });
        Ok(())
    }

    fn perform(&mut self, request: &Value) -> Result<Value, String> {
        let op = request["op"].as_str().ok_or("Нет команды.")?;
        match op {
            "open" => self.new_screen(request["code"].as_str().unwrap_or_default())?,
            "apply" if !self.ticket.is_empty() && request["ticket"] == self.ticket => {
                let controller = self.scene.as_mut().ok_or("Сначала откройте экран.")?;
                let action = &request["action"];
                if !action.is_object() {
                    return Err("Не указано действие.".into());
                }
                controller.input(&self.ticket, action)?;
            }
            "close" => {
                *self = Self::default();
                return Ok(json!({"ok":true}));
            }
            "refresh" if !self.ticket.is_empty() && request["ticket"] == self.ticket => {}
            "apply" | "refresh" => return Err("Экран изменился. Выберите действие заново.".into()),
            _ => return Err("Неизвестная команда.".into()),
        }
        // После принятой команды следующий просмотр всегда получает другой номер.
        self.ticket.clear();
        let id = NEXT_SCREEN
            .try_update(Ordering::Relaxed, Ordering::Relaxed, |n| n.checked_add(1))
            .map_err(|_| "Откройте стенд заново.")?;
        let key = format!("p{id}");
        let screen = self.scene.as_mut().ok_or("Экран закрыт.")?.present(&key)?;
        if !screen.is_object() {
            return Err("Неверные данные экрана.".into());
        }
        if !screen["_done"].as_bool().unwrap_or(false) {
            self.ticket = key;
        }
        Ok(json!({"ok":true, "ticket":self.ticket, "view":screen}))
    }

    pub fn request(&mut self, command: &Value) -> Value {
        self.perform(command)
            .unwrap_or_else(|error| json!({"ok":false,"error":error}))
    }
}

#[cfg(feature = "engine")]
mod node {
    use super::*;
    use godot::prelude::*;

    #[derive(GodotClass)]
    #[class(init,base=RefCounted)]
    struct GuildWorkshop {
        base: Base<RefCounted>,
        state: Bench,
    }

    #[godot_api]
    impl GuildWorkshop {
        #[func]
        fn dispatch(&mut self, data: GString) -> GString {
            let response = match serde_json::from_str::<Value>(&data.to_string()) {
                Ok(command) => self.state.request(&command),
                Err(_) => json!({"ok": false,"error":"Неверный формат команды."}),
            };
            GString::from(&response.to_string())
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn каждый_сценарий_должен_вернуть_словарь_для_показа() {
        let mut bench = Bench::default();
        for code in [
            "party", "route", "signals", "groups", "hours", "stock", "policy", "series", "estate",
            "squad",
        ] {
            let answer = bench.request(&json!({"op":"open","code":code}));
            assert_eq!(answer["ok"], true, "{code} {:?}", answer["error"]);
            assert!(answer["view"].is_object());
            assert!(answer["ticket"].as_str().is_some_and(|s| !s.is_empty()));
        }
    }

    #[test]
    fn повторный_ответ_не_должен_запустить_ещё_одно_действие() {
        let mut bench = Bench::default();
        let page = bench.request(&json!({"op":"open", "code":"signals"}));
        let next = json!({"op":"apply","ticket":page["ticket"],"action":{"key":"next"}});
        assert_eq!(bench.request(&next)["ok"], true);
        assert_eq!(bench.request(&next)["ok"], false);
    }

    #[test]
    fn команда_другого_окна_не_должна_подходить_даже_на_одинаковых_данных() {
        let open = json!({"op":"open","code":"signals"});
        let page = Bench::default().request(&open);
        let mut other = Bench::default();
        other.request(&open);
        let command = json!({"op":"apply","ticket":page["ticket"],"action":{"key":"next"}});
        assert_eq!(other.request(&command)["ok"], false);
    }

    #[test]
    fn закрытие_должно_отозвать_выданный_ключ() {
        let mut bench = Bench::default();
        let page = bench.request(&json!({"op":"open","code":"signals"}));
        bench.request(&json!({"op":"close"}));
        let command = json!({"op":"apply","ticket":page["ticket"],"action":{"key":"next"}});
        assert_eq!(bench.request(&command)["ok"], false);
    }
}
