//! Личное развитие одного героя. Кампания связывает его с HeroId, проверяет
//! однократность награды и передаёт состояние сеанса при подтверждении выбора.
//! Храним только опыт и решение. Уровень и условные прибавки R02 вычисляем
//! при чтении, поэтому смена баланса повлияет и на ранее сделанный выбор.

pub const EXPERIENCE_PER_LEVEL: u64 = 100;
const CHOICE_LEVEL: u64 = 5;

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum PersonalChoice {
    Attack,
    Health,
}

#[derive(Clone, Copy, Debug, Default, Eq, PartialEq)]
pub struct PersonalBonuses {
    pub attack: u32,
    pub health: u32,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum ChoiceContext {
    Home,
    HomeAfterEsc,
    Waiting,
    InBattle,
    Paused,
    BetweenEncounters,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
#[must_use = "Запись нужна только при изменении выбора"]
pub enum ChoiceChange {
    Changed,
    Unchanged,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum GrowthError {
    ExperienceOverflow,
    LevelTooLow,
    ChoiceUnavailable,
}

#[derive(Clone, Copy, Debug, Default, Eq, PartialEq)]
pub struct PersonalProgress {
    experience: u64,
    choice: Option<PersonalChoice>,
}

impl PersonalProgress {
    /// В старом профиле без поля опыта передаём 0.
    pub fn from_legacy(experience: u32) -> Self {
        Self {
            experience: u64::from(experience),
            choice: None,
        }
    }

    pub fn restore(experience: u64, choice: Option<PersonalChoice>) -> Result<Self, GrowthError> {
        let progress = Self { experience, choice };
        if choice.is_some() && !progress.choice_unlocked() {
            return Err(GrowthError::LevelTooLow);
        }
        Ok(progress)
    }

    pub fn total_experience(&self) -> u64 {
        self.experience
    }

    pub fn level(&self) -> u64 {
        1 + self.experience / EXPERIENCE_PER_LEVEL
    }

    pub fn gain_experience(&mut self, amount: u64) -> Result<(), GrowthError> {
        self.experience = self
            .experience
            .checked_add(amount)
            .ok_or(GrowthError::ExperienceOverflow)?;
        Ok(())
    }

    pub fn choice_unlocked(&self) -> bool {
        self.level() >= CHOICE_LEVEL
    }

    pub fn choice(&self) -> Option<PersonalChoice> {
        self.choice
    }

    /// Вызывать только после подтверждения. Сохранённая точка после Esc
    /// позволяет продолжить маршрут и не мешает смене бонуса дома.
    pub fn choose(
        &mut self,
        context: ChoiceContext,
        choice: PersonalChoice,
    ) -> Result<ChoiceChange, GrowthError> {
        if !matches!(context, ChoiceContext::Home | ChoiceContext::HomeAfterEsc) {
            return Err(GrowthError::ChoiceUnavailable);
        }
        if !self.choice_unlocked() {
            return Err(GrowthError::LevelTooLow);
        }
        if self.choice == Some(choice) {
            return Ok(ChoiceChange::Unchanged);
        }
        self.choice = Some(choice);
        Ok(ChoiceChange::Changed)
    }

    /// Полный личный вклад в постоянные параметры при новом расчёте stats.
    pub fn bonuses(&self) -> PersonalBonuses {
        match self.choice {
            None => PersonalBonuses::default(),
            Some(PersonalChoice::Attack) => PersonalBonuses {
                attack: 1,
                health: 0,
            },
            Some(PersonalChoice::Health) => PersonalBonuses {
                attack: 0,
                health: 5,
            },
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use ChoiceContext::*;
    use PersonalChoice::*;

    #[test]
    fn уровень_должен_расти_за_каждую_полную_сотню_опыта() {
        for (experience, level) in [(0, 1), (99, 1), (100, 2), (399, 4), (400, 5), (525, 6)] {
            assert_eq!(PersonalProgress::from_legacy(experience).level(), level);
        }
    }

    #[test]
    fn опыт_должен_расти_за_пределами_старого_формата() {
        let mut hero = PersonalProgress::from_legacy(u32::MAX);
        hero.gain_experience(25).unwrap();
        assert_eq!(hero.total_experience(), 4_294_967_320);
    }

    #[test]
    fn опыт_не_должен_начисляться_частично_при_переполнении() {
        let mut hero = PersonalProgress::restore(u64::MAX - 24, Some(Health)).unwrap();
        let before = hero;
        assert_eq!(
            hero.gain_experience(25),
            Err(GrowthError::ExperienceOverflow)
        );
        assert_eq!(hero, before);
    }

    #[test]
    fn герой_должен_сохранить_выбор_при_росте_до_предела_опыта() {
        let mut hero = PersonalProgress::restore(400, Some(Attack)).unwrap();
        hero.gain_experience(u64::MAX - 400).unwrap();
        assert_eq!(hero.level(), 184_467_440_737_095_517);
        assert_eq!(hero.choice(), Some(Attack));
    }

    #[test]
    fn перенос_должен_открыть_выбор_без_новой_награды() {
        let mut hero = PersonalProgress::from_legacy(525);
        assert_eq!(hero.choice(), None);
        assert_eq!(hero.choose(Home, Attack), Ok(ChoiceChange::Changed));
        assert_eq!(hero.total_experience(), 525);
    }

    #[test]
    fn перенос_не_должен_принимать_выбор_до_пятого_уровня() {
        assert_eq!(
            PersonalProgress::restore(399, Some(Health)),
            Err(GrowthError::LevelTooLow)
        );
    }

    #[test]
    fn герой_не_должен_получить_бонус_за_399_опыта() {
        let mut hero = PersonalProgress::from_legacy(399);
        let before = hero;
        assert_eq!(hero.choose(Home, Attack), Err(GrowthError::LevelTooLow));
        assert_eq!(hero, before);
    }

    #[test]
    fn пятый_уровень_должен_открыть_выбор_без_назначения_бонуса() {
        let mut hero = PersonalProgress::from_legacy(375);
        hero.gain_experience(25).unwrap();
        assert!(hero.choice_unlocked());
        assert_eq!(hero.choice(), None);
        assert_eq!(
            hero.bonuses(),
            PersonalBonuses {
                attack: 0,
                health: 0
            }
        );
        assert_eq!(PersonalProgress::restore(400, None), Ok(hero));
    }

    #[test]
    fn выбор_после_выхода_домой_должен_заменить_прежнюю_прибавку() {
        let mut hero = PersonalProgress::from_legacy(400);
        assert_eq!(hero.choose(Home, Attack), Ok(ChoiceChange::Changed));
        assert_eq!(
            hero.bonuses(),
            PersonalBonuses {
                attack: 1,
                health: 0
            }
        );
        assert_eq!(hero.choose(HomeAfterEsc, Health), Ok(ChoiceChange::Changed));
        assert_eq!(
            hero.bonuses(),
            PersonalBonuses {
                attack: 0,
                health: 5
            }
        );
        assert_eq!(hero.total_experience(), 400);
    }

    #[test]
    fn повтор_выбора_после_восстановления_не_должен_требовать_записи() {
        let mut hero = PersonalProgress::restore(525, Some(Health)).unwrap();
        let before = hero;
        assert_eq!(hero.choose(Home, Health), Ok(ChoiceChange::Unchanged));
        assert_eq!(hero, before);
    }

    fn проверить_запрет_выбора(context: ChoiceContext) {
        for choice in [None, Some(Attack), Some(Health)] {
            let mut hero = PersonalProgress::restore(525, choice).unwrap();
            let before = hero;
            assert_eq!(
                hero.choose(context, Attack),
                Err(GrowthError::ChoiceUnavailable)
            );
            assert_eq!(hero, before);
        }
    }

    #[test]
    fn сеанс_не_должен_принимать_выбор_при_ожидании() {
        проверить_запрет_выбора(Waiting);
    }

    #[test]
    fn сеанс_не_должен_принимать_выбор_в_бою() {
        проверить_запрет_выбора(InBattle);
    }

    #[test]
    fn сеанс_не_должен_принимать_выбор_на_паузе() {
        проверить_запрет_выбора(Paused);
    }

    #[test]
    fn сеанс_не_должен_принимать_выбор_между_встречами() {
        проверить_запрет_выбора(BetweenEncounters);
    }
}
