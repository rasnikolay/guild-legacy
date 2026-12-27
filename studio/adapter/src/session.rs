//! Один владелец подтверждённой копии и одной попытки. Бой не принимает
//! исход из клиента. Новый экран аннулирует ключи предыдущего просмотра.
use crate::{Legacy, arena::Arena, book, gear_page, progress, smith, store::Store, trial, wire};
use guild_systems::{
    campaign::{Command, Error, State},
    forge::{self, Action, Change, Preview},
    growth::{GrowthError, PersonalChoice},
    ids::ItemId,
    inventory::{InventoryError, Location},
    tempo::{Defaults, Playback},
};
use serde::Deserialize;
use serde_json::{Value, json};
use std::path::Path;
use std::sync::atomic::{AtomicU64, Ordering};

pub(crate) mod atlas;
mod automatic;
mod bag;
mod company;
mod outfits;
mod personal;
mod profiles;
mod room;
mod skills;
mod views;

const STALE: &str = "Экран изменился. Откройте действие ещё раз.";
const DEMO: &[u8] = include_bytes!("../tests/fixtures/equipped-v3.json");
static GENERATION: AtomicU64 = AtomicU64::new(1);

#[derive(Deserialize)]
#[serde(deny_unknown_fields, tag = "op", rename_all = "snake_case")]
enum Request {
    Home,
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
    SalvagePreview {
        ids: Vec<String>,
    },
    LoadoutPreview {
        key: String,
        name: Option<String>,
    },
    Gear,
    StockPage {
        slot: usize,
        index: usize,
    },
    Journal,
    Progress,
    SkillPreview {
        key: String,
    },
    Trial {
        key: Option<String>,
    },
    Forge {
        key: String,
    },
    Equip {
        key: String,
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
    Map,
    Company {
        key: String,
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
    Depart {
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

pub struct Session {
    store: Store,
    state: State,
    profiles: profiles::Profiles,
    selected_hero: guild_systems::ids::HeroId,
    gear_focus: Option<ItemId>,
    visible_items: std::collections::HashSet<ItemId>,
    page: Page,
    prefix: String,
    offers: Vec<(String, Preview)>,
    bag_offer: Option<(String, guild_systems::salvage::Review)>,
    outfit_offer: Option<(String, guild_systems::loadouts::Plan)>,
    sort_offer: Option<(String, guild_systems::sorting::automatic::Change)>,
    company_offer: Option<(String, guild_systems::roster::company::Exchange)>,
    skill_offer: Option<(String, guild_systems::skills::Plan)>,
    forge_from_bag: bool,
    arena: Option<Arena>,
}

impl Session {
    /// Студия работает исключительно в своей папке. В начале берём проверенный
    /// демонстрационный пример из исходников, без поиска установленных игр.
    pub fn open(root: &Path) -> Result<Self, String> {
        let (profiles, store, state) = profiles::Profiles::open(root)?;
        Ok(Self {
            state,
            store,
            profiles,
            selected_hero: guild_systems::campaign::FOUNDER,
            gear_focus: None,
            visible_items: Default::default(),
            page: Page::Home,
            prefix: String::new(),
            offers: Vec::new(),
            bag_offer: None,
            sort_offer: None,
            skill_offer: None,
            company_offer: None,
            outfit_offer: None,
            forge_from_bag: false,
            arena: None,
        })
    }

    pub fn request(&mut self, data: Value) -> Value {
        let call = serde_json::from_value(data).map_err(|_| "Неверная команда.".to_owned());
        match call.and_then(|request| self.dispatch(request)) {
            Ok(reply) => reply,
            Err(error) if self.profiles.unavailable && self.page == Page::Home => {
                match self.catalogue(&error) {
                    Ok(mut result) => {
                        result["ok"] = false.into();
                        result["error"] = error.into();
                        result
                    }
                    Err(_) => json!({"ok":false,"page":"blocked","error":error}),
                }
            }
            Err(error) if self.page == Page::Home => json!({
                "ok":false,"page":"home","error":error,"home":views::home(&self.state)
            }),
            Err(error) => json!({"ok":false,"error":error}),
        }
    }

    pub fn pulse(&mut self, speed: u8) -> Result<Value, String> {
        let run = self.state.playback().ok_or(STALE)?;
        let rate = if run.paused { 0 } else { speed };
        self.arena.as_mut().ok_or(STALE)?.pulse(rate)
    }

    pub fn select(&mut self, target: u32) -> bool {
        self.arena.as_mut().is_some_and(|a| a.select(target))
    }

    pub fn strike(&mut self) -> bool {
        self.arena.as_mut().is_some_and(|a| a.strike_selected())
    }

    pub fn set_auto(&mut self, enabled: bool) -> bool {
        self.arena.as_mut().is_some_and(|a| a.set_auto(enabled))
    }

    fn dispatch(&mut self, request: Request) -> Result<Value, String> {
        use Request::*;
        if self.page == Page::Fight && !matches!(request, Home | Finish { .. } | SetRunTempo { .. })
        {
            return Err("Вернитесь в гильдию, чтобы изменить подготовку.".into());
        }
        if self.profiles.unavailable || self.page == Page::Saves && !matches!(request, Home) {
            return self.profile_request(request);
        }
        match request {
            SelectHero { id, page } => self.select_hero(id, page),
            Home => {
                if self.page == Page::Fight {
                    self.save_room(self.state.playback().ok_or(STALE)?)?;
                }
                self.open_page(Page::Home)?;
                Ok(self.reply("home", Value::Null))
            }
            Saves if self.page == Page::Home => self.catalogue(""),
            Bag => self.bag(),
            SortPreview {
                automatic,
                gray,
                green,
                blue,
            } => self.sort_preview(automatic, gray, green, blue),
            SortReturn { id }
                if self.page == Page::Receipt && !views::can_return(&self.state, &id) =>
            {
                Err(STALE.into())
            }
            SortReturn { id } => self.sort_return(id),
            SortConfirm { key } => self.sort_confirm(key),
            SalvagePreview { ids } => self.salvage_preview(ids),
            Confirm { key } if self.page == Page::Bag => self.confirm_salvage(key),
            LoadoutPreview { key, name } if self.page == Page::Gear => {
                self.loadout_preview(key, name)
            }
            Confirm { key } if self.page == Page::Gear => self.confirm_loadout(key),
            Gear => {
                let focus = match self.page {
                    Page::Receipt => views::last_item(&self.state),
                    Page::Forge | Page::Trial => self.gear_focus,
                    _ => None,
                };
                if let Some(id) = focus
                    && views::foreign_owner(&self.state, id, self.selected_hero)
                {
                    let mut reply = self.bag()?;
                    reply["view"]["focus_id"] = id.get().to_string().into();
                    return Ok(reply);
                }
                self.stock(focus, "")
            }
            StockPage { slot, index } if self.page == Page::Gear && slot < 4 => {
                self.stock_page(None, "", Some((slot, index)))
            }
            Journal => {
                self.open_page(Page::Journal)?;
                Ok(self.reply("journal", book::view(&self.state)))
            }
            Progress => self.development(""),
            SkillPreview { key } if self.page == Page::Progress => self.skill_preview(key),
            Confirm { key } if self.page == Page::Progress => self.confirm_skill(key),
            Trial { key } => {
                let id = key.as_deref().map(|k| self.item_key(k)).transpose()?;
                let view = trial::view_for(&self.state, self.selected_hero, id)?;
                self.open_page(Page::Trial)?;
                self.gear_focus = id;
                Ok(self.reply("trial", view))
            }
            Equip { ref key } | Unequip { ref key } => {
                let id = self.item_key(key)?;
                let stored = self.state.inventory.location(id) == Some(Location::Storage);
                if matches!(request, Equip { .. }) != stored {
                    return Err(STALE.into());
                }
                use guild_systems::roster::company::Change as Personal;
                let command = if self.selected_hero != guild_systems::campaign::FOUNDER {
                    Command::Company(if stored {
                        Personal::Equip(self.selected_hero, id)
                    } else {
                        Personal::Unequip(self.selected_hero, id)
                    })
                } else if stored {
                    Command::Equip(id)
                } else {
                    Command::Unequip(id)
                };
                self.commit(command)?;
                self.stock(
                    Some(id),
                    if stored {
                        "Вещь надета."
                    } else {
                        "Вещь возвращена на склад."
                    },
                )
            }
            Pin { key, pinned } => {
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
            Forge { key } if matches!(self.page, Page::Gear | Page::Bag) => {
                let id = self.visible_item_key(&key)?;
                if !self.state.treasury.progress().forge_unlocked() {
                    return Err("Кузница откроется после первой победы.".into());
                }
                self.workshop(id, None)
            }
            Confirm { key } if self.page == Page::Forge => {
                let preview = self
                    .offers
                    .iter()
                    .find(|(token, _)| token == &key)
                    .map(|&(_, p)| p)
                    .ok_or(STALE)?;
                self.offers.clear();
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
            CompanyPreview { key } if self.page == Page::Map => self.preview_company(key),
            Confirm { key } if self.page == Page::Map => self.confirm_company(key),
            Map if matches!(self.page, Page::Home | Page::Receipt | Page::Map) => self.map_page(),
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
                self.save_room(Playback {
                    speed: speed.try_into()?,
                    paused,
                })?;
                Ok(
                    json!({"ok":true,"page":"tempo_ack","key":self.prefix,"view":{"run":self.run_view()?}}),
                )
            }
            Depart { key, slots } if self.page == Page::Map => {
                let command = atlas::depart(&self.state, &self.prefix, &key, slots)?;
                self.commit(command)?;
                self.start_room()
            }
            Begin if matches!(self.page, Page::Home | Page::Receipt) => {
                self.commit(atlas::begin(&self.state, &self.prefix)?)?;
                self.start_room()
            }
            Finish { key } if self.page == Page::Fight && key == self.prefix => {
                let report = self
                    .arena
                    .as_ref()
                    .and_then(Arena::report)
                    .ok_or("Встреча ещё идёт.")?;
                let point = self.state.active.ok_or(STALE)?;
                let summary = |r: crate::arena::BattleReport| guild_systems::room::Summary {
                    hero_hp: r.hero_hp,
                    damage_taken: r.damage_taken,
                    blocked: r.blocked,
                    brace_blocked: r.brace_blocked,
                    interrupted: r.interrupted,
                    useful: r.useful.counts(),
                };
                let command = if self.state.run().is_some() {
                    let members = self.arena.as_ref().ok_or(STALE)?.member_reports();
                    let school_uses = members.iter().map(|r| r.school_uses).collect();
                    let reports = members
                        .into_iter()
                        .map(|r| (r.hero_id, summary(r)))
                        .collect();
                    let threats = if self.state.trails.rules == guild_systems::room::Rules::Tactics
                    {
                        wire::threat::read(&self.arena.as_ref().ok_or(STALE)?.view())?
                    } else {
                        Vec::new()
                    };
                    Command::TeamReport {
                        school_uses,
                        threats,
                        point,
                        won: report.won,
                        steps: report.steps,
                        reports,
                    }
                } else {
                    Command::Report {
                        point,
                        won: report.won,
                        steps: report.steps,
                        summary: summary(report),
                    }
                };
                self.commit(command)?;
                if self.state.active.is_some() {
                    self.start_room()
                } else {
                    self.receipt()
                }
            }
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
        self.page = page;
        if page == Page::Saves {
            self.selected_hero = guild_systems::campaign::FOUNDER;
        }
        self.bag_offer = None;
        self.sort_offer = None;
        self.skill_offer = None;
        self.company_offer = None;
        self.outfit_offer = None;
        self.profiles.clear();
        self.gear_focus = None;
        self.visible_items.clear();
        self.offers.clear();
        self.arena = None;
        Ok(())
    }

    fn reply(&self, page: &str, view: Value) -> Value {
        let home = if self.profiles.unavailable {
            json!({})
        } else {
            views::home(&self.state)
        };
        let mut reply = json!({"ok":true,"page":page,"home":home});
        reply["view"] = view;
        self.add_personal(&mut reply);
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
        let id = suffix
            .parse::<u128>()
            .ok()
            .and_then(ItemId::new)
            .filter(|id| id.get().to_string() == suffix && self.visible_items.contains(id));
        id.ok_or_else(|| STALE.into())
    }

    fn stock(&mut self, focus: Option<ItemId>, message: &str) -> Result<Value, String> {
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
            gear_page::view_for(&self.state, self.selected_hero, &self.prefix, focus, window)?;
        self.add_outfits(&mut view)?;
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
        view["message"] = message.into();
        Ok(self.reply("progress", view))
    }

    fn workshop(&mut self, id: ItemId, confirmed: Option<String>) -> Result<Value, String> {
        self.open_page(Page::Forge)?;
        self.gear_focus = Some(id);
        let s = &self.state;
        let mut view = smith::view_for(s, self.selected_hero, id, &self.prefix).ok_or(STALE)?;
        for (name, action) in [("sharpen", Action::Sharpen), ("salvage", Action::Salvage)] {
            if let Some(token) = view[name]["token"].as_str() {
                let preview = forge::preview(&s.inventory, &s.treasury, s.revision, id, action)
                    .map_err(|_| STALE)?;
                preview.balance_after().map_err(|_| STALE)?;
                self.offers.push((token.to_string(), preview));
            }
        }
        if let Some(token) = confirmed {
            view["confirmed_token"] = token.into();
            let level = s.inventory.item(id).ok_or(STALE)?.level();
            view["message"] = format!("Заточено до +{level}.").into();
        }
        Ok(self.reply("forge", view))
    }

    fn receipt(&mut self) -> Result<Value, String> {
        let view = views::receipt(&self.state)?;
        self.open_page(Page::Receipt)?;
        Ok(self.reply("receipt", view))
    }

    fn run_view(&self) -> Result<Value, String> {
        views::run(&self.state).ok_or_else(|| STALE.into())
    }

    fn save_room(&mut self, playback: Playback) -> Result<(), String> {
        let point = self.state.active.ok_or(STALE)?;
        let tick = self.arena.as_ref().ok_or(STALE)?.tick();
        self.commit(Command::SaveRoom {
            point,
            tick,
            playback,
        })?;
        Ok(())
    }

    fn start_room(&mut self) -> Result<Value, String> {
        let arena = room::open(&self.state)?;
        self.open_page(Page::Fight)?;
        let mut response = self.reply("fight", arena.view());
        response["key"] = self.prefix.clone().into();
        response["view"]["run"] = self.run_view()?;
        self.arena = Some(arena);
        Ok(response)
    }

    fn commit(&mut self, command: Command) -> Result<bool, String> {
        let Some(mut next) = self
            .state
            .apply(self.state.revision, command)
            .map_err(explain)?
        else {
            return Ok(false);
        };
        // И предшествующий, и новый подтверждаемый исход могут содержать факты,
        // которых больше не будет в поле last после очередной вылазки.
        let mut journal = book::restore(&self.state, next.journal.take());
        book::observe(&self.state, &mut journal);
        book::observe(&next, &mut journal);
        let snapshot = journal.snapshot();
        if !snapshot.rows.is_empty() {
            next.journal = Some(snapshot);
        }
        if let Err(error) = self.store.commit(&self.state, &next) {
            // До разрешения неоднозначности не разрешаем повтор команды,
            // не показываем награду и не считаем выдачу потерянной.
            self.open_page(Page::Home)?;
            match self.store.read() {
                Ok(Some(saved)) => {
                    let message = recover_write(&mut self.state, &next, saved);
                    return Err(format!("{message} {error}"));
                }
                _ => {
                    self.profiles.unavailable = true;
                    return Err(format!(
                        "Запись не подтверждена. Проверьте резерв в списке кампаний. {error}"
                    ));
                }
            }
        }
        self.state = next;
        Ok(true)
    }
}

pub(crate) fn recover_write(current: &mut State, next: &State, saved: State) -> &'static str {
    let message = if &saved == next {
        "Изменение уже есть в сохранении. Проверьте обновлённые данные."
    } else if &saved == current {
        "Изменение не сохранено. Предыдущее состояние восстановлено."
    } else {
        "Копия изменилась в другом окне. Данные обновлены."
    };
    *current = saved;
    message
}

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
