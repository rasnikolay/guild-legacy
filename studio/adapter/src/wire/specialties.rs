use super::{Deserialize, INVALID, Serialize, State};
use guild_systems::{ids::HeroId, skills::Mode};

// В профиле сохраняем отдельно выбор двора и зафиксированный план каждого похода.
#[derive(Serialize, Deserialize)]
struct Plan(u64, u8, Vec<(u64, u8)>);
#[derive(Serialize, Deserialize)]
pub(super) struct Saved([bool; 3], Vec<(u64, [u8; 3])>, Vec<Plan>);
pub(super) fn capture(s: &State) -> Option<Saved> {
    let studies = s.skills.studies;
    let sets = s
        .loadouts
        .iter()
        .map(|pair| (pair.owner().get(), pair.specialization_ids()))
        .filter(|(_, ids)| *ids != [0; 3])
        .collect::<Vec<_>>();
    let plans = s
        .trails
        .company
        .specializations
        .iter()
        .map(|(&n, modes)| {
            Plan(
                n,
                crate::arena::specialized_version(s.support_run(n)),
                modes.iter().map(|(id, m)| (id.get(), *m as u8)).collect(),
            )
        })
        .collect::<Vec<_>>();
    (studies != [false; 3] || !sets.is_empty() || !plans.is_empty())
        .then_some(Saved(studies, sets, plans))
}
pub(super) fn restore(s: &mut State, saved: Option<Saved>) -> Result<(), &'static str> {
    let Some(Saved(studies, sets, plans)) = saved else {
        return Ok(());
    };
    if studies == [false; 3]
        || sets.len() > s.loadouts.len()
        || plans.len() > s.trails.company.runs.len()
    {
        return Err(INVALID);
    }
    s.skills.studies = studies;
    for (id, choice) in sets {
        let pair = s
            .loadouts
            .iter_mut()
            .find(|p| p.owner().get() == id)
            .ok_or(INVALID)?;
        if choice == [0; 3] || pair.specialization_ids() != [0; 3] {
            return Err(INVALID);
        }
        pair.restore_specializations(choice)?;
    }
    s.skills.validate_roster(&s.loadouts, &s.roster()?)?;
    for Plan(n, version, rows) in plans {
        if version != crate::arena::specialized_version(s.support_run(n))
            || rows.is_empty()
            || rows.len() > super::limits::TEAM
        {
            return Err(INVALID);
        }
        let mut modes = Vec::new();
        for (hero, code) in rows {
            let mode = match code {
                1 => Mode::Rescue,
                2 => Mode::Finish,
                3 => Mode::Rally,
                4 => Mode::Relay,
                _ => return Err(INVALID),
            };
            modes.push((HeroId::new(hero).ok_or(INVALID)?, mode));
        }
        if s.trails.company.specializations.insert(n, modes).is_some() {
            return Err(INVALID);
        }
    }
    Ok(())
}
