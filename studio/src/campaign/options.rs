//! У активной группы снимок совпадает с заблокированным выбором.
//! После возвращения сверяем последний зал и накопленные итоги с выбором при выходе.
use super::{
    State,
    company::{BAD, Company},
};
use crate::{
    formation::Formation,
    ids::HeroId,
    room::{Rules, Summary},
    skills::{Branch, Secondary, Selection},
};

impl Company {
    pub(super) fn clear_options(&mut self, attempt: u64) {
        self.belts.retain(|(n, _), _| *n != attempt);
        self.reactions.retain(|(n, _), _| *n != attempt);
        self.reserves.retain(|(n, _), _| *n != attempt);
    }
}

impl State {
    pub(super) fn freeze_options(&mut self, n: u64) -> Result<(), &'static str> {
        let c = &mut self.trails.company;
        for id in c.runs.get(&n).ok_or(BAD)?.formation.participants() {
            let sets = self.loadouts.iter().find(|p| p.owner() == id).ok_or(BAD)?;
            if let Some(slots) = sets.selection().belt {
                c.belts.insert((n, id), slots);
            }
            if let Some(r) = sets.reaction() {
                c.reactions.insert((n, id), r);
            }
            if let Some(r) = sets.reserve() {
                c.reserves.insert((n, id), r);
            }
        }
        Ok(())
    }

    // Лечение и бонус пробития накапливаются за всю попытку. Получатель
    // лечения может не владеть им, проверяем только автора действия.
    fn saved_belt(
        &self,
        n: u64,
        hero: HeroId,
        index: usize,
    ) -> Result<Option<Selection>, &'static str> {
        let c = &self.trails.company;
        let Some(&slots) = c.belts.get(&(n, hero)) else {
            return Ok(None);
        };
        let selection = Selection::default().with_slots(slots).map_err(|_| BAD)?;
        let healed = c
            .healing
            .get(&n)
            .and_then(|v| v.get(index))
            .is_some_and(|h| h[2] > 0);
        let sundered = c
            .shield_bonus
            .get(&n)
            .and_then(|v| v.get(index))
            .is_some_and(|&amount| amount > 0);
        if selection.belt != Some(slots)
            || !self.loadouts.iter().any(|set| set.owner() == hero)
            || slots
                .iter()
                .any(|&code| code != 0 && !self.skills.available(hero, code))
            || healed && !selection.has_secondary(Secondary::Mend)
            || sundered && !selection.has_secondary(Secondary::Sunder)
        {
            return Err(BAD);
        }
        Ok(Some(selection))
    }

    pub(super) fn validate_options(&self) -> Result<(), &'static str> {
        let c = &self.trails.company;
        let mut count = 0;
        for (&n, run) in &c.runs {
            for (i, id) in run.formation.participants().enumerate() {
                let sets = self.loadouts.iter().find(|p| p.owner() == id).ok_or(BAD)?;
                let belt = self.saved_belt(n, id, i)?;
                count += usize::from(belt.is_some());
                let saved = c.reserves.get(&(n, id)).copied();
                let reaction = c.reactions.get(&(n, id)).copied();
                count += usize::from(reaction.is_some());
                if belt.and_then(|s| s.belt) != sets.selection().belt
                    || saved != sets.reserve()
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
                let belt = self.saved_belt(n, id, i)?;
                if let Some(selection) = belt {
                    count += 1;
                    if !matches_report(selection, reserve.copied(), r, school)
                        || r.useful
                            .into_iter()
                            .zip(self.skills.record(id).mastery)
                            .any(|(uses, total)| u64::from(uses.min(3)) > total)
                    {
                        return Err(BAD);
                    }
                }
                if c.bonuses.contains_key(&n) {
                    let sets = self.loadouts.iter().find(|p| p.owner() == id).ok_or(BAD)?;
                    if belt.and_then(|s| s.belt) != sets.selection().belt
                        || reserve.copied() != sets.reserve()
                        || c.reactions.get(&(n, id)).copied() != sets.reaction()
                    {
                        return Err(BAD);
                    }
                }
                if let Some(branch) = c.reactions.get(&(n, id)) {
                    count += 1;
                    if !self.skills.guild_drill
                        || belt.map_or(school != [0; 2], |s| {
                            !matches!(
                                (branch, s.secondary),
                                (Branch::Assault, Some(Secondary::Sweep))
                                    | (Branch::Defense, Some(Secondary::BraceHit))
                            )
                        })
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
                        || belt.is_none() && school != [0; 2]
                        || match choice {
                            Secondary::Sweep => r.useful[2] > 1,
                            Secondary::BraceHit => r.useful[3] > 1,
                            _ => true,
                        }
                    {
                        return Err(BAD);
                    }
                } else if belt.is_none()
                    && school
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
        if count != c.reserves.len() + c.reactions.len() + c.belts.len() {
            return Err(BAD);
        }
        Ok(())
    }
}

// Обычная атака не занимает место. Владелец уже сменил набор или ушёл
// в новый поход, поэтому текущие ячейки с этим отчётом не сравниваем.
fn matches_report(
    selection: Selection,
    reserve: Option<Secondary>,
    report: &Summary,
    school: [u32; 2],
) -> bool {
    use Secondary::{BraceHit, Cover, Sunder, Sweep};
    if let Some(skill) = reserve
        && (!selection.fits_reserve(skill)
            || !matches!(
                (selection.secondary, skill),
                (Some(Sweep), BraceHit) | (Some(BraceHit), Sweep)
            ))
    {
        return false;
    }
    let [_, power, sweep, brace] = report.useful;
    (power == 0 || selection.slots().contains(&1))
        && [
            (Sweep, sweep),
            (BraceHit, brace),
            (Cover, school[0]),
            (Sunder, school[1]),
        ]
        .into_iter()
        .all(|(skill, uses)| uses == 0 || selection.has_secondary(skill) || reserve == Some(skill))
}

#[cfg(test)]
#[path = "belt_tests.rs"]
mod belt_tests;
