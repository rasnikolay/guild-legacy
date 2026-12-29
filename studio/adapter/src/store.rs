//! Один слот Studio в отдельном доверенном локальном каталоге. Путь задаёт вызывающий.
//! Блокировка кооперативная. Подмена компонентов пути во время операции и сетевые
//! файловые системы не поддерживаются. Остатки временных файлов не открываем.
//!
//! Атомарна замена каждого файла, а не пары. Сначала публикуем проверенную базу
//! как резерв. При остановке между заменами обе копии могут содержать эту базу.
//! После ошибки подтверждения или потери ответа нужно перечитать текущую копию
//! перед повтором команды. Резерв никогда не становится текущим автоматически.
use crate::wire::{decode, encode, outfits::implicit};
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
const BEFORE_ATLAS: &str = "studio-before-atlas.glstudio";
const BEFORE_TEMPO: &str = "studio-before-tempo.glstudio";
const BEFORE_LOADOUTS: &str = "studio-before-loadouts.glstudio";
const BEFORE_BATTLE_SETS: &str = "studio-before-battle-sets.glstudio";
const BEFORE_CATALOGUE: &str = "studio-before-catalogue.glstudio";
const BEFORE_EQUIPMENT: &str = "studio-before-equipment.glstudio";
const BEFORE_GRANTS: &str = "studio-before-grants.glstudio";
const BEFORE_CHAPTER_BATTLES: &str = "studio-before-chapter-battles.glstudio";
const BEFORE_COLLECTIONS: &str = "studio-before-collections.glstudio";
const BEFORE_WORKS: &str = "studio-before-works.glstudio";
const LOCK: &str = "studio-write.lock";

pub(crate) type Version = [u8; 32];

pub(crate) fn version_of(bytes: &[u8]) -> Version {
    use sha2::{Digest, Sha256};
    Sha256::digest(bytes).into()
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
    }

    pub(crate) fn commit_with_hold(
        &self,
        expected: &State,
        next: &State,
        held: bool,
        resumed: Option<u64>,
        legacy: bool,
        source: Option<Version>,
    ) -> Result<Version, String> {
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
        // Перед первой заменой оставляем прежние байты именно этого слота.
        if let Some(version @ (4 | 6)) = crate::wire::version(&bytes) {
            let name = if version == 4 {
                BEFORE_GRANTS
            } else {
                BEFORE_CATALOGUE
            };
            self.preserve(name, &current, &bytes, |_, previous| {
                crate::wire::version(previous) == Some(version)
            })?;
        }
        // Сохраняем отдельные рубежи переноса.
        // Обычный резерв продолжает двигаться вслед за текущей ревизией.
        if crate::wire::version(&bytes) != Some(crate::wire::EXTENDED_FORMAT)
            && crate::wire::version(&encoded) == Some(crate::wire::EXTENDED_FORMAT)
        {
            // Совместимость определяют исходные байты, повторное кодирование
            // старого снимка может выбрать уже другой формат.
            self.preserve(BEFORE_EQUIPMENT, &current, &bytes, |_, previous| {
                matches!(
                    crate::wire::version(previous),
                    Some(4 | 6 | crate::wire::FORMAT)
                )
            })?;
        }
        if current.circle.is_empty() && !next.circle.is_empty() {
            self.preserve("studio-before-circle.glstudio", &current, &bytes, |s, _| {
                s.circle.is_empty()
            })?;
        }
        if !crate::wire::extended_skills(&current) && crate::wire::extended_skills(next) {
            self.preserve(BEFORE_BATTLE_SETS, &current, &bytes, |s, _| {
                !crate::wire::extended_skills(s)
            })?;
        }
        if current.trails.lands == Default::default() && next.trails.lands != Default::default() {
            self.preserve("studio-before-lands.glstudio", &current, &bytes, |s, _| {
                s.trails.lands == Default::default()
            })?;
        }
        if current.trails.lands.works == [None; 2] && next.trails.lands.works != [None; 2] {
            self.preserve(BEFORE_WORKS, &current, &bytes, |_, previous| {
                previous == bytes
            })?;
        }
        if current.trails.lands.completed == [0; 4] && next.trails.lands.completed != [0; 4] {
            // После прерванной сдачи могла пройти ещё одна победа в главе.
            self.preserve(
                "studio-before-orders.glstudio",
                &current,
                &bytes,
                |_, previous| previous == bytes,
            )?;
        } else if current.trails.lands.order_commands.is_none()
            && next.trails.lands.order_commands.is_some()
        {
            // При прямом v1 → v3 уже сохранена точная копия до первой сдачи.
            // При v2 → v3 сохраняем отдельно последнюю одиночную ревизию.
            self.preserve(
                "studio-before-batch.glstudio",
                &current,
                &bytes,
                |_, previous| previous == bytes,
            )?;
        }
        if current.trails.chapters == Default::default()
            && next.trails.chapters != Default::default()
        {
            self.preserve(
                "studio-before-chapters.glstudio",
                &current,
                &bytes,
                |s, _| s.trails.chapters == Default::default(),
            )?;
        }
        if implicit(&current) && current.trails == Default::default() {
            self.preserve(BEFORE_ATLAS, &current, &bytes, |s, _| {
                implicit(s) && s.trails == Default::default()
            })?;
        }
        let legacy = |s: &State| {
            implicit(s) && s.trails.defaults == Default::default() && s.trails.playback.is_none()
        };
        if legacy(&current)
            && (next.trails.defaults != Default::default() || next.trails.playback.is_some())
        {
            self.preserve(BEFORE_TEMPO, &current, &bytes, |s, _| legacy(s))?;
        }
        if implicit(&current) && !implicit(next) {
            self.preserve(BEFORE_LOADOUTS, &current, &bytes, |s, _| implicit(s))?;
        }
        // Главы могли начаться задолго до первого зачёта. После прерванной
        // записи годится только точная копия последней совместимой ревизии.
        if current.skills.chapter_battles.is_empty() && !next.skills.chapter_battles.is_empty() {
            self.preserve(BEFORE_CHAPTER_BATTLES, &current, &bytes, |_, previous| {
                previous == bytes
            })?;
        }
        // Первый номер остаётся и после разбора последнего экземпляра.
        if current.inventory.first_part().is_none() && next.inventory.first_part().is_some() {
            self.preserve(BEFORE_COLLECTIONS, &current, &bytes, |_, previous| {
                previous == bytes
            })?;
        }
        self.publish(previous, BACKUP)?;
        self.publish(pending, CURRENT)?;
        Ok(version_of(&encoded))
    }

    fn preserve(
        &self,
        name: &str,
        current: &State,
        bytes: &[u8],
        compatible: impl FnOnce(&State, &[u8]) -> bool,
    ) -> Result<(), String> {
        match self.load(name)? {
            Some((old, previous))
                if old.campaign == current.campaign
                    && old.story == current.story
                    && compatible(&old, &previous) => {}
            Some(_) => return Err("Место для копии до обновления занято.".into()),
            None => {
                self.stage(bytes)?
                    .persist_noclobber(self.root.join(name))
                    .map_err(|e| io_error(e.error))?;
            }
        }
        Ok(())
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
