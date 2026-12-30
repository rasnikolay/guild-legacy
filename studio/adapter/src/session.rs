//! Один владелец подтверждённой копии и живых назначений. Бой не принимает
//! исход из клиента. Новый экран аннулирует ключи предыдущего просмотра.
use crate::{Legacy, arena::Arena, book, gear_page, progress, smith, store::Store, trial, wire};
use guild_systems::{
    campaign::{Command, Error, State},
    forge::{self, Change},
    growth::{GrowthError, PersonalChoice},
    ids::ItemId,
    inventory::{InventoryError, Location, Slot},
    tempo::{Defaults, Playback},
};
use serde::Deserialize;
use serde_json::{Value, json};
use std::path::Path;
use std::sync::atomic::{AtomicU64, Ordering};

pub(crate) mod atlas;
mod automatic;
mod bag;
use crate::bonus;
mod chapters;
mod circle;
mod company;
mod fit;
mod focus;
mod lands;
pub(crate) mod orders;
mod outfits;
mod path_gear;
mod personal;
mod preset;
mod profiles;
mod room;
mod runs;
mod skills;
mod storage;
mod teams;
mod views;
mod workshop;

const STALE: &str = "Экран изменился. Откройте действие ещё раз.";
const DEMO: &[u8] = include_bytes!("../tests/fixtures/equipped-v3.json");
static GENERATION: AtomicU64 = AtomicU64::new(1);

enum WriteKind {
    Regular,
    FarmBatch,
    PaidRecall,
}

fn surplus_scope(
    scope_key: Option<String>,
    ids: Option<Vec<String>>,
) -> Result<Option<(String, Vec<String>)>, &'static str> {
    match (scope_key, ids) {
        (None, None) => Ok(None),
        (Some(key), Some(ids)) => Ok(Some((key, ids))),
        _ => Err(STALE),
    }
}

// Явный null не должен расширять фильтр на весь склад.
fn supplied<'de, T: Deserialize<'de>, D: serde::Deserializer<'de>>(
    d: D,
) -> Result<Option<T>, D::Error> {
    T::deserialize(d).map(Some)
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields, tag = "op", rename_all = "snake_case")]
enum Request {
    Home,
    FounderName {},
    RenameFounder {
        key: String,
        campaign_id: String,
        revision: String,
        name: String,
    },
    Lands {},
    Land(lands::Request),
    CollectionJournal {},
    Chapters,
    Chapter {
        key: String,
        order: chapters::Order,
    },
    ChapterGear {
        key: String,
        id: String,
    },
    ResumeStorage,
    SelectHero {
        id: String,
        page: String,
    },
    Saves,
    Create {
        guild: String,
        founder: String,
    },
    Open {
        key: String,
    },
    Backup {
        key: String,
    },
    Preview {
        path: String,
    },
    Export {
        key: String,
        path: String,
    },
    ConfirmCopy {
        key: String,
    },
    CancelCopy,
    Bag,
    BagPage {
        #[serde(default, deserialize_with = "supplied")]
        after: Option<String>,
    },
    SortPreview {
        automatic: bool,
        gray: u8,
        green: u8,
        blue: u8,
    },
    SortReturn {
        id: String,
    },
    SortConfirm {
        key: String,
    },
    SurplusPreview {
        keep: u32,
        #[serde(default, deserialize_with = "supplied")]
        scope_key: Option<String>,
        #[serde(default, deserialize_with = "supplied")]
        ids: Option<Vec<String>>,
    },
    SalvagePreview {
        ids: Vec<String>,
    },
    LoadoutPreview {
        key: String,
        name: Option<String>,
    },
    Gear,
    BagGear {
        key: String,
        #[serde(default, deserialize_with = "supplied")]
        slot: Option<usize>,
    },
    FitPreview {
        key: String,
        goal: fit::Goal,
        #[serde(default)]
        others: bool,
    },
    UndoFit {
        key: String,
    },
    PathGear {
        id: String,
    },
    StockPage {
        slot: usize,
        index: usize,
    },
    Journal,
    Progress,
    SetTarget {
        key: String,
        stop: bool,
    },
    ReplaceTarget {
        key: String,
    },
    CancelSkill,
    ReforgePreview {
        key: String,
    },
    CancelReforge,
    SetFocus {
        id: String,
    },
    SkillPreview {
        key: String,
    },
    GuildCircle,
    CircleLearn {
        key: String,
        path: Vec<u16>,
        quantity: u8,
    },
    CircleReset {
        key: String,
    },
    BattleSet {
        key: String,
        slots: [String; 5],
    },
    Trial {
        key: Option<String>,
        #[serde(default, deserialize_with = "supplied")]
        slot: Option<usize>,
    },
    Forge {
        key: String,
        #[serde(default, deserialize_with = "supplied")]
        slot: Option<usize>,
    },
    Equip {
        key: String,
        #[serde(default, deserialize_with = "supplied")]
        slot: Option<usize>,
    },
    Unequip {
        key: String,
    },
    Pin {
        key: String,
        pinned: bool,
    },
    Choose {
        key: String,
    },
    Confirm {
        key: String,
    },
    Begin,
    PresetOpen,
    PresetSave {
        input: crate::company::preset::Input,
    },
    PresetDepart {
        key: String,
        background: bool,
    },
    Map {
        #[serde(default)]
        refresh: bool,
        #[serde(default)]
        chapter: bool,
    },
    Company {
        key: String,
    },
    TeamsPreview {
        key: String,
        second_key: Option<String>,
        goal_key: Option<String>,
        second_goal_key: Option<String>,
        slots: [[String; 5]; 2],
    },
    CompanyPreview {
        key: String,
    },
    SetTempo {
        key: String,
        new_speed: u8,
        cleared_speed: u8,
    },
    SetRunTempo {
        key: String,
        speed: u8,
        paused: bool,
    },
    Observe {
        run_id: String,
    },
    Report {
        run_id: String,
    },
    Settle,
    CatchUp,
    DeclineBonus {
        run_id: String,
    },
    StopRepeat {
        run_id: String,
    },
    Opening {
        key: String,
        slots: [String; 5],
    },
    CompareCycles {
        key: String,
        slots: [String; 5],
    },
    CompareSets {
        #[serde(default, deserialize_with = "supplied")]
        watch_preset: Option<usize>,
        key: String,
        slots: [String; 5],
        hero_id: String,
        room: u8,
    },
    Orders {
        #[serde(default, deserialize_with = "supplied")]
        revision: Option<String>,
        until_personal: Option<focus::Personal>,
        until_focus: Option<String>,
        key: String,
        slots: [String; 5],
        repeat: bool,
        away: bool,
    },
    Depart {
        #[serde(default, deserialize_with = "supplied")]
        revision: Option<String>,
        #[serde(default, deserialize_with = "supplied")]
        continuation_id: Option<String>,
        group_key: Option<String>,
        until_personal: Option<focus::Personal>,
        until_focus: Option<String>,
        order_key: Option<String>,
        #[serde(default)]
        background: bool,
        #[serde(default)]
        repeat: bool,
        #[serde(default)]
        away: bool,
        key: String,
        slots: Option<[String; 5]>,
    },
    Finish {
        key: String,
    },
    Receipt,
}

#[derive(Clone, Copy, PartialEq, Eq)]
enum Page {
    Home,
    Chapters,
    Map,
    Saves,
    Bag,
    Gear,
    Journal,
    Progress,
    Trial,
    Forge,
    Fight,
    Receipt,
}

impl Page {
    fn keeps_preparation(self, next: Self) -> bool {
        use Page::*;
        next == Map || matches!((self, next), (Map, Bag) | (Bag | Forge, Bag | Forge))
    }
}

pub struct Session {
    store: Store,
    reserve_conflict: bool,
    publication: Publication,
    state: State,
    profiles: profiles::Profiles,
    selected_hero: guild_systems::ids::HeroId,
    reforge_offer: Option<(String, forge::workshop::Review)>,
    teams_offer: Option<(String, crate::company::teams::Review)>,
    preset_offer: Option<crate::company::preset::Review>,
    retry: Option<atlas::Retry>,
    find_retry: Option<atlas::FindRetry>,
    target: Option<guild_systems::loadouts::target::Target>,
    path_items: path_gear::Shown,
    chapter_loot: Vec<guild_systems::inventory::IssuedItem>,
    gear_focus: Option<ItemId>,
    gear_slot: Option<Slot>,
    fit_offer: Option<fit::Plan>,
    undo_fit: Option<fit::Plan>,
    visible_items: std::collections::HashSet<ItemId>,
    page: Page,
    prefix: String,
    offers: smith::ForgeOffers,
    bag_offer: Option<(String, guild_systems::salvage::Review)>,
    outfit_offer: Option<(String, guild_systems::loadouts::Plan)>,
    sort_offer: Option<(String, guild_systems::sorting::automatic::Change)>,
    company_offer: Option<(String, guild_systems::roster::company::Exchange)>,
    skill_offer: Option<(String, guild_systems::skills::Plan)>,
    forge_from_bag: bool,
    live: runs::Live,
}

impl Session {
    /// Студия работает исключительно в своей папке. В начале берём проверенный
    /// демонстрационный пример из исходников, без поиска установленных игр.
    pub fn open(root: &Path) -> Result<Self, String> {
        let (mut profiles, store, state) = profiles::Profiles::open(root)?;
        let live = runs::Live::restore(&state).unwrap_or_else(|_| {
            profiles.unavailable = true;
            Default::default()
        });
        Ok(Self {
            state,
            store,
            profiles,
            selected_hero: guild_systems::campaign::FOUNDER,
            reserve_conflict: false,
            publication: Publication::default(),
            reforge_offer: None,
            teams_offer: None,
            preset_offer: None,
            retry: None,
            find_retry: None,
            target: None,
            path_items: Default::default(),
            chapter_loot: Vec::new(),
            gear_focus: None,
            gear_slot: None,
            fit_offer: None,
            undo_fit: None,
            visible_items: Default::default(),
            page: Page::Home,
            prefix: String::new(),
            offers: smith::ForgeOffers::default(),
            bag_offer: None,
            sort_offer: None,
            skill_offer: None,
            company_offer: None,
            outfit_offer: None,
            forge_from_bag: false,
            live,
        })
    }

    pub fn request(&mut self, data: Value) -> Value {
        self.reserve_conflict = false;
        self.publication = Publication::default();
        let call = serde_json::from_value(data).map_err(|_| "Неверная команда.".to_owned());
        let answer = call
            .and_then(|request| self.dispatch(request))
            .or_else(|error| {
                if error == profiles::NEEDS_COPY {
                    self.preview_continuation()
                } else {
                    Err(error)
                }
            });
        self.finish_request(answer)
    }

    fn finish_request(&mut self, answer: Result<Value, String>) -> Value {
        let error = match answer {
            Ok(reply) => return reply,
            Err(e) => e,
        };
        let progress = self.publication;
        // Не повторяем успешно записанную команду при ошибке следующей
        // записи или построения страницы. Ключи старых предложений гасим.
        let error = if progress.applied > 0 {
            if !self.profiles.unavailable
                && self.page != Page::Home
                && self.open_page(Page::Home).is_err()
            {
                self.profiles.unavailable = true;
            }
            format!(
                "Запись подтверждена до ревизии {}. Проверьте обновлённые данные. {error}",
                progress.last_revision
            )
        } else {
            error
        };
        let mut reply = self.error_reply(error);
        if progress.applied > 0 {
            reply["saved_revision"] = progress.last_revision.to_string().into();
            if reply["code"].is_null() {
                reply["code"] = "saved_before_error".into();
            }
        }
        if let Some(result) = progress.read_back {
            reply["write_status"] = result.key().into();
        }
        reply
    }

    fn error_reply(&mut self, error: String) -> Value {
        match () {
            () if self.reserve_conflict && !self.profiles.unavailable => {
                match self.preview_continuation() {
                    Ok(mut reply) => {
                        reply["ok"] = false.into();
                        reply["error"] = error.into();
                        reply["code"] = "reserve_conflict".into();
                        reply
                    }
                    Err(e) => self
                        .catalogue(&e)
                        .unwrap_or_else(|_| json!({"page":"blocked","ok":false,"error":e})),
                }
            }
            () if self.profiles.unavailable && self.page == Page::Home => {
                match self.catalogue(&error) {
                    Ok(mut result) => {
                        result["ok"] = false.into();
                        result["error"] = error.into();
                        result
                    }
                    Err(_) => json!({"ok":false,"page":"blocked","error":error}),
                }
            }
            () if self.page == Page::Home => {
                let mut reply = self.reply("home", Value::Null);
                reply["ok"] = false.into();
                if self.live.storage_hold && error == crate::store::NO_SPACE {
                    reply["code"] = "storage_full".into();
                }
                reply["error"] = error.into();
                reply
            }
            () => json!({"ok":false,"error":error}),
        }
    }

    pub fn pulse(&mut self, frames: u8) -> Result<Value, String> {
        if self.live.waiting()
            || self.profiles.unavailable
            || self.page == Page::Saves
            || self.needs_copy_on_open()
        {
            return Err(STALE.into());
        }
        self.live.pulse(&self.state, frames)
    }
    pub fn select(&mut self, _target: u32) -> bool {
        false
    }
    pub fn strike(&mut self) -> bool {
        false
    }
    pub fn set_auto(&mut self, _enabled: bool) -> bool {
        false
    }

    fn dispatch(&mut self, request: Request) -> Result<Value, String> {
        use Request::*;
        if self.page == Page::Fight
            && !matches!(
                request,
                Home | Observe { .. } | Settle | Finish { .. } | SetRunTempo { .. }
            )
        {
            return Err("Вернитесь в гильдию, чтобы изменить подготовку.".into());
        }
        if self.page == Page::Home && self.needs_copy_on_open() {
            return self.opening_preview();
        }
        if self.profiles.unavailable
            || self.page == Page::Saves
                && (!matches!(request, Home)
                    || self.needs_copy_on_open()
                    || !self.check_selection())
        {
            return self.profile_request(request);
        }
        if self.live.storage_hold {
            // До ручного продолжения разрешены только разгрузка и выбор копии.
            match (&request, self.page) {
                (ResumeStorage, Page::Home) => return self.resume_storage(),
                (Home | Saves, _)
                | (Bag, Page::Home | Page::Bag)
                | (Pin { pinned: false, .. }, Page::Bag)
                | (SalvagePreview { .. } | SurplusPreview { .. } | Confirm { .. }, Page::Bag) => {}
                _ => return Err(crate::store::NO_SPACE.into()),
            }
        }
        if self.live.waiting() && !matches!(request, Home | CatchUp) {
            return Err(STALE.into());
        }
        if matches!(
            (&request, self.page),
            (Equip { .. } | Unequip { .. } | Forge { .. }, Page::Gear)
                | (Confirm { .. }, Page::Forge)
        ) && let Some(find) = &self.find_retry
        {
            let reason = find
                .check(&self.state, self.selected_hero, find.run)
                .err()
                .or_else(|| {
                    (!self.prefix.ends_with(&format!(":{}", self.state.revision)))
                        .then(|| STALE.to_string())
                });
            if let Some(reason) = reason {
                return self.stock(find.focus(&self.state), &reason);
            }
        }
        match request {
            FounderName {} if self.page == Page::Home => self.founder_name(),
            RenameFounder {
                key,
                campaign_id,
                revision,
                name,
            } if self.page == Page::Home => self.rename_founder(key, campaign_id, revision, name),
            Lands {} if self.page == Page::Home => self.lands(None),
            Land(request) if self.page == Page::Home => self.lands(Some(request)),
            CollectionJournal {} if matches!(self.page, Page::Gear | Page::Chapters) => {
                let view =
                    crate::gear_page::collections::journal::view(&self.state, self.selected_hero)?;
                Ok(json!({"ok":true,"page":"collection_journal","view":view}))
            }
            Chapters
                if matches!(
                    self.page,
                    Page::Home | Page::Chapters | Page::Gear | Page::Progress
                ) =>
            {
                self.chapters(Value::Null)
            }
            Chapter { key, order } if self.chapter_key(&key) => self.chapter_order(order),
            ChapterGear { key, id } if self.chapter_key(&key) => self.chapter_gear(&id),
            CatchUp if self.page == Page::Home => self.catch_up(false),
            SelectHero { id, page } => self.select_hero(id, page),
            Home => {
                // Только первый Home при запуске открывает кампанию.
                // Возврат из меню и последующие расчёты не являются входом.
                let opening = self.prefix.is_empty();
                let reply = if self.live.waiting() {
                    self.catch_up(true)?
                } else {
                    self.checkpoint()?;
                    self.open_page(Page::Home)?;
                    self.reply("home", Value::Null)
                };
                if opening {
                    self.profiles.played(&self.state);
                }
                Ok(reply)
            }
            Saves if self.page == Page::Home => {
                self.checkpoint()?;
                self.catalogue("")
            }
            Settle => self.settle(),
            DeclineBonus { run_id } if matches!(self.page, Page::Home | Page::Receipt) => {
                self.decline_bonus(run_id.parse().map_err(|_| STALE)?)
            }
            StopRepeat { run_id } if self.page == Page::Home => {
                self.stop_repeat(run_id.parse().map_err(|_| STALE)?)
            }
            Observe { run_id } if matches!(self.page, Page::Home | Page::Map | Page::Fight) => {
                self.observe(run_id.parse().map_err(|_| STALE)?)
            }
            Report { run_id } if self.page == Page::Gear => {
                let id = run_id.parse().map_err(|_| STALE)?;
                let find = self.find_retry.as_ref().ok_or(STALE)?;
                if let Err(reason) = find.check(&self.state, self.selected_hero, id) {
                    return self.stock(find.focus(&self.state), &reason);
                }
                self.report(id)
            }
            Report { run_id } if self.page == Page::Journal => {
                let id = run_id.parse::<u64>().map_err(|_| STALE)?;
                if id.to_string() != run_id {
                    return Err(STALE.into());
                }
                self.report(id)
            }
            Report { run_id } if matches!(self.page, Page::Home | Page::Receipt | Page::Map) => {
                self.report(run_id.parse().map_err(|_| STALE)?)
            }
            Bag => self.bag(),
            BagPage { after } if matches!(self.page, Page::Home | Page::Bag) => {
                self.bag_page(after.as_deref())
            }
            SortPreview {
                automatic,
                gray,
                green,
                blue,
            } => self.sort_preview(automatic, gray, green, blue),
            SortReturn { id }
                if self.page == Page::Receipt
                    && (self.gear_focus.is_none_or(|i| i.get().to_string() != id)
                        || !views::can_return(&self.state, &id)) =>
            {
                Err(STALE.into())
            }
            SortReturn { id } => self.sort_return(id),
            SortConfirm { key } => self.sort_confirm(key),
            SurplusPreview {
                keep,
                scope_key,
                ids,
            } => match surplus_scope(scope_key, ids)? {
                None => self.surplus_preview(keep),
                Some((scope, ids)) => self.filtered_surplus(keep, scope, ids),
            },
            SalvagePreview { ids } => self.salvage_preview(ids),
            Confirm { key } if self.page == Page::Bag => self.confirm_salvage(key),
            LoadoutPreview { key, name } if self.page == Page::Gear => {
                self.loadout_preview(key, name)
            }
            FitPreview { key, goal, others } if self.page == Page::Gear => {
                self.fit_preview(&key, goal, others)
            }
            UndoFit { key } if self.page == Page::Gear => self.apply_fit(&key, true),
            Confirm { key } if self.page == Page::Gear && self.fit_offer.is_some() => {
                self.apply_fit(&key, false)
            }
            Confirm { key } if self.page == Page::Gear => self.confirm_loadout(key),
            BagGear { key, slot }
                if self.page == Page::Bag
                    && self.bag_offer.is_none()
                    && self.sort_offer.is_none() =>
            {
                let id = self.visible_item_key(&key)?;
                let place = self.destination(id, slot, false)?;
                self.stock_at(id, place, "")
            }
            PathGear { id } if self.page == Page::Progress => {
                let item = self
                    .path_items
                    .resolve(&self.state, self.selected_hero, &id)?;
                self.stock(Some(item), "")
            }
            Gear => {
                let focus = match self.page {
                    Page::Receipt => self
                        .gear_focus
                        .filter(|id| self.state.inventory.item(*id).is_some()),
                    Page::Forge | Page::Trial => self.gear_focus,
                    Page::Progress => {
                        let path =
                            crate::company::milestones::view(&self.state, self.selected_hero)?;
                        let next = &path["next"];
                        if next["kind"] == "equip" {
                            Some(
                                next["item_id"]
                                    .as_str()
                                    .and_then(|v| v.parse().ok())
                                    .and_then(ItemId::new)
                                    .ok_or(STALE)?,
                            )
                        } else {
                            None
                        }
                    }
                    _ => None,
                };
                if let Some(id) = focus
                    && views::foreign_owner(&self.state, id, self.selected_hero)
                {
                    let mut reply = self.bag()?;
                    reply["view"]["focus_id"] = id.get().to_string().into();
                    return Ok(reply);
                }
                if let (Some(id), Some(place)) = (focus, self.gear_slot) {
                    return self.stock_at(id, place, "");
                }
                self.stock(focus, "")
            }
            StockPage { slot, index } if self.page == Page::Gear && slot < Slot::COUNT => {
                self.stock_page(None, "", Some((slot, index)))
            }
            Journal => {
                self.open_page(Page::Journal)?;
                Ok(self.reply("journal", book::view(&self.state)))
            }
            SetTarget { key, stop } if self.page == Page::Progress => {
                self.target = Some(crate::company::targets::select(
                    &self.state,
                    &self.prefix,
                    self.selected_hero,
                    &key,
                    stop,
                )?);
                self.map_page()
            }
            ReplaceTarget { key } if self.page == Page::Receipt => {
                let t = self.target.ok_or(STALE)?;
                let cmd = crate::company::targets::replace(&self.state, &self.prefix, &t, &key)?;
                self.commit(cmd)?;
                self.selected_hero = t.hero;
                self.development("Набор обновлён.")
            }
            Progress => self.development(""),
            GuildCircle if self.page == Page::Progress => self.guild_circle(""),
            CircleLearn {
                key,
                path,
                quantity,
            } if self.page == Page::Progress => self.circle_change(
                &key,
                guild_systems::circle::Change::Learn { path, quantity },
            ),
            CircleReset { key } if self.page == Page::Progress => {
                self.circle_change(&key, guild_systems::circle::Change::Reset)
            }
            BattleSet { key, slots } if self.page == Page::Progress => {
                self.save_battle_set(&key, slots)
            }
            SetFocus { id } if self.page == Page::Progress => self.set_focus(&id),
            SkillPreview { key } if matches!(self.page, Page::Progress | Page::Forge) => {
                self.skill_preview(key)
            }
            CancelSkill if self.page == Page::Forge => {
                self.workshop(self.gear_focus.ok_or(STALE)?, None)
            }
            Confirm { key } if self.page == Page::Forge && self.skill_offer.is_some() => {
                self.confirm_skill(key)
            }
            Confirm { key } if self.page == Page::Progress => self.confirm_skill(key),
            Trial { key, slot } => {
                let id = key.as_deref().map(|k| self.item_key(k)).transpose()?;
                if id.is_none() && slot.is_some() {
                    return Err(STALE.into());
                }
                let place = id.map(|id| self.destination(id, slot, true)).transpose()?;
                let view = trial::view_at(&self.state, self.selected_hero, id, place)?;
                self.open_page(Page::Trial)?;
                self.gear_focus = id;
                self.gear_slot = place;
                Ok(self.reply("trial", view))
            }
            Equip { ref key, .. } | Unequip { ref key } => {
                let id = self.item_key(key)?;
                let stored = self.state.inventory.location(id) == Some(Location::Storage);
                if matches!(request, Equip { .. }) != stored {
                    return Err(STALE.into());
                }
                let index = match request {
                    Equip { slot, .. } => slot,
                    _ => None,
                };
                let place = self.destination(id, index, stored)?;
                self.state.locks()?.guard(
                    &self.state.inventory,
                    Some(self.selected_hero),
                    &[id],
                )?;
                use guild_systems::roster::company::Change as Personal;
                let command = if self.selected_hero != guild_systems::campaign::FOUNDER {
                    Command::Company(if stored {
                        Personal::EquipAt(self.selected_hero, id, place)
                    } else {
                        Personal::Unequip(self.selected_hero, id)
                    })
                } else if stored {
                    Command::EquipAt(id, place)
                } else {
                    Command::Unequip(id)
                };
                self.commit(command)?;
                self.stock_at(
                    id,
                    place,
                    if stored {
                        "Вещь надета."
                    } else {
                        "Вещь возвращена на склад."
                    },
                )
            }
            Pin { key, pinned }
                if self.page == Page::Bag
                    && self.bag_offer.is_none()
                    && self.sort_offer.is_none() =>
            {
                let id = self.bag_pin_item(&key, pinned)?;
                if self.state.inventory.item(id).ok_or(STALE)?.pinned() == pinned {
                    return Err(STALE.into());
                }
                self.commit(Command::Pin(id, pinned))?;
                let mut reply = self.bag()?;
                reply["view"]["focus_id"] = id.get().to_string().into();
                Ok(reply)
            }
            Pin { key, pinned } if self.page == Page::Gear => {
                let id = self.item_key(&key)?;
                if self.state.inventory.item(id).ok_or(STALE)?.pinned() == pinned {
                    return Err("Состояние уже установлено.".into());
                }
                self.commit(Command::Pin(id, pinned))?;
                self.stock(
                    Some(id),
                    if pinned {
                        "Вещь закреплена."
                    } else {
                        "Закрепление снято."
                    },
                )
            }
            Forge { key, slot } if matches!(self.page, Page::Gear | Page::Bag) => {
                let id = self.visible_item_key(&key)?;
                if !self.state.treasury.progress().forge_unlocked() {
                    return Err("Кузница откроется после первой победы.".into());
                }
                let place = slot
                    .map(|i| self.destination(id, Some(i), false))
                    .transpose()?;
                self.workshop_at(id, None, place)
            }
            ReforgePreview { key } if self.page == Page::Forge => self.reforge_preview(key),
            CancelReforge if self.page == Page::Forge => {
                self.workshop(self.gear_focus.ok_or(STALE)?, None)
            }
            Confirm { key } if self.page == Page::Forge && self.reforge_offer.is_some() => {
                self.confirm_reforge(key)
            }
            Confirm { key } if self.page == Page::Forge => {
                let preview = self.offers.take(&key).ok_or(STALE)?;
                self.commit(Command::Forge(Box::new(preview)))?;
                match preview.change() {
                    Change::Sharpen { .. } => self.workshop(preview.item().id(), Some(key)),
                    Change::Salvage { .. } if self.forge_from_bag => {
                        let mut reply = self.bag()?;
                        reply["view"]["message"] =
                            "Вещь разобрана. Металл добавлен в казну.".into();
                        reply["view"]["code"] = "applied".into();
                        Ok(reply)
                    }
                    Change::Salvage { .. } => {
                        self.stock(None, "Вещь разобрана. Металл добавлен в казну.")
                    }
                }
            }
            Choose { key } if self.page == Page::Progress => {
                let choice = match self.suffix(&key)? {
                    "attack" => PersonalChoice::Attack,
                    "health" => PersonalChoice::Health,
                    _ => return Err(STALE.into()),
                };
                let changed =
                    self.commit(if self.selected_hero == guild_systems::campaign::FOUNDER {
                        Command::Choose(choice)
                    } else {
                        Command::Company(guild_systems::roster::company::Change::Choose(
                            self.selected_hero,
                            choice,
                        ))
                    })?;
                self.development(if changed {
                    "Бонус выбран."
                } else {
                    ""
                })
            }
            Company { key } if self.page == Page::Map => self.change_company(key),
            TeamsPreview {
                key,
                slots,
                second_key,
                goal_key,
                second_goal_key,
            } if self.page == Page::Map => self.preview_teams(
                &key,
                slots,
                second_key.as_deref(),
                [goal_key.as_deref(), second_goal_key.as_deref()],
            ),
            Confirm { key } if self.page == Page::Map && self.teams_offer.is_some() => {
                self.confirm_teams(&key)
            }
            CompanyPreview { key } if self.page == Page::Map => self.preview_company(key),
            Confirm { key } if self.page == Page::Map => self.confirm_company(key),
            PresetOpen if matches!(self.page, Page::Home | Page::Map) => self.preset_page(""),
            PresetSave { input } if self.page == Page::Map => self.preset_save(input),
            PresetDepart { key, background } if self.page == Page::Map => {
                self.preset_depart(key, background)
            }
            Map {
                refresh: false,
                chapter: true,
            } if self.page == Page::Receipt => {
                self.target = None;
                self.retry = None;
                self.map_page()
            }
            Map {
                refresh,
                chapter: false,
            } if matches!(
                self.page,
                Page::Home | Page::Receipt | Page::Map | Page::Forge
            ) || (self.page == Page::Bag && refresh)
                || (self.page == Page::Journal && !refresh) =>
            {
                if self.page == Page::Receipt {
                    self.target = self.target.filter(|t| t.found.is_none());
                } else if !refresh || !matches!(self.page, Page::Map | Page::Bag | Page::Forge) {
                    self.target = None;
                    self.retry = None;
                }
                self.map_page()
            }
            SetTempo {
                key,
                new_speed,
                cleared_speed,
            } if self.page == Page::Map && self.suffix(&key)? == "tempo" => {
                self.commit(Command::SetDefaults(Defaults {
                    new: new_speed.try_into()?,
                    cleared: cleared_speed.try_into()?,
                }))?;
                self.map_page()
            }
            SetRunTempo { key, speed, paused }
                if self.page == Page::Fight && key == self.prefix =>
            {
                self.tempo(Playback {
                    speed: speed.try_into()?,
                    paused,
                })
            }
            Opening { key, slots } if self.page == Page::Map => {
                let view = atlas::opening(&self.state, &self.prefix, &key, slots)?;
                Ok(json!({"ok":true,"page":"opening","view":view}))
            }
            CompareCycles { key, slots } if self.page == Page::Map => {
                let view = runs::cycles::view(&self.state, &self.prefix, &key, slots)?;
                Ok(json!({"ok":true,"page":"compare_cycles","view":view}))
            }
            CompareSets {
                watch_preset,
                key,
                slots,
                hero_id,
                room,
            } if self.page == Page::Map => {
                let mut view = atlas::compare(
                    &self.state,
                    &self.prefix,
                    &key,
                    slots.clone(),
                    &hero_id,
                    room,
                    watch_preset
                        .is_none()
                        .then_some((&self.live.memory, self.retry.as_ref())),
                )?;
                if let Some(preset) = watch_preset {
                    self.live.memory.watch = None;
                    let (offer, f, id) =
                        atlas::comparison_input(&self.state, &self.prefix, &key, slots, &hero_id)?;
                    if let Ok(watch) = runs::observation::Watch::select(
                        &self.state,
                        &offer,
                        f.slots(),
                        id,
                        room,
                        preset,
                    ) {
                        self.live.memory.watch = Some(watch);
                        view["watched_preset"] = preset.into();
                    }
                }
                Ok(json!({"ok":true,"page":"compare_sets","view":view}))
            }
            Orders {
                revision,
                until_personal,
                until_focus,
                key,
                slots,
                repeat,
                away,
            } if self.page == Page::Map && orders::ENABLED => {
                check_workshop_revision(self.state.revision, revision)?;
                let cmd = atlas::depart(&self.state, &self.prefix, &key, Some(slots))?;
                let (_, scope) =
                    focus::scope(&self.state, &self.prefix, repeat, until_focus.as_deref())?;
                let (_, scope) = focus::personal(&self.state, scope, repeat, &cmd, until_personal)?;
                let (offer, formation) = orders::options(&self.state, &scope, &cmd)?;
                let rows = orders::rows(&offer, &formation, repeat, away);
                Ok(json!({"ok":true,"page":"orders","view":{"key":key,"orders":rows}}))
            }
            Depart {
                revision,
                continuation_id,
                group_key,
                until_personal,
                until_focus,
                order_key,
                key,
                slots,
                background,
                repeat,
                away,
            } if self.page == Page::Map => {
                check_workshop_revision(self.state.revision, revision)?;
                if away && !repeat {
                    return Err(STALE.into());
                }
                let cmd = atlas::depart(&self.state, &self.prefix, &key, slots)?;
                if continuation_id.is_none()
                    && let Some(t) = self.target
                {
                    let Command::Dispatch(mission, _) = &cmd else {
                        return Err(STALE.into());
                    };
                    t.check(&self.state, mission.departure)?;
                }
                if repeat {
                    let Command::Dispatch(mission, _) = &cmd else {
                        return Err(STALE.into());
                    };
                    crate::company::income::gate(&self.state, mission.departure)?;
                }
                let (goal, scope) =
                    focus::scope(&self.state, &self.prefix, repeat, until_focus.as_deref())?;
                let (personal, scope) =
                    focus::personal(&self.state, scope, repeat, &cmd, until_personal)?;
                let target = if let Some(id) = continuation_id {
                    if !repeat
                        || until_focus.is_some()
                        || group_key.is_some()
                        || order_key.is_some()
                    {
                        return Err(STALE.into());
                    }
                    self.retry
                        .as_ref()
                        .ok_or(STALE)?
                        .resume(&self.state, &id, &cmd, personal)?
                } else {
                    self.target
                };
                let choice = order_key
                    .map(|token| orders::select(&self.state, &scope, &cmd, repeat, away, &token))
                    .transpose()?;
                let start = matches!(cmd, Command::Dispatch(..));
                let draft = self.live.snapshot(&self.state)?;
                if let Some(mut next) = draft.apply(draft.revision, cmd).map_err(explain)? {
                    if let Some(t) = target {
                        let n = next.active.ok_or(STALE)?.attempt;
                        next.trails.company.serial = n;
                        next.trails.company.targets.insert(n, t);
                    }
                    if repeat {
                        next.enable_series(if away { Some(runs::away::now()?) } else { None })?;
                        let n = next.active.ok_or(STALE)?.attempt;
                        let order = next.trails.company.series.orders.get_mut(&n).ok_or(STALE)?;
                        order.until_focus = goal;
                        order.until_personal = personal;
                    }
                    if let Some(choice) = choice {
                        orders::begin(&mut next, choice)?;
                    }
                    if start {
                        room::check_start(&next)?;
                    }
                    if let Some(retry) = &self.retry {
                        retry.link(&mut next)?;
                    }
                    if let Some(key) = group_key {
                        focus::bind(&draft, &mut next, &key)?;
                    }
                    if start && background {
                        next.trails.playback = Some(Playback::BACKGROUND);
                    }
                    self.persist(next)?;
                    self.live.memory.bind(&self.state);
                }
                if background {
                    self.open_page(Page::Home)?;
                    Ok(self.reply("home", Value::Null))
                } else {
                    self.observe(
                        self.state
                            .assignment(self.state.active.ok_or(STALE)?.attempt),
                    )
                }
            }
            Begin if matches!(self.page, Page::Home | Page::Receipt) => {
                self.commit(atlas::begin(&self.state, &self.prefix)?)?;
                self.observe(
                    self.state
                        .assignment(self.state.active.ok_or(STALE)?.attempt),
                )
            }
            Finish { key } if self.page == Page::Fight && key == self.prefix => self.finish_view(),
            Receipt if self.page == Page::Home => self.receipt(),
            _ => Err(STALE.to_owned()),
        }
    }

    fn open_page(&mut self, page: Page) -> Result<(), String> {
        let generation = GENERATION
            .try_update(Ordering::Relaxed, Ordering::Relaxed, |n| n.checked_add(1))
            .map_err(|_| "Завершите сеанс студии.")?;
        self.prefix = format!("{generation}:{}", self.state.revision);
        self.forge_from_bag =
            page == Page::Forge && (self.page == Page::Bag || self.forge_from_bag);
        if !self.page.keeps_preparation(page) {
            self.retry = None;
            self.target = None;
        }
        if !matches!(page, Page::Gear | Page::Forge) {
            self.find_retry = None;
        }
        if !matches!(
            page,
            Page::Chapters | Page::Gear | Page::Forge | Page::Trial | Page::Bag | Page::Progress
        ) {
            self.chapter_loot.clear();
        }
        self.page = page;
        if page == Page::Saves {
            self.selected_hero = guild_systems::campaign::FOUNDER;
        }
        self.bag_offer = None;
        self.sort_offer = None;
        self.skill_offer = None;
        self.reforge_offer = None;
        self.preset_offer = None;
        self.teams_offer = None;
        self.company_offer = None;
        self.outfit_offer = None;
        self.profiles.clear();
        self.gear_focus = None;
        self.gear_slot = None;
        self.fit_offer = None;
        self.undo_fit = None;
        self.path_items = Default::default();
        self.visible_items.clear();
        self.offers.clear();
        if matches!(page, Page::Home | Page::Saves | Page::Receipt) {
            self.live.memory.cancel_unbound();
        }
        self.live.leave();
        if page == Page::Saves {
            self.live = Default::default();
        }
        Ok(())
    }

    fn reply(&self, page: &str, view: Value) -> Value {
        let home = if self.profiles.unavailable {
            json!({})
        } else {
            views::home_with_land_key(&self.state, self.land_key())
        };
        let mut reply = json!({"ok":true,"page":page,"home":home});
        reply["view"] = view;
        if self.profiles.unavailable {
            return reply;
        }
        focus::home(&self.state, self.selected_hero, page, &mut reply["home"]);
        if page == "map" {
            reply["view"]["sharpen_return_enabled"] = true.into();
            reply["view"]["sweep_watch_enabled"] = true.into();
            reply["view"]["opening_enabled"] = true.into();
            reply["view"]["teams_enabled"] = self.target.is_none().into();
            reply["view"]["teams_routes_enabled"] = self.target.is_none().into();
            reply["view"]["teams_goals_enabled"] =
                (self.target.is_none() && self.retry.is_none()).into();
        }
        if page == "bag" {
            reply["view"]["pin_enabled"] = true.into();
            reply["view"]["scope_max_bytes"] = crate::worker::SCOPE_MAX_BYTES.into();
            reply["view"]["groups"] = runs::bag_groups(&self.state);
        }
        self.add_personal(&mut reply);
        self.live.memory.home(&mut reply["home"]);
        self.live.progress(&mut reply["home"]);
        reply["home"]["storage_hold"] = self.live.storage_hold.into();
        if let Some(reason) = self.live.farm_hold {
            reply["home"]["farm_hold"] = true.into();
            if let Some(until) = self.recall_deadline() {
                reply["home"]["farm_recall_before_ms"] = until.into();
            }
            reply["home"]["farm_hold_reason"] = match reason {
                chapters::farms::Hold::Space => "space",
                chapters::farms::Hold::ItemIds => "item_ids",
            }
            .into();
        }
        reply
    }

    fn suffix<'a>(&self, key: &'a str) -> Result<&'a str, String> {
        key.strip_prefix(&self.prefix)
            .and_then(|k| k.strip_prefix(':'))
            .ok_or_else(|| STALE.into())
    }

    fn item_key(&self, key: &str) -> Result<ItemId, String> {
        if self.page != Page::Gear {
            return Err(STALE.into());
        }
        self.visible_item_key(key)
    }

    fn visible_item_key(&self, key: &str) -> Result<ItemId, String> {
        let suffix = self.suffix(key)?;
        // Общая опись и отдельное окно места имеют разные ключи показа.
        if self.page == Page::Gear
            && let Some(raw) = suffix.strip_prefix("stock:")
        {
            if !self.prefix.ends_with(&format!(":{}", self.state.revision)) {
                return Err(STALE.into());
            }
            return raw
                .parse()
                .ok()
                .and_then(ItemId::new)
                .filter(|id| {
                    id.get().to_string() == raw
                        && self.state.inventory.location(*id) == Some(Location::Storage)
                })
                .ok_or_else(|| STALE.into());
        }
        let id = suffix
            .parse::<u128>()
            .ok()
            .and_then(ItemId::new)
            .filter(|id| id.get().to_string() == suffix && self.visible_items.contains(id));
        id.ok_or_else(|| STALE.into())
    }

    fn destination(
        &self,
        id: ItemId,
        index: Option<usize>,
        explicit_ring: bool,
    ) -> Result<Slot, String> {
        let item = self.state.inventory.item(id).ok_or(STALE)?;
        let slot = match index {
            Some(index) => *Slot::ALL.get(index).ok_or(STALE)?,
            None if explicit_ring && item.slot().is_ring() => {
                return Err("Выберите место для кольца.".into());
            }
            None => item.slot(),
        };
        match self.state.inventory.location(id) {
            Some(Location::Storage) if item.fits(slot) => Ok(slot),
            Some(Location::Equipped(owner, place))
                if owner == self.selected_hero && slot == place =>
            {
                Ok(slot)
            }
            _ => Err(STALE.into()),
        }
    }

    fn stock_at(&mut self, id: ItemId, slot: Slot, message: &str) -> Result<Value, String> {
        let mut reply = self.stock(Some(id), message)?;
        let view = &mut reply["view"];
        if slot == Slot::Ring2
            && view["focus_id"] == id.get().to_string()
            && view["ring_find_compare"].is_array()
        {
            view["focus_slot"] = (slot as usize).into();
            view["find_compare"] = view["ring_find_compare"][1].clone();
        }
        Ok(reply)
    }

    fn recent_items(&self) -> std::collections::HashSet<ItemId> {
        if self.chapter_loot.is_empty() {
            views::last_item(&self.state).into_iter().collect()
        } else {
            self.chapter_loot.iter().map(|item| item.id).collect()
        }
    }

    fn stock(&mut self, focus: Option<ItemId>, message: &str) -> Result<Value, String> {
        // Полное обновление снаряжения после примерки, отмены и оплаты
        // сохраняет находку. Явное листание через stock_page остаётся свободным.
        let focus = atlas::FindRetry::stock_focus(self.find_retry.as_ref(), &self.state, focus);
        self.stock_page(focus, message, None)
    }

    fn stock_page(
        &mut self,
        focus: Option<ItemId>,
        message: &str,
        window: Option<(usize, usize)>,
    ) -> Result<Value, String> {
        self.open_page(Page::Gear)?;
        let mut view =
            gear_page::desktop(&self.state, self.selected_hero, &self.prefix, focus, window)?;
        view["fit_key"] = format!("{}:fit", self.prefix).into();
        let latest = self.recent_items();
        for (row, item) in view["rows"]
            .as_array_mut()
            .ok_or(STALE)?
            .iter_mut()
            .zip(self.state.inventory.storage())
        {
            row["new"] = latest.contains(&item.id()).into();
        }
        self.add_outfits(&mut view)?;
        if let Some(find) = &self.find_retry {
            view["find_retry"] = find.view(&self.state, self.selected_hero);
        }
        for group in view["slots"].as_array().ok_or(STALE)? {
            for card in group["items"]
                .as_array()
                .ok_or(STALE)?
                .iter()
                .chain([&group["worn"]])
            {
                if let Some(id) = card["id"]
                    .as_str()
                    .and_then(|value| value.parse().ok())
                    .and_then(ItemId::new)
                {
                    self.visible_items.insert(id);
                }
            }
        }
        if let Some((slot, index)) = window {
            view["page_slot"] = slot.into();
            view["page_index"] = index
                .min(
                    view["slots"][slot]["total"]
                        .as_u64()
                        .unwrap_or(0)
                        .saturating_sub(1) as usize,
                )
                .into();
        }
        if !message.is_empty() {
            view["message"] = message.into();
        }
        Ok(self.reply("gear", view))
    }

    fn development(&mut self, message: &str) -> Result<Value, String> {
        self.open_page(Page::Progress)?;
        let mut view = progress::view_for(&self.state, self.selected_hero, &self.prefix)?;
        self.add_skills(&mut view)?;
        view["circle_enabled"] = true.into();
        view["circle_points"] = self.state.circle.points(self.state.treasury.wins()).into();
        self.path_items = path_gear::Shown::attach(&mut view);
        focus::attach(&self.state, self.selected_hero, &self.prefix, &mut view)?;
        view["focus_enabled"] = true.into();
        view["support_enabled"] = crate::company::support::ENABLED.into();
        view["targets_enabled"] = true.into();
        view["specialties_enabled"] = crate::company::specialties::ENABLED.into();
        view["message"] = message.into();
        Ok(self.reply("progress", view))
    }

    fn workshop(&mut self, id: ItemId, confirmed: Option<String>) -> Result<Value, String> {
        let place = self
            .gear_slot
            .filter(|_| self.page == Page::Forge && self.gear_focus == Some(id));
        self.workshop_at(id, confirmed, place)
    }

    fn workshop_at(
        &mut self,
        id: ItemId,
        confirmed: Option<String>,
        place: Option<Slot>,
    ) -> Result<Value, String> {
        self.open_page(Page::Forge)?;
        self.gear_focus = Some(id);
        self.gear_slot = place;
        let s = &self.state;
        let smith::PreparedForge { mut view, offers } =
            smith::prepare_forge(s, self.selected_hero, id, &self.prefix, place).ok_or(STALE)?;
        view["specialties_enabled"] = crate::company::specialties::ENABLED.into();
        smith::workshop::attach_at(
            &mut view,
            s,
            s.trails.company.workshop,
            self.selected_hero,
            id,
            &self.prefix,
            place,
        );
        smith::workshop::attach_search(
            &mut view,
            s,
            self.selected_hero,
            id,
            &self.prefix,
            self.target.is_none() && self.retry.is_none(),
        );
        self.offers = offers;
        if let Some(token) = confirmed {
            view["confirmed_token"] = token.into();
            let level = s.inventory.item(id).ok_or(STALE)?.level();
            view["message"] = format!("Заточено до +{level}.").into();
        }
        Ok(self.reply("forge", view))
    }

    fn receipt(&mut self) -> Result<Value, String> {
        let id = runs::reports(&self.state)
            .first()
            .and_then(|r| r["id"].as_str())
            .and_then(|id| id.parse().ok())
            .ok_or(STALE)?;
        self.report(id)
    }

    fn commit(&mut self, command: Command) -> Result<bool, String> {
        let start = matches!(command, Command::Dispatch(..));
        let Some(next) = self
            .live
            .snapshot(&self.state)?
            .apply(self.state.revision, command)
            .map_err(explain)?
        else {
            return Ok(false);
        };
        if self.live.storage_hold {
            let mut held = next;
            storage::hold(&mut held)?;
            return self.persist(held);
        }
        if start {
            room::check_start(&next)?;
        }
        self.persist(next)
    }
    fn persist_checkpoint(&mut self, next: State) -> Result<bool, String> {
        self.persist_inner(next, self.live.resumed_attempt, WriteKind::Regular)
    }
    fn persist(&mut self, next: State) -> Result<bool, String> {
        self.persist_inner(next, None, WriteKind::Regular)
    }
    fn persist_inner(
        &mut self,
        mut next: State,
        resumed: Option<u64>,
        kind: WriteKind,
    ) -> Result<bool, String> {
        self.profiles.check_compatibility(&self.state, &next)?;
        // selected получен из проверенного каталога. Версии пройденных
        // маршрутов не определяют, где игрок решил продолжить кампанию.
        let legacy = self.profiles.legacy_selected();
        // Разгрузка и снятие остановки не меняют журнал, часы и поход.
        if !self.live.storage_hold {
            prepare_progress(&self.state, &mut next)?;
            if legacy {
                book::retain_legacy(&mut next);
            }
        }
        // Фоновый бой не расходует резерв, из которого ещё нужно
        // сохранить итоги походов. Учитываем также личный прогресс.
        let source = self.profiles.version.ok_or(STALE)?;
        match kind {
            WriteKind::Regular if !self.live.storage_hold => {
                chapters::farms::check_space(&self.state, &next, legacy)?;
            }
            WriteKind::FarmBatch if storage::tight(&next)? => {
                self.live.farm_hold = Some(chapters::farms::Hold::Space);
                return Ok(false);
            }
            WriteKind::PaidRecall => {
                // Проверяем окончательный размер после обновления журнала.
                // Основание сверяется ещё раз под блокировкой в commit_with_hold.
                let before = wire::encode(&self.state)?;
                if crate::store::version_of(&before) != source {
                    return Err(STALE.into());
                }
                if wire::encode(&next)?.len() > before.len() {
                    return Err(crate::store::NO_SPACE.into());
                }
            }
            _ => {}
        }
        match self.store.commit_with_hold(
            &self.state,
            &next,
            self.live.storage_hold,
            resumed,
            legacy,
            Some(source),
        ) {
            Ok(version) => {
                self.profiles.version = Some(version);
                self.publication.applied += 1;
                self.publication.last_revision = next.revision;
            }
            Err(error) => {
                let conflict = matches!(error, crate::store::WriteError::ReserveConflict);
                let error = error.message();
                let held = self.live.storage_hold;
                let opening = self.live.held_opening();
                // При смене имени нет черновика итога. Сохраняем наблюдения
                // лишь для точного совпадения с исходной или записанной копией.
                let observations = (next.founder != self.state.founder)
                    .then(|| std::mem::take(&mut self.live.memory));
                self.live = Default::default();
                // До разрешения неоднозначности не разрешаем повтор команды,
                // не показываем награду и не считаем выдачу потерянной.
                self.open_page(Page::Home)?;
                let loaded = self.store.read_versioned();
                let result = ReadBack::classify(
                    &self.state,
                    &next,
                    loaded.as_ref().ok().and_then(Option::as_ref).map(|p| &p.0),
                );
                self.publication.read_back = Some(result);
                match loaded {
                    Ok(Some((saved, version))) => {
                        self.reserve_conflict =
                            conflict && source == version && saved == self.state;
                        self.profiles.version = Some(version);
                        let observations =
                            observations.filter(|_| saved == self.state || saved == next);
                        let full = storage::confirmed(&self.state, &saved, &error);
                        let opening =
                            opening.filter(|_| saved == self.state || (held && saved == next));
                        let resumed = held
                            && self.state.trails.company.storage_hold
                            && !next.trails.company.storage_hold
                            && saved == next;
                        let message = result.message();
                        self.state = saved;
                        self.live = runs::Live::after_write_error(&self.state, opening)
                            .unwrap_or_else(|_| {
                                self.profiles.unavailable = true;
                                Default::default()
                            });
                        if !self.profiles.unavailable {
                            if let Some(mut memory) = observations {
                                if self.state.founder == next.founder {
                                    memory.rename_founder(&self.state.founder);
                                }
                                self.live.memory = memory;
                            }
                            self.live.storage_hold = full
                                || (held && !resumed)
                                || self.state.trails.company.storage_hold;
                            if full {
                                return Err(crate::store::NO_SPACE.into());
                            }
                        }
                        return Err(format!("{message} {error}"));
                    }
                    _ => {
                        self.profiles.unavailable = true;
                        return Err(format!("{} {error}", result.message()));
                    }
                }
            }
        }
        self.live.memory.confirm(&next);
        if next.founder != self.state.founder {
            self.live.memory.rename_founder(&next.founder);
        }
        self.live.time = Default::default();
        self.live.farm_hold = None;
        self.state = next;
        Ok(true)
    }
}

#[derive(Default, Clone, Copy)]
struct Publication {
    applied: usize,
    last_revision: u64,
    read_back: Option<ReadBack>,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
enum ReadBack {
    Applied,
    Unchanged,
    Diverged,
    Unreadable,
}
impl ReadBack {
    fn classify(before: &State, next: &State, loaded: Option<&State>) -> Self {
        match loaded {
            Some(s) if s == next => Self::Applied,
            Some(s) if s == before => Self::Unchanged,
            Some(_) => Self::Diverged,
            None => Self::Unreadable,
        }
    }
    fn key(self) -> &'static str {
        match self {
            Self::Applied => "applied",
            Self::Unchanged => "unchanged",
            Self::Diverged => "diverged",
            Self::Unreadable => "unreadable",
        }
    }
    fn message(self) -> &'static str {
        match self {
            Self::Applied => "Изменение уже есть в сохранении. Проверьте обновлённые данные.",
            Self::Unchanged => "Изменение не сохранено. Предыдущее состояние восстановлено.",
            Self::Diverged => "Копия изменилась в другом окне. Данные обновлены.",
            Self::Unreadable => "Запись не подтверждена. Проверьте резерв в списке кампаний.",
        }
    }
}

#[cfg(test)]
pub(crate) fn recover_write(current: &mut State, next: &State, saved: State) -> &'static str {
    let result = ReadBack::classify(current, next, Some(&saved));
    *current = saved;
    result.message()
}

#[cfg(test)]
mod write_tests;
fn explain(error: Error) -> String {
    match error {
        Error::Invalid(message) => message,
        Error::StaleRevision | Error::StaleResult => STALE,
        Error::EmptyBattle => "Встреча ещё не началась.",
        Error::Overflow => "Достигнут предел значения. Данные не изменены.",
        Error::Growth(GrowthError::ExperienceOverflow) => {
            "Достигнут предел опыта. Награду за вылазку сохранить не получится."
        }
        Error::Inventory(InventoryError::IdExhausted) => {
            "Исчерпаны номера предметов. Новую награду сохранить не получится."
        }
        Error::Inventory(_) => "Нельзя выполнить это действие с выбранной вещью.",
        Error::Forge(_) => "Условия кузницы изменились. Откройте просмотр снова.",
        Error::Growth(_) => "Бонус пока недоступен.",
        Error::Funds(_) => "Операция с казной недоступна.",
    }
    .into()
}

fn prepare_progress(before: &State, next: &mut State) -> Result<(), String> {
    runs::cycles::start(before, next)?;
    runs::away::mark(next)?;
    book::update_journal(before, next);
    Ok(())
}

fn check_workshop_revision(current: u64, supplied: Option<String>) -> Result<(), String> {
    if supplied.is_some_and(|v| v != current.to_string()) {
        return Err(STALE.into());
    }
    Ok(())
}

#[test]
fn карта_должна_проверять_переданную_ревизию_мастерской_без_округления() {
    let current = 9007199254740993;
    for op in ["orders", "depart"] {
        let mut req = serde_json::json!({"op":op,"slots":["1","","","",""],"key":"k","repeat":false,"away":false});
        let check = |v: Value| -> Result<(), String> {
            let parsed: Request = serde_json::from_value(v).map_err(|e| e.to_string())?;
            match parsed {
                Request::Orders { revision, .. } | Request::Depart { revision, .. } => {
                    check_workshop_revision(current, revision)
                }
                _ => unreachable!(),
            }
        };
        assert!(check(req.clone()).is_ok());
        req["revision"] = current.to_string().into();
        assert!(check(req.clone()).is_ok());
        for invalid in [
            Value::Null,
            current.into(),
            "".into(),
            (current - 1).to_string().into(),
        ] {
            req["revision"] = invalid;
            assert!(check(req.clone()).is_err());
        }
    }
}
