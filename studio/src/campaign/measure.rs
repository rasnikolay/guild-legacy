//! Наблюдения не служат источником баланса или разрешением на повтор.
//! Неполный цикл хранит только зачёты уже подтверждённых залов.
#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct Sample {
    pub window: u64,
    pub grant: (u8, u8, u16),
    pub elapsed: u64,
    pub key: [u8; 32],
    pub slots: [u64; 5],
    pub ticks: u64,
    pub active: u64,
    pub paused: Option<u64>,
    pub wins: u64,
    pub losses: u64,
    pub gold: u64,
    pub metal: u64,
    pub xp: u64,
    pub members: Vec<Personal>,
    pub rooms: u8,
    pub pending_ticks: u64,
}
#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct Personal {
    pub earned: [u64; 7],
    pub pending: [u64; 7],
}
