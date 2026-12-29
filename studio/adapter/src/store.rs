//! Один слот Studio в отдельном доверенном локальном каталоге. Путь задаёт вызывающий.
//! Блокировка кооперативная. Подмена компонентов пути во время операции и сетевые
//! файловые системы не поддерживаются. Остатки временных файлов не открываем.
//!
//! Атомарна замена каждого файла, а не пары. Сначала публикуем проверенную базу
//! как резерв. При остановке между заменами обе копии могут содержать эту базу.
//! После ошибки подтверждения или потери ответа нужно перечитать текущую копию
//! перед повтором команды. Резерв никогда не становится текущим автоматически.
#[cfg(test)]
use crate::wire::policy::*;
use crate::wire::{decode, encode, policy::plan_write};
use guild_profiles::MAX_BYTES;
use guild_systems::campaign::State;
use std::{
    fs::{self, File, TryLockError},
    io::{self, Read, Write},
    path::{Path, PathBuf},
};
use tempfile::{Builder, NamedTempFile};

#[cfg(feature = "prototypes")]
pub mod party;

const CURRENT: &str = "studio-current.bin";
const BACKUP: &str = "studio-backup.bin";
const LOCK: &str = "studio-write.lock";

pub(crate) type Version = [u8; 32];

pub(crate) fn version_of(bytes: &[u8]) -> Version {
    use sha2::{Digest, Sha256};
    Sha256::digest(bytes).into()
}

#[derive(Debug)]
pub(crate) enum WriteError {
    ReserveConflict,
    Other(String),
}
impl From<String> for WriteError {
    fn from(s: String) -> Self {
        Self::Other(s)
    }
}
impl From<&str> for WriteError {
    fn from(s: &str) -> Self {
        Self::Other(s.into())
    }
}
impl WriteError {
    pub fn message(self) -> String {
        match self {
            Self::ReserveConflict => "Место для копии до обновления занято.".into(),
            Self::Other(text) => text,
        }
    }
}

#[cfg(test)]
thread_local! { static STOP_AFTER:std::cell::Cell<Option<&'static str>>=const{std::cell::Cell::new(None)}; }

#[cfg(test)]
fn stop_after(name: &str) -> Result<(), String> {
    if STOP_AFTER.get() == Some(name) {
        STOP_AFTER.set(None);
        return Err("Проверка прерывания записи.".into());
    }
    Ok(())
}

pub struct Store {
    root: PathBuf,
}

mod growth;
pub(crate) use growth::*;
impl Store {
    pub fn open(root: &Path) -> Result<Self, String> {
        if !root.is_absolute() {
            return Err("Нужен абсолютный путь к испытательной папке".into());
        }
        fs::create_dir_all(root).map_err(io_error)?;
        check_root(root)?;
        Ok(Self { root: root.into() })
    }

    pub fn read(&self) -> Result<Option<State>, String> {
        Ok(self.read_current()?.map(|(state, _)| state))
    }

    /// Метка именно тех байтов, из которых собрана строка каталога.
    /// Не храним в памяти имущество всех просмотренных кампаний.
    pub(crate) fn read_versioned(&self) -> Result<Option<(State, [u8; 32])>, String> {
        Ok(self
            .read_current()?
            .map(|(state, bytes)| (state, version_of(&bytes))))
    }

    fn read_current(&self) -> Result<Option<(State, Vec<u8>)>, String> {
        let _lock = self.lock()?;
        self.current_locked()
    }

    fn current_locked(&self) -> Result<Option<(State, Vec<u8>)>, String> {
        match self.load(CURRENT)? {
            Some(data) => Ok(Some(data)),
            None if self.exists(BACKUP)? => Err("Остался только резерв испытательной копии".into()),
            None => Ok(None),
        }
    }

    pub(crate) fn with_source<T>(
        &self,
        expected: &State,
        version: [u8; 32],
        create: impl FnOnce() -> Result<T, String>,
    ) -> Result<T, String> {
        let _lock = self.lock()?;
        if !self
            .load(CURRENT)?
            .is_some_and(|(state, bytes)| state == *expected && version_of(&bytes) == version)
        {
            return Err("Исходная кампания изменилась. Откройте её заново.".into());
        }
        create()
    }

    pub(crate) fn backup_pair(&self) -> Result<(Option<Version>, Option<State>), String> {
        let _lock = self.lock()?;
        // Недоступное основное сохранение всё ещё позволяет проверить резерв.
        let current = self
            .current_locked()
            .ok()
            .flatten()
            .map(|(_, b)| version_of(&b));
        Ok((current, self.load(BACKUP)?.map(|(state, _)| state)))
    }

    pub fn backup(&self) -> Result<Option<State>, String> {
        let _lock = self.lock()?;
        Ok(self.load(BACKUP)?.map(|(state, _)| state))
    }

    pub fn initialize(&self, state: &State) -> Result<(), String> {
        let _lock = self.lock()?;
        if self.exists(CURRENT)? || self.exists(BACKUP)? {
            return Err("В этой папке уже есть испытательная копия или резерв".into());
        }
        self.publish(self.stage(&encode(state)?)?, CURRENT)
    }

    /// Допустимость команды проверяет State::apply. Здесь сравниваем весь
    /// снимок, включая имущество, и не отпускаем блокировку до конца записи.
    pub fn commit(&self, expected: &State, next: &State) -> Result<(), String> {
        self.commit_with_hold(expected, next, false, None, false, None)
            .map(|_| ())
            .map_err(WriteError::message)
    }

    pub(crate) fn commit_with_hold(
        &self,
        expected: &State,
        next: &State,
        held: bool,
        resumed: Option<u64>,
        legacy: bool,
        source: Option<Version>,
    ) -> Result<Version, WriteError> {
        let _lock = self.lock()?;
        let (current, bytes) = self
            .load(CURRENT)?
            .ok_or("Нет текущей испытательной копии")?;
        if &current != expected || source.is_some_and(|v| v != version_of(&bytes)) {
            return Err("Копия изменилась. Перечитайте её перед повтором".into());
        }
        if next.campaign != current.campaign || next.story != current.story {
            return Err("Другая кампания или сценарий".into());
        }
        if current.revision.checked_add(1) != Some(next.revision) {
            return Err("Нужна следующая ревизия без переполнения".into());
        }
        // Не затираем повреждённый или чужой резерв даже при исправной основе.
        if let Some((old, _)) = self.load(BACKUP)?
            && old != current
            && (old.campaign != current.campaign
                || old.story != current.story
                || old.revision.checked_add(1) != Some(current.revision))
        {
            return Err("Резерв не соответствует текущей копии".into());
        }
        let encoded = encode_for_slot(&current, &bytes, next, held, resumed, legacy)?;
        let pending = self.stage(&encoded)?;
        let previous = self.stage(&bytes)?;
        let source = crate::wire::version(&bytes).ok_or("Неизвестный формат записи.")?;
        let mut pending_names = Vec::new();
        // Сначала проверяем ВСЕ назначения. При занятом пути не публикуем
        // даже первый резерв. Между публикациями по-прежнему возможен обрыв.
        for point in plan_write(source, &current, next) {
            match self.load(point.name)? {
                Some((old, previous))
                    if old.campaign == current.campaign
                        && old.story == current.story
                        && point.accepts(&old, &previous, &bytes) => {}
                Some(_) => return Err(WriteError::ReserveConflict),
                None => pending_names.push(point.name),
            }
        }
        for name in pending_names {
            self.stage(&bytes)?
                .persist_noclobber(self.root.join(name))
                .map_err(|e| io_error(e.error))?;
            #[cfg(test)]
            stop_after(name)?;
        }
        self.publish(previous, BACKUP)?;
        self.publish(pending, CURRENT)?;
        Ok(version_of(&encoded))
    }

    fn lock(&self) -> Result<File, String> {
        check_root(&self.root)?;
        self.exists(LOCK)?;
        let file = File::options()
            .read(true)
            .write(true)
            .create(true)
            .truncate(false)
            .open(self.root.join(LOCK))
            .map_err(io_error)?;
        file.try_lock().map_err(|error| match error {
            TryLockError::WouldBlock => "Испытательная копия занята".into(),
            TryLockError::Error(error) => io_error(error),
        })?;
        Ok(file)
    }

    // Не следуем по ссылкам, в том числе битым. Только NotFound означает пустое место.
    fn exists(&self, name: &str) -> Result<bool, String> {
        let limit = if name == LOCK { 0 } else { MAX_BYTES as u64 };
        match fs::symlink_metadata(self.root.join(name)) {
            Ok(meta) if !meta.is_file() => Err(format!("{name} не является обычным файлом")),
            Ok(meta) if meta.len() > limit => Err(format!("Недопустимый размер {name}")),
            Ok(_) => Ok(true),
            Err(error) if error.kind() == io::ErrorKind::NotFound => Ok(false),
            Err(error) => Err(io_error(error)),
        }
    }

    fn load(&self, name: &str) -> Result<Option<(State, Vec<u8>)>, String> {
        if !self.exists(name)? {
            return Ok(None);
        }
        let mut bytes = Vec::new();
        File::open(self.root.join(name))
            .map_err(io_error)?
            .take(MAX_BYTES as u64 + 1)
            .read_to_end(&mut bytes)
            .map_err(io_error)?;
        Ok(Some((decode(&bytes)?, bytes)))
    }

    fn stage(&self, bytes: &[u8]) -> Result<NamedTempFile, String> {
        let mut file = Builder::new()
            .prefix("studio-temp-")
            .suffix(".bin")
            .tempfile_in(&self.root)
            .map_err(io_error)?;
        file.write_all(bytes).map_err(io_error)?;
        file.as_file().sync_all().map_err(io_error)?;
        Ok(file)
    }

    fn publish(&self, file: NamedTempFile, name: &str) -> Result<(), String> {
        file.persist(self.root.join(name))
            .map_err(|e| io_error(e.error))?;
        #[cfg(test)]
        stop_after(name)?;
        // На Windows std не даёт переносимого способа синхронизировать каталог.
        // Там не гарантируем сохранность переименования при потере питания.
        #[cfg(unix)]
        File::open(&self.root)
            .and_then(|dir| dir.sync_all())
            .map_err(|error| {
                format!("Запись {name} не подтверждена. Перечитайте копию перед повтором ({error})")
            })?;
        Ok(())
    }
}

fn check_root(root: &Path) -> Result<(), String> {
    if !fs::symlink_metadata(root).map_err(io_error)?.is_dir() {
        return Err("Ожидалась отдельная папка без ссылки".into());
    }
    Ok(())
}

fn io_error(error: io::Error) -> String {
    format!("Ошибка доступа к испытательной копии ({error})")
}

#[cfg(test)]
mod tests;
