//! Эти переключатели разрешают редактирование только после поддержки профилем.
//! Для продолжения используется ранее записанный выбор назначения.
use crate::arena;
use guild_systems::{campaign::State, formation::Formation, ids::HeroId, skills::Secondary};
pub const RESERVES_ENABLED: bool = false;
pub const REACTIONS_ENABLED: bool = false;
pub fn reserve_id(r: Option<Secondary>) -> &'static str {
    match r {
        Some(Secondary::Sweep) => "sweep",
        Some(Secondary::BraceHit) => "brace_hit",
        _ => "none",
    }
}
pub fn reserves(s: &State, f: &Formation) -> Result<Vec<(HeroId, arena::Secondary)>, String> {
    s.skills.validate_roster(&s.loadouts, &s.roster()?)?;
    let mut choices = Vec::new();
    for hero in f.participants() {
        let sets = s
            .loadouts
            .iter()
            .find(|p| p.owner() == hero)
            .ok_or("Нет наборов героя.")?;
        match sets.reserve() {
            None => {}
            Some(Secondary::Sweep) => choices.push((hero, arena::Secondary::Sweep)),
            Some(Secondary::BraceHit) => choices.push((hero, arena::Secondary::BraceHit)),
            _ => return Err("Недоступный резерв.".into()),
        }
    }
    Ok(choices)
}

#[cfg(test)]
mod tests {
    use super::*;
    use guild_systems::{campaign::FOUNDER, formation::Roster, skills::Selection};
    fn solo() -> Formation {
        Formation::restore(
            [Some(FOUNDER), None, None, None, None],
            Roster {
                available: &[FOUNDER],
                limit: 1,
            },
        )
        .unwrap()
    }
    #[test]
    fn отправка_должна_взять_резерв_только_у_подготовленного_героя() {
        let mut s = State::new(std::num::NonZeroU128::MIN, "test", "Г", "А").unwrap();
        assert!(reserves(&s, &solo()).unwrap().is_empty());
        s.skills.training = true;
        s.loadouts[0].set_selection(Selection::from_ids([2, 0, 0]).unwrap());
        s.loadouts[0].restore_reserves([1, 0, 0]).unwrap();
        assert!(reserves(&s, &solo()).is_err());
        s.progress.gain_experience(100).unwrap();
        assert_eq!(
            reserves(&s, &solo()).unwrap(),
            vec![(FOUNDER, arena::Secondary::Sweep)]
        );
    }
}
