//! Один набор фактов на квитанцию. Архив не восстанавливает факты из текущих наборов.
use super::{INVALID, State};
use crate::arena::DecisionFacts;

pub(super) type Saved = (u64, Vec<DecisionFacts>);
fn check(s: &State, n: u64, facts: &[DecisionFacts]) -> Result<(), &'static str> {
    let c = &s.trails.company;
    let (threats, (team, reports)) = if s.last.is_some_and(|e| e.attempt == n) {
        (&c.threats, c.last_team.as_ref().ok_or(INVALID)?)
    } else {
        let row = c
            .previous
            .iter()
            .find(|r| r.end.attempt == n)
            .ok_or(INVALID)?;
        (&row.threats, &row.team)
    };
    if team.participants().count() != facts.len()
        || team
            .participants()
            .zip(facts)
            .any(|(hero, f)| f.belt != c.belts.get(&(n, hero)).copied())
    {
        return Err(INVALID);
    }
    if facts.iter().any(|f| f.rear_reply.is_some()) {
        let ticks = super::moments::read(s, n)?.1;
        let mut actions = std::collections::BTreeSet::new();
        let places = team.slots();
        for (i, f) in facts.iter().enumerate() {
            let Some(reply) = f.rear_reply else { continue };
            let hero = team.participants().nth(i).ok_or(INVALID)?;
            // При гибели врага остаётся время отменённого, а не состоявшегося удара.
            if !places[2..].contains(&Some(hero))
                || !actions.insert(reply.action_id)
                || reply.tick >= ticks
                || (reply.hp != 0
                    && (reply.contact_tick >= ticks
                        || threats.get(i).ok_or(INVALID)?.flank.contacts == 0))
            {
                return Err(INVALID);
            }
        }
    }
    let recipient = |id: crate::arena::Recipient| {
        team.participants()
            .position(|hero| hero == id.0)
            .ok_or(INVALID)
    };
    if facts.iter().any(|f| f.best_guard.is_some()) {
        let ticks = super::moments::read(s, n)?.1;
        let mut contacts = std::collections::BTreeMap::new();
        let mut totals = vec![(0u64, 0u64, 0u64); reports.len()];
        for (i, f) in facts.iter().enumerate() {
            let Some(g) = f.best_guard else { continue };
            let j = recipient(g.victim_id)?;
            let r = reports.get(j).ok_or(INVALID)?;
            if i == j || g.tick >= ticks {
                return Err(INVALID);
            }
            // Прикрытие и защита строя могут помочь на одном контакте.
            let (blocked, loss, brace) = &mut totals[j];
            let (first, sum) = contacts.entry(g.action_id).or_insert_with(|| {
                *blocked += u64::from(g.blocked);
                *loss += u64::from(g.hp_loss);
                (g, 0u64)
            });
            *sum += u64::from(g.absorbed);
            if g.by_attack == crate::arena::Secondary::BraceHit {
                *brace += u64::from(g.absorbed);
            }
            if first.tick != g.tick
                || first.victim_id != g.victim_id
                || first.blocked != g.blocked
                || first.hp_loss != g.hp_loss
                || *sum > u64::from(g.blocked)
                || *blocked > u64::from(r.blocked)
                || *loss > u64::from(r.damage_taken)
                || *brace > u64::from(r.brace_blocked)
            {
                return Err(INVALID);
            }
        }
    }
    if facts.iter().any(|f| f.heavy_stagger.is_some()) {
        let mut remaining = threats
            .iter()
            .map(|t| t.heavy.interrupted)
            .collect::<Vec<_>>();
        let ticks = super::moments::read(s, n)?.1;
        let mut interrupted = std::collections::BTreeSet::new();
        for (i, f) in facts.iter().enumerate() {
            let Some(hit) = f.heavy_stagger else { continue };
            if let Some(target) = hit.victim_id {
                let left = remaining.get_mut(recipient(target)?).ok_or(INVALID)?;
                *left = left.checked_sub(1).ok_or(INVALID)?;
            }
            // Время отменённого контакта может быть позже исхода.
            if hit.tick >= ticks
                || reports.get(i).ok_or(INVALID)?.interrupted == 0
                || !interrupted.insert(hit.action_id)
            {
                return Err(INVALID);
            }
        }
        let targets = threats
            .iter()
            .map(|t| u64::from(t.heavy.interrupted))
            .sum::<u64>();
        if interrupted.len() as u64 > targets {
            return Err(INVALID);
        }
    }
    if facts.iter().any(|f| f.best_heal.is_some()) {
        let ticks = super::moments::read(s, n)?.1;
        let totals = c.healing.get(&n).ok_or(INVALID)?;
        let mut received = vec![0u64; totals.len()];
        for (i, f) in facts.iter().enumerate() {
            let Some(heal) = f.best_heal else { continue };
            if heal.tick >= ticks || u64::from(heal.total()) > totals.get(i).ok_or(INVALID)?[0] {
                return Err(INVALID);
            }
            for target in std::iter::once(heal.primary).chain(heal.extra) {
                let j = team
                    .participants()
                    .position(|h| h == target.hero_id)
                    .ok_or(INVALID)?;
                let sum = received.get_mut(j).ok_or(INVALID)?;
                *sum += u64::from(target.restored);
                if *sum > totals[j][1] {
                    return Err(INVALID);
                }
            }
        }
    }
    let mut breaks = facts.iter().filter_map(|f| f.shield_break);
    if let Some(hit) = breaks.next()
        && (breaks.next().is_some() || hit.tick >= super::moments::read(s, n)?.1)
    {
        return Err(INVALID);
    }
    if facts.is_empty()
        || facts.len() != threats.len()
        || facts
            .iter()
            .zip(threats)
            .any(|(f, t)| f.shield_left != facts[0].shield_left || !f.consistent_with(t))
    {
        return Err(INVALID);
    }
    Ok(())
}
pub(crate) fn read(s: &State, n: u64) -> Result<Vec<DecisionFacts>, &'static str> {
    let Some(bytes) = s.trails.company.decisions.get(&n) else {
        return Ok(vec![]);
    };
    let facts: Vec<DecisionFacts> = serde_json::from_slice(bytes).map_err(|_| INVALID)?;
    check(s, n, &facts)?;
    Ok(facts)
}
pub(crate) fn record(s: &mut State, n: u64, facts: &[DecisionFacts]) -> Result<(), &'static str> {
    check(s, n, facts)?;
    if s.trails.company.decisions.contains_key(&n) {
        return Err(INVALID);
    }
    s.trails
        .company
        .decisions
        .insert(n, serde_json::to_vec(facts).map_err(|_| INVALID)?);
    Ok(())
}
pub(super) fn capture(s: &State) -> Result<Vec<Saved>, &'static str> {
    s.trails
        .company
        .decisions
        .keys()
        .map(|&n| Ok((n, read(s, n)?)))
        .collect()
}
