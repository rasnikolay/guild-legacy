//! Одиночная вылазка в отдельной копии отряда до первого найма.
use super::{Campaign, FOUNDER, PartyState, State, WRONG};

// В исходной копии номер последней вылазки может быть выше ревизии.
// У каждого завершённого боя отряда есть две записи — старт и итог.
// Поэтому даже после повторного открытия верхнюю границу выданных
// номеров можно восстановить по двум счётчикам, не меняя историю R02.
fn attempt_bound(state: &State) -> u64 {
    let closed = state.last.map_or(0, |result| result.attempt);
    closed.saturating_add(state.revision / 2)
}

impl Campaign {
    /// В том числе дома до первой вылазки и между попытками.
    pub fn solo(&self) -> Result<State, String> {
        let saved = self.party.snapshot();
        if saved.roster.heroes().len() != 1 || saved.roster.founder() != FOUNDER {
            return Err("Одиночная вылазка доступна только до найма второго героя.".into());
        }
        if saved.assignments.active.is_some() && saved.continuation.is_none() {
            return Err("Сначала завершите начатый бой отряда.".into());
        }
        self.projection()
    }

    /// Сеанс передаёт результат одного State::apply с обновлённым журналом.
    /// Исход боя и начисления здесь повторно не рассчитываем.
    pub fn advance_solo(&self, next: &State) -> Result<Self, String> {
        let current = self.solo()?;
        if current.revision.checked_add(1) != Some(next.revision)
            || current.campaign != next.campaign
            || current.story != next.story
            || current.guild != next.guild
            || current.founder != next.founder
        {
            return Err(WRONG.into());
        }

        let saved = self.party.snapshot();
        let generation = saved.version.generation;
        // Резервируем возможность открыть скорректированный снимок уже
        // перед стартом, чтобы не застрять на записи окончательного итога.
        let reopened = generation.checked_add(1).ok_or("Сеанс исчерпан.")?;
        let mut copy = Self::migrate(next, generation)?;
        let migrated = copy.party.snapshot();
        let previous = saved.assignments.last_attempt;
        if next.active.is_some() {
            // До итога R02 требует номер last + 1. В исходном формате v4
            // места нет, поэтому переносим выбор из v5 при каждой записи.
            if current.active.is_none() && previous > attempt_bound(next) {
                return Err("Невозможно сохранить нумерацию походов отряда.".into());
            }
            if migrated.formation != saved.formation {
                let mut snapshot = migrated.clone();
                snapshot.formation = saved.formation.clone();
                copy.party = PartyState::restore(snapshot, reopened).map_err(|_| WRONG)?;
            }
            return Ok(copy);
        }

        // После итога пропускаем все номера, которые мог выдать отряд.
        // Домашняя команда без вылазки сохраняет прежний счётчик и строй.
        let floor = if current.active.is_some() {
            attempt_bound(next)
        } else {
            previous
        };
        if migrated.assignments.last_attempt < floor || migrated.formation != saved.formation {
            let mut snapshot = migrated.clone();
            snapshot.assignments.last_attempt = snapshot.assignments.last_attempt.max(floor);
            snapshot.formation = saved.formation.clone();
            copy.party = PartyState::restore(snapshot, reopened).map_err(|_| WRONG)?;
        }
        Ok(copy)
    }
}

#[cfg(test)]
mod tests;
