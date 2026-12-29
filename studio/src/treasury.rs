//! Казна R02 готовит значение для общей записи кампании. Проверку попытки,
//! ревизии и предмета выполняет вызывающий код. После отказа сохраняется исходная казна.
//! Пока слава имеет один источник, достаточно хранить число полных побед.
//! Из остатков после трат восстановить историю нельзя.

pub const FIRST_WIN_METAL: u64 = 2;

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct Amount {
    pub gold: u64,
    pub metal: u64,
}

/// Состав цены совпадает с составом остатка. Саму цену определяет кузница.
pub type Cost = Amount;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum TreasuryError {
    InvalidV3Gold,
    ForgeLocked,
    InsufficientFunds { missing: Amount },
    GoldOverflow,
    MetalOverflow,
    WinsOverflow,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum GuildProgress {
    Founded,
    Renowned,
}

impl GuildProgress {
    pub fn from_wins(wins: u64) -> Self {
        if wins == 0 {
            Self::Founded
        } else {
            Self::Renowned
        }
    }

    pub fn level(self) -> u8 {
        match self {
            Self::Founded => 1,
            Self::Renowned => 2,
        }
    }

    pub fn forge_unlocked(self) -> bool {
        self == Self::Renowned
    }
}

/// Новая кампания начинает с `Treasury::default()`.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct Treasury {
    balance: Amount,
    wins: u64,
}

impl Treasury {
    /// Кампания уже сверила победы с закрытыми попытками и последним итогом.
    /// Остатки принимаются как есть, включая полностью потраченный запас.
    pub fn from_validated(balance: Amount, wins: u64) -> Self {
        Self { balance, wins }
    }

    /// Только для проверенного v3, где трат ещё не было. Остальные условия
    /// прежнего формата проверяет загрузчик до вызова этого преобразования.
    pub fn from_validated_v3(gold: u64) -> Result<Self, TreasuryError> {
        const GOLD_PER_WIN_V3: u64 = 5;
        if !gold.is_multiple_of(GOLD_PER_WIN_V3) {
            return Err(TreasuryError::InvalidV3Gold);
        }
        let wins = gold / GOLD_PER_WIN_V3;
        let metal = if wins > 0 { FIRST_WIN_METAL } else { 0 };
        Ok(Self {
            balance: Amount { gold, metal },
            wins,
        })
    }

    pub fn balance(self) -> Amount {
        self.balance
    }

    pub fn wins(self) -> u64 {
        self.wins
    }

    pub fn progress(self) -> GuildProgress {
        GuildProgress::from_wins(self.wins)
    }

    /// За одну новую полную победу. Размер награды задают текущие правила вылазки.
    pub fn after_victory(self, gold_reward: u64) -> Result<Self, TreasuryError> {
        let wins = self
            .wins
            .checked_add(1)
            .ok_or(TreasuryError::WinsOverflow)?;
        let gold = self
            .balance
            .gold
            .checked_add(gold_reward)
            .ok_or(TreasuryError::GoldOverflow)?;
        let metal = if wins == 1 {
            self.balance
                .metal
                .checked_add(FIRST_WIN_METAL)
                .ok_or(TreasuryError::MetalOverflow)?
        } else {
            self.balance.metal
        };
        Ok(Self {
            balance: Amount { gold, metal },
            wins,
        })
    }

    /// Возвращает дефицит сразу по обоим ресурсам для просмотра цены.
    pub fn pay(self, cost: Cost) -> Result<Self, TreasuryError> {
        self.require_forge()?;
        let Amount { gold, metal } = self.balance;
        if gold < cost.gold || metal < cost.metal {
            return Err(TreasuryError::InsufficientFunds {
                missing: Amount {
                    gold: cost.gold.saturating_sub(gold),
                    metal: cost.metal.saturating_sub(metal),
                },
            });
        }
        let balance = Amount {
            gold: gold - cost.gold,
            metal: metal - cost.metal,
        };
        Ok(Self { balance, ..self })
    }

    /// Кузница проверяет возможность разбора и определяет выход металла.
    pub fn after_salvage(self, metal_yield: u64) -> Result<Self, TreasuryError> {
        self.require_forge()?;
        let metal = self
            .balance
            .metal
            .checked_add(metal_yield)
            .ok_or(TreasuryError::MetalOverflow)?;
        let balance = Amount {
            metal,
            ..self.balance
        };
        Ok(Self { balance, ..self })
    }

    fn require_forge(self) -> Result<(), TreasuryError> {
        if self.progress().forge_unlocked() {
            Ok(())
        } else {
            Err(TreasuryError::ForgeLocked)
        }
    }
}

#[cfg(test)]
#[path = "treasury/tests.rs"]
mod tests;
