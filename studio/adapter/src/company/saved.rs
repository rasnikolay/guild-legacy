use guild_systems::campaign::State;
pub(crate) fn saved_reserves(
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
                    _ => return Err("Экран изменился. Откройте действие ещё раз.".into()),
                },
            ))
        })
        .collect()
}
pub(crate) fn saved_reactions(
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
                    _ => return Err("Экран изменился. Откройте действие ещё раз.".into()),
                },
            ))
        })
        .collect()
}
