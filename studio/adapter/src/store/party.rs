//! Один слот v5 в доверенной локальной папке. Замок общий со Store, имена
//! снимков отдельные. После ошибки запись требует успешного чтения основной копии.
use super::{Store, io_error};
use crate::wire::squad::Campaign;
use guild_profiles::MAX_BYTES;
use serde::Deserialize;
use std::{
    fs::File,
    io::Read,
    path::Path,
    sync::atomic::{AtomicBool, Ordering},
};

const CURRENT: &str = "team-current.bin";
const BACKUP: &str = "team-backup.bin";

pub struct TeamStore {
    store: Store,
    needs_read: AtomicBool,
}

impl TeamStore {
    pub fn open(root: &Path) -> Result<Self, String> {
        Ok(Self {
            store: Store::open(root)?,
            needs_read: AtomicBool::new(false),
        })
    }

    pub fn read(&self, generation: u64) -> Result<Option<Campaign>, String> {
        self.locked(|| {
            let current = self.load(CURRENT, generation)?;
            if current.is_none() && self.store.exists(BACKUP)? {
                return Err("Остался только резерв отряда.".into());
            }
            self.needs_read.store(false, Ordering::Relaxed);
            Ok(current.map(|(campaign, _)| campaign))
        })
    }

    /// Проверка резерва доступна даже при повреждении основной записи.
    pub fn backup(&self, generation: u64) -> Result<Option<Campaign>, String> {
        self.locked(|| Ok(self.load(BACKUP, generation)?.map(|(campaign, _)| campaign)))
    }

    pub fn initialize(&self, first: &Campaign) -> Result<(), String> {
        self.write(|| {
            if self.store.exists(CURRENT)? || self.store.exists(BACKUP)? {
                return Err("В этой папке уже есть копия отряда или резерв.".into());
            }
            self.store
                .publish(self.store.stage(&first.encode()?)?, CURRENT)
        })
    }

    pub fn commit(&self, base: &Campaign, next: &Campaign) -> Result<(), String> {
        self.write(|| {
            let saved = base.party.snapshot();
            let generation = saved.version.generation;
            let (current, bytes) = self
                .load(CURRENT, generation)?
                .ok_or("Нет текущей копии отряда.")?;
            // Билет боя и поколение живут только в сеансе. Сравниваем все поля
            // на диске, включая журнал без фильтрации по текущему справочнику.
            let canonical = current.encode()?;
            if base.encode()? != canonical {
                return Err("Копия отряда изменилась. Откройте её заново.".into());
            }
            let proposed = next.party.snapshot();
            if saved.version.revision.checked_add(1) != Some(proposed.version.revision) {
                return Err("Нужна следующая ревизия отряда без переполнения.".into());
            }
            if let Some(point) = saved.continuation {
                if saved.formation != proposed.formation {
                    return Err("Сначала завершите начатую вылазку, затем измените строй.".into());
                }
                // Даже если хозяин сеанса передал итог боя другого режима,
                // одиночную точку закрывает только итог её собственной встречи.
                if proposed.continuation.is_none()
                    && next.last().is_none_or(|outcome| {
                        outcome.attempt != point.attempt
                            || outcome.encounter != point.encounter
                            || outcome.steps <= point.completed_steps
                    })
                {
                    return Err("Для завершения вылазки требуется итог текущей встречи.".into());
                }
            }
            let encoded = next.encode()?;
            let scenario = story(&canonical)?;
            if proposed.campaign != saved.campaign || story(&encoded)? != scenario {
                return Err("Другая кампания или сценарий.".into());
            }
            if let Some((backup, original)) = self.load(BACKUP, generation)? {
                let old = backup.party.snapshot();
                let previous = old.campaign == saved.campaign
                    && old.version.revision.checked_add(1) == Some(saved.version.revision)
                    && story(&original)? == scenario;
                // После прерывания между заменами обе копии могут быть одной базой.
                if !previous && backup.encode()? != canonical {
                    return Err("Резерв отряда не соответствует текущей копии.".into());
                }
            }

            // Сохраняем исходные байты, даже если на диске отличалось оформление.
            let pending = self.store.stage(&encoded)?;
            let previous = self.store.stage(&bytes)?;
            self.store.publish(previous, BACKUP)?;
            self.store.publish(pending, CURRENT)
        })
    }

    fn locked<T>(&self, operation: impl FnOnce() -> Result<T, String>) -> Result<T, String> {
        let on_error = |_: &String| self.needs_read.store(true, Ordering::Relaxed);
        let _lock = self.store.lock().inspect_err(on_error)?;
        operation().inspect_err(on_error)
    }

    fn write(&self, operation: impl FnOnce() -> Result<(), String>) -> Result<(), String> {
        self.locked(|| {
            if self.needs_read.load(Ordering::Relaxed) {
                return Err("Перед записью заново прочитайте копию отряда.".into());
            }
            operation()
        })
    }

    fn load(&self, name: &str, generation: u64) -> Result<Option<(Campaign, Vec<u8>)>, String> {
        if !self.store.exists(name)? {
            return Ok(None);
        }
        let mut bytes = Vec::new();
        File::open(self.store.root.join(name))
            .map_err(io_error)?
            .take(MAX_BYTES as u64 + 1)
            .read_to_end(&mut bytes)
            .map_err(io_error)?;
        Ok(Some((Campaign::decode(&bytes, generation)?, bytes)))
    }
}

// В открытом API Campaign доступен только идентификатор прохождения.
// Из уже проверенного формата v5 берём также неизменяемый ключ сценария.
fn story(bytes: &[u8]) -> Result<String, String> {
    #[derive(Deserialize)]
    struct Envelope {
        body: Body,
    }
    #[derive(Deserialize)]
    struct Body {
        story: String,
    }

    serde_json::from_slice::<Envelope>(bytes)
        .map(|envelope| envelope.body.story)
        .map_err(|_| "Не удалось проверить сценарий отряда.".into())
}

#[cfg(test)]
mod tests;
