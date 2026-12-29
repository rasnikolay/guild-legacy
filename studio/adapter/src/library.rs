//! Локальный каталог студии. Родитель корня доверенный, как у Store.
//! Блокировки кооперативные, подмена пути во время операции не поддерживается.
//! Вставка и выбор независимы. После неподтверждённой записи перечитать каталог
//! и выбор до повтора операции.
use crate::store::Store;
use guild_systems::campaign::State;
use std::{
    fs::{self, File, TryLockError},
    io::{self, Read, Write},
    path::{Component, Path, PathBuf},
};
use tempfile::NamedTempFile;

pub(crate) mod dates;

const DEMO: &str = "demo";
const SELECTED: &str = "studio-selected";
const NEXT_SELECTED: &str = "studio-selected-next";
const LOCK: &str = "studio-selection.lock";
const INVALID: &str = "Некорректный выбор кампании.";
const MAX_ID: u64 = 25; // slot- и до 20 цифр u64

pub struct Library {
    root: PathBuf,
    #[cfg(test)]
    pub(crate) fail_selection_sync: std::sync::atomic::AtomicBool,
}

impl Library {
    pub fn open(root: &Path) -> Result<Self, String> {
        if !root.is_absolute() || root.components().any(|c| c == Component::ParentDir) {
            return Err("Нужен абсолютный путь к папке студии.".into());
        }
        // Убираем завершающий разделитель до проверки ссылки на сам корень.
        let root: PathBuf = root.components().collect();
        fs::create_dir_all(&root).map_err(access)?;
        check_dir(&root)?;
        Ok(Self {
            root,
            #[cfg(test)]
            fail_selection_sync: std::sync::atomic::AtomicBool::new(false),
        })
    }

    /// Отсутствие настройки означает первый запуск. Ошибку чтения решает сеанс.
    pub fn selected(&self) -> Result<String, String> {
        check_dir(&self.root)?;
        let mut path = self.root.join(NEXT_SELECTED);
        if !regular_file(&path)? {
            path = self.root.join(SELECTED);
        }
        if !regular_file(&path)? {
            return Ok(DEMO.into());
        }
        let mut id = String::new();
        read_options()
            .open(path)
            .map_err(access)?
            .take(MAX_ID + 1)
            .read_to_string(&mut id)
            .map_err(access)?;
        self.slot(&id)?;
        Ok(id)
    }

    /// Демо всегда доступно для инициализации владельцем сеанса. Для остальных
    /// показываем и повреждённые записи, и единственные резервы, без декодирования.
    pub fn list(&self) -> Result<Vec<String>, String> {
        check_dir(&self.root)?;
        let mut numbers = Vec::new();
        for entry in fs::read_dir(&self.root).map_err(access)? {
            let entry = entry.map_err(access)?;
            if let Some(number) = entry.file_name().to_str().and_then(slot_number)
                && check_copy(&entry.path()).is_ok()
            {
                numbers.push((
                    entry.file_name().to_string_lossy().starts_with("next-"),
                    number,
                ));
            }
        }
        numbers.sort_unstable();
        let mut ids = vec![DEMO.to_owned()];
        ids.extend(
            numbers
                .into_iter()
                .map(|(new, n)| if new { format!("next-{n}") } else { slot_id(n) }),
        );
        Ok(ids)
    }

    pub fn slot(&self, id: &str) -> Result<Store, String> {
        Store::open(&self.slot_dir(id)?)
    }

    fn slot_dir(&self, id: &str) -> Result<PathBuf, String> {
        check_dir(&self.root)?;
        if id == DEMO {
            return Ok(self.root.clone());
        }
        slot_number(id).ok_or(INVALID)?;
        let path = self.root.join(id);
        // Store::open сам создаёт папки. Нельзя создать слот запросом на чтение.
        check_copy(&path)?;
        Ok(path)
    }

    /// Только create_dir определяет, кому досталось место, в том числе при
    /// одновременных вставках. Не занимаем повторно даже незавершённые папки.
    pub fn insert(&self, state: &State) -> Result<String, String> {
        check_dir(&self.root)?;
        for number in 1..=u64::MAX {
            let id = slot_id(number);
            let path = self.root.join(&id);
            match fs::create_dir(&path) {
                Ok(()) => {
                    Store::open(&path)?.initialize(state)?;
                    sync_dir(&self.root)?;
                    return Ok(id);
                }
                Err(error) if error.kind() == io::ErrorKind::AlreadyExists => continue,
                Err(error) => return Err(access(error)),
            }
        }
        Err("Нет свободного места для новой кампании.".into())
    }

    pub(crate) fn destination(&self) -> Result<String, String> {
        check_dir(&self.root)?;
        for n in 1..=u64::MAX {
            let id = format!("next-{n}");
            match fs::symlink_metadata(self.root.join(&id)) {
                Err(e) if e.kind() == io::ErrorKind::NotFound => return Ok(id),
                Err(e) => return Err(access(e)),
                Ok(_) => {}
            }
        }
        Err("Нет места для продолжения.".into())
    }

    pub(crate) fn insert_next(&self, id: &str, state: &State) -> Result<(), String> {
        check_dir(&self.root)?;
        if !id.starts_with("next-") || slot_number(id).is_none() {
            return Err(INVALID.into());
        }
        let path = self.root.join(id);
        fs::create_dir(&path).map_err(access)?;
        Store::open(&path)?.initialize(state)?;
        sync_dir(&self.root)
    }

    pub(crate) fn export(&self, path: &Path, state: &State) -> Result<(), String> {
        let directory = path
            .parent()
            .ok_or(INVALID)?
            .canonicalize()
            .map_err(access)?;
        let root = self.root.canonicalize().map_err(access)?;
        if directory.starts_with(root) {
            return Err("Сохраните файл вне папки кампаний Studio.".into());
        }
        crate::transfer::export_new(path, state)
    }

    pub fn select(&self, id: &str) -> Result<(), String> {
        let store = self.slot(id)?;
        let (state, version) = store.read_versioned()?.ok_or("Нет записи кампании.")?;
        self.select_checked(id, &state, version)
    }

    // Восстановление боя уже прошло. Под блокировками в порядке каталог → слот
    // сверяем именно исходные байты, затем публикуем указатель без окна записи.
    pub(crate) fn select_checked(
        &self,
        id: &str,
        state: &State,
        version: crate::store::Version,
    ) -> Result<(), String> {
        let _lock = self.lock()?;
        self.slot(id)?
            .with_source(state, version, || self.publish_selection(id))
    }

    fn publish_selection(&self, id: &str) -> Result<(), String> {
        // Старый клиент не должен выбрать или перечислить независимое продолжение.
        let path = if id.starts_with("next-") || regular_file(&self.root.join(NEXT_SELECTED))? {
            self.root.join(NEXT_SELECTED)
        } else {
            self.root.join(SELECTED)
        };
        publish(&self.root, &path, id.as_bytes())?;
        #[cfg(test)]
        if self
            .fail_selection_sync
            .swap(false, std::sync::atomic::Ordering::Relaxed)
        {
            return Err(INVALID.into());
        }
        sync_dir(&self.root)
    }

    fn lock(&self) -> Result<File, String> {
        lock_file(&self.root.join(LOCK))
    }
}

fn read_options() -> fs::OpenOptions {
    let mut options = File::options();
    options.read(true);
    #[cfg(target_os = "macos")]
    {
        use std::os::unix::fs::OpenOptionsExt;
        // Те же флаги Darwin, что при импорте. Дополнительная защита
        // от подмены проверенного файла ссылкой или каналом.
        const O_NOFOLLOW: i32 = 0x0100;
        const O_NONBLOCK: i32 = 0x0004;
        options.custom_flags(O_NOFOLLOW | O_NONBLOCK);
    }
    options
}

fn lock_file(path: &Path) -> Result<File, String> {
    regular_file(path)?;
    let file = read_options()
        .write(true)
        .create(true)
        .truncate(false)
        .open(path)
        .map_err(access)?;
    file.try_lock().map_err(|error| match error {
        TryLockError::WouldBlock => "Выбор кампании занят.".to_owned(),
        TryLockError::Error(error) => access(error),
    })?;
    Ok(file)
}

fn publish(dir: &Path, path: &Path, bytes: &[u8]) -> Result<(), String> {
    regular_file(path)?;
    let mut temp = NamedTempFile::new_in(dir).map_err(access)?;
    temp.write_all(bytes).map_err(access)?;
    temp.as_file().sync_all().map_err(access)?;
    temp.persist(path).map_err(|error| access(error.error))?;
    Ok(())
}

fn sync_dir(dir: &Path) -> Result<(), String> {
    #[cfg(not(unix))]
    let _ = dir;
    #[cfg(unix)]
    read_options()
        .open(dir)
        .and_then(|dir| dir.sync_all())
        .map_err(|_| "Запись не подтверждена. Перечитайте список и выбор кампании.")?;
    Ok(())
}

fn slot_id(number: u64) -> String {
    format!("slot-{number}")
}

fn slot_number(id: &str) -> Option<u64> {
    let digits = id
        .strip_prefix("slot-")
        .or_else(|| id.strip_prefix("next-"))?;
    let number = digits.parse::<u64>().ok()?;
    (number != 0 && digits == number.to_string()).then_some(number)
}

fn check_dir(path: &Path) -> Result<(), String> {
    let meta = fs::symlink_metadata(path).map_err(access)?;
    if !meta.is_dir() || is_link(&meta) {
        return Err("Ожидалась папка без ссылки.".into());
    }
    Ok(())
}

fn is_link(meta: &fs::Metadata) -> bool {
    #[cfg(windows)]
    {
        use std::os::windows::fs::MetadataExt;
        // FILE_ATTRIBUTE_REPARSE_POINT учитывает также соединения каталогов.
        if meta.file_attributes() & 0x400 != 0 {
            return true;
        }
    }
    meta.is_symlink()
}

fn regular_file(path: &Path) -> Result<bool, String> {
    match fs::symlink_metadata(path) {
        Ok(meta) if meta.is_file() && !is_link(&meta) => Ok(true),
        Ok(_) => Err("Ожидался обычный файл без ссылки.".into()),
        Err(error) if error.kind() == io::ErrorKind::NotFound => Ok(false),
        Err(error) => Err(access(error)),
    }
}

fn check_copy(path: &Path) -> Result<(), String> {
    check_dir(path)?;
    // Имена Store v4. Между create_dir и публикацией снимка папка ещё пуста.
    // Проверяем лишь наличие записи. Безопасное открытие и проверка — в Store.
    if ["studio-current.bin", "studio-backup.bin"]
        .iter()
        .any(|name| fs::symlink_metadata(path.join(name)).is_ok())
    {
        Ok(())
    } else {
        Err("Копия кампании недоступна.".into())
    }
}

fn access(error: io::Error) -> String {
    format!("Ошибка доступа к каталогу кампаний ({error})")
}

#[cfg(test)]
mod tests;
