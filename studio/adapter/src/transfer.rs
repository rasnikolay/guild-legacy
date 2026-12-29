//! Перенос одного снимка без доступа к слотам. Как и в store, каталоги
//! локальные и не должны подменяться во время операции.
use crate::wire;
use guild_profiles::{FormatError, MAX_BYTES, Snapshot};
use guild_systems::campaign::State;
use serde::Deserialize;
use std::{
    fs::{self, File},
    io::{self, Read, Write},
    path::{Component, Path, PathBuf},
};
use tempfile::NamedTempFile;

const TOO_LARGE: &str = "Размер сохранения превышает 1 МиБ.";
const INVALID: &str = "Файл повреждён или не является сохранением.";
const OCCUPIED: &str = "Это имя уже занято. Выберите новое имя файла.";

fn access(error: io::Error) -> String {
    format!("Не удалось получить доступ к файлу ({error}).")
}

fn extension(path: &Path, expected: &str) -> bool {
    path.extension()
        .is_some_and(|ext| ext.eq_ignore_ascii_case(expected))
}

// Проверяем от корня, чтобы не проходить через ссылку даже при проверке
// следующего каталога. Сам файл проверяем отдельно для чтения и публикации.
fn checked_path(path: &Path) -> Result<PathBuf, String> {
    let name = path.file_name().ok_or("Не указано имя файла.")?;
    // file_name() отбрасывает завершающие «/» и «/.». Не превращаем адрес
    // каталога в адрес файла, когда собираем проверенный путь.
    if !path
        .as_os_str()
        .as_encoded_bytes()
        .ends_with(name.as_encoded_bytes())
    {
        return Err("Путь должен заканчиваться именем файла.".into());
    }
    let parent = path.parent().ok_or("Не указана папка файла.")?;
    let mut directory = PathBuf::new();
    for component in parent.components() {
        if component == Component::ParentDir {
            return Err("Выберите файл по прямому пути без «..».".into());
        }
        directory.push(component);
        if !matches!(component, Component::Normal(_)) {
            continue;
        }
        // На Mac системный временный каталог обычно начинается с /var/folders.
        // В дальнейших операциях используем только физическое имя системного корня.
        #[cfg(target_os = "macos")]
        if directory == Path::new("/var") || directory == Path::new("/tmp") {
            let physical = directory.canonicalize().map_err(access)?;
            if physical != Path::new("/private").join(component) {
                return Err("Не удалось проверить системную папку.".into());
            }
            directory = physical;
        }
        if !fs::symlink_metadata(&directory).map_err(access)?.is_dir() {
            return Err("Выберите папку без символических ссылок.".into());
        }
    }
    Ok(directory.join(name))
}

fn read_source(path: &Path) -> Result<Vec<u8>, String> {
    let info = fs::symlink_metadata(path).map_err(access)?;
    if !info.is_file() {
        return Err("Выберите обычный файл без символической ссылки.".into());
    }
    if info.len() > MAX_BYTES as u64 {
        return Err(TOO_LARGE.into());
    }
    let mut options = File::options();
    options.read(true);
    #[cfg(target_os = "macos")]
    {
        use std::os::unix::fs::OpenOptionsExt;
        // Флаги Darwin на случай замены файла ссылкой или FIFO.
        const O_NOFOLLOW: i32 = 0x0100;
        const O_NONBLOCK: i32 = 0x0004;
        options.custom_flags(O_NOFOLLOW | O_NONBLOCK);
    }
    let file = options.open(path).map_err(access)?;
    if !file.metadata().map_err(access)?.is_file() {
        return Err("Тип файла изменился. Выберите сохранение заново.".into());
    }
    let mut bytes = Vec::new();
    file.take(MAX_BYTES as u64 + 1)
        .read_to_end(&mut bytes)
        .map_err(access)?;
    if bytes.len() > MAX_BYTES {
        return Err(TOO_LARGE.into());
    }
    Ok(bytes)
}

// Snapshot::decode возвращает уже обновлённый снимок без исходного номера.
// Заголовок нужен для выбора читателя. Проверку всего файла выполняет сам читатель.
#[derive(Deserialize)]
struct Header {
    kind: String,
    format: u32,
}

/// Возвращает готовую к записи копию и исходный формат. До подтверждения
/// вызывающий хранит результат в памяти и не открывает файл повторно.
pub fn preview(path: &Path) -> Result<(State, u8), String> {
    if !extension(path, "glsave") && !extension(path, "glstudio") {
        return Err("Выберите сохранение .glsave или .glstudio.".into());
    }
    let source = std::path::absolute(path).map_err(access)?;
    let bytes = read_source(&checked_path(&source)?)?;
    let header: Header = serde_json::from_slice(&bytes).map_err(|_| INVALID)?;
    let (state, version) = match (header.kind.as_str(), header.format) {
        ("guild-legacy", version @ 1..=3) => {
            if !extension(path, "glsave") {
                return Err("Для этого формата нужно расширение .glsave.".into());
            }
            let snapshot = Snapshot::decode(&bytes).map_err(|error| match error {
                FormatError::Integrity => "Контрольная сумма сохранения не совпадает.",
                FormatError::TooLarge => TOO_LARGE,
                FormatError::Campaign(_) => "Данные кампании несовместимы с этой версией.",
                _ => INVALID,
            })?;
            (wire::migrate(&snapshot)?, version as u8)
        }
        ("guild-r02-lab", version @ (4 | 6 | wire::FORMAT | wire::EXTENDED_FORMAT)) => {
            if !extension(path, "glstudio") {
                return Err("Для этого формата нужно расширение .glstudio.".into());
            }
            (wire::decode(&bytes)?, version as u8)
        }
        ("guild-legacy" | "guild-r02-lab", version) => {
            return Err(format!("Версия сохранения {version} не поддерживается."));
        }
        _ => return Err(INVALID.into()),
    };
    wire::encode(&state)?;
    Ok((state, version))
}

/// Публикует только целиком записанный снимок. Существующее имя, включая
/// оборванную ссылку, нельзя занять даже при одновременном экспорте.
pub fn export_new(path: &Path, state: &State) -> Result<(), String> {
    if !path.is_absolute() || !extension(path, "glstudio") {
        return Err("Выберите полный путь к новому файлу .glstudio.".into());
    }
    let target = checked_path(path)?;
    publish_new(&target, &wire::encode(state)?)
}

fn publish_new(target: &Path, bytes: &[u8]) -> Result<(), String> {
    let directory = target.parent().ok_or("Не указана папка файла.")?;
    let mut staged = NamedTempFile::new_in(directory).map_err(access)?;
    staged.write_all(bytes).map_err(access)?;
    staged.as_file().sync_all().map_err(access)?;
    // При любой ошибке до публикации NamedTempFile удаляет временный файл.
    staged.persist_noclobber(target).map_err(|failure| {
        if failure.error.kind() == io::ErrorKind::AlreadyExists {
            OCCUPIED.into()
        } else {
            access(failure.error)
        }
    })?;
    #[cfg(unix)]
    File::open(directory)
        .and_then(|dir| dir.sync_all())
        .map_err(|error| {
            format!(
                "Файл создан. Не удалось подтвердить запись на диск ({error}). Проверьте копию."
            )
        })?;
    Ok(())
}

/// Отдельное расширение исключает запись экспериментального формата на месте
/// исходного экспорта Studio. Из старой версии принимаем только проверенную копию.
#[cfg(feature = "prototypes")]
pub fn preview_squad(path: &Path, generation: u64) -> Result<wire::squad::Campaign, String> {
    if path.is_absolute() && extension(path, "glparty") {
        return wire::squad::Campaign::decode(&read_source(&checked_path(path)?)?, generation);
    }
    let (state, _) = preview(path)?;
    let prepared = wire::squad::Campaign::migrate(&state, generation)?;
    prepared.encode()?;
    Ok(prepared)
}

#[cfg(feature = "prototypes")]
pub fn export_squad(path: &Path, data: &wire::squad::Campaign) -> Result<(), String> {
    if !path.is_absolute() || !extension(path, "glparty") {
        return Err("Выберите полный путь к новому файлу .glparty.".into());
    }
    publish_new(&checked_path(path)?, &data.encode()?)
}

#[cfg(test)]
mod tests;
