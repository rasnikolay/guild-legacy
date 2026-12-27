//! Один герой, две тактики первого удара. Тренировка, зачёт и повторы
//! запускают один и тот же бой. Только зачёт и повторы занимают места.
use guild_core::battle::{Battle, BattleCommand, BattleEvent, BattleOutcome, Enemy};
use guild_sdk::Simulation;
use guild_systems::{
    assignments::{Assignments, Group, Member},
    formation::{Formation, Phase, Roster},
    ids::HeroId,
    inventory::{Inventory, ItemDef, ItemSpec, Quality},
    repeat::{
        Arrival, Attempt, Code, Confirmation, Goals, Outcome, REQUIRED_WINS, Repeat, SAMPLE, Setup,
        Stop, Trial,
    },
    sorting::{Batch, Decision, Facts, History, Keep, Part, Permission, Rule, Rules, Scope, Stock},
    tactics::{self, Action, Frame, Goal, Limits, Plan, Purpose, Request, Skill, Source},
};
use serde_json::{Value, json};
use std::num::NonZeroU64;

const FAILED: &str = "Не удалось выполнить команду. Зачёт и повторы без изменений.";
const STALE: &str = "Выберите доступную команду на текущем экране.";
const HERO: HeroId = HeroId::FIRST;
const POWER: Skill = Skill(1);
const BASIC: NonZeroU64 = NonZeroU64::MIN;
const STRONG: NonZeroU64 = BASIC.saturating_add(1);
const GLOVES: Code = Code::MIN;
const COUNTER: Code = Code::MIN;

fn setup(tactics: NonZeroU64) -> Setup {
    Setup {
        boss: Code::MIN,
        difficulty: Code::MIN,
        formation: [Some(HERO), None, None, None, None],
        equipment: NonZeroU64::MIN,
        talents: NonZeroU64::MIN,
        tactics,
        rules: NonZeroU64::MIN,
    }
}

fn first_move(plan: Setup, intervene: bool) -> Result<tactics::Decision, String> {
    let formation = Formation::restore(
        plan.formation,
        Roster {
            available: &[HERO],
            limit: 1,
        },
    )
    .map_err(|_| FAILED)?;
    let mut choice = tactics::Setup {
        generation: 1,
        revision: 0,
        next_encounter: NonZeroU64::MIN,
        phase: Phase::BetweenAttempts,
        limits: Limits {
            known: [(HERO, [(POWER, Purpose::Strike)].into())].into(),
            ..Default::default()
        },
        plan: Plan {
            formation,
            equipment: Default::default(),
            policy: Default::default(),
        },
    };
    if plan.tactics == STRONG {
        choice
            .preview(Request {
                goal: Goal::Risk,
                candidates: Vec::new(),
                overrides: Default::default(),
            })
            .map_err(|_| FAILED)?
            .confirm(&mut choice)
            .map_err(|_| FAILED)?;
    }
    let mut controls = choice.begin(choice.next_encounter).map_err(|_| FAILED)?;
    if intervene {
        controls
            .order(HERO, Action::Use(POWER))
            .map_err(|_| FAILED)?;
    }
    controls
        .decide(
            HERO,
            &Frame {
                ready: [POWER].into(),
                ..Default::default()
            },
        )
        .map_err(|_| FAILED.into())
}

// В этой модели единственный источник урона герою — ответный удар.
// Защитный предел шагов означает ошибку расчёта, а не поражение.
fn fight(plan: Setup, enemy: Enemy, intervene: bool) -> Result<(Trial, Outcome), String> {
    let decision = first_move(plan, intervene)?;
    let order = match decision.action {
        Action::Use(POWER) => Some(BattleCommand::PowerStrike(enemy.id)),
        Action::Attack => None,
        _ => return Err(FAILED.into()),
    };
    let battle = Battle::new(20, 4, vec![enemy]).map_err(|_| FAILED)?;
    let mut sim = Simulation::new(battle, 1);
    for ticks in 1..=1024 {
        let commands = if ticks == 1 { order.as_slice() } else { &[] };
        for event in sim.advance(commands) {
            match event {
                BattleEvent::Rejected(..) => return Err(FAILED.into()),
                BattleEvent::Finished(result) => {
                    let outcome = match result {
                        BattleOutcome::Defeat => Outcome::Defeat,
                        BattleOutcome::Victory if decision.source == Source::Manual => {
                            Outcome::ManualWin
                        }
                        BattleOutcome::Victory => Outcome::AutonomousWin,
                    };
                    let defeat = (outcome == Outcome::Defeat).then_some(COUNTER);
                    return Ok((Trial { ticks, defeat }, outcome));
                }
                _ => {}
            }
        }
    }
    Err(FAILED.into())
}

fn training(repeat: &Repeat, alternate: bool) -> Result<[Value; 2], String> {
    // Два набора по 5 значений здоровья × 4 силы ответа. Номер пробы
    // обозначает одного и того же соперника в обеих строках.
    let enemies: [Enemy; SAMPLE] = std::array::from_fn(|i| Enemy {
        id: 1,
        hp: 10 + 3 * (i % 5) as u32 + 2 * u32::from(alternate),
        damage: 4 + (i / 5) as u32,
    });
    let panel = |tactic, title: &str| -> Result<Value, String> {
        let mut trials = [Trial {
            ticks: 0,
            defeat: None,
        }; SAMPLE];
        for (trial, enemy) in trials.iter_mut().zip(enemies) {
            *trial = fight(setup(tactic), enemy, false)?.0;
        }
        let report = repeat.training(&trials).map_err(|_| FAILED)?;
        Ok(json!({
            "title": title,
            "outcomes": trials.map(|trial| trial.defeat.is_none()),
            "wins": format!("Побед — {} из {SAMPLE}", report.wins),
            "median": format!("Медиана — {} шагов", report.median_ticks),
            "reason": match report.common_defeat {
                Some(COUNTER) => "Чаще всего — ответный удар",
                None => "Без поражений",
                _ => return Err(FAILED.into()),
            },
        }))
    };
    Ok([
        panel(BASIC, "Обычные удары")?,
        panel(STRONG, "Мощный первый удар")?,
    ])
}

#[derive(Clone, Copy)]
enum Command {
    Train,
    Single(NonZeroU64),
    Intervene,
    Start(Goals),
    Next,
    Recall,
}

struct Button(&'static str, Option<Command>, &'static str);

fn action_key(prefix: &str, page: u64, index: usize) -> String {
    format!("{prefix}:series:{page}:{index}")
}

pub struct Demo {
    repeat: Repeat,
    groups: Assignments,
    panels: [Value; 2],
    alternate: bool,
    prefix: Option<String>,
    page: u64,
    status: String,
}

impl Demo {
    pub fn new() -> Result<Self, String> {
        // Прежняя победа открыла только тренировку.
        let repeat = Repeat::new(setup(BASIC), true, 0).map_err(|_| FAILED)?;
        Ok(Self {
            panels: training(&repeat, false)?,
            repeat,
            groups: Assignments::default(),
            alternate: false,
            prefix: None,
            page: 0,
            status: "Учебные бои завершены. Выберите тактику для зачёта.".into(),
        })
    }

    fn buttons(&self) -> Vec<Button> {
        use Command::*;
        let saved = self.repeat.snapshot();
        let manual = Button(
            "Мощный удар вручную",
            Some(Intervene),
            "Прервёт зачёт и сбросит допуск",
        );
        if self.repeat.next().is_some() {
            return vec![
                Button("Следующий бой", Some(Next), "Отряд действует сам"),
                manual,
                Button("Отозвать отряд", Some(Recall), "Освободить фоновое место"),
            ];
        }
        let basic = Button(
            "Бой без умения",
            Some(Single(BASIC)),
            "Автобой с обычными ударами",
        );
        let strong = Button(
            "Бой с умением",
            Some(Single(STRONG)),
            "Автобой с мощным первым ударом",
        );
        if saved.consecutive == REQUIRED_WINS {
            let limit = |n| {
                Some(Start(Goals {
                    wins: NonZeroU64::new(n),
                    part: None,
                }))
            };
            return vec![
                Button("До 2 побед", limit(2), "Занять фоновое место"),
                Button("До 3 побед", limit(3), "При поражении отряд остановится"),
                Button(
                    "До перчаток",
                    Some(Start(Goals {
                        part: Some(GLOVES),
                        wins: None,
                    })),
                    "Защитить цель от разбора",
                ),
                if saved.setup.tactics == BASIC {
                    strong
                } else {
                    basic
                },
                manual,
            ];
        }
        vec![
            basic,
            strong,
            manual,
            Button(
                "Другие 20 проб",
                Some(Train),
                "Сменить учебную выборку без зачёта",
            ),
            Button("Повторы", None, "Три победы подряд одной тактикой"),
        ]
    }

    pub fn view(&mut self, prefix: &str) -> Result<Value, String> {
        if prefix.is_empty() {
            return Err(STALE.into());
        }
        let saved = self.repeat.snapshot();
        let tactic = if saved.setup.tactics == BASIC {
            "Обычные удары"
        } else {
            "Мощный первый удар"
        };
        let summary = match saved.series {
            Some(run) if run.stop.is_none() => {
                let goal = run
                    .goals
                    .wins
                    .map_or_else(|| "до перчаток".into(), |n| format!("до {n} побед"));
                format!(
                    "Фоновое место занято · Повтор {goal} · Побед — {}",
                    run.wins
                )
            }
            _ if saved.consecutive == REQUIRED_WINS => {
                "Допуск открыт. Выберите цель повтора. Смена тактики начнёт новый зачёт.".into()
            }
            _ => "Выиграйте трижды подряд одной тактикой. Приказ вручную прервёт зачёт.".into(),
        };
        let id = self.page.checked_add(1).ok_or(FAILED)?;
        let actions: Vec<_> = self
            .buttons()
            .into_iter()
            .enumerate()
            .map(|(i, Button(title, cmd, reason))| {
                json!({
                    "title": title,
                    "key": action_key(prefix, id, i),
                    "enabled": cmd.is_some(),
                    "reason": reason,
                })
            })
            .collect();
        let page = json!({
            "_status": self.status,
            "heading": "Тренировка отряда",
            "caption": format!(
                "Выборка {} · В каждом столбце одинаковые условия для двух тактик. На стенде наград нет.",
                if self.alternate { 2 } else { 1 }
            ),
            "panels": self.panels,
            "state": format!("{tactic} · Самостоятельных побед подряд — {} из {REQUIRED_WINS}", saved.consecutive),
            "summary": summary,
            "actions": actions,
        });
        self.page = id;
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
            .buttons()
            .into_iter()
            .enumerate()
            .find(|(i, _)| key == action_key(prefix, self.page, *i))
            .and_then(|(_, button)| button.1)
            .ok_or(STALE)?;

        if let Command::Train = command {
            self.panels = training(&self.repeat, !self.alternate)?;
            self.alternate = !self.alternate;
            self.status = "Ещё 20 проб для каждой тактики. Зачёт не изменился.".into();
        } else {
            // Отказ при расчёте боя, защите цели или освобождении места
            // должен сохранить и старый допуск, и доступные кнопки.
            let mut repeat =
                Repeat::restore(self.repeat.snapshot(), self.repeat.next()).map_err(|_| FAILED)?;
            let mut groups =
                Assignments::restore(self.groups.snapshot().clone()).map_err(|_| FAILED)?;
            self.status = execute(&mut repeat, &mut groups, command)?;
            self.repeat = repeat;
            self.groups = groups;
        }
        self.prefix = None;
        Ok(())
    }
}

fn execute(repeat: &mut Repeat, groups: &mut Assignments, cmd: Command) -> Result<String, String> {
    let saved = repeat.snapshot();
    let plan = saved.setup;
    if let Some(attempt) = repeat.next() {
        let slot = groups.group(Group::Background).ok_or(FAILED)?.attempt;
        if slot.get() != attempt.assignment.get() {
            return Err(FAILED.into());
        }
        let status = match cmd {
            Command::Recall => {
                repeat.stop(attempt).map_err(|_| FAILED)?;
                "Отряд отозван. Допуск сохранён."
            }
            Command::Next | Command::Intervene => {
                if repeat
                    .recheck(attempt, Some(plan))
                    .map_err(|_| FAILED)?
                    .is_some()
                {
                    return Err(FAILED.into());
                }
                let manual = matches!(cmd, Command::Intervene);
                if manual {
                    groups.intervene(slot).map_err(|_| FAILED)?;
                }
                // У третьего соперника больше здоровья. Исход определяет Battle.
                let hp = match attempt.number.get() {
                    1 => 14,
                    2 => 16,
                    3 => 19,
                    _ => return Err(FAILED.into()),
                };
                let (_, outcome) = fight(
                    plan,
                    Enemy {
                        id: 1,
                        hp,
                        damage: 5,
                    },
                    manual,
                )?;
                confirm(repeat, attempt, outcome)?
            }
            _ => return Err(STALE.into()),
        };
        let run = repeat.snapshot().series.ok_or(FAILED)?;
        if run.stop.is_some() {
            groups.finish(Group::Background, slot).map_err(|_| FAILED)?;
        }
        return Ok(format!("{status} Побед в повторе — {}.", run.wins));
    }

    let members = vec![Member {
        hero: HERO,
        equipped: Vec::new(),
    }];
    match cmd {
        Command::Start(goals) => {
            let slot = groups
                .start(Group::Background, members)
                .map_err(|_| FAILED)?;
            repeat
                .start(NonZeroU64::new(slot.get()).ok_or(FAILED)?, plan, goals)
                .map_err(|_| FAILED)?;
            Ok("Повтор запущен. При первой неудаче отряд остановится.".into())
        }
        Command::Single(_) | Command::Intervene => {
            let slot = groups.start(Group::Active, members).map_err(|_| FAILED)?;
            let (selected, manual) = match cmd {
                Command::Single(tactic) => (setup(tactic), false),
                _ => (plan, true),
            };
            let enemy = Enemy {
                id: 1,
                hp: 13 + u32::from(saved.consecutive),
                damage: 5,
            };
            let (trial, outcome) = fight(selected, enemy, manual)?;
            repeat
                .single(
                    NonZeroU64::new(slot.get()).ok_or(FAILED)?,
                    selected,
                    outcome,
                )
                .map_err(|_| FAILED)?;
            groups.finish(Group::Active, slot).map_err(|_| FAILED)?;
            let result = match outcome {
                Outcome::Defeat => "Поражение от ответного удара. Зачёт сброшен.",
                Outcome::ManualWin => "Победа по приказу. Зачёт сброшен.",
                Outcome::AutonomousWin if selected != plan => {
                    "Новая тактика. Первая самостоятельная победа."
                }
                Outcome::AutonomousWin => "Самостоятельная победа.",
            };
            Ok(format!(
                "{result} Шагов — {}. Зачёт — {}/{REQUIRED_WINS}.",
                trial.ticks,
                repeat.snapshot().consecutive
            ))
        }
        _ => Err(STALE.into()),
    }
}

fn confirm(
    repeat: &mut Repeat,
    attempt: Attempt,
    outcome: Outcome,
) -> Result<&'static str, String> {
    let run = repeat.snapshot().series.ok_or(FAILED)?;
    // Условная находка во втором бою задания на поиск. Временная опись
    // нужна лишь для просмотра решения фильтра и не покидает функцию.
    let mut sample = Inventory::new(HERO);
    let after = sample.last_item_id();
    let mut arrivals = Vec::new();
    if run.goals.part.is_some() && attempt.number.get() == 2 && outcome != Outcome::Defeat {
        let gloves = sample
            .issue(ItemSpec {
                def: ItemDef::Gloves,
                base: 1,
                quality: Quality::Gray,
                property: None,
            })
            .map_err(|_| FAILED)?;
        arrivals.push(Arrival {
            item: gloves.id,
            part: Some(GLOVES),
        });
    }
    match repeat
        .confirm(attempt, Some(run.setup), outcome, &arrivals)
        .map_err(|_| FAILED)?
    {
        Confirmation::Defeat => return Ok("Ответный удар. Поражение, допуск сброшен."),
        Confirmation::Halted(_) => return Err(FAILED.into()),
        Confirmation::Victory { protected } => {
            if let Some(hit) = arrivals.first() {
                let facts = [(
                    hit.item,
                    Facts {
                        permission: Permission::Allowed(NonZeroU64::MIN),
                        part: Part::Repeat,
                        target: protected.contains(&hit.item),
                        unique: false,
                        returning: false,
                        excluded: false,
                    },
                )]
                .into();
                let batch = Batch {
                    scope: Scope::Arrivals { after },
                    rules: Rules {
                        automatic: true,
                        gray: Rule::Salvage,
                        ..Default::default()
                    },
                    facts: &facts,
                };
                let last_attempt = attempt.assignment.get();
                let stock = Stock {
                    inventory: &sample,
                    revision: 0,
                    last_attempt,
                    metal: 0,
                };
                let preview = History::new(last_attempt)
                    .preview(stock, batch)
                    .map_err(|_| FAILED)?;
                if !preview.rows().iter().any(|row| {
                    row.item.id() == hit.item && row.decision == Decision::Keep(Keep::Target)
                }) {
                    return Err(FAILED.into());
                }
            }
        }
    }
    match repeat.snapshot().series.ok_or(FAILED)?.stop {
        None => Ok("Отряд победил самостоятельно."),
        Some(Stop::Limit) => Ok("Цель достигнута. Повтор завершён."),
        Some(Stop::Target(_)) => Ok("Повтор завершён. Разбор пропустил перчатки."),
        Some(Stop::Intervention) if !arrivals.is_empty() => {
            Ok("Победа по приказу. Перчатки защищены, допуск сброшен.")
        }
        Some(Stop::Intervention) => Ok("Победа по приказу. Допуск сброшен."),
        _ => Err(FAILED.into()),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn key(page: &Value, title: &str) -> Value {
        let button = page["actions"]
            .as_array()
            .unwrap()
            .iter()
            .find(|action| action["title"] == title)
            .unwrap();
        json!({"key": button["key"]})
    }

    fn click(demo: &mut Demo, title: &str) {
        let page = demo.view("p").unwrap();
        demo.apply("p", &key(&page, title)).unwrap();
    }

    fn qualified(title: &str) -> Demo {
        let mut demo = Demo::new().unwrap();
        for _ in 0..REQUIRED_WINS {
            click(&mut demo, title);
        }
        demo
    }

    #[test]
    fn тренировка_должна_сравнивать_одни_и_те_же_двадцать_боёв() {
        let mut demo = Demo::new().unwrap();
        let panels = &demo.view("p").unwrap()["panels"];
        assert_eq!(panels.as_array().unwrap().len(), 2);
        // Пятая проба: 22 здоровья, ответ 4. Только мощный удар позволяет
        // победить до пятого ответа. В последней пробе проигрывают обе тактики.
        for (i, wins) in [false, true].into_iter().enumerate() {
            let results = panels[i]["outcomes"].as_array().unwrap();
            assert_eq!(results.len(), SAMPLE);
            assert!(results.iter().all(Value::is_boolean));
            assert_eq!(results[0], true);
            assert_eq!(results[4], wins);
            assert_eq!(results[19], false);
            let count = results.iter().filter(|v| v.as_bool() == Some(true)).count();
            assert_eq!(panels[i]["wins"], format!("Побед — {count} из 20"));
        }
    }

    #[test]
    fn смена_выборки_не_должна_влиять_на_зачёт() {
        let mut demo = Demo::new().unwrap();
        click(&mut demo, "Бой с умением");
        let before = demo.repeat.snapshot();
        let panels = demo.panels.clone();
        click(&mut demo, "Другие 20 проб");
        assert_ne!(panels, demo.panels);
        assert_eq!(demo.repeat.snapshot(), before);
        assert_eq!(demo.groups.snapshot().last_attempt, 1);
    }

    #[test]
    fn приказ_на_третьей_победе_должен_сбросить_зачёт() {
        let mut demo = Demo::new().unwrap();
        click(&mut demo, "Бой без умения");
        click(&mut demo, "Бой без умения");
        click(&mut demo, "Мощный удар вручную");
        assert_eq!(demo.repeat.snapshot().consecutive, 0);
        assert!(demo.status.contains("Победа по приказу"));
    }

    #[test]
    fn смена_тактики_должна_начать_новый_зачёт() {
        let mut demo = qualified("Бой без умения");
        click(&mut demo, "Бой с умением");
        assert_eq!(demo.repeat.snapshot().consecutive, 1);
        assert_eq!(demo.repeat.snapshot().setup, setup(STRONG));
    }

    #[test]
    fn повтор_должен_занимать_место_только_от_старта_до_лимита() {
        let mut demo = qualified("Бой с умением");
        assert!(demo.groups.group(Group::Background).is_none());
        click(&mut demo, "До 2 побед");
        click(&mut demo, "Следующий бой");
        assert!(demo.groups.group(Group::Background).is_some());
        click(&mut demo, "Следующий бой");
        let run = demo.repeat.snapshot().series.unwrap();
        assert_eq!((run.stop, run.wins), (Some(Stop::Limit), 2));
        assert!(demo.groups.group(Group::Background).is_none());
        assert!(demo.repeat.next().is_none());
    }

    #[test]
    fn поражение_должно_остановить_повтор_без_зачёта_последнего_боя() {
        let mut demo = qualified("Бой без умения");
        click(&mut demo, "До 3 побед");
        for _ in 0..3 {
            click(&mut demo, "Следующий бой");
        }
        let run = demo.repeat.snapshot().series.unwrap();
        assert_eq!(
            (run.stop, run.wins, run.completed()),
            (Some(Stop::Defeat), 2, 3)
        );
        assert_eq!(demo.repeat.snapshot().consecutive, 0);
        assert!(demo.groups.group(Group::Background).is_none());
        assert!(demo.status.contains("Поражение"));
    }

    #[test]
    fn поиск_должен_остановить_повтор_с_защитой_цели_от_разбора() {
        let mut demo = qualified("Бой с умением");
        click(&mut demo, "До перчаток");
        click(&mut demo, "Следующий бой");
        click(&mut demo, "Следующий бой");
        let run = demo.repeat.snapshot().series.unwrap();
        assert!(matches!(run.stop, Some(Stop::Target(hit)) if hit.part == Some(GLOVES)));
        assert!(demo.status.contains("Разбор пропустил перчатки"));
    }

    #[test]
    fn вмешательство_должно_сбросить_допуск_и_сохранить_защиту_цели() {
        let mut demo = qualified("Бой без умения");
        click(&mut demo, "До перчаток");
        click(&mut demo, "Следующий бой");
        click(&mut demo, "Мощный удар вручную");
        let run = demo.repeat.snapshot().series.unwrap();
        assert_eq!((run.stop, run.wins), (Some(Stop::Intervention), 2));
        assert_eq!(demo.repeat.snapshot().consecutive, 0);
        assert!(demo.status.contains("Перчатки защищены"));
        assert!(demo.groups.group(Group::Background).is_none());
    }

    #[test]
    fn отзыв_должен_сохранить_допуск_без_нового_боя() {
        let mut demo = qualified("Бой с умением");
        click(&mut demo, "До 3 побед");
        click(&mut demo, "Отозвать отряд");
        let run = demo.repeat.snapshot().series.unwrap();
        assert_eq!((run.stop, run.completed()), (Some(Stop::Manual), 0));
        assert_eq!(demo.repeat.snapshot().consecutive, REQUIRED_WINS);
        assert!(demo.groups.group(Group::Background).is_none());
    }

    #[test]
    fn повторный_ключ_не_должен_добавить_победу() {
        let mut demo = Demo::new().unwrap();
        let action = key(&demo.view("p").unwrap(), "Бой с умением");
        demo.apply("p", &action).unwrap();
        assert!(demo.apply("p", &action).is_err());
        demo.view("p").unwrap();
        assert!(demo.apply("p", &action).is_err());
        assert_eq!(demo.repeat.snapshot().consecutive, 1);
    }

    #[test]
    fn чужая_команда_не_должна_погасить_текущую() {
        let mut demo = Demo::new().unwrap();
        let old = key(&demo.view("p1").unwrap(), "Бой с умением");
        let current = key(&demo.view("p10").unwrap(), "Бой с умением");
        assert!(demo.apply("p1", &old).is_err());
        assert!(demo.apply("p10", &old).is_err());
        assert!(
            demo.apply("p10", &json!({"key":current["key"],"wins":3}))
                .is_err()
        );
        demo.apply("p10", &current).unwrap();
        assert_eq!(demo.repeat.snapshot().consecutive, 1);
    }

    #[test]
    fn недоступная_кнопка_не_должна_начать_повтор() {
        let mut demo = Demo::new().unwrap();
        let page = demo.view("p").unwrap();
        assert!(demo.apply("p", &key(&page, "Повторы")).is_err());
        assert!(demo.repeat.snapshot().series.is_none());
        assert_eq!(demo.groups.snapshot().last_attempt, 0);
    }

    #[test]
    fn отказ_после_резервирования_не_должен_изменить_отряд() {
        let mut demo = qualified("Бой с умением");
        // Счётчик назначений отстал. Repeat отклонит уже использованный номер.
        demo.groups = Assignments::default();
        let action = key(&demo.view("p").unwrap(), "До 2 побед");
        let before = demo.repeat.snapshot();
        let status = demo.status.clone();
        assert!(demo.apply("p", &action).is_err());
        assert_eq!(demo.groups.snapshot().last_attempt, 0);
        assert_eq!(demo.repeat.snapshot(), before);
        assert_eq!(demo.status, status);
        assert_eq!(demo.prefix.as_deref(), Some("p"));
    }
}
