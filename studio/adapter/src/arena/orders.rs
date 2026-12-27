//! Условия назначения не меняют обычный урон и не выдают наград.
//! Кампания сверяет заказ с предложением и хранит выбор между залами.
use super::*;
use guild_systems::ids::HeroId;
use serde::{Deserialize, Serialize};

pub const ORDER_VERSION: u8 = 1;

#[derive(Clone, Copy, Debug, Eq, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case", deny_unknown_fields)]
pub enum Order {
    Mining,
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
            Order::Mining => {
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
