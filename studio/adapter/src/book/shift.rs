//! Наблюдение хранит вид выдачи, а не адрес живого предмета или порядок побед.
use super::*;

pub(super) const ID: &str = "shift";
pub(super) const TITLE: &str = "Записка сменщику";
const INTRO: &str = "Домой стрелка есть, а за чем сюда идти следующей смене?";
const MISSED: &str = "Я уже вывел «нагрудник», а в тюке перчатки… Дай мел.";
const BOTH: &str = "Ученик зачеркнул «Здесь дадут» и написал «Здесь нашли».";
const START: Key = Key {
    route: 0,
    difficulty: 0,
    version: 1,
};
const A: Key = Key {
    route: 3,
    difficulty: 0,
    version: 2,
};
const B: Key = Key { route: 4, ..A };

#[derive(Clone, Copy)]
struct Sample {
    code: Observation,
    key: Key,
    spec: ItemSpec,
    label: &'static str,
}

const fn sample(
    n: u32,
    key: Key,
    def: ItemDef,
    quality: Quality,
    base: u32,
    label: &'static str,
) -> Sample {
    Sample {
        code: Observation::Note(Code::new(n).unwrap()),
        key,
        spec: ItemSpec {
            def,
            quality,
            base,
            property: None,
        },
        label,
    }
}

// Явные редакторские коды. Индекс для перехода определяется по открытой таблице.
const SAMPLES: [Sample; 4] = [
    sample(
        1,
        A,
        ItemDef::Gloves,
        Quality::Gray,
        2,
        "Сортировочный двор · серые перчатки",
    ),
    sample(
        2,
        A,
        ItemDef::Chest,
        Quality::Green,
        2,
        "Сортировочный двор · зелёный нагрудник",
    ),
    sample(
        3,
        B,
        ItemDef::Gloves,
        Quality::Green,
        3,
        "Канатная мастерская · зелёные перчатки",
    ),
    sample(
        4,
        B,
        ItemDef::Gloves,
        Quality::Blue,
        4,
        "Канатная мастерская · синие перчатки",
    ),
];

pub(super) fn entry() -> Entry<'static> {
    Entry {
        title: TITLE,
        body: None,
        observations: SAMPLES.map(|x| (x.code, x.label)).into(),
        sources: [(AWARD, "Записано по итогам вылазок.")].into(),
        record_id: None,
    }
}

fn open(s: &State) -> Option<[Offer; 2]> {
    let get = |key: Key| {
        let v = atlas_data::get(key.route, key.difficulty)?;
        let offer = Offer::with_training(
            "book",
            &s.trails.history.wins,
            v,
            s.skills.guild_drill,
            s.training_busy(),
            s.skills.training,
        )
        .ok()?;
        (offer.unlocked && offer.grant == key).then_some(offer)
    };
    let (a, b) = (get(A)?, get(B)?);
    (a.variant.location_id == b.variant.location_id).then_some([a, b])
}

fn confirmed(s: &State, end: Outcome, grant: Grant, selection: Option<Departure>) -> Option<Key> {
    let item = end.reward?;
    let key = grant.key;
    if !matches!(key, START | A | B)
        || end.attempt == 0
        || end.attempt > s.sequence()
        || end.encounter != ENCOUNTERS
        || end.steps < u64::from(ENCOUNTERS)
        || grant.item_id != item.id
        || item.source != Source::Route
        || item.id > s.inventory.last_item_id()
        || s.inventory
            .item(item.id)
            .is_some_and(|owned| owned.issued() != item)
        || s.trails.history.wins.get(&key).copied().unwrap_or(0) == 0
    {
        return None;
    }
    let reward = atlas_data::reward(key)?;
    if grant.gold != reward.gold || grant.xp != reward.experience {
        return None;
    }
    match selection {
        Some(d) if d.key == key && d.draw(s.campaign, end.attempt).ok()? == item.spec => Some(key),
        // У первого обычного выхода может не быть выбранной цели и Departure.
        None if key == START
            && s.trails.history.wins[&key] == 1
            && atlas_data::table(key, 0)?
                .entries()
                .iter()
                .any(|(spec, _)| *spec == item.spec) =>
        {
            Some(key)
        }
        _ => None,
    }
}

fn facts(s: &State, include_archive: bool) -> impl Iterator<Item = (Key, Outcome)> + '_ {
    let current = s
        .last
        .zip(s.trails.history.last_grant)
        .map(|(end, g)| (end, g, s.trails.last_selection));
    let previous = s.trails.company.previous.iter().filter_map(|row| {
        let grant = row.grant.filter(|g| g.key == row.key)?;
        Some((row.end, grant, row.selection))
    });
    current
        .into_iter()
        .chain(include_archive.then_some(previous).into_iter().flatten())
        .filter_map(|(end, g, d)| Some((confirmed(s, end, g, d)?, end)))
}

fn find(key: Key, end: Outcome) -> Option<Sample> {
    let item = end.reward?;
    SAMPLES
        .into_iter()
        .find(|x| x.key == key && x.spec == item.spec)
}

pub(super) fn observe(s: &State, book: &mut Bestiary, include_archive: bool) -> bool {
    let observations: std::collections::BTreeSet<_> = facts(s, include_archive)
        .filter_map(|(key, end)| Some(find(key, end)?.code))
        .collect();
    if observations.is_empty() || open(s).is_none() {
        return false;
    }
    book.observe(
        Confirmed {
            campaign: s.campaign,
            entry: SHIFT,
            evidence: Evidence {
                sources: [AWARD].into(),
                observations,
                ..Evidence::default()
            },
        },
        &CATALOG,
    )
}

fn link(offers: &[Offer; 2], sample: Sample) -> Option<Value> {
    let o = offers.iter().find(|o| o.grant == sample.key)?;
    let index = o.loot.iter().position(|row| row.spec == sample.spec)?;
    Some(
        json!({"route_id":o.grant.route,"difficulty":o.grant.difficulty,"grant_version":o.grant.version,
        "index":index,"label":sample.label,"color":crate::gear::color(sample.spec.quality),"tasks":true}),
    )
}

pub(super) fn receipt(s: &State) -> Option<Value> {
    let (key, end) = facts(s, false).next()?;
    let x = find(key, end)?;
    let mut value = link(&open(s)?, x)?;
    if key == A
        && x.spec.def == ItemDef::Gloves
        && let Some(goal) = s.trails.last_selection?.goal
        && SAMPLES
            .iter()
            .any(|entry| entry.key == key && entry.spec.def == ItemDef::Chest && entry.spec == goal)
    {
        value["text"] = MISSED.into();
    }
    Some(value)
}

const QUESTION: &str = "В обеих строках перчатки, а стрелку к нагруднику оставим?";
const RETREAT: &str = "Здесь отступили — стрелку оставить или перенести к перчаткам?";
const FOUND: &str = "Нагрудник — в графу „нашли“";

/// В списке итогов первая ссылка ведёт к намерению, вторая — к выдаче.
/// У журнала остаются собственные ссылки только на наблюдавшиеся вещи.
pub(crate) fn report_note(s: &State) -> Option<(u64, Value)> {
    let c = &s.trails.company;
    let last = s.last.filter(|_| !c.series.continuing).and_then(|end| {
        Some((
            end,
            s.trails.last_key()?,
            s.trails.history.last_grant,
            c.last_team.as_ref()?,
        ))
    });
    let previous = c.previous.iter().map(|r| (r.end, r.key, r.grant, &r.team));
    let mut left = None;
    let mut right = None;
    for (end, key, grant, team) in last.into_iter().chain(previous) {
        let n = end.attempt;
        if !matches!(key, A | B)
            || c.series.orders.contains_key(&n)
            || c.contracts.contains_key(&n)
            || c.targets.contains_key(&n)
        {
            continue;
        }
        let d = s.target_departure(n)?;
        if d.key != key
            || n == 0
            || n > s.sequence()
            || s.assignment(n) != n
            || !(1..=ENCOUNTERS).contains(&end.encounter)
            || end.steps < u64::from(end.encounter)
            || team.1.is_empty()
            || team.0.participants().count() != team.1.len()
            || team.1.iter().any(|r| r.hero_hp > 0) != end.reward.is_some()
            || d.completed > s.trails.completed(key.route, key.difficulty)?
        {
            return None;
        }
        let issued = match (end.reward, grant) {
            (Some(_), Some(g)) if g.metal == 0 && confirmed(s, end, g, Some(d))? == key => {
                Some(find(key, end)?)
            }
            (None, None) if key == A && !end.salvaged => {
                d.pool().ok()?;
                None
            }
            _ => return None,
        };
        if key == A {
            let goal = d.goal?;
            let chest = SAMPLES
                .into_iter()
                .find(|x| x.key == A && x.spec.def == ItemDef::Chest && x.spec == goal)?;
            let text = match issued {
                None => RETREAT,
                Some(x) if x.spec == goal => FOUND,
                Some(x) if x.spec.def == ItemDef::Gloves => QUESTION,
                _ => return None,
            };
            if left.replace((end, chest, text)).is_some() {
                return None;
            }
        } else {
            let gloves = issued?;
            if gloves.spec.def != ItemDef::Gloves || right.replace((end, gloves)).is_some() {
                return None;
            }
        }
    }
    let (a, chest, text) = left?;
    let (b, gloves) = right?;
    if a.attempt == b.attempt
        || a.reward
            .is_some_and(|x| b.reward.is_some_and(|y| x.id == y.id))
    {
        return None;
    }
    let offers = open(s)?;
    let address = |end: Outcome, sample| {
        let mut row = link(&offers, sample)?;
        row["run_id"] = s.assignment(end.attempt).to_string().into();
        row["attempt_id"] = end.attempt.to_string().into();
        Some(row)
    };
    Some((
        a.attempt,
        json!({"campaign_id":s.campaign.to_string(),"revision":s.revision.to_string(),
        "text":text,"compare":[address(a,chest)?,address(b,gloves)?]}),
    ))
}

fn known(s: &State, book: &Bestiary) -> Vec<Sample> {
    let Some(row) = book.snapshot().rows.into_iter().find(|r| {
        r.campaign == s.campaign && r.entry == SHIFT && r.evidence.sources.contains(&AWARD)
    }) else {
        return vec![];
    };
    SAMPLES
        .into_iter()
        .filter(|x| {
            row.evidence.observations.contains(&x.code)
                && s.trails.history.wins.get(&x.key).is_some_and(|n| *n > 0)
        })
        .collect()
}

fn both(rows: &[Sample]) -> bool {
    [A, B].iter().all(|key| rows.iter().any(|x| x.key == *key))
}

pub(super) fn row(s: &State, book: &Bestiary) -> Option<Value> {
    let offers = open(s)?;
    let known = known(s, book);
    if known.is_empty() {
        return None;
    }
    let links = known
        .iter()
        .map(|&x| link(&offers, x))
        .collect::<Option<Vec<_>>>()?;
    let source = if both(&known) { BOTH } else { INTRO };
    Some(
        json!({"id":ID,"title":TITLE,"portrait":null,"body":"","sources":[source],
        "observations":known.iter().map(|x|x.label).collect::<Vec<_>>(),"compare":links}),
    )
}

pub(crate) fn note(s: &State) -> Option<Value> {
    open(s)?;
    let mut book = restore(s, s.journal.clone());
    observe(s, &mut book, true);
    let known = known(s, &book);
    if known.is_empty() && !facts(s, true).any(|(key, _)| key == START) {
        return None;
    }
    let text = if both(&known) { BOTH } else { INTRO };
    Some(
        json!({"route_id":A.route,"difficulty":A.difficulty,"other_id":B.route,"other_difficulty":B.difficulty,"text":text}),
    )
}

#[cfg(test)]
mod tests;
