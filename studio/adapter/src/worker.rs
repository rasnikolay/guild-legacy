//! Во время работы с диском владение сеансом целиком передаётся потоку.
//! Кадры движка в это время не могут обратиться к бою или повторить запись.
use crate::session::Session;
use serde_json::{Value, json};
use std::path::Path;
use std::sync::mpsc::{self, Receiver, SyncSender, TryRecvError};
use std::thread::{self, JoinHandle};

type Reply = (Option<Box<Session>>, String);
type Job = (Option<Box<Session>>, Value, SyncSender<Reply>);

pub struct Worker {
    session: Option<Box<Session>>,
    queue: Option<SyncSender<Job>>,
    pending: Option<Receiver<Reply>>,
    thread: Option<JoinHandle<()>>,
}

impl Default for Worker {
    fn default() -> Self {
        let (sender, jobs) = mpsc::sync_channel::<Job>(1);
        let thread = thread::Builder::new()
            .name("guild-studio".into())
            .spawn(move || {
                for (mut session, job, reply) in jobs {
                    let value = match session.as_mut() {
                        Some(s) => s.request(job),
                        None => match init(&job) {
                            Ok(mut active) => {
                                let first = active.request(json!({"op":"home"}));
                                session = Some(Box::new(active));
                                first
                            }
                            Err(message) => json!({"page":"blocked","ok":false,"error":message}),
                        },
                    };
                    let _ = reply.send((session, value.to_string()));
                }
            })
            .ok();
        Self {
            session: None,
            queue: Some(sender),
            pending: None,
            thread,
        }
    }
}

fn init(job: &Value) -> Result<Session, String> {
    let root = job["root"]
        .as_str()
        .map(Path::new)
        .ok_or("Нет папки студии.")?;
    if job["op"] != "init" || !root.is_absolute() || !root.ends_with("r02-studio-v4") {
        return Err("Для студии нужна отдельная папка.".into());
    }
    Session::open(root)
}

pub(crate) const SCOPE_MAX_BYTES: usize = 2 * guild_profiles::MAX_BYTES;

impl Worker {
    pub fn submit(&mut self, data: &str) -> bool {
        // Номера всего склада в JSON могут занять больше 16 КиБ.
        if self.pending.is_some() || data.len() > SCOPE_MAX_BYTES {
            return false;
        }
        let Some(queue) = self.queue.as_ref() else {
            return false;
        };
        let Ok(call) = serde_json::from_str::<Value>(data) else {
            return false;
        };
        if data.len() > 16384
            && call["op"] != "salvage_preview"
            && !(call["op"] == "surplus_preview"
                && call["scope_key"].is_string()
                && call["ids"].is_array())
        {
            return false;
        }
        let (reply, pending) = mpsc::sync_channel(1);
        if let Err(failure) = queue.try_send((self.session.take(), call, reply)) {
            self.session = match failure {
                mpsc::TrySendError::Disconnected((s, ..)) | mpsc::TrySendError::Full((s, ..)) => s,
            };
            return false;
        }
        self.pending = Some(pending);
        true
    }

    pub fn poll(&mut self) -> Option<String> {
        let result=match self.pending.as_ref()?.try_recv(){
            Ok((session,output))=>{ self.session=session;output }
            Err(TryRecvError::Empty)=>return None,
            Err(TryRecvError::Disconnected)=>json!({
                "page":"blocked","ok":false,"error":"Нет ответа от хранилища. Откройте студию заново."
            }).to_string(),
        };
        self.pending = None;
        Some(result)
    }

    pub fn current(&mut self) -> Option<&mut Session> {
        self.session.as_deref_mut()
    }
}

impl Drop for Worker {
    fn drop(&mut self) {
        // Завершаем принятую запись до выгрузки GDExtension.
        self.queue.take();
        if let Some(thread) = self.thread.take() {
            let _ = thread.join();
        }
    }
}

#[cfg(test)]
mod limits {
    use super::*;

    fn scope(count: u64) -> String {
        let ids = (0..count)
            .map(|i| ((1u64 << 63) + i).to_string())
            .collect::<Vec<_>>();
        json!({"op":"surplus_preview","scope_key":"1:2:scope","keep":1,"ids":ids}).to_string()
    }

    #[test]
    fn фильтр_должен_пройти_целиком_по_обе_стороны_старой_границы() {
        for (n, bytes) in [(741, 16367), (742, 16389)] {
            let data = scope(n);
            assert_eq!(data.len(), bytes);
            let mut worker = Worker::default();
            let (send, receive) = mpsc::sync_channel(1);
            worker.queue = Some(send);
            assert!(worker.submit(&data));
            let (_, call, _) = receive.try_recv().unwrap();
            assert_eq!(call["ids"].as_array().unwrap().len(), n as usize);
            assert_eq!(call, serde_json::from_str::<Value>(&data).unwrap());
        }
    }

    #[test]
    fn фильтр_должен_соблюдать_общий_предел_байтов() {
        let mut data = scope(742);
        data.push_str(&" ".repeat(SCOPE_MAX_BYTES - data.len()));
        let mut worker = Worker::default();
        assert!(!worker.submit(&format!("{data} ")));
        assert!(worker.submit(&data));
    }

    #[test]
    fn неполный_выбор_не_должен_повышать_предел_запроса() {
        for request in [
            json!({"op":"surplus_preview","ids":[],"keep":1}),
            json!({"op":"surplus_preview","scope_key":"ключ","keep":1}),
            json!({"op":"home","ids":[],"scope_key":"ключ"}),
        ] {
            let mut data = request.to_string();
            data.push_str(&" ".repeat(16384 - data.len()));
            let mut worker = Worker::default();
            assert!(!worker.submit(&format!("{data} ")));
            assert!(worker.submit(&data));
        }
    }

    #[test]
    fn ручной_выбор_должен_сохранить_прежний_допуск() {
        let call: Value = serde_json::from_str(&scope(750)).unwrap();
        let data = json!({"op":"salvage_preview","ids":call["ids"]}).to_string();
        assert_eq!(data.len(), 16532);
        assert!(Worker::default().submit(&data));
    }
}
