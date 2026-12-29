//! У активной группы снимок совпадает с заблокированным выбором.
//! У вернувшейся группы проверяем только сохранённый последний зал.
use super::{State, company::BAD};
use crate::{
    formation::Formation,
    room::{Rules, Summary},
    skills::{Branch, Secondary},
};

impl State {
    pub(super) fn freeze_options(&mut self, n: u64) -> Result<(), &'static str> {
        let c = &mut self.trails.company;
        for id in c.runs.get(&n).ok_or(BAD)?.formation.participants() {
            let sets = self.loadouts.iter().find(|p| p.owner() == id).ok_or(BAD)?;
            if let Some(r) = sets.reaction() {
                c.reactions.insert((n, id), r);
            }
            if let Some(r) = sets.reserve() {
                c.reserves.insert((n, id), r);
            }
        }
        Ok(())
    }

    pub(super) fn validate_options(&self) -> Result<(), &'static str> {
        let c = &self.trails.company;
        let mut count = 0;
        for (&n, run) in &c.runs {
            for id in run.formation.participants() {
                let sets = self.loadouts.iter().find(|p| p.owner() == id).ok_or(BAD)?;
                let saved = c.reserves.get(&(n, id)).copied();
                let reaction = c.reactions.get(&(n, id)).copied();
                count += usize::from(reaction.is_some());
                if saved != sets.reserve()
                    || reaction != sets.reaction()
                    || (saved.is_some() || reaction.is_some())
                        && self.context(n).ok_or(BAD)?.rules != Rules::Tactics
                {
                    return Err(BAD);
                }
                count += usize::from(saved.is_some());
            }
        }
        let mut check = |n: u64, team: &(Formation, Vec<Summary>), schools: &[[u32; 2]]| {
            for (i, (id, r)) in team.0.participants().zip(&team.1).enumerate() {
                let reserve = c.reserves.get(&(n, id));
                let school = schools.get(i).copied().unwrap_or_default();
                if c.bonuses.contains_key(&n) {
                    let sets = self.loadouts.iter().find(|p| p.owner() == id).ok_or(BAD)?;
                    if reserve.copied() != sets.reserve()
                        || c.reactions.get(&(n, id)).copied() != sets.reaction()
                    {
                        return Err(BAD);
                    }
                }
                if let Some(branch) = c.reactions.get(&(n, id)) {
                    count += 1;
                    if !self.skills.guild_drill
                        || school != [0; 2]
                        || !matches!(
                            (branch, reserve),
                            (Branch::Assault, None | Some(Secondary::BraceHit))
                                | (Branch::Defense, None | Some(Secondary::Sweep))
                        )
                    {
                        return Err(BAD);
                    }
                }
                if let Some(choice) = reserve {
                    count += 1;
                    if !self.skills.training
                        || school != [0; 2]
                        || match choice {
                            Secondary::Sweep => r.useful[2] > 1,
                            Secondary::BraceHit => r.useful[3] > 1,
                            _ => true,
                        }
                    {
                        return Err(BAD);
                    }
                } else if school
                    .iter()
                    .chain(&r.useful[2..])
                    .filter(|&&v| v > 0)
                    .count()
                    > 1
                {
                    return Err(BAD);
                }
            }
            Ok(())
        };
        if let Some(team) = &c.last_team {
            check(self.last.ok_or(BAD)?.attempt, team, &c.school_uses)?;
        }
        for a in &c.previous {
            check(a.end.attempt, &a.team, &a.schools)?;
        }
        if count != c.reserves.len() + c.reactions.len() {
            return Err(BAD);
        }
        Ok(())
    }
}
