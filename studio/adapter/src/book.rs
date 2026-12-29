//! Данные для Journal.present. Хранилище журнала принадлежит кампании.
//! Только observe добавляет факты, чтение не изменяет историю.
use guild_core::{expedition::ENCOUNTERS, route};
use guild_systems::{
    bestiary::{Bestiary, Catalog, Code, Confirmed, Entry, Evidence, Observation, Snapshot},
    campaign::{FOUNDER, Outcome, State},
    drops::atlas_data::{self, Departure, Offer},
    grants::{Grant, Key},
    inventory::{ItemDef, ItemSpec, Quality, Source},
};
use serde_json::{Value, json};
use std::sync::LazyLock;

pub(crate) mod shift;

const ENEMY: Code = Code::MIN;
const WEAPON: Code = Code::new(2).unwrap();
const SUPPLY: Code = Code::new(3).unwrap();
const SHIFT: Code = Code::new(4).unwrap();

/// Копия уже содержит факт, который прежний читатель не сможет сохранить.
pub(crate) fn requires_separate_copy(s: &State) -> bool {
    s.journal
        .as_ref()
        .is_some_and(|snapshot| snapshot.rows.iter().any(|row| row.entry == SHIFT))
}

/// Совместимая копия хранит только знакомые прежнему читателю записи.
/// Свежие квитанции доступны для просмотра независимо от места записи.
pub(crate) fn retain_legacy(draft: &mut State) {
    if let Some(snapshot) = &mut draft.journal {
        snapshot.rows.retain(|row| row.entry != SHIFT);
        if snapshot.rows.is_empty() {
            draft.journal = None;
        }
    }
}

const SUPPLY_TITLE: &str = "Перчатки с пристани";
const SUPPLY_ID: &str = "supply";
const SUPPLY_KEY: Key = Key {
    route: 10,
    difficulty: 0,
    version: 7,
};
// Коды описывают точную выдачу этой версии. Порядок в новой таблице
// и номер предмета после повторной находки на них не влияют.
const SAMPLES: [(Observation, Quality, &str); 2] = [
    (
        Observation::Note(Code::MIN),
        Quality::Green,
        "Зелёные перчатки",
    ),
    (
        Observation::Note(Code::new(2).unwrap()),
        Quality::Blue,
        "Синие перчатки",
    ),
];
const LOCATION: Code = Code::MIN;
const PAIR: Observation = Observation::Note(Code::MIN);
const SINGLE: Observation = Observation::Note(Code::new(2).unwrap());
const AWARD: Code = Code::MIN;
const ENEMY_TITLE: &str = "Паук";
const WEAPON_TITLE: &str = "Клинок";

// Названия целей и места соответствуют battle.gd в R01. Подтверждения и
// сведения о кампании никогда не входят в общий каталог.
static CATALOG: LazyLock<Catalog<'static>> = LazyLock::new(|| {
    Catalog::from([
        (SHIFT,shift::entry()),
        (
            ENEMY,
            Entry {
                title: ENEMY_TITLE,
                body: Some((LOCATION, "Место встречи — Каменные своды")),
                observations: [
                    (PAIR, "Сразу два паука в одном зале — на паузе проще выбрать, кого бить первым."),
                    (SINGLE, "Когда в зале один паук, цель можно не выбирать — герой ударит сам."),
                ]
                .into(),
                sources: Default::default(),
                record_id: None,
            },
        ),
        (
            WEAPON,
            Entry {
                title: WEAPON_TITLE,
                body: None,
                observations: Default::default(),
                sources: [(AWARD, "Клинок получен за победу в вылазке. Сравните урон клинков перед следующим походом.")].into(),
                record_id: None,
            },
        ),
        (
            SUPPLY,
            Entry {
                title: SUPPLY_TITLE,
                body: None,
                observations: SAMPLES.map(|(code, _, label)| (code, label)).into(),
                sources: [(AWARD, "В «Отборной партии» гильдия получила перчатки.")].into(),
                record_id: None,
            }
        ),
    ])
});

fn supply_spec(quality: Quality) -> Option<ItemSpec> {
    let table = atlas_data::table(SUPPLY_KEY, 0)?;
    let mut matching = table
        .entries()
        .iter()
        .filter(|(spec, _)| spec.def == ItemDef::Gloves && spec.quality == quality);
    let spec = matching.next()?.0;
    matching.next().is_none().then_some(spec)
}

fn supply_fact(end: Outcome, grant: Grant, selection: Option<Departure>) -> Option<Observation> {
    let item = end.reward?;
    if end.attempt == 0
        || end.encounter != ENCOUNTERS
        || end.steps < u64::from(ENCOUNTERS)
        || grant.key != SUPPLY_KEY
        || grant.item_id != item.id
        || item.source != Source::Route
        || selection.is_some_and(|d| d.key != grant.key)
        || supply_spec(item.spec.quality)? != item.spec
    {
        return None;
    }
    SAMPLES
        .iter()
        .find(|(_, quality, _)| *quality == item.spec.quality)
        .map(|row| row.0)
}

fn last_supply(s: &State) -> Option<Observation> {
    supply_fact(
        s.last?,
        s.trails.history.last_grant?,
        s.trails.last_selection,
    )
}

/// Только факт показываемой попытки, даже когда в журнале уже есть запись.
pub(crate) fn receipt_entry(s: &State) -> Option<&'static str> {
    last_supply(s)
        .map(|_| SUPPLY_ID)
        .or_else(|| shift::receipt(s).map(|_| shift::ID))
}

/// Та же строка сравнения, но только для предмета этой попытки.
pub(crate) fn receipt_link(s: &State) -> Option<Value> {
    let Some(fact) = last_supply(s) else {
        return shift::receipt(s);
    };
    let evidence = Evidence {
        observations: [fact].into(),
        ..Evidence::default()
    };
    supply_comparison(s, &evidence).pop()
}

fn supply_comparison(s: &State, facts: &Evidence) -> Vec<Value> {
    let Key {
        route, difficulty, ..
    } = SUPPLY_KEY;
    let open = |r, d| {
        let v = atlas_data::get(r, d)?;
        Offer::with_training(
            "book",
            &s.trails.history.wins,
            v,
            s.skills.guild_drill,
            s.training_busy(),
            s.skills.training,
        )
        .ok()
        .filter(|o| o.unlocked)
    };
    let (Some(offer), Some(other)) = (open(route, difficulty), open(4, 0)) else {
        return Vec::new();
    };
    if offer.variant.location_id != other.variant.location_id {
        return Vec::new();
    }
    SAMPLES
        .iter()
        .filter_map(|&(fact, quality, label)| {
            if !facts.observations.contains(&fact) {
                return None;
            }
            let spec = supply_spec(quality)?;
            if !other.loot.iter().any(|row| row.spec == spec) {
                return None;
            }
            let index = offer.loot.iter().position(|row| row.spec == spec)?;
            Some(json!({
                "route_id":route, "difficulty":difficulty, "grant_version":offer.grant.version,
                "index":index, "label":label, "color":crate::gear::color(quality)
            }))
        })
        .collect()
}

/// Одноразовая выдача по сохранившимся фактам, без реконструкции прежних попыток.
pub fn view(s: &State) -> Value {
    let mut book = restore(s, s.journal.clone());
    observe(s, &mut book);
    view_from(s, &book)
}

/// Для длительной игры владелец передаёт ранее сохранённый book.snapshot().
pub fn restore(s: &State, saved: Option<Snapshot>) -> Bestiary {
    Bestiary::restore(s.campaign, saved, &CATALOG)
}

/// Следующий цикл может заменить last до общей записи. Берём только факт
/// завершённой попытки, архив соседей обработает обычная запись порции.
pub(crate) fn stage_cycle(draft: &mut State, attempt: u64) {
    if !draft
        .last
        .is_some_and(|end| end.attempt == attempt && end.reward.is_some())
    {
        return;
    }
    let saved = draft.journal.take();
    let mut book = restore(draft, saved);
    observe_rows(draft, &mut book, false);
    let snapshot = book.snapshot();
    draft.journal = (!snapshot.rows.is_empty()).then_some(snapshot);
}

/// Вызывать после подтверждения результата. Возвращает признак изменения журнала.
pub fn observe(s: &State, book: &mut Bestiary) -> bool {
    observe_rows(s, book, true)
}

fn observe_rows(s: &State, book: &mut Bestiary, include_archive: bool) -> bool {
    if s.inventory.equipped(FOUNDER).is_none() {
        return false;
    }

    // В active текущий бой ещё не подтверждён. В last учтён и последний
    // бой, в том числе при поражении. Маршрут R01 линейный.
    let previous = s
        .active
        .filter(|point| {
            point.attempt > 0
                && (2..=ENCOUNTERS).contains(&point.encounter)
                && point.completed_steps >= u64::from(point.encounter - 1)
        })
        .map_or(0, |point| point.encounter - 1);
    let last = s.last.filter(|end| {
        end.attempt > 0
            && (1..=ENCOUNTERS).contains(&end.encounter)
            && end.steps >= u64::from(end.encounter)
    });
    let completed = previous.max(last.map_or(0, |end| end.encounter));
    let mut changed = false;
    if completed > 0 {
        let observations = (1..=completed)
            .filter_map(route::encounter)
            .filter_map(|setup| match setup.enemies.len() {
                2 => Some(PAIR),
                1 => Some(SINGLE),
                _ => None,
            })
            .collect();
        changed = book.observe(
            Confirmed {
                campaign: s.campaign,
                entry: ENEMY,
                evidence: Evidence {
                    body: Some(LOCATION),
                    observations,
                    ..Evidence::default()
                },
            },
            &CATALOG,
        );
    }

    // Снимок выдачи сохраняется и после разбора. Содержимое склада,
    // текущее оружие и суммарные победы не доказывают источник.
    if let Some(end) = last
        && end.encounter == ENCOUNTERS
        && let Some(item) = end.reward
        && item.source == Source::Route
        && matches!(item.spec.def, ItemDef::LegacyBlade | ItemDef::Blade)
    {
        changed |= book.observe(
            Confirmed {
                campaign: s.campaign,
                entry: WEAPON,
                evidence: Evidence {
                    sources: [AWARD].into(),
                    ..Evidence::default()
                },
            },
            &CATALOG,
        );
    }
    // Параллельные группы могут завершиться за одну запись. У каждой
    // проверяем только её собственные итог, ключ и номер выдачи.
    let previous = s.trails.company.previous.iter().filter_map(|row| {
        let grant = row.grant?;
        if row.key != grant.key {
            return None;
        }
        supply_fact(row.end, grant, row.selection)
    });
    let observations = last_supply(s)
        .into_iter()
        .chain(include_archive.then_some(previous).into_iter().flatten())
        .collect::<std::collections::BTreeSet<_>>();
    if !observations.is_empty() {
        changed |= book.observe(
            Confirmed {
                campaign: s.campaign,
                entry: SUPPLY,
                evidence: Evidence {
                    sources: [AWARD].into(),
                    observations,
                    ..Evidence::default()
                },
            },
            &CATALOG,
        );
    }
    changed |= shift::observe(s, book, include_archive);
    changed
}

/// Показывает только подтверждения переданного журнала, без добавления фактов из State.
pub fn view_from(s: &State, book: &Bestiary) -> Value {
    if s.inventory.equipped(FOUNDER).is_none() {
        return Value::Array(Vec::new());
    }
    Value::Array(
        book.rows(s.campaign, &CATALOG)
            .into_iter()
            .filter_map(|row| {
                // Row не содержит кода. Ключи интерфейса не зависят от позиции в списке.
                let id = match row.title {
                    ENEMY_TITLE => "encounter",
                    WEAPON_TITLE => "weapon",
                    SUPPLY_TITLE => SUPPLY_ID,
                    shift::TITLE => return shift::row(s,book),
                    _ => return None,
                };
                let mut value = json!({
                    "id": id,
                    "title": row.title,
                    "body": row.body.unwrap_or_default(),
                    "observations": row.observations,
                    "sources": row.sources,
                    "portrait": null,
                });
                if id == SUPPLY_ID {
                    // Прежний снимок с неизвестными кодами сам по себе не
                    // подтверждает, что эта версия выдачи была у кампании.
                    if !s.trails.history.wins.contains_key(&SUPPLY_KEY) {
                        return None;
                    }
                    let facts = book
                        .snapshot()
                        .rows
                        .into_iter()
                        .find(|r| r.entry == SUPPLY)?
                        .evidence;
                    if !facts.sources.contains(&AWARD) || facts.observations.is_empty() {
                        return None;
                    }
                    let links = supply_comparison(s, &facts);
                    if !links.is_empty() {
                        let source = row.sources.first()?;
                        value["sources"][0] = format!("{source} В Канатной мастерской встречаются такие же. Сравните шанс находки, плату и защиту врагов.").into();
                    }
                    value["compare"] = Value::Array(links);
                }
                Some(value)
            })
            .collect(),
    )
}

#[cfg(test)]
mod tests {
    use super::*;
    use guild_systems::{
        campaign::{Checkpoint, Outcome},
        ids::HeroId,
        inventory::Inventory,
    };
    use std::num::NonZeroU128;

    fn start() -> State {
        let inventory = Inventory::new(FOUNDER);
        State {
            campaign: NonZeroU128::MIN,
            story: "А".into(),
            guild: "Б".into(),
            founder: "В".into(),
            revision: 1,
            treasury: Default::default(),
            progress: Default::default(),
            loadouts: vec![
                guild_systems::loadouts::Loadouts::migrate(FOUNDER, &inventory).unwrap(),
            ],
            inventory,
            active: None,
            last: None,
            journal: None,
            trails: Default::default(),
            skills: Default::default(),
            circle: Default::default(),
            sort_rules: Default::default(),
            sort_history: Default::default(),
        }
    }

    fn finished() -> State {
        let mut s = start();
        s.inventory = Inventory::migrate_with_reward(FOUNDER, (1, 3), [(2, 5)], 2).unwrap();
        s.treasury = s.treasury.after_victory(5).unwrap();
        s.progress.gain_experience(25).unwrap();
        s.last = Some(Outcome {
            attempt: 1,
            encounter: ENCOUNTERS,
            steps: 120,
            reward: Some(s.inventory.storage()[0].issued()),
            salvaged: false,
        });
        s
    }

    #[test]
    fn имущество_и_прогресс_не_должны_заменять_подтверждение() {
        let mut s = finished();
        s.last = None;
        assert_eq!(view(&s), json!([]));
    }

    #[test]
    fn старт_не_должен_открывать_встречу() {
        let mut s = start();
        s.active = Some(Checkpoint {
            attempt: 1,
            encounter: 1,
            completed_steps: 0,
        });
        assert_eq!(view(&s), json!([]));
    }

    #[test]
    fn точка_продолжения_должна_открывать_только_завершённые_встречи() {
        let mut s = start();
        s.active = Some(Checkpoint {
            attempt: 1,
            encounter: 3,
            completed_steps: 80,
        });
        assert_eq!(
            view(&s),
            json!([{
                "id": "encounter", "title": "Паук", "body": "Место встречи — Каменные своды",
                "observations": ["Сразу два паука в одном зале — на паузе проще выбрать, кого бить первым."],
                "sources": [], "portrait": null
            }])
        );
    }

    #[test]
    fn закрытая_попытка_без_выдачи_должна_подтвердить_саму_встречу() {
        let mut s = start();
        s.last = Some(Outcome {
            attempt: 1,
            encounter: 1,
            steps: 50,
            reward: None,
            salvaged: false,
        });
        let mut book = restore(&s, None);
        observe(&s, &mut book);
        assert_eq!(
            book.snapshot().rows,
            [Confirmed {
                campaign: s.campaign,
                entry: ENEMY,
                evidence: Evidence {
                    body: Some(LOCATION),
                    observations: [PAIR].into(),
                    ..Evidence::default()
                },
            }]
        );
    }

    #[test]
    fn результат_должен_дать_готовые_словари_журнала() {
        assert_eq!(
            view(&finished()),
            json!([
                {
                    "id": "encounter", "title": "Паук", "body": "Место встречи — Каменные своды",
                    "observations": [
                        "Сразу два паука в одном зале — на паузе проще выбрать, кого бить первым.",
                        "Когда в зале один паук, цель можно не выбирать — герой ударит сам."
                    ],
                    "sources": [], "portrait": null
                },
                {
                    "id": "weapon", "title": "Клинок", "body": "",
                    "observations": [], "sources": ["Клинок получен за победу в вылазке. Сравните урон клинков перед следующим походом."],
                    "portrait": null
                }
            ])
        );
    }

    #[test]
    fn другой_основатель_с_тем_же_именем_не_должен_видеть_журнал() {
        let mut s = finished();
        let mut book = restore(&s, None);
        assert!(observe(&s, &mut book));
        s.campaign = NonZeroU128::MAX;
        assert_eq!(view_from(&s, &book), json!([]));
    }

    #[test]
    fn чужая_кампания_не_должна_заполнять_журнал() {
        let mut s = finished();
        let mut book = restore(&s, None);
        s.campaign = NonZeroU128::MAX;
        assert!(!observe(&s, &mut book));
        assert!(book.snapshot().rows.is_empty());
    }

    #[test]
    fn другой_герой_не_должен_подменять_основателя() {
        let mut s = finished();
        s.inventory = Inventory::new(HeroId::new(2).unwrap());
        assert_eq!(view(&s), json!([]));
    }

    #[test]
    fn неизвестные_коды_не_должны_открывать_даже_заголовок() {
        let s = finished();
        let saved = Snapshot {
            campaign: s.campaign,
            rows: vec![Confirmed {
                campaign: s.campaign,
                entry: ENEMY,
                evidence: Evidence {
                    body: Some(Code::MAX),
                    observations: [Observation::Move(Code::MIN)].into(),
                    sources: [AWARD].into(),
                    record: None,
                },
            }],
        };
        assert_eq!(view_from(&s, &restore(&s, Some(saved))), json!([]));
    }

    #[test]
    fn отдельное_наблюдение_не_должно_раскрывать_остальные_поля() {
        let s = finished();
        let saved = Snapshot {
            campaign: s.campaign,
            rows: vec![Confirmed {
                campaign: s.campaign,
                entry: ENEMY,
                evidence: Evidence {
                    observations: [PAIR, Observation::Note(Code::MAX)].into(),
                    ..Evidence::default()
                },
            }],
        };
        assert_eq!(
            view_from(&s, &restore(&s, Some(saved))),
            json!([{
                "id": "encounter", "title": "Паук", "body": "",
                "observations": ["Сразу два паука в одном зале — на паузе проще выбрать, кого бить первым."],
                "sources": [], "portrait": null
            }])
        );
    }

    #[test]
    fn повтор_после_переноса_не_должен_удваивать_наблюдения() {
        let mut s = finished();
        s.active = Some(Checkpoint {
            attempt: 2,
            encounter: 2,
            completed_steps: 40,
        });
        let mut book = restore(&s, None);
        assert!(observe(&s, &mut book));
        let saved = book.snapshot();
        let mut loaded = restore(&s, Some(saved.clone()));
        assert!(!observe(&s, &mut loaded));
        assert_eq!(loaded.snapshot(), saved);
    }

    #[test]
    fn журнал_должен_сохранить_подтверждения_после_смены_итога() {
        let mut s = finished();
        let mut book = restore(&s, None);
        observe(&s, &mut book);
        let expected = view(&s);
        s.last = Some(Outcome {
            attempt: 2,
            encounter: 1,
            steps: 40,
            reward: None,
            salvaged: false,
        });
        observe(&s, &mut book);
        assert_eq!(view_from(&s, &book), expected);
    }
}

pub(crate) fn update_journal(before: &State, next: &mut State) {
    // И предшествующий, и новый подтверждаемый исход могут содержать факты,
    // которых больше не будет в поле last после очередной вылазки.
    let mut journal = restore(before, next.journal.take());
    observe(before, &mut journal);
    observe(next, &mut journal);
    let snapshot = journal.snapshot();
    if !snapshot.rows.is_empty() {
        next.journal = Some(snapshot);
    }
}
