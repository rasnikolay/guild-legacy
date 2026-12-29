//! Условные часы стенда могут отставать от подтверждённой границы Elapsed.
//! Между показами храним единый снимок Background с казной и последним отчётом.
use guild_systems::{
    assignments::{Assignments, Member},
    background::{Background, Snapshot},
    elapsed::{Event, LIMIT_SECS},
    ids::HeroId,
    inventory::{Inventory, Item},
    roster::{Hero, JoinFact, Roster},
    settlement::{Encounter, EncounterId, Evaluator, OnLoad, Outcome, StopReason},
};
use serde_json::{Value, json};
use std::num::NonZeroU64;

const HOUR: u64 = 3600;
const FIGHT: u64 = 120;
const GOLD: u64 = 3;
const SETUP: &str = "Не удалось назначить отряд.";
const FAILED: &str = "Не удалось подтвердить итог похода.";
const STALE: &str = "Выберите действие на текущем экране.";

type Job = Background<u64, Earnings>;

#[derive(Clone, Debug, Default, PartialEq, Eq)]
struct Earnings {
    wins: u64,
    gold: u64,
}

// Пример с поражением выбирается только до первой встречи и завершает поход.
// Во всех остальных случаях у одной и той же встречи всегда одинаковый исход.
struct Crossing {
    fail_twelfth: bool,
}

impl Evaluator for Crossing {
    type Reward = u64;
    type Earnings = Earnings;
    type Error = &'static str;

    fn encounter(&self, id: EncounterId) -> Result<Encounter<u64>, Self::Error> {
        Ok(Encounter {
            id,
            duration_secs: NonZeroU64::new(FIGHT).ok_or(FAILED)?,
            elite: id.number.is_multiple_of(12),
            outcome: if self.fail_twelfth && id.number == 12 {
                Outcome::Defeat
            } else {
                Outcome::Victory(GOLD)
            },
        })
    }

    fn accumulate(
        &self,
        total: &mut Earnings,
        _: EncounterId,
        reward: u64,
    ) -> Result<(), Self::Error> {
        total.wins = total.wins.checked_add(1).ok_or(FAILED)?;
        total.gold = total.gold.checked_add(reward).ok_or(FAILED)?;
        Ok(())
    }
}

#[derive(Clone, Copy, PartialEq, Eq)]
enum Action {
    Hour,
    TenHours,
    Defeat,
    Back,
    CatchUp,
    Stop,
    Review,
    Reset,
}

impl Action {
    fn title(self) -> &'static str {
        match self {
            Self::Hour => "Вернуться через 1 ч",
            Self::TenHours => "Вернуться через 10 ч",
            Self::Defeat => "Проиграть 12-й бой",
            Self::Back => "Часы назад на 1 ч",
            Self::CatchUp => "Вернуть часы",
            Self::Stop => "Остановить все задания",
            Self::Review => "Открыть отчёт снова",
            Self::Reset => "Начать заново",
        }
    }

    fn key(self, prefix: &str) -> String {
        format!("{prefix}:hours:{}", self as u8)
    }
}

pub struct Demo {
    saved: Snapshot<u64, Earnings>,
    now: u64,
    prefix: Option<String>,
    status: &'static str,
}

impl Demo {
    pub fn new() -> Result<Self, String> {
        let founder = Hero {
            id: HeroId::FIRST,
            name: "Основатель".into(),
            progress: Default::default(),
        };
        let mut inventory = Inventory::new(founder.id);
        let (mut roster, _) = Roster::migrate(founder, &inventory).map_err(|_| SETUP)?;
        let hero = HeroId::new(2).ok_or(SETUP)?;
        roster
            .join(
                &mut inventory,
                JoinFact::Confirmed {
                    id: hero,
                    name: "Участник отряда".into(),
                },
            )
            .map_err(|_| SETUP)?;
        let member = Member {
            hero,
            equipped: inventory
                .equipped(hero)
                .ok_or(SETUP)?
                .items()
                .map(Item::id)
                .collect(),
        };
        let job = Job::start(&Assignments::default(), vec![member], 0, 0).map_err(|_| SETUP)?;
        Ok(Self {
            saved: job.snapshot(),
            now: 0,
            prefix: None,
            status: "Фоновый отряд подтверждён. Выберите пример.",
        })
    }

    fn actions(&self) -> &'static [Action] {
        use Action::*;
        let elapsed = self.saved.progress.elapsed;
        if elapsed.interval_start().is_none() {
            &[Review, Reset]
        } else if self.saved.last.is_none() {
            &[Hour, TenHours, Defeat, Stop]
        } else if self.now < elapsed.confirmed_through() {
            &[CatchUp, Review, Stop, Reset]
        } else {
            &[Hour, Back, Stop, Review, Reset]
        }
    }

    pub fn view(&mut self, prefix: &str) -> Result<Value, String> {
        if prefix.is_empty() {
            return Err(STALE.into());
        }
        let actions: Vec<_> = self.actions().iter().map(|action| json!({
            "title": action.title(), "key": action.key(prefix), "enabled": true, "reason": ""
        })).collect();
        let mut page = match &self.saved.last {
            None => json!({
                "state": "Отряд на переправе",
                "summary": "Первая неудача остановит поход.",
                "metrics": [
                    metric("Лимит", duration(LIMIT_SECS)),
                    metric("Одна встреча", duration(FIGHT)),
                    metric("Золота за победу", GOLD),
                    metric("Золота в час", HOUR / FIGHT * GOLD)
                ],
                "lines": [
                    "Прогноз дан для похода без поражений.",
                    "За каждую победу золото сразу поступает в казну.",
                    "Условные часы идут только по вашей команде."
                ]
            }),
            Some(report) => {
                let mut lines = vec![
                    format!(
                        "Прошло {}. Лимит за перерыв — {}.",
                        duration(report.elapsed_secs),
                        duration(report.limit_secs)
                    ),
                    format!(
                        "Побед — {}. Встреч с элитой — {}.",
                        report.earned.wins, report.elite
                    ),
                ];
                let state = match report.stop {
                    Some(StopReason::Defeat) => {
                        lines.push(format!(
                            "После поражения прошло {} без наград.",
                            duration(report.after_defeat_secs)
                        ));
                        "Поражение в бою с элитой"
                    }
                    Some(StopReason::Requested) => "Остановлено по вашей команде",
                    None if self.now < self.saved.progress.elapsed.confirmed_through() => {
                        lines.push(
                            "Часы ушли назад. Показан прежний отчёт без новых начислений.".into(),
                        );
                        "Часы отстают на 1 ч"
                    }
                    None if report.excess_secs > 0 => "Достигнут лимит за перерыв",
                    None => "Отряд продолжает поход",
                };
                if report.excess_secs > 0 {
                    lines.push("Время сверх лимита не приносит золота.".into());
                }
                lines.push(format!(
                    "Всего завершено встреч за поход — {}.",
                    self.saved.progress.completed
                ));
                json!({
                    "state": state,
                    "summary": format!("В казне {} золота. Ниже — последний отчёт.", self.saved.data),
                    "metrics": [
                        metric("В походе", duration(report.worked_secs)),
                        metric("Встреч завершено", report.completed),
                        metric("Золота получено", report.earned.gold),
                        metric("Сверх лимита", duration(report.excess_secs))
                    ],
                    "lines": lines
                })
            }
        };
        page["_status"] = self.status.into();
        page["heading"] = "Фоновый поход".into();
        page["actions"] = actions.into();
        self.prefix = Some(prefix.to_owned());
        Ok(page)
    }

    pub fn apply(&mut self, prefix: &str, action: &Value) -> Result<(), String> {
        if self.prefix.as_deref() != Some(prefix) {
            return Err(STALE.into());
        }
        let key = action
            .as_object()
            .filter(|fields| fields.len() == 1)
            .and_then(|fields| fields.get("key"))
            .and_then(Value::as_str)
            .ok_or(STALE)?;
        let command = self
            .actions()
            .iter()
            .copied()
            .find(|cmd| cmd.key(prefix) == key)
            .ok_or(STALE)?;

        // Каждый пример отсутствия заканчивается возвращением к игре.
        // Перевод часов сам по себе не открывает следующий перерыв.
        let (now, event) = match command {
            Action::Hour | Action::Defeat => (
                self.now.checked_add(HOUR).ok_or(FAILED)?,
                Event::NextInterval,
            ),
            Action::TenHours => (
                self.now.checked_add(10 * HOUR).ok_or(FAILED)?,
                Event::NextInterval,
            ),
            Action::Back => (self.now.checked_sub(HOUR).ok_or(FAILED)?, Event::Continue),
            Action::CatchUp => (
                self.saved.progress.elapsed.confirmed_through(),
                Event::Continue,
            ),
            Action::Stop => (self.now, Event::Stop),
            Action::Review => {
                self.status = "Повторный просмотр. Казна не изменилась.";
                self.prefix = None;
                return Ok(());
            }
            Action::Reset => {
                *self = Self::new()?;
                return Ok(());
            }
        };
        let mut job = Job::restore(self.saved.clone(), OnLoad::Continue).map_err(|_| FAILED)?;
        let rules = Crossing {
            fail_twelfth: command == Action::Defeat,
        };
        let pending = job.propose(now, event, &rules).map_err(|_| FAILED)?;
        let report = job
            .confirm(pending, |balance, _, report| {
                balance.checked_add(report.earned.gold).ok_or(FAILED)
            })
            .map_err(|_| FAILED)?;
        self.status = match report.stop {
            Some(StopReason::Requested) => "Все задания остановлены. Заработанное сохранено.",
            Some(StopReason::Defeat) => "Первое поражение остановило поход.",
            None if report.clock_went_back => "Часы ушли назад. Это время уже учтено.",
            None if command == Action::CatchUp => "Часы снова идут верно. Повторной награды нет.",
            None => "Золото за победы уже в казне.",
        };
        self.saved = job.snapshot();
        self.now = now;
        self.prefix = None;
        Ok(())
    }
}

fn duration(seconds: u64) -> String {
    if seconds.is_multiple_of(HOUR) {
        format!("{} ч", seconds / HOUR)
    } else {
        format!("{} мин", seconds / 60)
    }
}

fn metric(title: &str, value: impl ToString) -> Value {
    json!({"title": title, "value": value.to_string()})
}

#[cfg(test)]
mod tests {
    use super::*;

    fn button(page: &Value, command: Action) -> Value {
        let button = page["actions"]
            .as_array()
            .unwrap()
            .iter()
            .find(|a| a["title"] == command.title() && a["enabled"] == true)
            .unwrap();
        json!({"key": button["key"]})
    }

    fn press(demo: &mut Demo, prefix: &str, command: Action) {
        let page = demo.view(prefix).unwrap();
        demo.apply(prefix, &button(&page, command)).unwrap();
    }

    #[test]
    fn за_час_отряд_должен_заработать_обещанную_сумму_до_показа_отчёта() {
        let mut demo = Demo::new().unwrap();
        let start = demo.view("a").unwrap();
        assert_eq!(start["metrics"][3]["value"], "90");
        demo.apply("a", &button(&start, Action::Hour)).unwrap();
        assert_eq!((demo.saved.progress.completed, demo.saved.data), (30, 90));
    }

    #[test]
    fn за_десять_часов_отчёт_должен_показать_два_часа_сверх_лимита() {
        let mut demo = Demo::new().unwrap();
        press(&mut demo, "a", Action::TenHours);
        let page = demo.view("b").unwrap();
        let metrics = &page["metrics"];
        assert_eq!(metrics[0]["value"], "8 ч");
        assert_eq!(metrics[1]["value"], "240");
        assert_eq!(metrics[2]["value"], "720");
        assert_eq!(metrics[3]["value"], "2 ч");
        assert_eq!(demo.saved.progress.elapsed.confirmed_through(), 10 * HOUR);
    }

    #[test]
    fn первое_поражение_должно_остановить_поход_после_одиннадцати_побед() {
        let mut demo = Demo::new().unwrap();
        press(&mut demo, "a", Action::Defeat);
        let report = demo.saved.last.as_ref().unwrap();
        assert_eq!(report.stop, Some(StopReason::Defeat));
        assert_eq!(
            (report.completed, report.earned.wins, demo.saved.data),
            (12, 11, 33)
        );
        assert_eq!(
            (report.worked_secs, report.after_defeat_secs),
            (24 * 60, 36 * 60)
        );
        assert!(demo.saved.groups.background.is_none());
        assert!(!demo.actions().contains(&Action::Hour));
    }

    #[test]
    fn возврат_часов_не_должен_оплачивать_прошлый_перерыв_заново() {
        let mut demo = Demo::new().unwrap();
        press(&mut demo, "a", Action::TenHours);
        let before = demo.saved.clone();
        press(&mut demo, "b", Action::Back);
        assert!(demo.status.contains("назад"));
        assert_eq!(demo.saved, before);
        press(&mut demo, "c", Action::CatchUp);
        assert_eq!(demo.saved, before);
        press(&mut demo, "d", Action::Hour);
        assert_eq!(demo.saved.data, 720 + 90);
    }

    #[test]
    fn повторный_просмотр_должен_сохранить_сводку_и_казну() {
        let mut demo = Demo::new().unwrap();
        press(&mut demo, "a", Action::Hour);
        let before = demo.saved.clone();
        let original = demo.view("b").unwrap();
        for prefix in ["c", "d"] {
            press(&mut demo, prefix, Action::Review);
            assert_eq!(demo.saved, before);
        }
        let page = demo.view("e").unwrap();
        assert_eq!(page["metrics"], original["metrics"]);
        assert_eq!(page["lines"], original["lines"]);
    }

    #[test]
    fn остановка_должна_сохранить_заработанное_и_закрыть_продолжение() {
        let mut demo = Demo::new().unwrap();
        press(&mut demo, "a", Action::Hour);
        press(&mut demo, "b", Action::Stop);
        press(&mut demo, "c", Action::Review);
        assert_eq!(demo.saved.progress.elapsed.interval_start(), None);
        assert_eq!(demo.saved.data, 90);
        demo.view("d").unwrap();
        assert!(
            demo.apply("d", &json!({"key":Action::Hour.key("d")}))
                .is_err()
        );
    }

    #[test]
    fn новый_пример_должен_начаться_с_чистой_казной_и_подтверждённым_отрядом() {
        let mut demo = Demo::new().unwrap();
        press(&mut demo, "a", Action::Defeat);
        press(&mut demo, "b", Action::Reset);
        assert_eq!(demo.saved, Demo::new().unwrap().saved);
    }

    #[test]
    fn использованный_ключ_не_должен_повторить_начисление() {
        let mut demo = Demo::new().unwrap();
        let hour = button(&demo.view("a").unwrap(), Action::Hour);
        demo.apply("a", &hour).unwrap();
        let before = demo.saved.clone();
        assert!(demo.apply("a", &hour).is_err());
        assert_eq!(demo.saved, before);
    }

    #[test]
    fn чужая_команда_не_должна_изменить_состояние_или_отозвать_текущий_ключ() {
        let mut demo = Demo::new().unwrap();
        let old = button(&demo.view("a").unwrap(), Action::Hour);
        let current = button(&demo.view("b").unwrap(), Action::Hour);
        let before = demo.saved.clone();
        assert!(demo.apply("a", &old).is_err());
        assert!(demo.apply("b", &old).is_err());
        assert_eq!(demo.saved, before);
        demo.apply("b", &current).unwrap();
    }

    #[test]
    fn кнопка_не_должна_принимать_дополнительные_параметры() {
        let mut demo = Demo::new().unwrap();
        let current = button(&demo.view("a").unwrap(), Action::Hour);
        let before = demo.saved.clone();
        let extra = json!({"key": current["key"], "now": 1});
        assert!(demo.apply("a", &extra).is_err());
        assert_eq!(demo.saved, before);
        demo.apply("a", &current).unwrap();
    }

    #[test]
    fn ошибка_начисления_не_должна_сдвинуть_часы_или_изменить_снимок() {
        let mut demo = Demo::new().unwrap();
        demo.saved.data = u64::MAX;
        let hour = button(&demo.view("a").unwrap(), Action::Hour);
        let before = demo.saved.clone();
        assert!(demo.apply("a", &hour).is_err());
        assert_eq!(demo.saved, before);
        assert_eq!(demo.now, 0);
        assert_eq!(demo.prefix.as_deref(), Some("a"));
    }
}
