//! Сквозной номер от 1 до 200. Длина журнала побед — единственная граница
//! пройденного. Состав хранится в порядке от первого ряда к заднему.
use crate::{
    campaign::{FOUNDER, State},
    formation::{Formation, Slots},
    ids::HeroId,
    treasury::Treasury,
};
use std::collections::BTreeMap;
mod farms;
mod rewards;
pub use farms::{FARM_INTERVAL_MS, Farm};
pub use rewards::{Drop, RoadReward};

pub const LENGTH: u8 = 40;
pub const COUNT: u8 = 5;
pub const END: u16 = LENGTH as u16 * COUNT as u16;
pub const NO_ITEM_IDS: &str = "Исчерпаны номера предметов.";
pub const INVALID: &str = "Проверьте этап и состав похода.";
pub const fn capacity(chapter: u8) -> usize {
    match chapter {
        0 => 0,
        1..=3 => 1,
        4..=8 => (chapter - 2) as usize,
        _ => 7,
    }
}

#[derive(Clone, Copy, Debug, Eq, Ord, PartialEq, PartialOrd)]
pub struct Stage(u16);
impl Stage {
    pub fn new(number: impl TryInto<u16>) -> Result<Self, &'static str> {
        Self::on_scale(number.try_into().map_err(|_| INVALID)?, COUNT)
    }
    fn on_scale(number: u16, chapters: u8) -> Result<Self, &'static str> {
        (1..=u16::from(chapters) * u16::from(LENGTH))
            .contains(&number)
            .then_some(Self(number))
            .ok_or(INVALID)
    }
    pub fn number(self) -> u16 {
        self.0
    }
    pub fn index(self) -> usize {
        usize::from(self.0 - 1)
    }
    pub fn end_of(chapter: u8) -> Result<Self, &'static str> {
        Self::new(u16::from(chapter) * u16::from(LENGTH))
    }
    pub fn chapter(self) -> u8 {
        u8::try_from((self.0 - 1) / u16::from(LENGTH) + 1).expect("номер главы проверен")
    }
    pub fn local(self) -> u8 {
        u8::try_from((self.0 - 1) % u16::from(LENGTH) + 1).expect("позиция в главе")
    }
    pub fn tier(self) -> u16 {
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
    pub farms: Vec<Farm>,
    /// Только повторы без основателя. Ключ — этап и участники по возрастанию ID.
    pub away: BTreeMap<(Stage, Vec<HeroId>), u32>,
}
impl Default for Road {
    fn default() -> Self {
        Self {
            entered: 1,
            wins: vec![],
            lessons: [0; 2],
            guard: false,
            line: vec![FOUNDER],
            farms: Vec::new(),
            away: BTreeMap::new(),
        }
    }
}
impl Road {
    pub fn cleared(&self) -> u16 {
        u16::try_from(self.wins.len()).unwrap_or(u16::MAX)
    }
    pub fn goal(&self) -> Option<Stage> {
        (self.cleared() < u16::from(self.entered) * u16::from(LENGTH))
            .then(|| Stage(self.cleared() + 1))
    }
    pub fn permits(&self, stage: Stage) -> bool {
        stage.number() <= self.cleared() || self.goal() == Some(stage)
    }
    pub fn limit(&self) -> u8 {
        u8::try_from(1 + self.cleared() / 10)
            .unwrap_or(u8::MAX)
            .min(COUNT.saturating_mul(4))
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
    pub(crate) fn income(
        &self,
        s: &State,
        expedition_xp: u128,
    ) -> Result<(u128, u128), &'static str> {
        if !(1..=COUNT).contains(&self.entered)
            || self.wins.len() > END as usize
            || self.cleared() < u16::from(self.entered - 1) * u16::from(LENGTH)
            || self.cleared() > u16::from(self.entered) * u16::from(LENGTH)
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
        let away = self.check_parties(s)?;
        let (mut gold, mut xp, mut shared) = (0u128, 0u128, 0u128);
        let (mut victories, mut group_wins, mut seats) = (0u64, 0u64, 0u64);
        for (i, &count) in self.wins.iter().enumerate() {
            let repeats = u128::from(count.checked_sub(1).ok_or(INVALID)?);
            let stage = Stage::new(i + 1)?;
            let (first, exp) = stage.prize(true);
            let (again, repeat) = stage.prize(false);
            gold += u128::from(first) + repeats * u128::from(again);
            let present = count - away.stages.get(&stage).copied().unwrap_or_default();
            let earned = u128::from(exp) + u128::from(present - 1) * u128::from(repeat);
            xp += earned;
            victories += u64::from(present);
            let companions = capacity(stage.chapter()) - 1;
            if companions > 0 {
                group_wins += u64::from(present);
                seats += u64::from(present) * companions as u64;
                shared += earned
            }
        }
        if s.skills
            .chapter_battles
            .get(&FOUNDER)
            .copied()
            .unwrap_or_default()
            > victories
        {
            return Err(INVALID);
        }
        let mut possible_expedition_xp = 0;
        for person in &s.trails.company.companions {
            let without_founder = away.heroes.get(&person.id).copied().unwrap_or_default();
            let received = person.progress.total_experience();
            let other = u128::from(
                received
                    .checked_sub(without_founder * Victory::REPEAT_XP_V1)
                    .ok_or(INVALID)?,
            );
            if other > expedition_xp + shared {
                return Err(INVALID);
            }
            // Состав действующего отряда известен. Опыт его побед рядом
            // с основателем тоже нельзя выдать за опыт из обычной вылазки.
            let known = self.farms.iter().find(|farm| {
                farm.slots.contains(&Some(FOUNDER)) && farm.slots.contains(&Some(person.id))
            });
            let known_xp = known.map_or(0, |farm| u128::from(farm.xp));
            possible_expedition_xp += other.checked_sub(known_xp).ok_or(INVALID)?;
            let n = s
                .skills
                .chapter_battles
                .get(&person.id)
                .copied()
                .unwrap_or_default();
            // Зачёт выдаётся только за полезное действие. Для остальных
            // побед сохраняем прежний общий предел мест рядом с основателем.
            let together = n
                .saturating_sub(without_founder)
                .max(known.map_or(0, |farm| farm.wins));
            if together > group_wins || n * Victory::REPEAT_XP_V1 > received {
                return Err(INVALID);
            }
            seats = seats.checked_sub(together).ok_or(INVALID)?;
        }
        if possible_expedition_xp < s.trails.company.away_xp {
            return Err(INVALID);
        }
        Ok((gold, xp))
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
    fn road_slots(&self, stage: Stage) -> Result<Slots, &'static str> {
        let road = &self.trails.chapters;
        if !road.permits(stage) {
            return Err(INVALID);
        }
        Road::check_line(road.entered, &road.line)?;
        let line = road.line_at(stage);
        Road::check_line(stage.chapter(), &line)?;
        default_slots(&line)
    }

    pub fn road_formation(&self, stage: Stage) -> Result<Formation, &'static str> {
        self.road_party(stage, self.road_slots(stage)?)
    }

    pub fn road_party(&self, stage: Stage, slots: Slots) -> Result<Formation, &'static str> {
        let road = &self.trails.chapters;
        if !road.permits(stage)
            || slots.iter().flatten().count() > capacity(stage.chapter())
            || (stage.number() > road.cleared() && !slots.contains(&Some(FOUNDER)))
        {
            return Err(INVALID);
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
        self.earn_road_for(stage, self.road_slots(stage)?)
    }

    pub fn earn_road_for(
        &mut self,
        stage: Stage,
        slots: Slots,
    ) -> Result<RoadReward, &'static str> {
        let team = self.road_party(stage, slots)?;
        let index = stage.index();
        let win = match self.trails.chapters.wins.get(index) {
            None => 1, // road_party допускает только следующий этап.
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
        let away = if slots.contains(&Some(FOUNDER)) {
            None
        } else {
            let mut ids: Vec<_> = team.participants().collect();
            ids.sort_unstable();
            let key = (stage, ids);
            let n = self.trails.chapters.away.get(&key).copied().unwrap_or(0);
            Some((key, n.checked_add(1).ok_or(INVALID)?))
        };
        let reserved = self.run_ids().len();
        let items = rewards::issue(&mut self.inventory, self.campaign, stage, win, reserved)?;
        if let Some((key, n)) = away {
            self.trails.chapters.away.insert(key, n);
        }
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

fn default_slots(line: &[HeroId]) -> Result<Slots, &'static str> {
    let mut slots = Slots::default();
    for (index, &id) in line.iter().enumerate() {
        let pos = *[0, 2, 3].get(index).ok_or(INVALID)?;
        slots[pos] = Some(id);
    }
    Ok(slots)
}

#[test]
fn расстановка_не_должна_молча_отрезать_лишнего_участника() {
    let line = [1, 2, 3, 4].map(|i| HeroId::new(i).unwrap());
    assert!(default_slots(&line).is_err());
}

#[test]
fn номер_должен_сохранять_координаты_за_границей_байта_на_условной_шкале() {
    for n in [1, 40, 41, 255, 256, 1600] {
        let s = Stage::on_scale(n, 40).unwrap();
        assert_eq!((u16::from(s.chapter()) - 1) * 40 + u16::from(s.local()), n);
        assert_eq!(s.index(), usize::from(n - 1));
    }
    assert!(Stage::on_scale(0, 40).is_err());
    assert!(Stage::on_scale(1601, 40).is_err());
    assert!(Stage::new(256).is_err());
}
