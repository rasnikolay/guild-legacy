//! Один набор фактов на квитанцию. Архив не восстанавливает факты из текущих наборов.
use super::{INVALID, State};
use crate::arena::DecisionFacts;

pub(super) type Saved = (u64, Vec<DecisionFacts>);
fn check(s: &State, n: u64, facts: &[DecisionFacts]) -> Result<(), &'static str> {
    let c = &s.trails.company;
    let threats = if s.last.is_some_and(|e| e.attempt == n) {
        &c.threats
    } else {
        &c.previous
            .iter()
            .find(|r| r.end.attempt == n)
            .ok_or(INVALID)?
            .threats
    };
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
