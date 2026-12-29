//! Единственная граница Godot. Во фоновый поток попадают только данные Rust.
use crate::worker::Worker;
use godot::prelude::*;
use serde_json::json;

#[derive(GodotClass)]
#[class(init,base=RefCounted)]
struct GuildStudio {
    base: Base<RefCounted>,
    worker: Worker,
}

#[godot_api]
impl GuildStudio {
    #[func]
    fn submit(&mut self, job: GString) -> bool {
        self.worker.submit(&job.to_string())
    }
    #[func]
    fn poll(&mut self) -> GString {
        match self.worker.poll() {
            Some(data) => GString::from(data.as_str()),
            None => GString::new(),
        }
    }
    #[func]
    fn pulse(&mut self, speed: i64) -> GString {
        let view = match (self.worker.current(), u8::try_from(speed)) {
            (Some(s), Ok(v)) => s.pulse(v).unwrap_or_else(|e| json!({"error":e})),
            _ => json!({"error":"Нет доступного боя."}),
        };
        GString::from(view.to_string().as_str())
    }
    #[func]
    fn select(&mut self, target: i64) -> bool {
        let Ok(id) = u32::try_from(target) else {
            return false;
        };
        self.worker.current().is_some_and(|s| s.select(id))
    }
    #[func]
    fn strike(&mut self) -> bool {
        self.worker.current().is_some_and(|s| s.strike())
    }
    #[func]
    fn set_auto(&mut self, enabled: bool) -> bool {
        self.worker.current().is_some_and(|s| s.set_auto(enabled))
    }
}
