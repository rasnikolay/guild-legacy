//! Одна законченная минута даёт право рассчитать ровно одну попытку.
//! Номер уровня, расписание и фактическую выдачу берём из записи кампании.
use super::{
    HeroId, INVALID, STALE, Session, Slots, Stage, State, Value, award, chapters, json, parties,
};
use guild_systems::chapters::{FARM_INTERVAL_MS, Farm};

// Короткая порция после долгого перерыва. Остаток не теряется и не
// заграждает управление другими отрядами. По одному порядку на все группы.
const BATCH: usize = 12;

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
pub(super) fn check_recall(s: &State, members: &[HeroId]) -> Result<(), String> {
    let next = s
        .trails
        .chapters
        .farms
        .iter()
        .filter(|f| f.slots.iter().flatten().any(|id| members.contains(id)))
        .map(|f| f.next_at_ms)
        .min();
    if let Some(deadline) = next
        && deadline <= clock_ms()?
    {
        return Err(
            "Дождитесь начисления добычи за прошедшие минуты. Если сумка полна, освободите место."
                .into(),
        );
    }
    Ok(())
}

pub(super) fn stop(s: &mut State, hero: HeroId) -> Result<(), String> {
    check_recall(s, &[hero])?;
    let farms = &mut s.trails.chapters.farms;
    let index = farms
        .iter()
        .position(|f| f.slots.contains(&Some(hero)))
        .ok_or(STALE)?;
    farms.remove(index);
    Ok(())
}

fn tick(s: &mut State, index: usize) -> Result<(), String> {
    // Только свой отряд временно снимает блокировку на черновике.
    // При любой ошибке весь черновик остаётся неподтверждённым.
    let mut farm = s.trails.chapters.farms.remove(index);
    let stage = farm.stage;
    if stage.number() > s.trails.chapters.cleared() {
        return Err(INVALID.into());
    }
    let formation = s.road_party(stage, farm.slots)?;
    let row = chapters::fight_in(s, stage, formation, false)?;
    farm.attempts = farm.attempts.checked_add(1).ok_or(INVALID)?;
    farm.next_at_ms = farm
        .next_at_ms
        .checked_add(FARM_INTERVAL_MS)
        .ok_or(INVALID)?;
    if row.won {
        let reward = award(s, stage, farm.slots, row.reports)?;
        farm.wins = farm.wins.checked_add(1).ok_or(INVALID)?;
        farm.gold = farm.gold.checked_add(reward.gold).ok_or(INVALID)?;
        farm.xp = farm.xp.checked_add(reward.xp).ok_or(INVALID)?;
        farm.items = farm
            .items
            .checked_add(reward.items.len() as u64)
            .ok_or(INVALID)?;
    }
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

impl Session {
    pub(in crate::session) fn settle_farms(&mut self, now_ms: u64) -> Result<bool, String> {
        if self.live.farm_hold || self.live.storage_hold || due(&self.state, now_ms).is_none() {
            return Ok(false);
        }
        let mut next = self.live.snapshot(&self.state)?;
        for _ in 0..BATCH {
            let Some(index) = due(&next, now_ms) else {
                break;
            };
            tick(&mut next, index)?;
        }
        next.finish_road_change().map_err(super::super::explain)?;
        self.persist_inner(next, None, true)
    }
}
