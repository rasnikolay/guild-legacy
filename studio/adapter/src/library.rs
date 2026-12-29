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
        File::open(path)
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
        check_dir(&self.root)?;
        if id == DEMO {
            return Store::open(&self.root);
        }
        slot_number(id).ok_or(INVALID)?;
        let path = self.root.join(id);
        // Store::open сам создаёт папки. Нельзя создать слот запросом на чтение.
        check_copy(&path)?;
        Store::open(&path)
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
                    self.sync_root()?;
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
        self.sync_root()
    }

    pub fn select(&self, id: &str) -> Result<(), String> {
        let store = self.slot(id)?;
        let _lock = self.lock()?;
        store.read()?.ok_or("Нет записи кампании.")?;
        // Старый клиент не должен выбрать или перечислить независимое продолжение.
        let path = if id.starts_with("next-") || regular_file(&self.root.join(NEXT_SELECTED))? {
            self.root.join(NEXT_SELECTED)
        } else {
            self.root.join(SELECTED)
        };
        regular_file(&path)?;
        let mut temp = NamedTempFile::new_in(&self.root).map_err(access)?;
        temp.write_all(id.as_bytes()).map_err(access)?;
        temp.as_file().sync_all().map_err(access)?;
        temp.persist(path).map_err(|error| access(error.error))?;
        #[cfg(test)]
        if self
            .fail_selection_sync
            .swap(false, std::sync::atomic::Ordering::Relaxed)
        {
            return Err(INVALID.into());
        }
        self.sync_root()
    }

    fn lock(&self) -> Result<File, String> {
        let path = self.root.join(LOCK);
        regular_file(&path)?;
        let file = File::options()
            .read(true)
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

    fn sync_root(&self) -> Result<(), String> {
        #[cfg(unix)]
        File::open(&self.root)
            .and_then(|dir| dir.sync_all())
            .map_err(|_| "Запись не подтверждена. Перечитайте список и выбор кампании.")?;
        Ok(())
    }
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
