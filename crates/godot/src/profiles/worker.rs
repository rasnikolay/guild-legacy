use super::session::{Command, Session, View};
use std::{
    sync::mpsc::{self, Receiver, Sender, TryRecvError},
    thread::{self, JoinHandle},
};

type Reply = Result<View, &'static str>;
type Job = (Command, Sender<Reply>);

pub(super) struct Worker {
    jobs: Option<Sender<Job>>,
    thread: Option<JoinHandle<()>>,
    pending: Option<Receiver<Reply>>,
}

impl Default for Worker {
    fn default() -> Self {
        let (jobs, queue) = mpsc::channel::<Job>();
        let thread = thread::Builder::new()
            .name("guild-profiles".into())
            .spawn(move || {
                let Ok(runtime) = tokio::runtime::Builder::new_current_thread().build() else {
                    return;
                };
                let mut session = Session::default();
                for (command, reply) in queue {
                    let result = runtime.block_on(session.execute(command));
                    let _ = reply.send(result);
                }
            });
        Self {
            jobs: Some(jobs),
            thread: thread.ok(),
            pending: None,
        }
    }
}

impl Worker {
    pub fn submit(&mut self, command: Command) -> bool {
        if self.pending.is_some() {
            return false;
        }
        // A private reply channel belongs to exactly one command. No session switch
        // can be submitted until that reply has been consumed by the main thread.
        let (reply, result) = mpsc::channel();
        self.pending = Some(result);
        if let Some(jobs) = &self.jobs {
            let _ = jobs.send((command, reply));
        }
        true
    }

    pub fn poll(&mut self) -> Option<Reply> {
        let result = match self.pending.as_ref()?.try_recv() {
            Ok(result) => result,
            Err(TryRecvError::Empty) => return None,
            Err(TryRecvError::Disconnected) => Err(
                "Нет ответа от хранилища. Перезапустите игру и проверьте сохранения перед повтором.",
            ),
        };
        self.pending = None;
        Some(result)
    }
}

impl Drop for Worker {
    fn drop(&mut self) {
        // Finish accepted work before the extension can be unloaded.
        self.jobs.take();
        if let Some(thread) = self.thread.take() {
            let _ = thread.join();
        }
    }
}
