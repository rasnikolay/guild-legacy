//! Резерв места на исход и допустимые переходы при заполнении.
use super::{MAX_BYTES, State, encode};
// Предел для итогов и замороженного плана дополнительной встречи.
// Проверяется до отправки, пока ни один герой ещё не занят новым заказом.
pub(crate) const NO_SPACE: &str = "Для записи итога освободите место на складе.";
pub(crate) fn outcome_reserve(s: &State) -> usize {
    let c = &s.trails.company;
    let pending = c
        .runs
        .keys()
        .filter(|n| c.contracts.contains_key(n))
        .count();
    // У назначения с карты к квитанции добавляются контакт и личные факты.
    // Первый итог тройки может превысить прежние 2048 байт ещё до архива.
    let detailed = c.runs.values().filter(|run| run.mission.is_some()).count();
    2048 + detailed * 1024
        + s.run_ids().len().saturating_sub(1) * 4096
        + pending * 8192
        + c.bonuses.len() * 512
}

// Разрешаем только стоимость метки остановки и разряда ревизии (99 → 100).
// Проверяем результат всей команды. Жёсткий предел уже проверен encode.
fn exact_release(current: &State, next: &State) -> bool {
    let Some((old, _)) = current
        .inventory
        .storage()
        .iter()
        .zip(next.inventory.storage())
        .find(|(old, new)| old.pinned() && !new.pinned() && old.id() == new.id())
    else {
        return false;
    };
    guild_systems::salvage::release_candidates(current).contains(&old.id())
        && current
            .apply(
                current.revision,
                guild_systems::campaign::Command::Pin(old.id(), false),
            )
            .is_ok_and(|v| {
                v.is_some_and(|mut released| {
                    released.trails.company.storage_hold |= next.trails.company.storage_hold;
                    released == *next
                })
            })
}

// Только для явного продолжения единственной попытки без доступной разгрузки.
// Расходуем не более 512 байт из её запаса. encode по-прежнему проверяет 1 МиБ.
pub(crate) fn exhausted_attempt(s: &State) -> Option<u64> {
    let n = s.active?.attempt;
    if s.run_ids().len() != 1
        || s.run()?.mission.is_none()
        || guild_systems::salvage::prices(s).any(|(_, p)| p.is_ok())
        || !guild_systems::salvage::release_candidates(s).is_empty()
    {
        return None;
    }
    Some(n)
}

pub(crate) fn checkpoint_limit(s: &State) -> usize {
    MAX_BYTES
        .saturating_sub(outcome_reserve(s))
        .saturating_add(512)
}

// При паузе такт не растёт. Сверяем полный ожидаемый снимок, допуская
// лишь ход часов, запись времени наблюдения и снятие самой паузы.
fn paused_checkpoint(before: &State, next: &State, n: u64, legacy: bool) -> bool {
    use guild_systems::elapsed::Event;
    let Some(mut playback) = before.playback().filter(|v| v.paused) else {
        return false;
    };
    let mut expected = before.clone();
    expected.revision = next.revision;
    playback.paused = false;
    let unpause = next.playback() == Some(playback);
    if unpause {
        expected.trails.playback = Some(playback);
    }
    let mut clock_changed = false;
    if let Some(order) = expected.trails.company.series.orders.get_mut(&n) {
        let Some(after) = next.trails.company.series.orders.get(&n) else {
            return false;
        };
        if order.clock != after.clock {
            order.clock = order
                .clock
                .propose(after.clock.confirmed_through(), Event::NextInterval)
                .next;
            if after.last_away_units == 0 {
                order.last_away_units = 0;
            }
            clock_changed = true;
        }
    }
    let id = before.assignment(n);
    if let Some(sample) = expected.trails.company.samples.get_mut(&id) {
        let Some(after) = next.trails.company.samples.get(&id) else {
            return false;
        };
        if after.elapsed < sample.elapsed || after.paused < sample.paused {
            return false;
        }
        clock_changed |= after.elapsed > sample.elapsed;
        sample.elapsed = after.elapsed;
        sample.paused = after.paused;
    }
    if !unpause && !clock_changed {
        return false;
    }
    crate::book::update_journal(before, &mut expected);
    if legacy {
        crate::book::retain_legacy(&mut expected);
    }
    expected == *next
}

fn continued_tick(
    before: &State,
    next: &State,
    attempt: Option<u64>,
    size: usize,
    legacy: bool,
) -> bool {
    let Some(n) = attempt else { return false };
    size <= checkpoint_limit(next)
        && !before.trails.company.storage_hold
        && !next.trails.company.storage_hold
        && before.active.is_some_and(|p| p.attempt == n)
        && before.active == next.active
        && before.sequence() == next.sequence()
        && before.revision.checked_add(1) == Some(next.revision)
        && before.campaign == next.campaign
        && before.story == next.story
        && (before
            .run()
            .zip(next.run())
            .is_some_and(|(a, b)| b.tick > a.tick)
            || paused_checkpoint(before, next, n, legacy))
        && before.inventory == next.inventory
        && before.loadouts == next.loadouts
        && before.treasury == next.treasury
        && exhausted_attempt(before) == Some(n)
}

#[cfg(test)]
pub(crate) fn encode_commit(
    current: &State,
    bytes: &[u8],
    next: &State,
    held: bool,
) -> Result<Vec<u8>, String> {
    encode_checkpoint(current, bytes, next, held, None)
}

#[cfg(test)]
pub(crate) fn encode_checkpoint(
    current: &State,
    bytes: &[u8],
    next: &State,
    held: bool,
    resumed: Option<u64>,
) -> Result<Vec<u8>, String> {
    encode_for_slot(current, bytes, next, held, resumed, false)
}

pub(crate) fn starts_farm(current: &State, next: &State) -> bool {
    !next.treasury.progress().forge_unlocked()
        && next.trails.chapters.farms.iter().any(|farm| {
            !current.trails.chapters.farms.iter().any(|old| {
                old.stage == farm.stage
                    && old.started_at_ms == farm.started_at_ms
                    && old.slots == farm.slots
            })
        })
}

pub(crate) fn encode_for_slot(
    current: &State,
    bytes: &[u8],
    next: &State,
    held: bool,
    resumed: Option<u64>,
    legacy: bool,
) -> Result<Vec<u8>, String> {
    let encoded = encode(next)?;
    // Если склад почти полон, оставляем место для итога, ещё одной вещи
    // и первых записей журнала. Во время похода продолжаем принимать
    // уже оплаченные этим запасом переходы. Можно вернуться и разгрузить склад.
    // До открытия разбора у игрока нет обычной разгрузки. Не занимаем
    // отряд новым назначением, если уже исчерпан резерв для расчёта.
    let entering = next.latest_attempt() > current.latest_attempt() || starts_farm(current, next);
    let same_checkpoint = (current.active.is_some() || !current.trails.company.bonuses.is_empty())
        && current.active == next.active
        && current.last == next.last;
    let reserve = outcome_reserve(next);
    if encoded.len() > MAX_BYTES.saturating_sub(reserve)
        && (entering
            || (same_checkpoint
                && encoded.len() > bytes.len()
                && !(held && exact_release(current, next))
                && !continued_tick(current, next, resumed, encoded.len(), legacy)))
    {
        return Err(NO_SPACE.into());
    }
    Ok(encoded)
}
