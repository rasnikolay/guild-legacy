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

pub fn reaction_id(r: Option<guild_systems::skills::Branch>) -> &'static str {
    use guild_systems::skills::Branch;
    match r {
        Some(Branch::Assault) => "assault",
        Some(Branch::Defense) => "defense",
        _ => "none",
    }
}
pub fn reactions(s: &State, f: &Formation) -> Result<Vec<(HeroId, arena::Reaction)>, String> {
    use guild_systems::skills::Branch;
    s.skills.validate_roster(&s.loadouts, &s.roster()?)?;
    let mut choices = Vec::new();
    for hero in f.participants() {
        let sets = s
            .loadouts
            .iter()
            .find(|p| p.owner() == hero)
            .ok_or("Нет наборов героя.")?;
        match sets.reaction() {
            None => {}
            Some(Branch::Assault) => choices.push((hero, arena::Reaction::Assault)),
            Some(Branch::Defense) => choices.push((hero, arena::Reaction::Defense)),
            _ => return Err("Недоступная реакция.".into()),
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

    #[test]
    fn старая_ветвь_не_должна_включать_реакцию_без_выбора() {
        let mut s = State::new(std::num::NonZeroU128::MIN, "test", "Г", "А").unwrap();
        s.skills.training = true;
        s.skills.guild_drill = true;
        s.progress.gain_experience(415).unwrap();
        let main = Selection::from_ids([1, 0, 0]).unwrap();
        for n in 1..=4 {
            s.skills.credit(FOUNDER, n, 1, [0, 0, 3, 0], main).unwrap();
        }
        s.loadouts[0].set_selection(Selection::from_ids([1, 0, 1]).unwrap());
        assert!(reactions(&s, &solo()).unwrap().is_empty());
        s.loadouts[0].restore_reactions([1, 0, 0]).unwrap();
        assert_eq!(
            reactions(&s, &solo()).unwrap(),
            vec![(FOUNDER, arena::Reaction::Assault)]
        );
    }
}
