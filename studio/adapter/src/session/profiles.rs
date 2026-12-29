//! Выбор локальной копии отделён от её записи. Предпросмотр запоминает
//! проверенные данные, а не адрес файла, который мог измениться на диске.
use super::{
    DEMO, GENERATION, Legacy, Ordering, Page, Path, Request, STALE, Session, State, Store, Value,
    json, wire,
};
use crate::{
    library::{
        Library,
        dates::{Dates, Event},
    },
    transfer,
};
use std::num::NonZeroU128;
use std::sync::atomic::AtomicU64;
use std::time::{SystemTime, UNIX_EPOCH};

const DEMO_ID: &str = "demo";
const NEED_CHOICE: &str =
    "Не удалось открыть выбранную кампанию. Выберите другую или проверьте резерв.";
const CHANGED: &str = "Запись изменилась. Откройте список заново.";
const NO_BACKUP: &str = "Для этой кампании пока нет резерва.";

pub(super) const NEEDS_COPY: &str = "Для продолжения нужна отдельная копия.";

// До версии каталога 7 прежняя студия знает все ключи. Строка плана
// может ссылаться на второй путь ещё до отправки второй группы.
fn needs_current(s: &State) -> Result<bool, String> {
    let t = &s.trails;
    let c = &t.company;
    Ok(s.inventory.extended()
        || wire::extended_skills(s)
        || !s.circle.is_empty()
        || t.lands != Default::default()
        || t.chapters != Default::default()
        || t.history.started.is_some_and(|k| k.version > 6)
        || t.history.wins.keys().any(|k| k.version > 6)
        || t.loss.is_some_and(|k| k.version > 6)
        || c.targets.values().any(|target| target.key.version > 6)
        || c.others.values().any(|ctx| ctx.key.version > 6)
        || c.previous.iter().any(|row| row.key.version > 6)
        || c.preset.as_ref().is_some_and(|p| {
            guild_systems::drops::atlas_data::latest(p.route, p.difficulty)
                .is_some_and(|k| k.version > 6)
        })
        || wire::tracking(s)?.is_some_and(|plan| plan.groups.iter().any(|g| g.key().version > 6)))
}

struct Continuation {
    destination: String,
    version: [u8; 32],
}

struct Entry {
    id: String,
    version: Option<[u8; 32]>,
}

pub(super) struct Profiles {
    library: Library,
    selected: String,
    pub(super) version: Option<crate::store::Version>,
    entries: Vec<Entry>,
    rows: Vec<Value>,
    preview: Option<(String, State)>,
    continuation: Option<Continuation>,
    pub(super) unavailable: bool,
}

impl Profiles {
    pub(super) fn legacy_selected(&self) -> bool {
        !self.unavailable && (self.selected == DEMO_ID || self.selected.starts_with("slot-"))
    }

    pub(super) fn open(root: &Path) -> Result<(Self, Store, State), String> {
        let library = Library::open(root)?;
        let requested = library.selected();
        let selected = requested.as_deref().unwrap_or(DEMO_ID).to_owned();
        let store = library.slot(&selected)?;
        let mut loaded = store.read_versioned();
        if requested.is_ok() && selected == DEMO_ID && matches!(loaded, Ok(None)) {
            let initial = demo()?;
            // Два одновременных запуска могут оба увидеть пустой каталог.
            loaded = match store.initialize(&initial) {
                Ok(()) => {
                    library.record_date(DEMO_ID, initial.campaign, Event::Created);
                    store.read_versioned()
                }
                Err(_) => store.read_versioned(),
            };
        }
        let (state, version) = match (requested, loaded) {
            (Ok(_), Ok(Some((s, v)))) => (s, Some(v)),
            // Временный объект не записывается и никогда не открывается в игре.
            // Единственный доступный экран до успешного выбора — каталог.
            _ => (demo()?, None),
        };
        Ok((
            Self {
                library,
                selected,
                entries: Vec::new(),
                rows: Vec::new(),
                preview: None,
                continuation: None,
                unavailable: version.is_none(),
                version,
            },
            store,
            state,
        ))
    }

    pub(super) fn clear(&mut self) {
        self.entries.clear();
        self.rows.clear();
        self.preview = None;
        self.continuation = None;
    }

    pub(super) fn played(&self, state: &State) {
        self.library
            .record_date(&self.selected, state.campaign, Event::Played);
    }

    pub(super) fn check_compatibility(&self, before: &State, next: &State) -> Result<(), String> {
        // Ранее импорт мог выбрать обычный слот по одним версиям путей.
        // В нём уже есть история, которую фильтр совместимости удалил бы.
        if self.legacy_selected() && crate::book::requires_separate_copy(before) {
            return Err(NEEDS_COPY.into());
        }
        if self.selected.starts_with("next-") || !needs_current(next)? {
            return Ok(());
        }
        if before.active.is_some() || !before.trails.company.bonuses.is_empty() {
            return Err(
                "Дождитесь возвращения отрядов, чтобы продолжить в отдельной копии.".into(),
            );
        }
        Err(NEEDS_COPY.into())
    }
}

fn demo() -> Result<State, String> {
    let source = Legacy::decode(DEMO).map_err(|_| "Не прочитан пример переноса")?;
    wire::migrate(&source)
}

fn new_id() -> Result<NonZeroU128, String> {
    static LAST: AtomicU64 = AtomicU64::new(0);
    let time = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map_err(|_| "Проверьте системное время.")?;
    let now = u64::try_from(time.as_nanos()).map_err(|_| "Проверьте дату.")?;
    let prior = LAST
        .try_update(Ordering::Relaxed, Ordering::Relaxed, |n| {
            n.checked_add(1).map(|next| next.max(now))
        })
        .map_err(|_| "Не удалось создать номер кампании.")?;
    let stamp = (prior + 1).max(now);
    NonZeroU128::new((u128::from(stamp) << 32) | u128::from(std::process::id()))
        .ok_or_else(|| "Не удалось создать кампанию.".into())
}

fn detail(s: &State) -> String {
    let status = s.active.map_or_else(
        || "Дома".to_owned(),
        |p| format!("Зал {} из 3", p.encounter),
    );
    format!(
        "{} · Уровень {}\n{} · Побед {}\nЗапись №{}",
        s.founder,
        s.progress.level(),
        status,
        s.treasury.wins(),
        s.revision
    )
}

fn meta(s: &State, dates: Dates) -> Value {
    json!({
        "created_at": dates.created_at,
        "last_played_at": dates.last_played_at,
        "founder_level": s.progress.level(),
        "guild_level": guild_systems::circle::level(s.treasury.wins()),
        "founder": s.founder,
    })
}

impl Session {
    // До явного открытия не возвращаем старый снимок даже при повторном Esc.
    pub(super) fn check_selection(&mut self) -> bool {
        if !self.profiles.unavailable {
            self.profiles.unavailable = !matches!(self.profiles.library.selected(), Ok(id) if id == self.profiles.selected)
                || !matches!(self.store.read_versioned(), Ok(Some((state,v))) if state == self.state && Some(v) == self.profiles.version);
        }
        !self.profiles.unavailable
    }

    pub(super) fn catalogue(&mut self, message: &str) -> Result<Value, String> {
        self.check_selection();
        let ids = self.profiles.library.list()?;
        self.open_page(Page::Saves)?;
        let list = &mut self.profiles;
        for id in ids {
            let checked = list
                .library
                .slot(&id)
                .and_then(|store| store.read_versioned());
            let (label, detail, version, meta) = match checked {
                Ok(Some((state, version))) => (
                    state.guild.clone(),
                    detail(&state),
                    Some(version),
                    meta(&state, list.library.dates(&id, state.campaign)),
                ),
                _ => (
                    "Кампания недоступна".into(),
                    "Проверьте резерв или откройте список повторно.".into(),
                    None,
                    Value::Null,
                ),
            };
            let number = if let Some(n) = id.strip_prefix("next-") {
                format!("Продолжение №{n}")
            } else {
                id.strip_prefix("slot-").map_or_else(
                    || "Начальная кампания".to_owned(),
                    |n| format!("Кампания №{n}"),
                )
            };
            let entry = json!({
                "key":format!("{}:{}",self.prefix,list.entries.len()),
                "number":number,"label":label,"detail":detail,"meta":meta,
                "current":!list.unavailable && list.selected==id,"valid":version.is_some()
            });
            list.rows.push(entry);
            list.entries.push(Entry { id, version });
        }
        Ok(self.saves_reply(message, json!({})))
    }

    // Старый импорт мог сохранить действующую группу в обычном слоте.
    // После отмены нельзя вернуться к расчёту этого слота через Home.
    pub(super) fn needs_copy_on_open(&self) -> bool {
        self.profiles.legacy_selected()
            && (self.state.active.is_some() || !self.state.trails.company.bonuses.is_empty())
            && crate::book::requires_separate_copy(&self.state)
    }

    pub(super) fn opening_preview(&mut self) -> Result<Value, String> {
        self.preview_continuation()
            .or_else(|error| self.catalogue(&error))
    }

    fn saves_reply(&self, message: &str, preview: Value) -> Value {
        self.reply(
            "saves",
            json!({"rows":self.profiles.rows,"preview":preview,"message":message,
                   "requires_selection":self.profiles.unavailable || self.needs_copy_on_open()}),
        )
    }

    fn entry(&self, key: &str) -> Result<&Entry, String> {
        let suffix = self.suffix(key)?;
        let index = suffix.parse::<usize>().map_err(|_| STALE)?;
        if index.to_string() != suffix {
            return Err(STALE.into());
        }
        self.profiles.entries.get(index).ok_or_else(|| STALE.into())
    }

    fn checked_entry(&self, key: &str) -> Result<(String, State, crate::store::Version), String> {
        let entry = self.entry(key)?;
        let expected = entry
            .version
            .ok_or("Запись недоступна. Проверьте резерв.")?;
        let store = self.profiles.library.slot(&entry.id)?;
        let (state, version) = store.read_versioned()?.ok_or(CHANGED)?;
        if version != expected {
            return Err(CHANGED.into());
        }
        Ok((entry.id.clone(), state, version))
    }

    fn select_copy(
        &mut self,
        id: String,
        state: State,
        version: crate::store::Version,
    ) -> Result<Value, String> {
        let store = self.profiles.library.slot(&id)?;
        let live = super::runs::Live::restore(&state)?;
        // Даже при ошибке синхронизации указатель уже мог смениться.
        self.profiles.unavailable = true;
        self.profiles.library.select_checked(&id, &state, version)?;
        self.profiles.version = Some(version);
        self.live = live;
        self.profiles.selected = id;
        self.profiles.unavailable = false;
        self.store = store;
        self.selected_hero = guild_systems::campaign::FOUNDER;
        self.state = state;
        self.open_page(Page::Home)?;
        if self.needs_copy_on_open() {
            return self.opening_preview();
        }
        self.profiles.played(&self.state);
        Ok(self.reply("home", Value::Null))
    }

    pub(super) fn preview_continuation(&mut self) -> Result<Value, String> {
        let (source, version) = self.store.read_versioned()?.ok_or(CHANGED)?;
        if source != self.state || Some(version) != self.profiles.version {
            return Err(CHANGED.into());
        }
        let destination = self.profiles.library.destination()?;
        let number = destination.strip_prefix("next-").ok_or(STALE)?;
        self.catalogue("")?;
        if self.profiles.unavailable {
            return self.catalogue(NEED_CHOICE);
        }
        let note = format!(
            "Продолжение №{number} откроется во дворе. Исходная кампания останется доступна в прежней версии. Прогресс копий раздельный. Выберите действие заново."
        );
        let note = if crate::book::requires_separate_copy(&source) {
            format!(
                "Продолжение №{number} сохранит историю кампании. Исходная запись останется без изменений. Выберите действие заново."
            )
        } else {
            note
        };
        let dates = self
            .profiles
            .library
            .dates(&self.profiles.selected, source.campaign);
        let reply = self.preview_copy(source, &note, dates)?;
        self.profiles.continuation = Some(Continuation {
            destination,
            version,
        });
        Ok(reply)
    }

    fn insert_copy(&mut self, state: State) -> Result<Value, String> {
        let library = &self.profiles.library;
        let result = if let Some(source) = self.profiles.continuation.take() {
            self.store
                .with_source(&state, source.version, || {
                    library.insert_next(&source.destination, &state)
                })
                .map(|_| source.destination)
        } else if needs_current(&state)? || crate::book::requires_separate_copy(&state) {
            let id = library.destination()?;
            library.insert_next(&id, &state).map(|_| id)
        } else {
            library.insert(&state)
        };
        let id = match result {
            Ok(id) => id,
            Err(error) => {
                return self.catalogue(&format!(
                    "Запись не подтверждена. Проверьте список. {error}"
                ));
            }
        };
        library.record_date(&id, state.campaign, Event::Created);
        let version = crate::store::version_of(&wire::encode(&state)?);
        match self.select_copy(id.clone(), state, version) {
            Ok(reply) => Ok(reply),
            Err(_) => {
                if let Some(n) = id.strip_prefix("next-") {
                    return self.catalogue(&format!(
                        "Проверьте выбор кампании. Продолжение №{n} сохранено отдельно."
                    ));
                }
                let number = id.strip_prefix("slot-").unwrap_or(&id);
                self.catalogue(&format!("Копия сохранена. Автоматический выбор не удался. Откройте из списка «Кампания №{number}»."))
            }
        }
    }

    fn preview_copy(&mut self, state: State, note: &str, dates: Dates) -> Result<Value, String> {
        let generation = GENERATION
            .try_update(Ordering::Relaxed, Ordering::Relaxed, |n| n.checked_add(1))
            .map_err(|_| "Перезапустите студию.")?;
        let key = format!("{}:copy:{generation}", self.prefix);
        let preview = json!({
            "key":key, "label":state.guild,"detail":detail(&state),"note":note,
            "meta":meta(&state, dates),
        });
        self.profiles.preview = Some((key, state));
        Ok(self.saves_reply("", preview))
    }

    pub(super) fn profile_request(&mut self, request: Request) -> Result<Value, String> {
        use Request::*;
        if matches!(request, Home | Saves) {
            return self.catalogue(if self.profiles.unavailable {
                NEED_CHOICE
            } else {
                ""
            });
        }
        if self.page != Page::Saves {
            return Err(STALE.into());
        }
        if self.profiles.preview.is_some() {
            return match request {
                CancelCopy => {
                    if !self.check_selection() {
                        return self.catalogue(NEED_CHOICE);
                    }
                    self.profiles.preview = None;
                    self.profiles.continuation = None;
                    Ok(self.saves_reply("Создание копии отменено.", json!({})))
                }
                ConfirmCopy { key }
                    if self
                        .profiles
                        .preview
                        .as_ref()
                        .is_some_and(|(k, _)| *k == key) =>
                {
                    if self.profiles.continuation.is_some() && !self.check_selection() {
                        return self.catalogue(CHANGED);
                    }
                    let (_, state) = self.profiles.preview.take().ok_or(STALE)?;
                    self.insert_copy(state)
                }
                _ => Err(STALE.into()),
            };
        }
        match request {
            Create { guild, founder } => {
                let state =
                    State::new(new_id()?, "r02", &guild, &founder).map_err(super::explain)?;
                self.insert_copy(state)
            }
            Open { key } => {
                let (id, state, version) = match self.checked_entry(&key) {
                    // Esc закрыт до явного выбора. При повторной внешней
                    // записи выдаём свежие ключи, но не открываем слот за игрока.
                    Err(error) if self.profiles.unavailable && error == CHANGED => {
                        return self.catalogue(CHANGED);
                    }
                    result => result?,
                };
                self.select_copy(id, state, version)
                    .or_else(|_| self.catalogue(NEED_CHOICE))
            }
            Backup { key } => {
                let entry = self.entry(&key)?;
                let store = self.profiles.library.slot(&entry.id)?;
                let (current, previous) = store.backup_pair()?;
                if current != entry.version {
                    // Если прежде строка не читалась, только резерв был доступен.
                    // Новый ключ даём для явного выбора, не открывая запись.
                    if self.profiles.unavailable {
                        return self.catalogue(CHANGED);
                    }
                    return Err(CHANGED.into());
                }
                let previous = previous.ok_or(NO_BACKUP)?;
                let dates = self.profiles.library.dates(&entry.id, previous.campaign);
                self.preview_copy(
                    previous,
                    "Резервная запись. Текущая кампания останется на месте.",
                    dates,
                )
            }
            Preview { path } => {
                let (state, version) = transfer::preview(Path::new(&path))?;
                let note = if version < 4 {
                    format!(
                        "Сохранение R01 · Формат {version}. Копия будет обновлена для этой версии."
                    )
                } else {
                    "Копия из тестовой версии R02.".into()
                };
                self.preview_copy(state, &note, Dates::default())
            }
            Export { key, path } => {
                let (_, state, _) = self.checked_entry(&key)?;
                transfer::export_new(Path::new(&path), &state)?;
                Ok(self.saves_reply("Кампания сохранена в новом файле .glstudio.", json!({})))
            }
            _ => Err(STALE.into()),
        }
    }
}

#[cfg(test)]
mod continuation;
#[cfg(test)]
mod metadata;
