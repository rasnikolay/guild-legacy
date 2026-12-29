use super::selection;
use guild_core::{
    Campaign, CampaignCommand, InvalidCampaign,
    battle::{Battle, BattleOutcome},
    expedition::{Checkpoint, ENCOUNTERS, Expedition, ExpeditionError, RouteResult},
    progression::{Founder, Weapon, WeaponId},
    route::{self, Setup},
};
use guild_local::{LocalSlot, export_save, list_slots, preview_import};
use guild_profiles::{FormatError, Loaded, SlotId, Snapshot, StoreError, advance, insert, load};
use std::{
    io::{self, ErrorKind},
    num::NonZeroU128,
    path::PathBuf,
    sync::atomic::{AtomicU64, Ordering},
    time::{SystemTime, UNIX_EPOCH},
};

#[derive(Clone, Copy, PartialEq, Eq)]
pub(crate) struct Ticket {
    pub generation: u64,
    pub revision: u64,
    pub point: Checkpoint,
}

pub(super) const CREATED_NOT_SELECTED: &str =
    "Копия создана. Не удалось выбрать её текущей. Откройте копию из списка.";

pub(super) enum Command {
    Init(PathBuf),
    Create {
        founder: String,
        guild: String,
    },
    List,
    Open(String),
    Equip(String),
    Begin,
    Finish {
        ticket: Ticket,
        outcome: BattleOutcome,
        steps: u64,
    },
    Export(String, PathBuf),
    Preview(PathBuf),
    PreviewBackup(String),
    Confirm,
    Cancel,
    Invalid,
}

#[derive(Clone, PartialEq)]
pub(super) struct Row {
    pub id: String,
    pub label: String,
    pub guild: String,
    pub revision: i64,
    pub level: u32,
    pub requires_copy: bool,
    source: Option<[u8; 32]>,
}

impl Row {
    fn from_slot(id: SlotId, loaded: &Loaded) -> Result<Self, &'static str> {
        let mut row = Self::new(Some(id), loaded.snapshot(), loaded.requires_copy())?;
        row.source = Some(loaded.source_digest());
        Ok(row)
    }

    fn new(id: Option<SlotId>, data: &Snapshot, requires_copy: bool) -> Result<Self, &'static str> {
        Ok(Self {
            id: id.map(|id| id.to_string()).unwrap_or_default(),
            label: id.map_or_else(|| "Из файла".into(), |id| format!("Кампания {}", id.0)),
            guild: data.campaign().guild_name().into(),
            revision: data
                .revision()
                .try_into()
                .map_err(|_| "Слишком большой номер записи.")?,
            level: data.campaign().founder().level(),
            requires_copy,
            source: None,
        })
    }
}

pub(super) enum Preview {
    Save(Row),
    Backup(Row),
}

#[derive(Default)]
pub(super) struct View {
    pub session: u64,
    pub current_id: String,
    pub unconfirmed: bool,
    pub slots: Vec<Row>,
    pub guild: String,
    pub founder: String,
    pub gold: u64,
    pub encounter: u8,
    pub last: Option<RouteResult>,
    pub prepared: Option<(Ticket, Battle, Setup)>,
    pub level: u32,
    pub equipped: Option<Weapon>,
    pub storage: Vec<(Weapon, i64)>,
    pub preview: Option<Preview>,
}

#[derive(Default)]
pub(super) struct Session {
    root: PathBuf,
    slots: Vec<Row>,
    current: Option<(SlotId, Loaded)>,
    generation: u64,
    preview: Option<Snapshot>,
    #[cfg(test)]
    fail_next_selection: bool,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
enum Write {
    Confirmed,
    VisibleUnconfirmed,
}

impl Session {
    pub async fn execute(&mut self, command: Command) -> Result<View, &'static str> {
        // Any other operation, including a failed one, retires the previous dialog.
        let previous = self.preview.take();
        let prepare = matches!(command, Command::Begin);
        match command {
            Command::Invalid => return Err("Проверьте параметры запроса и путь к файлу."),
            Command::Init(root) => {
                *self = Self {
                    root,
                    ..Self::default()
                };
                let ids = list_slots(&self.root).await.map_err(message)?;
                if ids.is_empty() && selection::first_run(&self.root)? {
                    // Concurrent first launches must contend for the same empty slot.
                    self.create(SlotId(NonZeroU128::MIN), starter()).await?;
                } else {
                    self.refresh(ids, true).await;
                }
            }
            _ if self.root.as_os_str().is_empty() => {
                return Err("Сначала откройте каталог сохранений.");
            }
            Command::Create { founder, guild } => {
                let campaign = Campaign::restore(
                    campaign_id(),
                    "r01",
                    &guild,
                    &founder,
                    Founder::new(weapon(1, 3)),
                    Expedition::default(),
                )
                .map_err(|error| message(StoreError::Rejected(error)))?;
                self.create(selection::vacant(&self.root)?, Snapshot::first(campaign))
                    .await?;
            }
            Command::List => {
                let ids = list_slots(&self.root).await.map_err(message)?;
                self.refresh(ids, false).await;
            }
            Command::Open(key) => {
                let (id, loaded) = self.read(&key).await?;
                if loaded.requires_copy() {
                    let row = Row::new(Some(id), loaded.snapshot(), true)?;
                    return self.show_preview(Preview::Save(row), loaded.snapshot().clone());
                }
                self.select(id, loaded)?;
            }
            Command::Equip(key) => {
                let weapon = key
                    .strip_prefix(&format!("{}:", self.generation))
                    .and_then(|value| value.parse().ok())
                    .map(WeaponId)
                    .ok_or("Выбор устарел. Откройте снаряжение заново.")?;
                self.commit(CampaignCommand::EquipWeapon(weapon)).await?;
            }
            Command::Begin => self.begin().await?,
            Command::Finish {
                ticket,
                outcome,
                steps,
            } => {
                if self.ticket() != Some(ticket) {
                    return Err("Результат устарел. Откройте текущую встречу заново.");
                }
                let status = self
                    .commit(CampaignCommand::FinishEncounter {
                        point: ticket.point,
                        outcome,
                        steps,
                    })
                    .await?;
                let mut view = self.view(true)?;
                view.unconfirmed = status == Write::VisibleUnconfirmed;
                return Ok(view);
            }
            Command::Export(key, path) => {
                if let Some((id, loaded)) = &self.current
                    && id.to_string() == key
                {
                    export_save(loaded, path).await.map_err(message)?;
                } else {
                    let (id, loaded) = self.read(&key).await?;
                    let row = Row::from_slot(id, &loaded)?;
                    if !self.slots.contains(&row) {
                        return Err(message(StoreError::Conflict));
                    }
                    export_save(&loaded, path).await.map_err(message)?;
                }
            }
            Command::Preview(path) => {
                let source = preview_import(path).await.map_err(message)?;
                let row = Row::new(None, source.snapshot(), false)?;
                return self.show_preview(Preview::Save(row), source.snapshot().clone());
            }
            Command::PreviewBackup(key) => {
                let id = self.catalog_id(&key)?;
                let data = LocalSlot::new(&self.root, id)
                    .backup()
                    .await
                    .map_err(|error| match error {
                        StoreError::Format(FormatError::Version(_)) => {
                            "Версия резервной копии не поддерживается."
                        }
                        StoreError::Format(FormatError::TooLarge) => {
                            "Файл резервной копии слишком большой."
                        }
                        StoreError::Format(_) => {
                            "Резервная копия повреждена или имеет неверный формат."
                        }
                        _ => "Не удалось прочитать резервную копию.",
                    })?
                    .ok_or("У этой кампании нет резервной копии.")?;
                let row = Row::new(Some(id), &data, false)?;
                return self.show_preview(Preview::Backup(row), data);
            }
            Command::Confirm => {
                let data = previous.ok_or("Сначала выберите сохранение для просмотра.")?;
                self.create(selection::vacant(&self.root)?, data).await?;
            }
            Command::Cancel => {}
        }
        self.view(prepare)
    }

    fn show_preview(&mut self, preview: Preview, data: Snapshot) -> Result<View, &'static str> {
        // Confirm only a snapshot whose preview could actually be returned.
        let mut view = self.view(false)?;
        view.preview = Some(preview);
        self.preview = Some(data);
        Ok(view)
    }

    fn catalog_id(&self, key: &str) -> Result<SlotId, &'static str> {
        selection::parse(key)
            .filter(|_| self.slots.iter().any(|row| row.id == key))
            .ok_or("Выберите кампанию из списка.")
    }

    async fn read(&self, key: &str) -> Result<(SlotId, Loaded), &'static str> {
        let id = self.catalog_id(key)?;
        let loaded = load(&mut LocalSlot::new(&self.root, id))
            .await
            .map_err(message)?
            .ok_or("Запись недоступна. Выберите другую кампанию.")?;
        Ok((id, loaded))
    }

    async fn refresh(&mut self, ids: Vec<SlotId>, initial: bool) {
        let preferred = self
            .current
            .take()
            .map(|(id, _)| id)
            .or_else(|| selection::read(&self.root));
        // Listing after a failed selection must not activate the new copy,
        // even if it is the first readable slot in a backup-only catalog.
        let select_first = initial && preferred.is_none();
        self.slots.clear();
        for id in ids {
            if let Ok(Some(loaded)) = load(&mut LocalSlot::new(&self.root, id)).await
                && let Ok(row) = Row::from_slot(id, &loaded)
            {
                self.slots.push(row);
                // A missing or unreadable active slot must not switch the player
                // to another campaign with the same guild name.
                if !loaded.requires_copy()
                    && (Some(id) == preferred || (select_first && self.current.is_none()))
                {
                    self.current = Some((id, loaded));
                }
            } else {
                // Keep the backup reachable even when the current revision cannot fit a Godot int.
                self.slots.push(Row {
                    id: id.to_string(),
                    label: format!("Кампания {}", id.0),
                    guild: "Запись недоступна".into(),
                    level: 0,
                    revision: 0,
                    requires_copy: false,
                    source: None,
                });
            }
        }
        self.generation = next_generation();
    }

    async fn create(&mut self, id: SlotId, data: Snapshot) -> Result<(), &'static str> {
        let mut slot = LocalSlot::new(&self.root, id);
        let loaded = match insert(&mut slot, data).await {
            Ok(loaded) => loaded,
            Err(error @ StoreError::Unconfirmed(_)) => {
                if let Ok(Some(value)) = load(&mut slot).await {
                    self.update_row(id, &value)?;
                }
                return Err(message(error));
            }
            Err(error) => return Err(message(error)),
        };
        self.select(id, loaded).map_err(|_| CREATED_NOT_SELECTED)
    }

    fn update_row(&mut self, id: SlotId, loaded: &Loaded) -> Result<(), &'static str> {
        let row = Row::from_slot(id, loaded)?;
        if let Some(old) = self.slots.iter_mut().find(|old| old.id == row.id) {
            *old = row;
        } else {
            self.slots.push(row);
            self.slots.sort_by(|a, b| a.id.cmp(&b.id));
        }
        Ok(())
    }

    fn select(&mut self, id: SlotId, loaded: Loaded) -> Result<(), &'static str> {
        self.update_row(id, &loaded)?;
        #[cfg(test)]
        if std::mem::take(&mut self.fail_next_selection) {
            return Err("Не удалось запомнить выбор кампании.");
        }
        selection::write(&self.root, id)?;
        self.current = Some((id, loaded));
        self.generation = next_generation();
        Ok(())
    }

    fn ticket(&self) -> Option<Ticket> {
        let (_, loaded) = self.current.as_ref()?;
        let snapshot = loaded.snapshot();
        Some(Ticket {
            generation: self.generation,
            revision: snapshot.revision(),
            point: snapshot.campaign().expedition().active()?,
        })
    }

    async fn begin(&mut self) -> Result<(), &'static str> {
        let (id, base) = self.current.as_ref().ok_or("Сначала откройте кампанию.")?;
        if let Some(point) = base.snapshot().campaign().expedition().active() {
            (point.encounter..=ENCOUNTERS)
                .try_fold(point.completed_steps, |total, room| {
                    total.checked_add(route::encounter(room)?.tick_bound()?)
                })
                .ok_or("Недостаточно места в счётчике шагов похода.")?;
        }
        base.snapshot()
            .check_expedition_capacity()
            .map_err(message)?;
        if base.snapshot().campaign().expedition().active().is_none() {
            return self
                .commit(CampaignCommand::BeginExpedition)
                .await
                .map(|_| ());
        }
        check_revisions(base.snapshot(), None)?;
        // A resume has no write to detect a missing or changed checkpoint.
        let (_, saved) = self.read(&id.to_string()).await?;
        if !saved.same_source(base) {
            return Err(message(StoreError::Conflict));
        }
        // The previous battle object may still exist at the same revision and point.
        self.generation = next_generation();
        Ok(())
    }

    async fn commit(&mut self, command: CampaignCommand) -> Result<Write, &'static str> {
        let id = self.current.as_ref().ok_or("Сначала откройте кампанию.")?.0;
        self.commit_to(&mut LocalSlot::new(&self.root, id), command)
            .await
    }

    async fn commit_to(
        &mut self,
        slot: &mut impl guild_profiles::Slot,
        command: CampaignCommand,
    ) -> Result<Write, &'static str> {
        let (id, base) = self.current.as_ref().ok_or("Сначала откройте кампанию.")?;
        let id = *id;
        check_revisions(base.snapshot(), Some(&command))?;
        if let CampaignCommand::EquipWeapon(id) = &command
            && base.snapshot().campaign().expedition().active().is_some()
        {
            base.snapshot()
                .check_expedition_after_equip(*id)
                .map_err(message)?;
        }
        match advance(slot, base, command.clone()).await {
            Ok(next) => {
                self.update_row(id, &next)?;
                self.current = Some((id, next));
                Ok(Write::Confirmed)
            }
            Err(error @ (StoreError::Conflict | StoreError::Unconfirmed(_))) => {
                self.generation = next_generation();
                let Some((_, before)) = self.current.take() else {
                    return Err(message(error));
                };
                let Ok(Some(value)) = load(slot).await else {
                    return Err(message(error));
                };
                self.update_row(id, &value)?;
                let result = if matches!(error, StoreError::Conflict) {
                    Err(message(error))
                } else if before.same_source(&value) {
                    Err("На диске осталась прежняя запись. Откройте её заново.")
                } else if before.shows_transition(command.clone(), &value) {
                    if matches!(command, CampaignCommand::FinishEncounter { .. })
                        && value.snapshot().campaign().expedition().active().is_none()
                    {
                        Ok(Write::VisibleUnconfirmed)
                    } else {
                        Err("Новая запись видна, сохранность не подтверждена. Откройте её заново.")
                    }
                } else {
                    Err(message(StoreError::Conflict))
                };
                if !value.requires_copy() {
                    self.current = Some((id, value));
                }
                result
            }
            Err(error) => Err(message(error)),
        }
    }

    fn view(&self, prepare: bool) -> Result<View, &'static str> {
        let mut view = View {
            session: self.generation,
            slots: self.slots.clone(),
            ..View::default()
        };
        if let Some((id, loaded)) = &self.current {
            let campaign = loaded.snapshot().campaign();
            let founder = campaign.founder();
            view.current_id = id.to_string();
            view.guild = campaign.guild_name().into();
            view.founder = campaign.founder_name().into();
            let expedition = campaign.expedition();
            view.gold = expedition.gold();
            view.last = expedition.last();
            view.encounter = expedition.active().map_or(0, |point| point.encounter);
            if prepare && let Some(ticket) = self.ticket() {
                let setup =
                    route::encounter(ticket.point.encounter).ok_or("Встреча недоступна.")?;
                let battle = campaign
                    .start_battle(setup.hero_hp, setup.enemies.clone())
                    .map_err(|_| "Не удалось подготовить встречу.")?;
                view.prepared = Some((ticket, battle, setup));
            }
            view.level = founder.level();
            view.equipped = Some(founder.equipped());
            view.storage = founder.storage_deltas().collect();
        }
        Ok(view)
    }
}

/// The bridge represents revisions as signed integers. A resume itself is
/// read-only. Independent commands must leave every remaining result writable.
fn check_revisions(base: &Snapshot, command: Option<&CampaignCommand>) -> Result<(), &'static str> {
    let remaining = base
        .campaign()
        .expedition()
        .active()
        .map_or(0, |p| ENCOUNTERS + 1 - p.encounter);
    let writes = match command {
        None => remaining,
        Some(CampaignCommand::BeginExpedition) => 1 + ENCOUNTERS,
        Some(CampaignCommand::FinishEncounter {
            outcome: BattleOutcome::Defeat,
            ..
        }) => 1,
        Some(CampaignCommand::FinishEncounter { .. }) => remaining.max(1),
        Some(CampaignCommand::EquipWeapon(_) | CampaignCommand::RenameGuild(_)) => 1 + remaining,
    };
    if base.revision() > i64::MAX as u64 - u64::from(writes) {
        return Err(message(StoreError::Exhausted));
    }
    Ok(())
}

fn next_generation() -> u64 {
    static NEXT: AtomicU64 = AtomicU64::new(1);
    NEXT.fetch_add(1, Ordering::Relaxed)
}

fn weapon(id: u64, damage: u32) -> Weapon {
    Weapon {
        id: WeaponId(id.try_into().unwrap()),
        damage: damage.try_into().unwrap(),
    }
}

fn campaign_id() -> NonZeroU128 {
    let timestamp = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap_or_default()
        .as_nanos();
    NonZeroU128::new((timestamp << 32) | u128::from(std::process::id())).unwrap()
}

fn starter() -> Snapshot {
    let founder = Founder::restore(weapon(1, 3), vec![weapon(2, 5), weapon(3, 2)], 0).unwrap();
    Snapshot::first(Campaign::with_founder(campaign_id(), "r01", "Маяк", founder).unwrap())
}

fn message(error: StoreError) -> &'static str {
    match error {
        StoreError::Format(FormatError::Version(_)) => "Эта версия сохранения не поддерживается.",
        StoreError::Format(FormatError::TooLarge) => "Файл сохранения слишком большой.",
        StoreError::Format(_) => "Сохранение повреждено или имеет неверный формат.",
        StoreError::CopyRequired => "Продолжите в отдельной копии.",
        StoreError::Busy => "Кампания занята. Попробуйте позже.",
        StoreError::Conflict => "Сохранение изменилось. Обновите список и откройте кампанию снова.",
        StoreError::Unconfirmed(_) => "Запись не подтверждена. Проверьте результат перед повтором.",
        StoreError::Rejected(InvalidCampaign::Name) => {
            "Проверьте имя основателя и название гильдии. Оба поля обязательны."
        }
        StoreError::Rejected(InvalidCampaign::Weapon(_)) => "Этого клинка нет на складе.",
        StoreError::Rejected(InvalidCampaign::Expedition(ExpeditionError::Overflow)) => {
            "Достигнут предел счётчика похода."
        }
        StoreError::Rejected(_) => "Не удалось применить действие к текущей кампании.",
        StoreError::Exhausted => "Достигнут предел записей кампании.",
        StoreError::Storage(cause) => {
            match cause.downcast_ref::<io::Error>().map(io::Error::kind) {
                Some(ErrorKind::AlreadyExists) => "Файл уже существует. Выберите другое имя.",
                Some(ErrorKind::NotFound) => "Файл или папка не найдены.",
                Some(ErrorKind::PermissionDenied) => "Нет доступа к файлу или папке.",
                Some(ErrorKind::StorageFull) => "Недостаточно места на диске.",
                Some(ErrorKind::InvalidInput) => "Выберите файл с расширением .glsave.",
                _ => "Не удалось прочитать или записать сохранение.",
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::fs;

    fn with_catalog(test: impl AsyncFnOnce(PathBuf)) {
        struct Catalog(PathBuf);

        impl Drop for Catalog {
            fn drop(&mut self) {
                let _ = fs::remove_dir_all(&self.0);
            }
        }

        let path = std::env::temp_dir().join(format!(
            "guild-profiles-{}-{}",
            campaign_id(),
            next_generation()
        ));
        fs::create_dir(&path).unwrap();
        let catalog = Catalog(path);
        tokio::runtime::Builder::new_current_thread()
            .build()
            .unwrap()
            .block_on(test(catalog.0.clone()));
    }

    mod interrupted;
    mod limits;
    mod source;

    async fn confirm_without_selection(session: &mut Session, source: String) {
        session
            .execute(Command::PreviewBackup(source))
            .await
            .unwrap();
        session.fail_next_selection = true;
        let result = session.execute(Command::Confirm).await;
        assert!(matches!(result, Err(error) if error.starts_with("Копия создана.")));
    }

    async fn restore_from_active(root: PathBuf) -> (Session, String, Ticket) {
        let mut session = Session::default();
        let source = session
            .execute(Command::Init(root))
            .await
            .unwrap()
            .current_id;
        let view = session.execute(Command::Begin).await.unwrap();
        let (ticket, _, _) = view.prepared.unwrap();
        confirm_without_selection(&mut session, source.clone()).await;
        (session, source, ticket)
    }

    #[test]
    fn каталог_должен_показать_копию_с_прежним_выбором_после_отказа() {
        with_catalog(async |root| {
            let (mut session, source, _) = restore_from_active(root).await;
            let view = session.execute(Command::List).await.unwrap();
            assert_eq!(view.current_id, source);
            assert_eq!(selection::read(&session.root), selection::parse(&source));
            assert_eq!(view.slots.len(), 2);
            let copy = view.slots.iter().find(|row| row.id != source).unwrap();
            let opened = session
                .execute(Command::Open(copy.id.clone()))
                .await
                .unwrap();
            assert_eq!(opened.current_id, copy.id);
            assert_eq!(opened.slots.len(), 2);
        });
    }

    #[test]
    fn каталог_не_должен_сам_выбирать_копию_единственного_резерва_после_отказа() {
        with_catalog(async |root| {
            let source = SlotId(NonZeroU128::MIN).to_string();
            let directory = root.join(&source);
            fs::create_dir(&directory).unwrap();
            fs::write(directory.join("previous.glsave"), starter().encode()).unwrap();
            let mut session = Session::default();
            session.execute(Command::Init(root)).await.unwrap();
            confirm_without_selection(&mut session, source).await;

            let view = session.execute(Command::List).await.unwrap();
            assert_eq!(view.slots.len(), 2);
            assert!(view.current_id.is_empty());
        });
    }

    #[test]
    fn повторное_подтверждение_не_должно_создать_вторую_копию_после_отказа() {
        with_catalog(async |root| {
            let (mut session, _, _) = restore_from_active(root).await;
            assert!(session.execute(Command::Confirm).await.is_err());
            assert_eq!(list_slots(&session.root).await.unwrap().len(), 2);
        });
    }

    #[test]
    fn обновление_после_отказа_должно_отклонить_запоздалый_результат() {
        with_catalog(async |root| {
            let (mut session, _, ticket) = restore_from_active(root).await;
            session.execute(Command::List).await.unwrap();
            let result = session
                .execute(Command::Finish {
                    ticket,
                    outcome: BattleOutcome::Defeat,
                    steps: 1,
                })
                .await;
            assert!(matches!(result, Err(error) if error.starts_with("Результат устарел.")));
        });
    }
}
