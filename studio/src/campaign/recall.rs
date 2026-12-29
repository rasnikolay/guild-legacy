//! Что освободится при подтверждённом отзыве перед входом в главу.
use super::{FOUNDER, State};
use crate::{formation::Slots, ids::HeroId};

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum ChapterRecall {
    Guard {
        index: usize,
    },
    Expedition {
        attempt: u64,
        assignment: u64,
        slots: Slots,
        bonus: bool,
    },
}

impl State {
    /// Участники одной вылазки возвращаются вместе. При повторе номер
    /// назначения сохраняется, а номер попытки меняется.
    pub fn chapter_recall(&self, hero: HeroId) -> Option<ChapterRecall> {
        if let Some(index) = self
            .trails
            .lands
            .holdings
            .iter()
            .position(|p| p.is_some_and(|p| p.guard == Some(hero)))
        {
            return Some(ChapterRecall::Guard { index });
        }
        let company = &self.trails.company;
        if hero == FOUNDER
            && company.runs.is_empty()
            && let Some(point) = self.active
        {
            // У прежнего одиночного похода нет отдельной записи строя.
            return Some(ChapterRecall::Expedition {
                attempt: point.attempt,
                assignment: point.attempt,
                slots: [Some(FOUNDER), None, None, None, None],
                bonus: false,
            });
        }
        company
            .runs
            .iter()
            .map(|(&n, run)| (n, &run.formation, false))
            .chain(
                company
                    .bonuses
                    .iter()
                    .map(|(&n, b)| (n, &b.formation, true)),
            )
            .find(|(_, team, _)| team.participants().any(|id| id == hero))
            .map(|(attempt, team, bonus)| ChapterRecall::Expedition {
                attempt,
                assignment: self.assignment(attempt),
                slots: team.slots(),
                bonus,
            })
    }
}
