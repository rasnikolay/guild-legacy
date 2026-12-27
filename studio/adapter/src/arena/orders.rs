//! Условия назначения не меняют обычный урон и не выдают наград.
//! Кампания сверяет заказ с предложением и хранит выбор между залами.
use super::*;
use guild_systems::ids::HeroId;
use serde::{Deserialize, Serialize};

pub const ORDER_VERSION: u8 = 1;
pub const BONUS_ROOM: u8 = 4;

#[derive(Clone, Copy, Debug, Eq, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case", deny_unknown_fields)]
pub enum Order {
    Mining,
    Blueprint,
    Escort {
        #[serde(with = "skills::hero_id")]
        hero: HeroId,
        failed: bool,
    },
}

#[derive(Clone, Copy, Debug, Eq, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub(super) struct Stamp {
    version: u8,
    choice: Order,
}

impl Plan {
    pub fn with_order(mut self, choice: Order) -> Result<Self, String> {
        let data = self
            .scenario
            .as_ref()
            .ok_or("Заказ требует сценария карты.")?;
        let key = data.key();
        let allowed = match choice {
            Order::Escort { hero, failed } => {
                (key.route, key.difficulty, key.version) == (7, 0, 4)
                    && data.battle_id == 7
                    && !(self.room == 1 && failed)
                    && self
                        .build
                        .into_iter()
                        .chain(self.allies.iter().map(|a| a.build))
                        .any(|b| b.hero_id == hero)
            }
            Order::Mining | Order::Blueprint => {
                (key.route, key.difficulty, key.version) == (4, 0, 2) && data.battle_id == 4
            }
        };
        if !allowed || !self.tactical() || self.order.is_some() {
            return Err("Заказ не соответствует назначению.".into());
        }
        self.order = Some(Stamp {
            version: ORDER_VERSION,
            choice,
        });
        Ok(self)
    }
}

impl BattleCheckpoint {
    pub fn order(&self) -> Option<Order> {
        self.order.map(|s| s.choice)
    }
}

impl Arena {
    pub(super) fn describe_order(&self, view: &mut Value) {
        let Some(order) = self.plan.order else {
            return;
        };
        view["order_version"] = order.version.into();
        view["order"] = match order.choice {
            Order::Mining => "mining",
            Order::Blueprint => {
                if self.plan.is_bonus() {
                    view["bonus"] = true.into();
                    for entry in view["heroes"].as_array_mut().into_iter().flatten() {
                        clear_mastery(entry);
                    }
                    clear_mastery(view);
                }
                "blueprint"
            }
            Order::Escort { hero, failed } => {
                let h = self
                    .visible
                    .heroes
                    .iter()
                    .find(|h| h.id() == hero)
                    .expect("участник охраны");
                view["protected_actor_id"] = h.actor.into();
                view["protected_hero_id"] = hero.get().to_string().into();
                view["escort_failed"] = (failed || h.hero.hp == 0).into();
                "escort"
            }
        }
        .into();
    }
}

impl scheduler::batch::Row {
    /// Только новый исход. Отсутствие результата не сбрасывает статус заказа.
    pub fn escort_failed(&self) -> Result<Option<bool>, String> {
        let Some(Order::Escort { hero, failed }) = self.checkpoint.order() else {
            return Ok(None);
        };
        if self.member_reports.is_empty() {
            return Ok(None);
        }
        let mut rows = self.member_reports.iter().filter(|r| r.hero_id == hero);
        let row = rows.next().ok_or("Нет отчёта защищаемого героя.")?;
        if rows.next().is_some() || row.steps != self.tick {
            return Err("Неверная строка охраны.".into());
        }
        Ok(Some(failed || row.hero_hp == 0))
    }
}

impl Plan {
    /// При загрузке кампания уже проверила подтверждённую победу и bonus_pending.
    /// Использовать замороженный план третьей встречи до начисления опыта.
    pub fn bonus(mut self) -> Result<Self, String> {
        if self.room != ENCOUNTERS || !self.blueprint() {
            return Err("Для добавки нужен план третьего зала с заказом на чертёж.".into());
        }
        self.room = BONUS_ROOM;
        Ok(self)
    }

    pub(super) fn blueprint(&self) -> bool {
        self.order.is_some_and(|s| s.choice == Order::Blueprint)
    }

    pub(super) fn is_bonus(&self) -> bool {
        self.room == BONUS_ROOM && self.blueprint()
    }
}

impl BattleCheckpoint {
    pub fn is_bonus(&self) -> bool {
        self.room == BONUS_ROOM && self.order() == Some(Order::Blueprint)
    }
}

impl Arena {
    /// Только план. Замена в Fleet выполняется после фиксации обычной победы.
    pub fn bonus_plan(&self) -> Result<Plan, String> {
        if !matches!(self.result(), Some((true, _))) {
            return Err("Основная встреча ещё не выиграна.".into());
        }
        self.plan.clone().bonus()
    }

    pub(super) fn report_member(&self, member: &Member, won: bool, steps: u64) -> BattleReport {
        let mut row = member.report(won, steps);
        if self.plan.is_bonus() {
            row.mastery = Uses::default();
            row.school_mastery = [0; 2];
            row.healing.mastery = 0;
        }
        row
    }
}

fn clear_mastery(view: &mut Value) {
    if let Some(fields) = view["mastery"].as_object_mut() {
        for value in fields.values_mut() {
            *value = 0.into();
        }
    }
    if view.get("healing").is_some() {
        view["healing"]["mastery"] = 0.into();
    }
}
