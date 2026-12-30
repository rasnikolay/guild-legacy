//! Формат испытательной копии R02. Чтение R01 остаётся в guild_profiles.
//! Версия фиксирует также правила выдачи. При их смене нужен отдельный читатель.
use guild_core::progression::Weapon;
use guild_profiles::{MAX_BYTES, Snapshot};
use guild_systems::{
    campaign::{Checkpoint, FOUNDER, Outcome, State},
    growth::{PersonalChoice, PersonalProgress},
    ids::ItemId,
    inventory::{
        Equipment, Inventory, IssuedItem, Item, ItemDef, ItemSpec, Property, Quality, Slot, Source,
    },
    treasury::{Amount, Treasury},
};
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};
use std::num::NonZeroU128;

mod atlas;
mod chapters;
mod collections;
mod company;
pub(crate) mod decisions;
mod grants;
mod journal;
mod lands;
pub(crate) mod moments;
mod options;
mod pairs;
mod room;
mod runs;
mod samples;
mod series;
mod skills;
pub(crate) use skills::extended_skills;
mod sorting;
mod specialties;
mod targets;
pub(crate) mod threat;
pub(crate) mod volley;
use guild_systems::grants::{CURRENT, Catalogue};
pub(crate) mod outfits;
use guild_systems::{
    tempo::{Defaults, Playback},
    trails::Trails,
};
use journal::Journal;
#[cfg(feature = "prototypes")]
pub mod crew;
#[cfg(feature = "prototypes")]
pub mod squad;

// Пределы поддерживаемых записей не растут вместе с правилами игры.
pub(crate) mod limits {
    pub const MEMBERS: usize = 3;
    pub const TEAM: usize = 3;
    pub const TEAM_ITEMS: usize = TEAM * super::Slot::COUNT;
    pub const RUNS: usize = 3;
    pub const HISTORY: usize = 3;

    // Писатель текущей версии не должен создавать данные, которые её
    // читатель уже отклоняет. Каждый предел пересматривается отдельно.
    const _: () = assert!(guild_systems::roster::MAX_MEMBERS <= MEMBERS);
    const _: () = assert!(guild_systems::formation::MAX_PARTICIPANTS <= TEAM);
    const _: () = assert!(guild_systems::campaign::runs::MAX_CONCURRENT <= RUNS);
    const _: () = assert!(guild_systems::campaign::runs::HISTORY_DEPTH <= HISTORY);
}
pub(crate) mod policy;
pub(crate) const KIND: &str = "guild-r02-lab";
pub(crate) const FORMAT: u32 = 7;
pub(crate) const EXTENDED_FORMAT: u32 = 8;
const INVALID: &str = "Неверная структура пробного снимка";
const BAD_ITEM: &str = "Некорректные данные имущества";
pub(crate) const TOO_LARGE: &str = "Пробный снимок превышает 1 МиБ";

fn pair(weapon: Weapon) -> (u64, u32) {
    (weapon.id.0.get(), weapon.damage.get())
}

/// Snapshot уже проверил старую выдачу с тем же основателем и заполнил пропуски v1/v2.
pub fn migrate(snapshot: &Snapshot) -> Result<State, String> {
    let campaign = snapshot.campaign();
    let founder = campaign.founder();
    let route = campaign.expedition();
    let blade = pair(founder.equipped());
    let storage = founder.storage().iter().copied().map(pair);
    let (mut inventory, reward) = match route.last().and_then(|last| last.reward) {
        Some(award) => {
            let id = award.weapon.id.0.get();
            let inventory = Inventory::migrate_with_reward(FOUNDER, blade, storage, id)
                .map_err(|_| BAD_ITEM)?;
            let issued = inventory
                .item(ItemId::new(id.into()).ok_or(BAD_ITEM)?)
                .ok_or(BAD_ITEM)?
                .issued();
            (inventory, Some(issued))
        }
        None => (
            Inventory::migrate(FOUNDER, blade, storage).map_err(|_| BAD_ITEM)?,
            None,
        ),
    };
    inventory.ensure_starter_blade().map_err(|_| BAD_ITEM)?;
    let mut state = State {
        campaign: campaign.id(),
        journal: None,
        trails: Trails::default(),
        story: campaign.story().into(),
        guild: campaign.guild_name().into(),
        founder: campaign.founder_name().into(),
        revision: snapshot.revision(),
        treasury: Treasury::from_validated_v3(route.gold()).map_err(|_| "Ошибка переноса казны")?,
        progress: PersonalProgress::from_legacy(founder.total_experience()),
        skills: Default::default(),
        circle: Default::default(),
        sort_rules: Default::default(),
        sort_history: Default::default(),
        loadouts: outfits::restore(Vec::new(), &inventory)?,
        inventory,
        active: route.active().map(|point| Checkpoint {
            attempt: point.attempt,
            encounter: point.encounter,
            completed_steps: point.completed_steps,
        }),
        last: route.last().map(|last| Outcome {
            attempt: last.attempt,
            encounter: last.encounter,
            steps: last.steps,
            reward,
            salvaged: false,
        }),
    };
    state.trails.history = state.legacy_history()?;
    if state.last.is_some_and(|end| end.reward.is_none()) {
        state.trails.loss = CURRENT.latest(0, 0);
    }
    state.sort_history = guild_systems::sorting::History::new(
        guild_systems::sorting::automatic::stock(&state).last_attempt,
    );
    state.validate()?;
    Ok(state)
}

#[derive(Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
struct Envelope {
    kind: String,
    format: u32,
    body: Body,
    checksum: String,
}

// Порядок полей входит в контрольную сумму. В R02 gear хранит вещи основателя.
// Короткие группы оставляют место для счётчика даже у снимка v3 ровно в 1 МиБ.
#[derive(Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
struct Body {
    #[serde(rename = "id")]
    campaign: String,
    story: String,
    guild: String,
    founder: String,
    revision: u64,
    funds: (u64, u64, u64),
    growth: (u64, Option<Choice>),
    counter: String,
    gear: Vec<SavedItem>,
    storage: Vec<SavedItem>,
    route: (Option<Point>, Option<ResultRecord>),
    #[serde(
        default,
        skip_serializing_if = "Option::is_none",
        deserialize_with = "journal::present"
    )]
    journal: Option<Journal>,
    #[serde(
        default,
        skip_serializing_if = "Option::is_none",
        deserialize_with = "chapters::present"
    )]
    chapters: Option<chapters::Saved>,
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    chapter_battles: Vec<(u64, u64)>,
    #[serde(
        default,
        skip_serializing_if = "Option::is_none",
        deserialize_with = "collections::present"
    )]
    collections: Option<collections::Saved>,
    #[serde(
        default,
        skip_serializing_if = "Option::is_none",
        deserialize_with = "lands::present"
    )]
    lands: Option<lands::Saved>,
    #[serde(default, skip_serializing_if = "SavedTrails::empty")]
    trails: SavedTrails,
    #[serde(default, skip_serializing_if = "SavedTempo::empty")]
    tempo: SavedTempo,
    #[serde(
        default,
        skip_serializing_if = "Option::is_none",
        deserialize_with = "present_run"
    )]
    run_tempo: Option<SavedRun>,
    #[serde(
        default,
        skip_serializing_if = "Vec::is_empty",
        deserialize_with = "outfits::present"
    )]
    loadouts: Vec<outfits::SavedOwner>,
    #[serde(
        default,
        skip_serializing_if = "Option::is_none",
        deserialize_with = "grants::present"
    )]
    grants: Option<grants::SavedHistory>,
    #[serde(
        default,
        skip_serializing_if = "Option::is_none",
        deserialize_with = "sorting::present"
    )]
    sorting: Option<sorting::SavedSort>,
    #[serde(
        default,
        skip_serializing_if = "Option::is_none",
        deserialize_with = "skills::present"
    )]
    skills: Option<skills::SavedBook>,
    #[serde(
        default,
        skip_serializing_if = "Option::is_none",
        deserialize_with = "room::present"
    )]
    room: Option<room::SavedRoom>,
    #[serde(
        default,
        skip_serializing_if = "Option::is_none",
        deserialize_with = "room::battle"
    )]
    battle: Option<room::SavedBattle>,
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    companions: Vec<company::Companion>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    team: Option<company::Team>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    atlas: Option<atlas::Atlas>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    plans: Option<atlas::Plans>,
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    threats: Vec<threat::SavedThreat>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    schools: Option<skills::SavedSchools>,
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    school_uses: Vec<[u32; 2]>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    runs: Option<runs::Runs>,
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    previous: Vec<runs::Report>,
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    returns: Vec<sorting::SavedReturn>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    series: Option<series::SavedSeries>,
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    breaks: Vec<(u64, Option<u64>)>,
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    targets: Vec<targets::Saved>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    specialties: Option<specialties::Saved>,
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    shield_bonus: Vec<(u64, Vec<u32>)>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    preset: Option<crate::company::preset::SavedPlan>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    support: Option<crate::company::support::SavedSupport>,
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    support_runs: Vec<(u64, u8)>,
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    healing: Vec<(u64, Vec<[u64; 4]>)>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    workshop: Option<(u64, bool, bool)>,
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    contracts: Vec<(u64, crate::contracts::Contract)>,
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    bonuses: Vec<crate::bonus::Saved>,
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    decisions: Vec<decisions::Saved>,
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    volleys: Vec<(u64, volley::Saved)>,
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    retries: Vec<(u64, u64)>,
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    moments: Vec<(u64, moments::Saved)>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    focus_id: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    tracking: Option<crate::company::income::Tracking>,
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    until_focus: Vec<(u64, String)>,
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    until_personal: Vec<(u64, u64, String)>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pairs: Option<pairs::Saved>,
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    samples: Vec<samples::Saved>,
    #[serde(default, skip_serializing_if = "std::ops::Not::not")]
    storage_hold: bool,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    reserves: Option<options::Saved>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    reactions: Option<options::Saved>,
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    battle_sets: Vec<(u64, u64, [u8; 5])>,
    #[serde(
        default,
        skip_serializing_if = "Option::is_none",
        deserialize_with = "present_circle"
    )]
    circle: Option<SavedCircle>,
}

#[derive(Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
struct SavedCircle {
    ranks: Vec<(u16, u8)>,
    level: u8,
    metal: u8,
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    payouts: Vec<(u64, u64)>,
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    series: Vec<(u64, u64)>,
}

fn present_circle<'de, D: serde::Deserializer<'de>>(d: D) -> Result<Option<SavedCircle>, D::Error> {
    SavedCircle::deserialize(d).map(Some)
}

#[derive(Serialize, Deserialize)]
struct SavedTempo(u8, u8);

impl Default for SavedTempo {
    fn default() -> Self {
        Self::capture(Defaults::default())
    }
}

impl SavedTempo {
    fn capture(settings: Defaults) -> Self {
        Self(settings.new as u8, settings.cleared as u8)
    }

    fn empty(&self) -> bool {
        let initial = Self::default();
        self.0 == initial.0 && self.1 == initial.1
    }
}

#[derive(Serialize, Deserialize)]
struct SavedRun(u8, bool);

impl From<Playback> for SavedRun {
    fn from(run: Playback) -> Self {
        Self(run.speed as u8, run.paused)
    }
}

fn present_run<'de, D: serde::Deserializer<'de>>(d: D) -> Result<Option<SavedRun>, D::Error> {
    SavedRun::deserialize(d).map(Some)
}

// Даже порядок полей участвует в контрольной сумме старого снимка.
// Пустая история не добавляет байтов, null не заменяет отсутствие поля.
#[derive(Default, Serialize, Deserialize)]
struct SavedTrails(u8, u8, [u64; 2], [u64; 3]);

impl SavedTrails {
    fn empty(&self) -> bool {
        self.0 == 0 && self.1 == 0 && self.2 == [0; 2] && self.3 == [0; 3]
    }
    #[cfg(any(test, feature = "prototypes"))]
    fn capture(t: &Trails) -> Self {
        Self(
            t.current,
            t.last,
            [1, 2].map(|r| t.completed(r, 0).unwrap_or_default()),
            [0, 1, 2].map(|r| t.records.get(&(r, 0)).copied().unwrap_or_default()),
        )
    }
    fn with_tempo(&self, tempo: SavedTempo, run: Option<SavedRun>) -> Result<Trails, &'static str> {
        Ok(Trails {
            defaults: Defaults {
                new: tempo.0.try_into()?,
                cleared: tempo.1.try_into()?,
            },
            playback: match run {
                Some(SavedRun(speed, paused)) => Some(Playback {
                    speed: speed.try_into()?,
                    paused,
                }),
                None => None,
            },
            ..self.restore()
        })
    }

    fn restore(&self) -> Trails {
        Trails {
            current: self.0,
            last: self.1,
            records: self
                .3
                .into_iter()
                .enumerate()
                .filter(|(_, n)| *n != 0)
                .map(|(r, n)| ((r as u8, 0), n))
                .collect(),
            ..Default::default()
        }
    }
}

#[derive(Serialize, Deserialize)]
struct Point(u64, u8, u64);

#[derive(Serialize, Deserialize)]
struct ResultRecord(u64, u8, u64, Option<Issue>, bool);

#[derive(Serialize, Deserialize)]
struct Choice(#[serde(with = "SavedChoice")] PersonalChoice);

#[derive(Serialize, Deserialize)]
#[serde(remote = "PersonalChoice")]
enum SavedChoice {
    Attack,
    Health,
}

#[derive(Serialize, Deserialize)]
#[serde(untagged)]
enum SavedItem {
    // Старые представления нужны в том числе для проверки суммы до переноса.
    Pair(u64, u32),
    Full(Issue, u8, bool),
    // 0..3 — уровень. 4..7 — тот же уровень закреплённой вещи. Отмена
    // закрепления не должна увеличивать длину строки у предельного снимка.
    Ranked(Issue, u8),
    // Чередуем номера и значения без скобок вокруг каждой прежней пары.
    Series(Vec<u64>),
}

#[derive(Serialize, Deserialize)]
struct Issue(
    String,
    #[serde(with = "Definition")] ItemDef,
    u32,
    #[serde(with = "Grade")] Quality,
    Option<Effect>,
    #[serde(with = "Origin")] Source,
);

#[derive(Serialize, Deserialize)]
#[serde(remote = "ItemDef")]
enum Definition {
    StarterBlade,
    LegacyBlade,
    Blade,
    Chest,
    Gloves,
    Boots,
    Helm,
    Belt,
    Cloak,
    Amulet,
    Offhand,
    Bracers,
    Shoulders,
    Brooch,
    Ring,
    Seal,
    Relic,
}

#[derive(Serialize, Deserialize)]
#[serde(remote = "Quality")]
enum Grade {
    Gray,
    Green,
    Blue,
}

#[derive(Serialize, Deserialize)]
struct Effect(#[serde(with = "SavedProperty")] Property);

#[derive(Serialize, Deserialize)]
#[serde(remote = "Property")]
enum SavedProperty {
    Group(u32),
    Shield(u32),
}

#[derive(Serialize, Deserialize)]
#[serde(remote = "Source")]
enum Origin {
    Starter,
    Legacy,
    Route,
    Collection(u8),
}

// Для u128 используем строки, без знака, ведущих нулей и перехода через f64.
fn number(text: &str) -> Result<NonZeroU128, &'static str> {
    if text.starts_with('0') || !text.bytes().all(|c| c.is_ascii_digit()) {
        return Err(INVALID);
    }
    text.parse().map_err(|_| INVALID)
}

fn item_id(text: &str) -> Result<ItemId, &'static str> {
    ItemId::new(number(text)?.get()).ok_or(BAD_ITEM)
}

impl From<IssuedItem> for Issue {
    fn from(item: IssuedItem) -> Self {
        Self(
            item.id.get().to_string(),
            item.spec.def,
            item.spec.base,
            item.spec.quality,
            item.spec.property.map(Effect),
            item.source,
        )
    }
}

impl Issue {
    fn restore(self) -> Result<IssuedItem, &'static str> {
        let Self(id, def, base, quality, property, source) = self;
        Ok(IssuedItem {
            id: item_id(&id)?,
            spec: ItemSpec {
                def,
                base,
                quality,
                property: property.map(|effect| effect.0),
            },
            source,
        })
    }

    // Даже если самой вещи уже нет, исходная выдача обязана быть допустимой на +0.
    fn reward(self) -> Result<IssuedItem, &'static str> {
        // Итоги обычных вылазок и история разбора их наград не выдают части глав.
        if matches!(self.5, Source::Collection(_)) {
            return Err(BAD_ITEM);
        }
        Item::restore(self.restore()?, 0, false)
            .map(|item| item.issued())
            .map_err(|_| BAD_ITEM)
    }
}

// В прежних файлах для уровня есть только два младших бита. Расширить
// шкалу в этом писателе нельзя: +4 прочитается как закрепление уровня 0.
const LEVEL_MASK: u8 = 3;
const PINNED: u8 = 4;
const REFORGED: u8 = 8;
const SECOND_RING: u8 = 16;
const _: () = assert!(guild_systems::inventory::MAX_LEVEL <= LEVEL_MASK);

impl From<&Item> for SavedItem {
    fn from(item: &Item) -> Self {
        let issued = item.issued();
        if issued.source == Source::Legacy
            && issued.spec.def == ItemDef::LegacyBlade
            && item.level() == 0
            && !item.pinned()
            && let Ok(id) = u64::try_from(issued.id.get())
        {
            return Self::Pair(id, issued.spec.base);
        }
        Self::Ranked(
            issued.into(),
            item.level()
                + PINNED * u8::from(item.pinned())
                + REFORGED * u8::from(item.reforged())
                + SECOND_RING * u8::from(item.slot() == Slot::Ring2),
        )
    }
}

impl SavedItem {
    fn restore(self) -> Result<Item, &'static str> {
        match self {
            Self::Pair(id, base) => Item::restore(
                IssuedItem {
                    id: ItemId::new(id.into()).ok_or(BAD_ITEM)?,
                    spec: ItemSpec {
                        def: ItemDef::LegacyBlade,
                        base,
                        quality: Quality::Gray,
                        property: None,
                    },
                    source: Source::Legacy,
                },
                0,
                false,
            ),
            Self::Full(issue, level, pinned) => Item::restore(issue.restore()?, level, pinned),
            Self::Ranked(issue, code @ 0..=31) => {
                let item = Item::restore_with_reforge(
                    issue.restore()?,
                    code & LEVEL_MASK,
                    code & PINNED != 0,
                    code & REFORGED != 0,
                );
                if code & SECOND_RING != 0 {
                    item.and_then(|i| i.at_slot(Slot::Ring2))
                } else {
                    item
                }
            }
            Self::Ranked(..) | Self::Series(..) => return Err(BAD_ITEM),
        }
        .map_err(|_| BAD_ITEM)
    }
}

fn stock(items: &[Item]) -> Vec<SavedItem> {
    let mut result = Vec::new();
    let mut pairs = Vec::<u64>::new();
    let flush = |result: &mut Vec<SavedItem>, pairs: &mut Vec<u64>| match pairs.as_slice() {
        [] => (),
        [id, base] => {
            result.push(SavedItem::Pair(*id, *base as u32));
            pairs.clear();
        }
        _ => result.push(SavedItem::Series(std::mem::take(pairs))),
    };
    for item in items {
        match SavedItem::from(item) {
            SavedItem::Pair(id, base) => pairs.extend([id, u64::from(base)]),
            other => {
                flush(&mut result, &mut pairs);
                result.push(other);
            }
        }
    }
    flush(&mut result, &mut pairs);
    result
}

fn unpack(rows: Vec<SavedItem>) -> Result<Vec<Item>, &'static str> {
    let mut items = Vec::new();
    for row in rows {
        if let SavedItem::Series(numbers) = row {
            let (pairs, rest) = numbers.as_chunks::<2>();
            if pairs.len() < 2 || !rest.is_empty() {
                return Err(BAD_ITEM);
            }
            for &[id, damage] in pairs {
                let base = u32::try_from(damage).map_err(|_| BAD_ITEM)?;
                items.push(SavedItem::Pair(id, base).restore()?);
            }
        } else {
            items.push(row.restore()?);
        }
    }
    Ok(items)
}

fn support_runs(state: &State) -> Vec<(u64, u8)> {
    state
        .trails
        .company
        .runs
        .keys()
        .filter(|&&id| state.support_run(id))
        .map(|&id| (id, 8))
        .collect()
}

impl Body {
    fn capture(state: &State) -> Result<Self, &'static str> {
        let mut heroes = state.inventory.heroes();
        let (owner, gear) = heroes.next().ok_or(BAD_ITEM)?;
        if owner != FOUNDER {
            return Err(BAD_ITEM);
        }
        let Amount { gold, metal } = state.treasury.balance();
        Ok(Self {
            campaign: state.campaign.to_string(),
            story: state.story.clone(),
            guild: state.guild.clone(),
            founder: state.founder.clone(),
            revision: state.revision,
            funds: (gold, metal, state.treasury.wins()),
            growth: (
                state.progress.total_experience(),
                state.progress.choice().map(Choice),
            ),
            counter: state.inventory.last_item_id().get().to_string(),
            gear: gear.items().map(SavedItem::from).collect(),
            companions: company::capture(state)?,
            team: company::team(state),
            storage: stock(state.inventory.storage()),
            route: (
                state
                    .active
                    .map(|p| Point(p.attempt, p.encounter, p.completed_steps)),
                state.last.map(|r| {
                    ResultRecord(
                        r.attempt,
                        r.encounter,
                        r.steps,
                        r.reward.map(Issue::from),
                        r.salvaged,
                    )
                }),
            ),
            journal: state.journal.as_ref().map(Journal::capture).transpose()?,
            chapters: chapters::Saved::capture(&state.trails.chapters),
            collections: collections::capture(&state.inventory),
            chapter_battles: state
                .skills
                .chapter_battles
                .iter()
                .map(|(hero, &n)| (hero.get(), n))
                .collect(),
            lands: lands::Saved::capture(state.trails.lands),
            trails: SavedTrails::default(),
            atlas: Some(atlas::Atlas::capture(&state.trails)),
            plans: atlas::Plans::capture(state),
            runs: runs::Runs::capture(state),
            previous: state
                .trails
                .company
                .previous
                .iter()
                .map(runs::Report::capture)
                .collect(),
            returns: sorting::returns(state),
            series: series::SavedSeries::capture(state)?,
            breaks: state.trails.company.series.breaks.clone(),
            targets: targets::capture(state),
            specialties: specialties::capture(state),
            pairs: pairs::capture(state),
            samples: samples::capture(state)?,
            storage_hold: state.trails.company.storage_hold,
            reserves: options::Kind::Reserve.capture(state),
            reactions: options::Kind::Reaction.capture(state),
            battle_sets: state
                .trails
                .company
                .belts
                .iter()
                .map(|(&(n, hero), &slots)| (n, hero.get(), slots))
                .collect(),
            support: crate::company::support::capture(&state.skills),
            support_runs: support_runs(state),
            decisions: decisions::capture(state)?,
            volleys: volley::capture(state)?,
            moments: moments::capture(state)?,
            tracking: tracking(state)?,
            retries: state
                .trails
                .company
                .retries
                .iter()
                .map(|(&n, &origin)| (n, origin))
                .collect(),
            until_personal: state
                .trails
                .company
                .series
                .orders
                .iter()
                .filter_map(|(&n, o)| {
                    let goal = o.until_personal?;
                    Some((n, goal.hero.get(), goal.milestone.id().to_owned()))
                })
                .collect(),
            until_focus: state
                .trails
                .company
                .series
                .orders
                .iter()
                .filter_map(|(&n, o)| Some((n, o.until_focus?.id().to_owned())))
                .collect(),
            focus_id: state.trails.company.focus.map(|r| r.id().to_owned()),
            bonuses: crate::bonus::capture(state)?,
            contracts: crate::contracts::capture(state)?,
            workshop: {
                let w = state.trails.company.workshop;
                (w != Default::default()).then_some((w.alloy, w.plan_escort, w.plan_mining))
            },
            healing: state
                .trails
                .company
                .healing
                .iter()
                .map(|(&n, row)| (n, row.clone()))
                .collect(),
            preset: state
                .trails
                .company
                .preset
                .as_ref()
                .map(crate::company::preset::capture),
            shield_bonus: state
                .trails
                .company
                .shield_bonus
                .iter()
                .map(|(&n, row)| (n, row.clone()))
                .collect(),
            threats: state
                .trails
                .company
                .threats
                .iter()
                .map(Into::into)
                .collect(),
            tempo: SavedTempo::capture(state.trails.defaults),
            run_tempo: state.trails.playback.map(SavedRun::from),
            grants: Some(grants::SavedHistory::capture(&state.trails.history)),
            sorting: sorting::capture_campaign(state)?,
            school_uses: state.trails.company.school_uses.clone(),
            schools: skills::capture_schools(&state.skills),
            skills: skills::capture(&state.skills, &state.loadouts),
            circle: (!state.circle.is_empty()).then(|| SavedCircle {
                ranks: state.circle.ranks().collect(),
                level: state.circle.attuned(),
                metal: state.circle.metal_parts(),
                payouts: state.circle.payouts().collect(),
                series: state.circle.series().collect(),
            }),
            room: room::capture(&state.trails),
            battle: state.trails.last_battle.map(Into::into),
            loadouts: if outfits::extended(state) {
                outfits::capture_for(&state.loadouts, Slot::COUNT)
            } else if outfits::implicit(state) {
                Vec::new()
            } else {
                outfits::capture_for(&state.loadouts, outfits::LEGACY_COUNT)
            },
        })
    }

    #[cfg(test)]
    fn restore(self) -> Result<State, String> {
        self.restore_in(CURRENT)
    }

    fn restore_in(self, catalogue: Catalogue<'_>) -> Result<State, String> {
        let (gold, metal, wins) = self.funds;
        let (xp, choice) = self.growth;
        let (active, last) = self.route;
        let gear = self
            .gear
            .into_iter()
            .map(SavedItem::restore)
            .collect::<Result<Vec<_>, _>>()?;
        let equipment = Equipment::restore(gear.into_iter().map(|item| (item.slot(), item)))
            .map_err(|_| BAD_ITEM)?;
        let storage = unpack(self.storage)?;
        let (companions, equipment) = company::restore(self.companions, equipment)?;
        let mut inventory = Inventory::restore(item_id(&self.counter)?, equipment, storage)
            .map_err(|_| BAD_ITEM)?;
        collections::restore(self.collections, &mut inventory)?;
        let mut state = State {
            campaign: number(&self.campaign)?,
            journal: self.journal.map(Journal::restore).transpose()?,
            trails: self.trails.with_tempo(self.tempo, self.run_tempo)?,
            story: self.story,
            guild: self.guild,
            founder: self.founder,
            revision: self.revision,
            treasury: Treasury::from_validated(Amount { gold, metal }, wins),
            progress: PersonalProgress::restore(xp, choice.map(|c| c.0))
                .map_err(|_| "Некорректные данные развития")?,
            skills: Default::default(),
            circle: match self.circle {
                Some(SavedCircle {
                    ranks,
                    level,
                    metal,
                    payouts,
                    series,
                }) => guild_systems::circle::Circle::restore_with_receipts(
                    &ranks, level, metal, wins, &payouts, &series,
                )?,
                None => Default::default(),
            },
            sort_rules: Default::default(),
            sort_history: Default::default(),
            loadouts: outfits::restore(self.loadouts, &inventory)?,
            inventory,
            active: active.map(|Point(attempt, encounter, completed_steps)| Checkpoint {
                attempt,
                encounter,
                completed_steps,
            }),
            last: match last {
                Some(ResultRecord(attempt, encounter, steps, reward, salvaged)) => Some(Outcome {
                    attempt,
                    encounter,
                    steps,
                    reward: reward.map(Issue::reward).transpose()?,
                    salvaged,
                }),
                None => None,
            },
        };
        if let Some((alloy, plan_escort, plan_mining)) = self.workshop {
            if alloy == 0 && !plan_escort && !plan_mining {
                return Err(INVALID.into());
            }
            state.trails.company.workshop = guild_systems::forge::workshop::Workshop {
                alloy,
                plan_escort,
                plan_mining,
            };
        }
        state.trails.chapters = self
            .chapters
            .map(chapters::Saved::restore)
            .transpose()?
            .unwrap_or_default();
        state.trails.lands = self
            .lands
            .map(lands::Saved::restore)
            .transpose()?
            .unwrap_or_default();
        state.trails.company.companions = companions;
        company::restore_team(self.team, &mut state)?;
        state.trails.last_battle = self.battle.map(Into::into);
        room::restore(self.room, &mut state.trails)?;
        state.skills = skills::restore(self.skills, &mut state.loadouts, &state.inventory)?;
        if self.chapter_battles.len() > state.skills.heroes.len() {
            return Err(INVALID.into());
        }
        for (id, count) in self.chapter_battles {
            let hero = guild_systems::ids::HeroId::new(id).ok_or(INVALID)?;
            if state.skills.chapter_battles.insert(hero, count).is_some() {
                return Err(INVALID.into());
            }
        }
        skills::restore_schools(&mut state.skills, self.schools)?;
        crate::company::support::restore(&mut state.skills, self.support)?;

        state.trails.history = if let Some(atlas) = self.atlas {
            if !self.trails.empty() {
                return Err(INVALID.into());
            }
            atlas.restore(&mut state.trails)?;
            if self.threats.len() > limits::TEAM {
                return Err(INVALID.into());
            }
            state.trails.company.school_uses = self.school_uses;
            state.trails.company.threats = self.threats.into_iter().map(Into::into).collect();
            if let Some(plans) = self.plans {
                plans.restore(&mut state.trails)?;
            }
            self.grants.ok_or(INVALID)?.restore()?
        } else {
            self.trails.history(
                self.grants,
                wins,
                &mut state.trails,
                state.last,
                state.active.is_some(),
            )?
        };
        if let Some(runs) = self.runs {
            runs.restore(&mut state)?;
        }
        if self.previous.len() >= limits::HISTORY {
            return Err(INVALID.into());
        }
        state.trails.company.previous = self
            .previous
            .into_iter()
            .map(|r| r.restore(&state))
            .collect::<Result<_, _>>()?;
        crate::bonus::restore(&mut state, self.bonuses)?;
        if let Some(series) = self.series {
            series.restore(&mut state)?;
        }
        state.trails.company.series.breaks = self.breaks;
        targets::restore(&mut state, self.targets)?;
        specialties::restore(&mut state, self.specialties)?;
        pairs::restore(&mut state, self.pairs)?;
        options::restore_sets(&mut state, self.battle_sets)?;
        options::Kind::Reserve.restore(&mut state, self.reserves)?;
        options::Kind::Reaction.restore(&mut state, self.reactions)?;
        if self.support_runs != support_runs(&state) {
            return Err(INVALID.into());
        }
        for (n, row) in self.healing {
            if state.trails.company.healing.insert(n, row).is_some() {
                return Err(INVALID.into());
            }
        }
        for (n, row) in self.shield_bonus {
            if state.trails.company.shield_bonus.insert(n, row).is_some() {
                return Err(INVALID.into());
            }
        }
        (state.sort_rules, state.sort_history) =
            sorting::restore_campaign(self.sorting, self.returns, &state)?;
        state.trails.company.preset = self
            .preset
            .map(|p| crate::company::preset::restore(p, &state))
            .transpose()?;
        crate::contracts::restore(&mut state, self.contracts)?;
        crate::bonus::capture(&state)?;
        for (n, origin) in self.retries {
            if state.trails.company.retries.insert(n, origin).is_some() {
                return Err(INVALID.into());
            }
        }
        for (n, v) in self.volleys {
            volley::record(&mut state, n, v)?;
        }
        for (n, moment) in self.moments {
            moments::record(&mut state, n, moment)?;
        }
        for (n, facts) in self.decisions {
            decisions::record(&mut state, n, &facts)?;
        }
        state.trails.company.focus = self
            .focus_id
            .map(|id| guild_systems::skills::focus::Research::parse(&id).ok_or(INVALID))
            .transpose()?;
        for (n, hero, id) in self.until_personal {
            use guild_systems::{
                ids::HeroId,
                skills::milestones::{Goal, Milestone},
            };
            let o = state
                .trails
                .company
                .series
                .orders
                .get_mut(&n)
                .ok_or(INVALID)?;
            if o.until_personal.is_some() {
                return Err(INVALID.into());
            }
            o.until_personal = Some(Goal {
                hero: HeroId::new(hero).ok_or(INVALID)?,
                milestone: Milestone::parse(&id).ok_or(INVALID)?,
            });
        }
        for (n, id) in self.until_focus {
            let order = state
                .trails
                .company
                .series
                .orders
                .get_mut(&n)
                .ok_or(INVALID)?;
            if order.until_focus.is_some() {
                return Err(INVALID.into());
            }
            order.until_focus =
                Some(guild_systems::skills::focus::Research::parse(&id).ok_or(INVALID)?);
        }
        if self.storage_hold && state.active.is_none() && state.trails.company.bonuses.is_empty() {
            return Err(INVALID.into());
        }
        state.trails.company.storage_hold = self.storage_hold;
        samples::restore(&mut state, self.samples)?;
        series::check_links(&state)?;
        if let Some(plan) = self.tracking {
            set_tracking(&mut state, plan)?;
        }
        state.validate_in(catalogue)?;
        Ok(state)
    }

    fn checksum(&self) -> Result<String, &'static str> {
        let bytes = serde_json::to_vec(self).map_err(|_| INVALID)?;
        Ok(format!("{:x}", Sha256::digest(bytes)))
    }
}

pub(crate) fn tracking(
    s: &State,
) -> Result<Option<crate::company::income::Tracking>, &'static str> {
    let Some(bytes) = &s.trails.company.tracking else {
        return Ok(None);
    };
    let plan: crate::company::income::Tracking =
        serde_json::from_slice(bytes).map_err(|_| INVALID)?;
    plan.validate(s)?;
    Ok(Some(plan))
}
pub(crate) fn set_tracking(
    s: &mut State,
    plan: crate::company::income::Tracking,
) -> Result<(), &'static str> {
    plan.validate(s)?;
    s.trails.company.tracking = Some(serde_json::to_vec(&plan).map_err(|_| INVALID)?);
    Ok(())
}

pub fn encode(state: &State) -> Result<Vec<u8>, String> {
    encode_in(state, CURRENT)
}

fn encode_in(state: &State, catalogue: Catalogue<'_>) -> Result<Vec<u8>, String> {
    state.validate_in(catalogue)?;
    let body = Body::capture(state)?;
    let envelope = Envelope {
        kind: KIND.into(),
        format: write_format(state),
        checksum: body.checksum()?,
        body,
    };
    let bytes = serde_json::to_vec(&envelope).map_err(|_| INVALID)?;
    if bytes.len() > MAX_BYTES {
        return Err(TOO_LARGE.into());
    }
    Ok(bytes)
}

pub fn decode(bytes: &[u8]) -> Result<State, String> {
    decode_in(bytes, CURRENT)
}

pub(crate) fn write_format(state: &State) -> u32 {
    if outfits::extended(state) {
        EXTENDED_FORMAT
    } else {
        FORMAT
    }
}

#[derive(Deserialize)]
pub(crate) struct Header {
    pub kind: String,
    pub format: u32,
}

pub(crate) fn read_header(bytes: &[u8]) -> Option<Header> {
    if bytes.len() > MAX_BYTES {
        return None;
    }
    serde_json::from_slice(bytes).ok()
}

pub(crate) fn supported(format: u32) -> bool {
    matches!(format, 4 | 6 | FORMAT | EXTENDED_FORMAT)
}

pub(crate) fn version(bytes: &[u8]) -> Option<u32> {
    read_header(bytes)
        .filter(|h| h.kind == KIND)
        .map(|h| h.format)
}

fn decode_in(bytes: &[u8], catalogue: Catalogue<'_>) -> Result<State, String> {
    if bytes.len() > MAX_BYTES {
        return Err(TOO_LARGE.into());
    }
    let envelope: Envelope = serde_json::from_slice(bytes).map_err(|_| INVALID)?;
    if envelope.kind != KIND || !supported(envelope.format) {
        return Err("Неизвестный формат пробного снимка".into());
    }
    if envelope.checksum != envelope.body.checksum()? {
        return Err("Контрольная сумма пробного снимка не совпадает".into());
    }
    // До проверки суммы не меняем длину прежних наборов. В v8 даже пустые
    // дополнительные места учитываются при расчёте контрольной суммы.
    let extended = envelope.format == EXTENDED_FORMAT;
    if !extended && envelope.body.collections.is_some() {
        return Err(BAD_ITEM.into());
    }
    outfits::check_width(&envelope.body.loadouts, extended)?;
    if envelope.format < FORMAT
        && (envelope.body.lands.is_some()
            || envelope
                .body
                .skills
                .as_ref()
                .is_some_and(skills::SavedBook::has_extension)
            || envelope.body.chapters.is_some()
            || !envelope.body.chapter_battles.is_empty()
            || envelope.body.storage_hold
            || envelope.body.preset.is_some()
            || envelope.body.workshop.is_some()
            || !envelope.body.contracts.is_empty()
            || !envelope.body.bonuses.is_empty()
            || !envelope.body.decisions.is_empty()
            || !envelope.body.volleys.is_empty()
            || !envelope.body.moments.is_empty()
            || !envelope.body.retries.is_empty()
            || envelope.body.focus_id.is_some()
            || envelope.body.tracking.is_some()
            || !envelope.body.until_focus.is_empty()
            || !envelope.body.until_personal.is_empty()
            || envelope.body.support.is_some()
            || !envelope.body.support_runs.is_empty()
            || !envelope.body.healing.is_empty()
            || !envelope.body.shield_bonus.is_empty()
            || envelope.body.specialties.is_some()
            || envelope.body.pairs.is_some()
            || !envelope.body.samples.is_empty()
            || envelope.body.reserves.is_some()
            || !envelope.body.battle_sets.is_empty()
            || envelope.body.circle.is_some()
            || envelope.body.reactions.is_some()
            || !envelope.body.targets.is_empty()
            || !envelope.body.breaks.is_empty()
            || envelope.body.series.is_some()
            || !envelope.body.previous.is_empty()
            || !envelope.body.returns.is_empty()
            || envelope.body.runs.is_some()
            || envelope.body.schools.is_some()
            || !envelope.body.school_uses.is_empty()
            || envelope.body.plans.is_some()
            || !envelope.body.threats.is_empty())
    {
        return Err(INVALID.into());
    }
    let mut state = match (envelope.format, envelope.body.grants.is_some()) {
        (4, false)
            if envelope.body.sorting.is_none()
                && envelope.body.skills.is_none()
                && envelope.body.room.is_none()
                && envelope.body.battle.is_none()
                && envelope.body.companions.is_empty()
                && envelope.body.team.is_none()
                && envelope.body.atlas.is_none() =>
        {
            envelope.body.restore_in(CURRENT)
        }
        (6, true) if envelope.body.atlas.is_none() => envelope.body.restore_in(CURRENT),
        (FORMAT | EXTENDED_FORMAT, true) if envelope.body.atlas.is_some() => {
            envelope.body.restore_in(catalogue)
        }
        _ => Err(INVALID.into()),
    }?;
    if extended {
        state.inventory.retain_extension();
    } else if state.inventory.extended() {
        return Err(BAD_ITEM.into());
    }
    Ok(state)
}

#[cfg(test)]
mod equipment_tests;
#[cfg(test)]
mod journal_tests;
#[cfg(test)]
mod tests;

#[cfg(test)]
mod tempo_tests;
