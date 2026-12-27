//! Изолированный пример для двух героев. Меняются только приоритеты.
//! Условия двух боевых ситуаций одинаковы для каждого плана.

use guild_systems::{
    formation::{Formation, Phase, Roster},
    ids::{HeroId, ItemId},
    tactics::{
        Action, Condition, Decision, Frame, Goal, Limits, Plan, Policy, Preview, Purpose, Request,
        Rule, Setup, Skill, Slot, Source, Undo,
    },
};
use serde_json::{Value, json};
use std::num::NonZeroU64;

const IVAR: HeroId = HeroId::FIRST;
const SHIELD: Skill = Skill(1);
const SPEAR: Skill = Skill(2);
const BLOW: Skill = Skill(3);
const HEAL: Skill = Skill(4);
const PLANS: [(Goal, &str); 4] = [
    (Goal::Reliable, "Надёжно"),
    (Goal::Balanced, "Баланс"),
    (Goal::Risk, "Риск"),
    (Goal::Challenge, "Испытание"),
];
const STALE: &str = "Выберите действие на текущем экране.";
const FAILED: &str = "Не удалось проверить план отряда.";

fn propose(setup: &Setup, goal: Goal) -> Result<Preview, String> {
    setup
        .preview(Request {
            goal,
            candidates: Vec::new(),
            overrides: Default::default(),
        })
        .map_err(|_| FAILED.into())
}

pub struct Demo {
    setup: Setup,
    active: Goal,
    offer: Option<Preview>,
    undo: Option<(Goal, Undo)>,
    prefix: Option<String>,
    status: &'static str,
    trial: Option<String>,
}

impl Demo {
    pub fn new() -> Result<Self, String> {
        let ally = HeroId::new(2).ok_or(FAILED)?;
        let amulet = ItemId::new(1).ok_or(FAILED)?;
        let formation = Formation::restore(
            [Some(IVAR), None, Some(ally), None, None],
            Roster {
                available: &[IVAR, ally],
                limit: 2,
            },
        )
        .map_err(|_| FAILED)?;
        let mut setup = Setup {
            generation: 1,
            revision: 0,
            next_encounter: NonZeroU64::MIN,
            phase: Phase::BetweenAttempts,
            limits: Limits {
                fixed_heroes: [IVAR, ally].into(),
                pinned: [amulet].into(),
                known: [
                    (
                        IVAR,
                        [
                            (SHIELD, Purpose::Guard),
                            (SPEAR, Purpose::Interrupt),
                            (BLOW, Purpose::Strike),
                            (HEAL, Purpose::Aid),
                        ]
                        .into(),
                    ),
                    (ally, [(BLOW, Purpose::Strike)].into()),
                ]
                .into(),
                forbidden: [(IVAR, HEAL)].into(),
                ..Limits::default()
            },
            plan: Plan {
                formation,
                equipment: [((IVAR, Slot(1)), amulet)].into(),
                policy: Policy::default(),
            },
        };
        let active = Goal::Balanced;
        propose(&setup, active)?
            .confirm(&mut setup)
            .map_err(|_| FAILED)?;
        Ok(Self {
            setup,
            active,
            offer: None,
            undo: None,
            prefix: None,
            status: "Два героя. Амулет закреплён. Ивару запрещено лечить. Для прогноза победы мало данных.",
            trial: None,
        })
    }

    fn shown(&self) -> Setup {
        let mut shown = self.setup.clone();
        if let Some(offer) = &self.offer {
            shown.plan = offer.after().clone();
        }
        shown
    }

    pub fn view(&mut self, prefix: &str) -> Result<Value, String> {
        if prefix.is_empty() {
            return Err(STALE.into());
        }
        let selected = self.offer.as_ref().map_or(self.active, Preview::goal);
        let shown = self.shown();
        let rules: Vec<_> = shown
            .plan
            .policy
            .rules(IVAR)
            .ok_or(FAILED)?
            .iter()
            .map(rule_text)
            .collect();
        let plans = PLANS.map(|(goal, title)| json!({
            "title": title, "key": format!("{prefix}:policy:{title}"), "selected": goal == selected
        }));
        let (_, active) = PLANS
            .iter()
            .find(|(goal, _)| *goal == self.active)
            .ok_or(FAILED)?;
        let button = |title: &str, id: &str, reason: &str| {
            json!({
                "title": title, "key": format!("{prefix}:policy:{id}"), "enabled": true, "reason": reason
            })
        };
        let mut actions = Vec::new();
        if self.offer.is_some() {
            actions.push(button("Принять план", "apply", "Со следующего боя"));
            actions.push(button("Оставить прежний", "cancel", "Закрыть предпросмотр"));
        } else if let Some((goal, _)) = &self.undo {
            let (_, previous) = PLANS.iter().find(|(g, _)| g == goal).ok_or(FAILED)?;
            actions.push(button("Вернуть прежний", "undo", previous));
        }
        actions.push(button(
            "Приказ на паузе",
            "order",
            "Проба обычной атаки вместо умения",
        ));
        let (strength, risk) = match selected {
            Goal::Reliable => (
                "Щит срабатывает до удара.",
                "Ивар может упустить прерывание.",
            ),
            Goal::Balanced => ("Ивар сперва прерывает замах.", "Сильный удар важнее щита."),
            Goal::Risk => ("Сильный удар идёт первым.", "Ивар может пропустить замах."),
            Goal::Challenge => ("Ивар сосредоточен на атаке.", "Автоматического щита нет."),
        };
        let report = match &self.trial {
            Some(result) => result.clone(),
            None => compare(&self.setup, &shown)?,
        };
        let page = json!({
            "_status":self.status, "heading":"Тактика Ивара",
            "current": active,
            "plans":plans, "rules":rules, "strength":strength, "risk":risk,
            "report":report, "actions":actions
        });
        self.prefix = Some(prefix.to_owned());
        Ok(page)
    }

    pub fn apply(&mut self, prefix: &str, action: &Value) -> Result<(), String> {
        if self.prefix.as_deref() != Some(prefix) {
            return Err(STALE.into());
        }
        let id = action
            .as_object()
            .filter(|fields| fields.len() == 1)
            .and_then(|fields| fields.get("key"))
            .and_then(Value::as_str)
            .and_then(|key| key.strip_prefix(prefix))
            .and_then(|key| key.strip_prefix(":policy:"))
            .ok_or(STALE)?;

        let mut trial = None;
        let status = match id {
            "apply" if self.offer.is_some() => {
                self.check_revision()?;
                let offer = self.offer.take().ok_or(STALE)?;
                let goal = offer.goal();
                let undo = offer.confirm(&mut self.setup).map_err(|_| FAILED)?;
                self.undo = Some((self.active, undo));
                self.active = goal;
                "План принят для следующего боя. Строй и вещи сохранены."
            }
            "cancel" if self.offer.is_some() => {
                self.offer = None;
                "Просмотр закрыт. Прежний план в силе."
            }
            "undo" if self.offer.is_none() && self.undo.is_some() => {
                self.check_revision()?;
                let (goal, undo) = self.undo.take().ok_or(STALE)?;
                undo.revert(&mut self.setup).map_err(|_| FAILED)?;
                self.active = goal;
                "Предыдущий план восстановлен."
            }
            "order" => {
                trial = Some(pause(&self.shown())?);
                "Пробный бой. Приказ действует один раз, затем Ивар снова следует плану."
            }
            _ => {
                let (goal, _) = PLANS
                    .into_iter()
                    .find(|(_, title)| *title == id)
                    .ok_or(STALE)?;
                if goal == self.active {
                    self.offer = None;
                    "Этот план уже действует."
                } else {
                    self.offer = Some(propose(&self.setup, goal)?);
                    "Предпросмотр. Меняются только приоритеты Ивара. Амулет закреплён, лечение запрещено."
                }
            }
        };
        self.trial = trial;
        self.status = status;
        self.prefix = None;
        Ok(())
    }

    // Между выдачей и погашением Preview / Undo никто не пишет в Setup.
    // Проверяем предел до передачи одноразового объекта по значению.
    fn check_revision(&self) -> Result<(), String> {
        self.setup
            .revision
            .checked_add(1)
            .map(|_| ())
            .ok_or_else(|| FAILED.into())
    }
}

fn action_text(action: Action) -> &'static str {
    match action {
        Action::Use(SHIELD) => "щит",
        Action::Use(SPEAR) => "бросок копья",
        Action::Use(BLOW) => "сильный удар",
        Action::Use(HEAL) => "лечение",
        Action::Attack => "обычная атака",
        Action::Use(_) => "умение",
    }
}

fn rule_text(rule: &Rule) -> String {
    let when = match rule.when {
        Condition::IncomingThreat => "При угрозе",
        Condition::Interruptible => "Замах можно прервать",
        Condition::Always => "При готовности",
        Condition::AllyWounded => "Если союзник ранен",
    };
    format!("{when} — {}", action_text(Action::Use(rule.skill)))
}

fn decision_text(choice: Decision) -> String {
    let action = action_text(choice.action);
    match choice.source {
        Source::Rule(index) => format!("{action} (правило {})", index + 1),
        Source::Manual => format!("{action} по приказу"),
        Source::Fallback | Source::Legacy => action.to_owned(),
    }
}

fn windup() -> Frame {
    Frame {
        incoming_threat: true,
        interruptible: true,
        ready: [SHIELD, SPEAR, BLOW].into(),
        ..Frame::default()
    }
}

fn compare(current: &Setup, shown: &Setup) -> Result<String, String> {
    let mut before = current.begin(current.next_encounter).map_err(|_| FAILED)?;
    let mut after = shown.begin(shown.next_encounter).map_err(|_| FAILED)?;
    let mut difference = |frame: &Frame| -> Result<String, String> {
        let old = before.decide(IVAR, frame).map_err(|_| FAILED)?;
        let new = after.decide(IVAR, frame).map_err(|_| FAILED)?;
        if old.action == new.action {
            Ok(decision_text(new))
        } else {
            Ok(format!(
                "{} → {}",
                action_text(old.action),
                decision_text(new)
            ))
        }
    };
    let threat = Frame {
        incoming_threat: true,
        ready: [SHIELD].into(),
        ..Frame::default()
    };
    Ok(format!(
        "Замах врага — {}. Готов только щит — {}.",
        difference(&windup())?,
        difference(&threat)?
    ))
}

fn pause(setup: &Setup) -> Result<String, String> {
    let mut battle = setup.begin(setup.next_encounter).map_err(|_| FAILED)?;
    let frame = windup();
    battle.order(IVAR, Action::Attack).map_err(|_| FAILED)?;
    let first = battle.decide(IVAR, &frame).map_err(|_| FAILED)?;
    let second = battle.decide(IVAR, &frame).map_err(|_| FAILED)?;
    Ok(format!(
        "При замахе — {}. Следующий замах — {}.",
        decision_text(first),
        decision_text(second)
    ))
}

#[cfg(test)]
mod tests {
    use super::*;

    fn button(page: &Value, title: &str) -> Value {
        let button = ["plans", "actions"]
            .into_iter()
            .flat_map(|group| page[group].as_array().unwrap())
            .find(|button| button["title"] == title)
            .unwrap();
        json!({"key": button["key"]})
    }

    fn click(demo: &mut Demo, prefix: &str, title: &str) {
        let page = demo.view(prefix).unwrap();
        demo.apply(prefix, &button(&page, title)).unwrap();
    }

    #[test]
    fn просмотр_должен_показать_разницу_до_принятия() {
        let mut demo = Demo::new().unwrap();
        let initial = demo.setup.clone();
        click(&mut demo, "a", "Надёжно");
        let preview = demo.view("b").unwrap();
        assert_eq!(demo.setup, initial);
        assert_eq!(preview["plans"].as_array().unwrap().len(), 4);
        assert_eq!(preview["plans"][0]["selected"], true);
        assert!(
            preview["report"]
                .as_str()
                .unwrap()
                .contains("бросок копья → щит")
        );
        let shown = demo.shown().plan;
        demo.apply("b", &button(&preview, "Принять план")).unwrap();
        assert_eq!(demo.setup.plan, shown);
        assert_eq!(demo.view("c").unwrap()["rules"], preview["rules"]);
    }

    #[test]
    fn отказ_от_предложения_не_должен_стирать_возможность_отмены() {
        let mut demo = Demo::new().unwrap();
        let original = demo.setup.plan.clone();
        click(&mut demo, "a", "Риск");
        click(&mut demo, "b", "Принять план");
        let accepted = demo.setup.clone();
        click(&mut demo, "c", "Испытание");
        click(&mut demo, "d", "Оставить прежний");
        assert_eq!(demo.setup, accepted);
        click(&mut demo, "e", "Вернуть прежний");
        assert_eq!(demo.setup.plan, original);
        assert_eq!(demo.active, Goal::Balanced);
        assert!(demo.undo.is_none());
    }

    #[test]
    fn каждый_план_должен_сохранить_состав_амулет_и_запрет() {
        let mut demo = Demo::new().unwrap();
        let initial = demo.setup.clone();
        for (index, (_, title)) in PLANS.into_iter().enumerate() {
            click(&mut demo, &format!("p{index}"), title);
            click(&mut demo, &format!("a{index}"), "Принять план");
            let plan = &demo.setup.plan;
            assert_eq!(plan.formation, initial.plan.formation);
            assert_eq!(plan.formation.participants().count(), 2);
            assert_eq!(plan.equipment, initial.plan.equipment);
            assert!(
                demo.setup
                    .limits
                    .pinned
                    .contains(&plan.equipment[&(IVAR, Slot(1))])
            );
            let rules = plan.policy.rules(IVAR).unwrap();
            assert!(rules.len() <= 3 && rules.iter().all(|rule| rule.skill != HEAL));
            let mut battle = demo.setup.begin(demo.setup.next_encounter).unwrap();
            assert!(battle.order(IVAR, Action::Use(HEAL)).is_err());
        }
    }

    #[test]
    fn испытание_должно_отличаться_от_риска_при_неготовом_ударе() {
        let mut demo = Demo::new().unwrap();
        click(&mut demo, "a", "Риск");
        click(&mut demo, "b", "Принять план");
        click(&mut demo, "c", "Испытание");
        let report = demo.view("d").unwrap();
        assert!(
            report["report"]
                .as_str()
                .unwrap()
                .contains("щит → обычная атака")
        );
    }

    #[test]
    fn приказ_на_паузе_должен_опередить_правило_ровно_один_раз() {
        let mut demo = Demo::new().unwrap();
        let original = demo.setup.clone();
        click(&mut demo, "a", "Надёжно");
        click(&mut demo, "b", "Приказ на паузе");
        let page = demo.view("c").unwrap();
        assert_eq!(
            page["report"],
            "При замахе — обычная атака по приказу. Следующий замах — щит (правило 1)."
        );
        assert_eq!(demo.setup, original);
    }

    #[test]
    fn повтор_ключа_не_должен_изменить_план_дважды() {
        let mut demo = Demo::new().unwrap();
        click(&mut demo, "a", "Риск");
        let accept = button(&demo.view("b").unwrap(), "Принять план");
        demo.apply("b", &accept).unwrap();
        let accepted = demo.setup.clone();
        assert!(demo.apply("b", &accept).is_err());
        assert_eq!(demo.setup, accepted);
    }

    #[test]
    fn чужая_команда_не_должна_погасить_текущий_ключ() {
        let mut demo = Demo::new().unwrap();
        let old = button(&demo.view("p1").unwrap(), "Риск");
        let valid = button(&demo.view("p10").unwrap(), "Риск");
        assert!(demo.apply("p1", &old).is_err());
        assert!(demo.apply("p10", &old).is_err());
        assert!(
            demo.apply("p10", &json!({"key":"p10:policy:apply"}))
                .is_err()
        );
        assert!(
            demo.apply("p10", &json!({"key":valid["key"],"goal":1}))
                .is_err()
        );
        assert!(demo.offer.is_none());
        demo.apply("p10", &valid).unwrap();
    }

    #[test]
    fn отказ_при_исчерпании_ревизий_должен_сохранить_предложение() {
        let mut demo = Demo::new().unwrap();
        demo.setup.revision = u64::MAX;
        click(&mut demo, "a", "Риск");
        let page = demo.view("b").unwrap();
        let initial = demo.setup.clone();
        assert!(demo.apply("b", &button(&page, "Принять план")).is_err());
        assert_eq!(demo.setup, initial);
        demo.apply("b", &button(&page, "Оставить прежний")).unwrap();
    }
}
