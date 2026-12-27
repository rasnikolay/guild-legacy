//! Условия назначения не меняют обычный урон и не выдают наград.
//! Кампания сверяет заказ с предложением и хранит выбор между залами.
use super::*;
use serde::{Deserialize, Serialize};

pub const ORDER_VERSION: u8 = 1;

#[derive(Clone, Copy, Debug, Eq, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case", deny_unknown_fields)]
pub enum Order {
    Mining,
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
        }
        .into();
    }
}
