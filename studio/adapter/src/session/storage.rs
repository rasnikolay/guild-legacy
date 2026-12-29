//! Разрешение только на разгрузку. Отказ ввода-вывода или чужая запись
//! никогда не подтверждают, что наша исходная точка восстановлена.
use super::{Page, STALE, Session, State, Value};
use crate::{
    store::{NO_SPACE, checkpoint_limit, exhausted_attempt, outcome_reserve},
    wire::{TOO_LARGE, encode},
};

fn active(s: &State) -> bool {
    s.active.is_some() || !s.trails.company.bonuses.is_empty()
}

pub(super) fn confirmed(before: &State, saved: &State, error: &str) -> bool {
    matches!(error, NO_SPACE | TOO_LARGE) && active(before) && before == saved
}

pub(super) fn tight(s: &State) -> Result<bool, String> {
    match encode(s) {
        Ok(bytes) => Ok(bytes.len() > guild_profiles::MAX_BYTES.saturating_sub(outcome_reserve(s))),
        Err(e) if e == TOO_LARGE => Ok(true),
        Err(e) => Err(e),
    }
}

pub(super) fn required(s: &State) -> Result<bool, String> {
    Ok(active(s) && (s.trails.company.storage_hold || tight(s)?))
}

// Пока размер сам запрещает продолжение, новая метка могла бы сделать
// даже снятие одной булавки дороже исходной записи. После разгрузки
// остановку обязательно сохраняем явно до ручного продолжения.
pub(super) fn hold(next: &mut State) -> Result<(), String> {
    if !required(next)? {
        next.trails.company.storage_hold = true;
    }
    Ok(())
}

pub(super) fn resume(s: &State, saved: &State) -> Result<Option<State>, String> {
    if s != saved {
        return Err(STALE.into());
    }
    // Без записи разгрузки повтор той же порции снова упрётся в резерв.
    if !s.trails.company.storage_hold {
        // После повторного входа над мягким пределом нужна новая явная команда,
        // но не ещё одна запись пустого разбора.
        if exhausted_attempt(s).is_some() && encode(s)?.len() <= checkpoint_limit(s) {
            return Ok(None);
        }
        return Err(NO_SPACE.into());
    }
    let mut next = s.clone();
    next.trails.company.storage_hold = false;
    next.revision = next.revision.checked_add(1).ok_or(STALE)?;
    // В резерв должна войти именно новая запись, без временной метки
    // остановки, но с возможным дополнительным разрядом ревизии.
    if tight(&next)?
        && (exhausted_attempt(&next).is_none() || encode(&next)?.len() > checkpoint_limit(&next))
    {
        return Err(NO_SPACE.into());
    }
    Ok(Some(next))
}

// Только точное перечитывание снятой остановки с прежней границей входа
// позволяет продолжить расчёт. Долговечность замены всё ещё не подтверждена.
pub(super) fn recovered_resume(
    next: &State,
    current: &State,
    opening: Option<u64>,
    live: &super::runs::Live,
    mut reply: Value,
    error: String,
) -> Result<Value, String> {
    if current != next
        || !live.waiting()
        || live.held_opening() != opening
        || reply["home"]["away_pending"] != true
        || reply["home"]["storage_hold"] != false
    {
        return Err(error);
    }
    reply["ok"] = false.into();
    reply["code"] = "resume_recovered".into();
    reply["error"] = format!(
        "Продолжение перечитано. Сохранность при отключении питания не подтверждена. {error}"
    )
    .into();
    Ok(reply)
}

pub(super) fn recover_limit(
    before: &State,
    saved: &State,
    error: &str,
    opening: Option<u64>,
) -> Option<super::runs::Live> {
    if error != TOO_LARGE || !confirmed(before, saved, error) {
        return None;
    }
    let mut live = super::runs::Live::after_write_error(saved, opening).ok()?;
    live.storage_hold = true;
    Some(live)
}

impl Session {
    // Переполнение может обнаружиться ещё при расчёте места для повтора.
    pub(super) fn storage_error(&mut self, error: String, opening: Option<u64>) -> String {
        if error == TOO_LARGE
            && let Ok(Some(saved)) = self.store.read()
            && let Some(live) = recover_limit(&self.state, &saved, &error, opening)
        {
            self.live = live;
            return NO_SPACE.into();
        }
        error
    }
    pub(super) fn resume_storage(&mut self) -> Result<Value, String> {
        let saved = self.store.read()?.ok_or(STALE)?;
        if let Some(next) = resume(&self.state, &saved)? {
            let opening = self.live.held_opening();
            if let Err(error) = self.persist(next.clone()) {
                if self.profiles.unavailable || self.page != Page::Home {
                    return Err(error);
                }
                if self.state == next {
                    self.live.resumed_attempt = exhausted_attempt(&next);
                }
                return recovered_resume(
                    &next,
                    &self.state,
                    opening,
                    &self.live,
                    self.reply("home", Value::Null),
                    error,
                );
            }
        }
        self.live.resumed_attempt = exhausted_attempt(&self.state);
        self.live.time = Default::default();
        self.live.storage_hold = false;
        self.open_page(Page::Home)?;
        Ok(self.reply("home", Value::Null))
    }
}
