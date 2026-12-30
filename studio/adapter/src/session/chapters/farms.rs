//! Одна законченная минута даёт право рассчитать ровно одну попытку.
//! Номер уровня, расписание и фактическую выдачу берём из записи кампании.
use super::{
    HeroId, INVALID, STALE, Session, Slots, Stage, State, Value, award, chapters, json, parties,
};
use guild_systems::chapters::Farm;

// Короткая порция после долгого перерыва. Остаток не теряется и не
// заграждает управление другими отрядами. По одному порядку на все группы.
const BATCH: usize = 12;

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub(in crate::session) enum Hold {
    Space,
    ItemIds,
}

pub(in crate::session) fn clock_ms() -> Result<u64, String> {
    use std::time::{SystemTime, UNIX_EPOCH};
    let elapsed = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map_err(|_| "Проверьте системные часы.")?;
    u64::try_from(elapsed.as_millis()).map_err(|_| INVALID.into())
}

pub(super) fn label(stage: Stage) -> String {
    const NUMBERS: [&str; guild_systems::chapters::COUNT as usize] = ["I", "II", "III", "IV", "V"];
    format!(
        "{}–{}",
        NUMBERS[usize::from(stage.chapter() - 1)],
        stage.local()
    )
}

pub(in crate::session) fn view(s: &State) -> Value {
    let list = &s.trails.chapters.farms;
    if list.is_empty() {
        return json!([]);
    }
    let Ok(roster) = s.roster() else {
        return json!([]);
    };
    Value::Array(list.iter().map(|f| {
        json!({
            "hero":f.slots.iter().flatten().next().map(|id| id.get()),
            "stage":f.stage.number(), "label":label(f.stage), "team":parties::names(&roster,f.slots),
            "slots":f.slots.map(|h|h.map_or(0,HeroId::get)),
            "next_at_ms":f.next_at_ms, "attempts":f.attempts, "wins":f.wins,
            "gold":f.gold, "xp":f.xp, "items":f.items
        })
    }).collect())
}

pub(super) fn start(s: &mut State, stage: Stage, slots: Slots, now_ms: u64) -> Result<(), String> {
    if stage.number() > s.trails.chapters.cleared() {
        return Err(INVALID.into());
    }
    let farm = Farm::new(stage, slots, now_ms)?;
    s.trails.chapters.farms.push(farm);
    Ok(())
}

// Между порциями расчёта отряд ещё хранит право на попытки за прошедшие
// минуты. После его удаления восстановить эти сроки было бы неоткуда.
pub(super) fn check_recall(s: &State, members: &[HeroId], at_ms: u64) -> Result<(), String> {
    let next = s
        .trails
        .chapters
        .farms
        .iter()
        .filter(|f| f.slots.iter().flatten().any(|id| members.contains(id)))
        .map(|f| f.next_at_ms)
        .min();
    if let Some(deadline) = next
        && deadline <= at_ms
    {
        return Err(
            "Дождитесь начисления добычи за прошедшие минуты. Если сумка полна, освободите место."
                .into(),
        );
    }
    Ok(())
}

pub(super) fn stop(s: &mut State, hero: HeroId, at_ms: u64) -> Result<(), String> {
    check_recall(s, &[hero], at_ms)?;
    let farms = &mut s.trails.chapters.farms;
    let index = farms
        .iter()
        .position(|f| f.slots.contains(&Some(hero)))
        .ok_or(STALE)?;
    farms.remove(index);
    Ok(())
}

fn tick(s: &mut State, index: usize, at_ms: u64) -> Result<(), String> {
    // Только свой отряд временно снимает блокировку на черновике.
    // При любой ошибке весь черновик остаётся неподтверждённым.
    let expected = s.trails.chapters.farms.get(index).ok_or(INVALID)?.clone();
    let mut farm = s.trails.chapters.farms.remove(index);
    let stage = farm.stage;
    if stage.number() > s.trails.chapters.cleared() {
        return Err(INVALID.into());
    }
    let formation = s.road_party(stage, farm.slots)?;
    let row = chapters::fight_in(s, stage, formation, false)?;
    let reward = if row.won {
        Some(award(s, stage, farm.slots, row.reports)?)
    } else {
        None
    };
    farm.record_attempt(&expected, at_ms, reward.as_ref())?;
    s.trails.chapters.farms.insert(index, farm);
    Ok(())
}

fn due(s: &State, now_ms: u64) -> Option<usize> {
    s.trails
        .chapters
        .farms
        .iter()
        .enumerate()
        .filter(|(_, f)| f.next_at_ms <= now_ms)
        .min_by_key(|(_, f)| f.next_at_ms)
        .map(|(index, _)| index)
}

fn pay_due(next: &mut State, now_ms: u64) -> Result<(), String> {
    for _ in 0..BATCH {
        let Some(index) = due(next, now_ms) else {
            break;
        };
        tick(next, index, now_ms)?;
    }
    Ok(())
}

// В старом заполненном профиле обычная выплата могла не оставить резерв.
// При явном отзыве единственного назначения место займёт меньший итог.
// Пока остаётся хотя бы один срок, stop отклоняет весь черновик.
pub(super) fn recall(
    session: &Session,
    next: &mut State,
    hero: HeroId,
    at_ms: u64,
) -> Result<bool, String> {
    let paying = session.recall_deadline().is_some_and(|until| at_ms < until)
        && matches!(next.trails.chapters.farms.as_slice(), [f] if f.slots.contains(&Some(hero)))
        && due(next, at_ms).is_some();
    if paying {
        pay_due(next, at_ms)?;
    }
    stop(next, hero, at_ms)?;
    Ok(paying)
}

fn settle_batch(mut next: State, now_ms: u64) -> Result<State, String> {
    pay_due(&mut next, now_ms)?;
    next.finish_road_change().map_err(super::super::explain)?;
    Ok(next)
}

/// До открытия разгрузки нельзя отдавать последнее место посторонней записи.
/// Прогноз использует обычное начисление на черновике, не двигает реальные сроки.
/// Проверяем ближайшую выплату и полную порцию после перерыва, не бесконечный долг.
pub(in crate::session) fn check_space(
    before: &State,
    next: &State,
    legacy: bool,
) -> Result<(), String> {
    use crate::{store, wire};
    if next.treasury.progress().forge_unlocked() || next.trails.chapters.farms.is_empty() {
        return Ok(());
    }
    let starts = store::starts_farm(before, next);
    if !starts
        && (before.active != next.active
            || before.last != next.last
            || before.trails.chapters.farms.len() > next.trails.chapters.farms.len())
    {
        // Уже запущенная попытка и отзыв имеют право на свой резерв.
        return Ok(());
    }
    let size = wire::encode(next)?.len();
    // Вдали от предела не проигрываем бои при каждой обычной записи.
    const NEAR_LIMIT: usize = 64 * 1024;
    if size + store::outcome_reserve(next) + NEAR_LIMIT <= guild_profiles::MAX_BYTES
        || (!starts && size <= wire::encode(before)?.len())
    {
        return Ok(());
    }
    let first = next
        .trails
        .chapters
        .farms
        .iter()
        .map(|f| f.next_at_ms)
        .min()
        .ok_or(INVALID)?;
    for time in [first, u64::MAX] {
        let mut draft = settle_batch(next.clone(), time)?;
        super::super::prepare_progress(next, &mut draft)?;
        if legacy {
            crate::book::retain_legacy(&mut draft);
        }
        if super::super::storage::tight(&draft)? {
            return Err(store::NO_SPACE.into());
        }
    }
    Ok(())
}

impl Session {
    // До этой границы все наступившие сроки ещё помещаются в одну порцию.
    // Это только право запросить расчёт. Размер проверяется перед записью.
    pub(in crate::session) fn recall_deadline(&self) -> Option<u64> {
        let s = &self.state;
        let [farm] = s.trails.chapters.farms.as_slice() else {
            return None;
        };
        if self.live.farm_hold != Some(Hold::Space)
            || self.live.storage_hold
            || s.treasury.progress().forge_unlocked()
            || !s.run_ids().is_empty()
            || !s.trails.company.bonuses.is_empty()
        {
            return None;
        }
        farm.next_at_ms
            .checked_add(BATCH as u64 * guild_systems::chapters::FARM_INTERVAL_MS)
    }

    pub(in crate::session) fn settle_farms(&mut self, now_ms: u64) -> Result<bool, String> {
        if self.live.farm_hold.is_some()
            || self.live.storage_hold
            || due(&self.state, now_ms).is_none()
        {
            return Ok(false);
        }
        let next = match settle_batch(self.live.snapshot(&self.state)?, now_ms) {
            Err(message) if message == guild_systems::chapters::NO_ITEM_IDS => {
                // Не теряем срок и не блокируем фиксацию уже начатого похода.
                self.live.farm_hold = Some(Hold::ItemIds);
                return Ok(false);
            }
            result => result?,
        };
        self.persist_inner(next, None, super::super::WriteKind::FarmBatch)
    }
}
