//! Снимок хранит входы в расчёт и номер шага. При открытии одного боя
//! воспроизводим только его шаги, без накопления событий и без выдачи наград.
use super::{Arena, State};
use crate::arena::{Build, CLASSIC_RULES, Plan};
use guild_systems::{campaign::FOUNDER, growth::PersonalProgress, room::Rules, stats::stats};

fn saved_choices(
    state: &State,
    attempt: u64,
) -> Vec<(guild_systems::ids::HeroId, crate::arena::Specialization)> {
    use crate::arena::Specialization as S;
    use guild_systems::skills::Mode;
    state
        .trails
        .company
        .specializations
        .get(&attempt)
        .into_iter()
        .flatten()
        .map(|&(id, m)| {
            (
                id,
                match m {
                    Mode::Rescue => S::Rescue,
                    Mode::Finish => S::Finish,
                    Mode::Rally => S::Rally,
                    Mode::Relay => S::Relay,
                },
            )
        })
        .collect()
}
fn saved_pairs(s: &State, n: u64) -> Vec<(guild_systems::ids::HeroId, crate::arena::Pair)> {
    s.trails
        .company
        .pairs
        .get(&n)
        .into_iter()
        .flatten()
        .map(|c| {
            (
                c.hero,
                match c.pair {
                    guild_systems::skills::Pair::Guard => crate::arena::Pair::Guard,
                    guild_systems::skills::Pair::Tempo => crate::arena::Pair::Tempo,
                },
            )
        })
        .collect()
}
pub(super) fn saved_reserves(
    s: &State,
    n: u64,
) -> Result<Vec<(guild_systems::ids::HeroId, crate::arena::Secondary)>, String> {
    s.trails
        .company
        .reserves
        .iter()
        .filter(|((attempt, _), _)| *attempt == n)
        .map(|(&(_, id), r)| {
            Ok((
                id,
                match r {
                    guild_systems::skills::Secondary::Sweep => crate::arena::Secondary::Sweep,
                    guild_systems::skills::Secondary::BraceHit => crate::arena::Secondary::BraceHit,
                    _ => return Err(super::STALE.into()),
                },
            ))
        })
        .collect()
}
pub(super) fn saved_reactions(
    s: &State,
    n: u64,
) -> Result<Vec<(guild_systems::ids::HeroId, crate::arena::Reaction)>, String> {
    use crate::arena::Reaction;
    use guild_systems::skills::Branch;
    s.trails
        .company
        .reactions
        .iter()
        .filter(|((attempt, _), _)| *attempt == n)
        .map(|(&(_, id), r)| {
            Ok((
                id,
                match r {
                    Branch::Assault => Reaction::Assault,
                    Branch::Defense => Reaction::Defense,
                    _ => return Err(super::STALE.into()),
                },
            ))
        })
        .collect()
}
pub(super) fn check_start(state: &State) -> Result<(), String> {
    let run = state.run().ok_or(super::STALE)?;
    let n = state.active.ok_or(super::STALE)?.attempt;
    let mut choices = crate::company::options::reserves(state, &run.formation)?;
    choices.sort_by_key(|row| row.0);
    let mut reactions = crate::company::options::reactions(state, &run.formation)?;
    reactions.sort_by_key(|row| row.0);
    if choices != saved_reserves(state, n)? || reactions != saved_reactions(state, n)? {
        return Err(super::STALE.into());
    }
    if crate::company::specialties::choices(state, &run.formation)?
        != saved_choices(state, state.active.ok_or(super::STALE)?.attempt)
        || crate::company::pairs::choices(state, &run.formation)?
            != saved_pairs(state, state.active.ok_or(super::STALE)?.attempt)
    {
        return Err(super::STALE.into());
    }
    Ok(())
}

pub(super) fn open(state: &State) -> Result<Arena, String> {
    state.validate()?;
    let point = state.active.ok_or("Нет активной встречи.")?;
    let route = state.trails.current;
    if let Some(run) = state.run() {
        let members = crate::company::members(
            &state.roster()?,
            &state.inventory,
            &state.loadouts,
            &run.formation,
        )?;
        let plan = if let Some(mission) = &run.mission {
            let mut scenario = super::atlas::scenario(mission)?;
            if state.trails.rules == Rules::Tactics {
                scenario = scenario.with_tactics();
                if run.focused_power {
                    scenario = scenario.with_focused_power();
                }
            }
            Plan::with_scenario(scenario, point.encounter, 17, &run.formation, members)?
                .with_specializations(saved_choices(state, point.attempt))?
                .with_pairs(saved_pairs(state, point.attempt))?
                .with_reserves(saved_reserves(state, point.attempt)?)?
                .with_reactions(saved_reactions(state, point.attempt)?)?
        } else {
            Plan::with_party(route, point.encounter, 17, &run.formation, members)?
        };
        let plan = if let Some(order) = super::orders::choice(state, point.attempt)? {
            plan.with_order(order)?
        } else {
            plan
        };
        return if run.tick == 0 {
            plan.start()
        } else {
            plan.restore(&plan.checkpoint(run.tick))
        };
    }
    let (stats, tick) = if let Some(saved) = &state.trails.resume {
        let progress = PersonalProgress::restore(state.progress.total_experience(), saved.choice)
            .map_err(|_| "Не удалось восстановить выбор героя.")?;
        (stats(&saved.gear, &progress), saved.tick)
    } else {
        let gear = state
            .inventory
            .equipped(FOUNDER)
            .ok_or("Снаряжение недоступно.")?;
        (stats(gear, &state.progress), 0)
    };
    let plan = match state.trails.rules {
        Rules::Party | Rules::Scenario | Rules::Tactics => return Err("Нет состава похода.".into()),
        Rules::Classic => Plan::new(route, point.encounter, stats, 17, CLASSIC_RULES)?,
        Rules::Build => Plan::with_build(
            route,
            point.encounter,
            stats,
            17,
            Build::from_selection(FOUNDER, state.loadouts[0].selection()),
        )?,
    };
    if tick == 0 {
        plan.start()
    } else {
        plan.restore(&plan.checkpoint(tick))
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::wire::{decode, encode};
    use guild_systems::campaign::Command;
    use std::num::NonZeroU128;

    fn step(state: &State, command: Command) -> State {
        state.apply(state.revision, command).unwrap().unwrap()
    }
    fn start() -> State {
        step(
            &State::new(NonZeroU128::MIN, "test", "А", "Б").unwrap(),
            Command::Begin,
        )
    }
    fn save(state: &State, tick: u64) -> Command {
        Command::SaveRoom {
            point: state.active.unwrap(),
            tick,
            playback: state.playback().unwrap(),
        }
    }

    #[test]
    fn продолжение_должно_восстановить_замах_и_паузу() {
        let state = start();
        let mut arena = open(&state).unwrap();
        arena.pulse(4).unwrap();
        assert_eq!(arena.view()["rules_version"], 3);
        assert!(!arena.view()["windups"].as_array().unwrap().is_empty());
        let mut command = save(&state, arena.tick());
        if let Command::SaveRoom { playback, .. } = &mut command {
            playback.paused = true;
        }
        let saved = step(&state, command.clone());
        let copy = decode(&encode(&saved).unwrap()).unwrap();
        assert!(copy.playback().unwrap().paused);
        assert_eq!(open(&copy).unwrap().view(), arena.view());
        assert!(copy.apply(copy.revision, command).unwrap().is_none());
    }
    #[test]
    fn выход_до_первого_шага_не_должен_менять_ревизию() {
        let state = start();
        assert!(
            state
                .apply(state.revision, save(&state, 0))
                .unwrap()
                .is_none()
        );
    }
    #[test]
    fn старый_поход_должен_продолжаться_по_старым_правилам() {
        let mut state = start();
        state.trails.rules = Rules::Classic;
        let copy = decode(&encode(&state).unwrap()).unwrap();
        let next = step(
            &copy,
            Command::Finish {
                point: copy.active.unwrap(),
                won: true,
                steps: 100,
            },
        );
        assert_eq!(open(&next).unwrap().view()["rules_version"], 1);
    }
    #[test]
    fn продолжение_должно_отклонять_запредельный_шаг_до_расчёта() {
        let state = start();
        let mut saved = step(&state, save(&state, 4));
        saved.trails.resume.as_mut().unwrap().tick = u64::MAX;
        assert!(open(&saved).is_err());
        assert!(encode(&saved).is_err());
    }

    #[test]
    fn новый_бонус_должен_действовать_только_со_следующего_зала() {
        use guild_systems::growth::PersonalChoice::{Attack, Health};
        let mut state = start();
        state.progress = PersonalProgress::restore(400, Some(Attack)).unwrap();
        let saved = step(&state, save(&state, 4));
        let changed = step(&saved, Command::Choose(Health));
        let copy = decode(&encode(&changed).unwrap()).unwrap();
        assert_eq!(open(&copy).unwrap().view(), open(&saved).unwrap().view());
        let next = step(
            &copy,
            Command::Finish {
                point: copy.active.unwrap(),
                won: true,
                steps: 100,
            },
        );
        assert_eq!(open(&next).unwrap().view()["hero_max"], 35);
    }
}
