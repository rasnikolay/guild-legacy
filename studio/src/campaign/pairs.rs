//! Выбор из набора переносится в назначение один раз. В квитанции остаётся
//! только результат последнего зала, без привязки к нынешнему инвентарю.
use super::{HeroId, ItemId, State, company::BAD};
use crate::{formation::Formation, room::Rules, skills::Pair};

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct Choice {
    pub hero: HeroId,
    pub pair: Pair,
    pub items: [ItemId; 2],
}
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct Effect {
    pub pair: Pair,
    pub spent: bool,
    pub blocked: u32,
    pub ticks: u64,
}

impl State {
    pub(super) fn pair_choices(&self, f: &Formation) -> Result<Vec<Choice>, &'static str> {
        let mut rows = Vec::new();
        for hero in f.participants() {
            let sets = self
                .loadouts
                .iter()
                .find(|p| p.owner() == hero)
                .ok_or(BAD)?;
            if let Some(pair) = sets.effective_pair(self)? {
                let gear = self.inventory.equipped(hero).ok_or(BAD)?;
                let [a, b] = pair
                    .slots()
                    .map(|slot| gear.get(slot).map(|i| i.id()).ok_or(BAD));
                rows.push(Choice {
                    hero,
                    pair,
                    items: [a?, b?],
                });
            }
        }
        Ok(rows)
    }
    pub(super) fn validate_pairs(&self) -> Result<(), &'static str> {
        let c = &self.trails.company;
        if !self.skills.pair_study {
            return if c.pairs.is_empty() && c.pair_results.is_empty() {
                Ok(())
            } else {
                Err(BAD)
            };
        }
        if !crate::skills::study_open(self) || c.pairs.keys().any(|n| !c.runs.contains_key(n)) {
            return Err(BAD);
        }
        for (&n, run) in &c.runs {
            let choices = self.pair_choices(&run.formation)?;
            if c.pairs.get(&n) != (!choices.is_empty()).then_some(&choices)
                || !choices.is_empty() && self.context(n).ok_or(BAD)?.rules != Rules::Tactics
            {
                return Err(BAD);
            }
        }
        let mut last_stagger = None;
        for (&(n, hero), e) in &c.pair_results {
            let (formation, reports) = if self.last.is_some_and(|end| end.attempt == n) {
                c.last_team.as_ref().ok_or(BAD)?
            } else {
                &c.previous
                    .iter()
                    .find(|a| a.end.attempt == n)
                    .ok_or(BAD)?
                    .team
            };
            let index = formation
                .participants()
                .position(|id| id == hero)
                .ok_or(BAD)?;
            let report = reports.get(index).ok_or(BAD)?;
            if !e.spent && (e.blocked != 0 || e.ticks != 0)
                || match e.pair {
                    Pair::Guard => e.ticks != 0 || e.blocked > 3 || e.blocked > report.blocked,
                    Pair::Tempo => {
                        e.blocked != 0
                            || e.ticks > 30
                            || e.spent
                                && (report.interrupted == 0 || last_stagger.replace(n) == Some(n))
                    }
                }
            {
                return Err(BAD);
            }
        }
        Ok(())
    }
}
