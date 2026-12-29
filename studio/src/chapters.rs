//! Сквозной номер от 1 до 200. Длина журнала побед — единственная граница
//! пройденного. Состав хранится в порядке от первого ряда к заднему.
use crate::{
    campaign::{FOUNDER, State},
    formation::Formation,
    ids::HeroId,
    treasury::Treasury,
};
mod rewards;
pub use rewards::{Drop, RoadReward};

pub const LENGTH: u8 = 40;
pub const COUNT: u8 = 5;
pub const END: u8 = LENGTH * COUNT;
pub const INVALID: &str = "Проверьте этап и состав похода.";
pub const fn capacity(chapter: u8) -> usize {
    match chapter {
        0 => 0,
        1..=3 => 1,
        4..=8 => (chapter - 2) as usize,
        _ => 7,
    }
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct Stage(u8);
impl Stage {
    pub fn new(number: u8) -> Result<Self, &'static str> {
        (1..=END)
            .contains(&number)
            .then_some(Self(number))
            .ok_or(INVALID)
    }
    pub fn number(self) -> u8 {
        self.0
    }
    pub fn chapter(self) -> u8 {
        (self.0 - 1) / LENGTH + 1
    }
    pub fn local(self) -> u8 {
        (self.0 - 1) % LENGTH + 1
    }
    pub fn tier(self) -> u8 {
        (self.0 - 1) / 10
    }
    pub fn boss(self) -> bool {
        self.0.is_multiple_of(10)
    }
    pub fn elite(self) -> bool {
        self.0.is_multiple_of(20)
    }
    pub fn prize(self, first: bool) -> (u64, u64) {
        let win = Victory { stage: self, first };
        (win.gold_v1(), win.experience_v1())
    }
}

/// Факт не зависит от числа героев и источника их уровней. Расчёты v1
/// нужны также для проверки начислений в уже записанных профилях.
#[derive(Clone, Copy)]
struct Victory {
    stage: Stage,
    first: bool,
}
impl Victory {
    const REPEAT_XP_V1: u64 = 2;

    fn gold_v1(self) -> u64 {
        let base = 2 + u64::from(self.stage.tier()) / 3;
        if !self.first {
            return base;
        }
        base + if self.stage.elite() {
            14
        } else if self.stage.boss() {
            8
        } else {
            1
        }
    }
    fn experience_v1(self) -> u64 {
        if !self.first {
            Self::REPEAT_XP_V1
        } else if self.stage.boss() {
            20
        } else {
            8
        }
    }
    fn grant_experience(
        self,
        roster: &mut crate::roster::Roster,
        team: &Formation,
    ) -> Result<u64, &'static str> {
        let each = self.experience_v1();
        roster.gain_experience(team, each).map_err(|_| INVALID)?;
        Ok(each)
    }
}

#[derive(Clone, Debug, Eq, PartialEq)]
pub struct Road {
    pub entered: u8,
    pub wins: Vec<u32>,
    pub lessons: [u8; 2],
    pub guard: bool,
    pub line: Vec<HeroId>,
}
impl Default for Road {
    fn default() -> Self {
        Self {
            entered: 1,
            wins: vec![],
            lessons: [0; 2],
            guard: false,
            line: vec![FOUNDER],
        }
    }
}
impl Road {
    pub fn cleared(&self) -> u8 {
        self.wins.len() as u8
    }
    pub fn goal(&self) -> Option<Stage> {
        (self.cleared() < self.entered * LENGTH).then(|| Stage(self.cleared() + 1))
    }
    pub fn permits(&self, stage: Stage) -> bool {
        stage.number() <= self.cleared() || self.goal() == Some(stage)
    }
    pub fn limit(&self) -> u8 {
        (1 + self.cleared() / 10).min(COUNT * 4)
    }
    pub fn price(level: u8) -> u64 {
        18 + u64::from(level) * 3
    }
    pub fn advance(&mut self) -> Result<(), &'static str> {
        if self.entered >= COUNT || self.goal().is_some() {
            return Err(INVALID);
        }
        self.entered += 1;
        Ok(())
    }
    pub fn line_at(&self, stage: Stage) -> Vec<HeroId> {
        let mut free = capacity(stage.chapter()) - 1;
        self.line
            .iter()
            .copied()
            .filter(|id| {
                if *id == FOUNDER {
                    return true;
                }
                if free == 0 {
                    return false;
                }
                free -= 1;
                true
            })
            .collect()
    }
    pub fn check_line(chapter: u8, line: &[HeroId]) -> Result<(), &'static str> {
        if line.len() > capacity(chapter)
            || !line.contains(&FOUNDER)
            || line
                .iter()
                .enumerate()
                .any(|(i, id)| line[..i].contains(id))
        {
            return Err(INVALID);
        }
        Ok(())
    }
    pub(crate) fn income(&self, s: &State) -> Result<(u128, u128, u128), &'static str> {
        if !(1..=COUNT).contains(&self.entered)
            || self.wins.len() > END as usize
            || self.cleared() < (self.entered - 1) * LENGTH
            || self.cleared() > self.entered * LENGTH
            || self.lessons.iter().any(|l| *l > self.limit())
        {
            return Err(INVALID);
        }
        Self::check_line(self.entered, &self.line)?;
        if self
            .line
            .iter()
            .any(|id| s.inventory.equipped(*id).is_none())
        {
            return Err(INVALID);
        }
        let (mut gold, mut xp, mut shared) = (0u128, 0u128, 0u128);
        let (mut victories, mut group_wins, mut seats) = (0u64, 0u64, 0u64);
        for (i, &count) in self.wins.iter().enumerate() {
            let repeats = u128::from(count.checked_sub(1).ok_or(INVALID)?);
            let stage = Stage(i as u8 + 1);
            let (first, exp) = stage.prize(true);
            let (again, repeat) = stage.prize(false);
            gold += u128::from(first) + repeats * u128::from(again);
            let earned = u128::from(exp) + repeats * u128::from(repeat);
            xp += earned;
            victories += u64::from(count);
            let companions = capacity(stage.chapter()) - 1;
            if companions > 0 {
                group_wins += u64::from(count);
                seats += u64::from(count) * companions as u64;
                shared += earned
            }
        }
        // Состав меняется между победами. Одиночные этапы, включая их
        // повторы поздним отрядом, не дают спутникам ни одного места.
        for (&hero, &n) in &s.skills.chapter_battles {
            if n > victories {
                return Err(INVALID);
            }
            if hero != FOUNDER {
                let person = s
                    .trails
                    .company
                    .companions
                    .iter()
                    .find(|h| h.id == hero)
                    .ok_or(INVALID)?;
                if n > group_wins || n * Victory::REPEAT_XP_V1 > person.progress.total_experience()
                {
                    return Err(INVALID);
                }
                seats = seats.checked_sub(n).ok_or(INVALID)?;
            }
        }
        Ok((gold, xp, shared))
    }
    pub fn cost(&self) -> u128 {
        self.lessons
            .iter()
            .flat_map(|&n| 0..n)
            .map(|l| u128::from(Self::price(l)))
            .sum()
    }
}

impl State {
    pub fn road_formation(&self, stage: Stage) -> Result<Formation, &'static str> {
        let road = &self.trails.chapters;
        if !road.permits(stage) {
            return Err(INVALID);
        }
        Road::check_line(road.entered, &road.line)?;
        let line = road.line_at(stage);
        Road::check_line(stage.chapter(), &line)?;
        let mut slots = [None; 5];
        for (pos, id) in [0, 2, 3].into_iter().zip(line) {
            slots[pos] = Some(id)
        }
        Ok(self
            .locks()?
            .prepare(&self.roster()?, &self.inventory, slots)?
            .0)
    }
    pub fn train_road(&mut self, index: usize) -> Result<(), &'static str> {
        self.locks()?.guard(&self.inventory, Some(FOUNDER), &[])?;
        let road = &mut self.trails.chapters;
        let limit = road.limit();
        let n = road.lessons.get_mut(index).ok_or(INVALID)?;
        if *n >= limit {
            return Err(INVALID);
        }
        let mut balance = self.treasury.balance();
        balance.gold = balance
            .gold
            .checked_sub(Road::price(*n))
            .ok_or("Недостаточно золота.")?;
        self.treasury = Treasury::from_validated(balance, self.treasury.wins());
        *n += 1;
        Ok(())
    }
    /// Вызывается на черновике исключительно по факту победы арены.
    pub fn earn_road(&mut self, stage: Stage) -> Result<(u64, u64), &'static str> {
        let reward = self.earn_road_with_loot(stage)?;
        Ok((reward.gold, reward.xp))
    }

    /// Предметы и номер победы относятся к тому же черновику, что золото и опыт.
    pub fn earn_road_with_loot(&mut self, stage: Stage) -> Result<RoadReward, &'static str> {
        let team = self.road_formation(stage)?;
        let index = usize::from(stage.number() - 1);
        let win = match self.trails.chapters.wins.get(index) {
            None => 1, // road_formation допускает только следующий этап.
            Some(0) => return Err(INVALID),
            Some(n) => n.checked_add(1).ok_or(INVALID)?,
        };
        let first = win == 1;
        let victory = Victory { stage, first };
        let gold = victory.gold_v1();
        let mut balance = self.treasury.balance();
        balance.gold = balance.gold.checked_add(gold).ok_or(INVALID)?;
        let mut roster = self.roster()?;
        let xp = victory.grant_experience(&mut roster, &team)?;
        let progress = roster.hero(FOUNDER).map_err(|_| INVALID)?.progress;
        let items = rewards::issue(&mut self.inventory, self.campaign, stage, win)?;
        let wins = &mut self.trails.chapters.wins;
        if first {
            wins.push(win)
        } else {
            wins[index] = win;
        }
        self.progress = progress;
        self.trails.company.companions = roster.heroes()[1..].to_vec();
        self.treasury = Treasury::from_validated(balance, self.treasury.wins());
        Ok(RoadReward {
            gold,
            xp,
            win,
            items,
        })
    }
}
