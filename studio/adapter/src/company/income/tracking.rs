//! Два источника конкретной цели. Никаких начислений при чтении.
//! Номер попытки серии меняется, номер назначения остаётся прежним.
use super::{Deserialize, Serialize, State, Value, json};
use guild_systems::{
    formation::Slots, grants::Key, ids::HeroId, roster::company::payout::income::Income,
    skills::focus::Research,
};

pub(crate) const CHANGED: &str = "План изменился. Откройте цель ещё раз.";

#[derive(Clone, Debug, Eq, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Tracking {
    campaign: String,
    focus: String,
    pub(crate) groups: [Group; 2],
}

#[derive(Clone, Debug, Eq, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct Group {
    route: u8,
    difficulty: u8,
    version: u16,
    slots: [u64; 5],
    pub(crate) expected: u64,
    start: Option<Start>,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
struct Start {
    assignment: u64,
    attempt: u64,
    // None означает одиночную отправку. У серии начальный снимок
    // обязателен, даже если на старте все счётчики равны нулю.
    baseline: Option<Totals>,
}

#[derive(Clone, Copy, Debug, Default, Eq, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
struct Totals {
    wins: u64,
    losses: u64,
    gold: u64,
    metal: u64,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
enum Credit {
    Running,
    Done,
    MissingReceipt,
}

impl Totals {
    fn read(income: &Income, extra: u64) -> Option<Self> {
        let v = income.snapshot();
        Some(Self {
            wins: v.wins,
            losses: v.losses,
            gold: v.gold,
            metal: v.metal.checked_add(extra)?,
        })
    }

    fn delta(self, before: Self) -> Option<Self> {
        Some(Self {
            wins: self.wins.checked_sub(before.wins)?,
            losses: self.losses.checked_sub(before.losses)?,
            gold: self.gold.checked_sub(before.gold)?,
            metal: self.metal.checked_sub(before.metal)?,
        })
    }
}

impl Group {
    pub(crate) fn new(key: Key, slots: Slots, expected: u64) -> Self {
        Self {
            route: key.route,
            difficulty: key.difficulty,
            version: key.version,
            slots: slots.map(|id| id.map_or(0, HeroId::get)),
            expected,
            start: None,
        }
    }

    pub(crate) fn key(&self) -> Key {
        Key {
            route: self.route,
            difficulty: self.difficulty,
            version: self.version,
        }
    }

    pub(crate) fn slots(&self) -> Slots {
        self.slots.map(HeroId::new)
    }
    pub(crate) fn started(&self) -> bool {
        self.start.is_some()
    }

    pub(crate) fn bind(&mut self, s: &State, n: u64) -> Result<(), &'static str> {
        let c = &s.trails.company;
        let run = c.runs.get(&n).ok_or(CHANGED)?;
        let actual = run.formation.slots().map(|id| id.map_or(0, HeroId::get));
        let mut expected = self.slots;
        let mut members = actual;
        expected.sort_unstable();
        members.sort_unstable();
        if self.started()
            || n == 0
            || run.room != 1
            || run.tick != 0
            || members != expected
            || s.target_departure(n).ok_or(CHANGED)?.key != self.key()
        {
            return Err(CHANGED);
        }
        // До подтверждения можно переставить тех же участников. Для
        // последующих отчётов важны уже фактические места отправки.
        self.slots = actual;
        let start = Start {
            assignment: s.assignment(n),
            attempt: n,
            baseline: match c.series.orders.get(&n) {
                Some(order) => Some(
                    Totals::read(&order.income, s.circle.series_income(order.id)).ok_or(CHANGED)?,
                ),
                None => None,
            },
        };
        if start.assignment != n || self.credit(s, start).is_none() {
            return Err(CHANGED);
        }
        self.start = Some(start);
        Ok(())
    }

    // Данные профиля уже проверены при чтении. Дополнительно сверяем
    // происхождение суммы с зафиксированной отправкой, включая строй.
    fn credit(&self, s: &State, start: Start) -> Option<(Totals, Credit)> {
        let c = &s.trails.company;
        if let Some(base) = start.baseline {
            let (&n, order) = c
                .series
                .orders
                .iter()
                .find(|(_, o)| o.id == start.assignment)?;
            let snapshot = order.income.snapshot();
            if n < start.attempt
                || snapshot.campaign != Some(s.campaign)
                || snapshot.slots != self.slots()
                || s.target_departure(n)?.key != self.key()
            {
                return None;
            }
            let delta =
                Totals::read(&order.income, s.circle.series_income(order.id))?.delta(base)?;
            // Последняя квитанция уже входит в накопительные счётчики.
            return Some((
                delta,
                if c.runs.contains_key(&n) {
                    Credit::Running
                } else {
                    Credit::Done
                },
            ));
        }
        let n = start.attempt;
        if c.series.orders.contains_key(&n) || s.target_departure(n)?.key != self.key() {
            return None;
        }
        if let Some(run) = c.runs.get(&n) {
            return (run.formation.slots() == self.slots())
                .then_some((Totals::default(), Credit::Running));
        }
        let (end, grant, slots) = if let Some(end) = s.last.filter(|e| e.attempt == n) {
            (
                end,
                s.trails.history.last_grant,
                c.last_team.as_ref()?.0.slots(),
            )
        } else {
            let row = c.previous.iter().find(|row| row.end.attempt == n)?;
            (row.end, row.grant, row.team.0.slots())
        };
        if slots != self.slots() {
            return None;
        }
        match (end.reward, grant) {
            (None, None) => Some((
                Totals {
                    losses: 1,
                    ..Default::default()
                },
                Credit::Done,
            )),
            (Some(item), Some(g)) if g.item_id == item.id && g.key == self.key() => {
                // После новой отправки исчезает квитанция. Само отсутствие
                // вещи не отличает автоматический разбор от ручного.
                let (auto, status) = match s.sort_history.entry(item.id) {
                    Some(e) if e.receipt.item.issued() != item => return None,
                    Some(e) if !e.returned => (e.receipt.metal.get(), Credit::Done),
                    Some(_) => (0, Credit::Done),
                    None if s.inventory.item(item.id).is_none() => (0, Credit::MissingReceipt),
                    None => (0, Credit::Done),
                };
                Some((
                    Totals {
                        wins: 1,
                        gold: g.gold,
                        metal: g.metal.checked_add(auto)?.checked_add(s.circle.payout(n))?,
                        losses: 0,
                    },
                    status,
                ))
            }
            _ => None,
        }
    }
}

impl Tracking {
    pub(crate) fn new(s: &State, node: Research, groups: [Group; 2]) -> Self {
        Self {
            campaign: s.campaign.to_string(),
            focus: node.id().into(),
            groups,
        }
    }

    pub(crate) fn node(&self, s: &State) -> Option<Research> {
        let node = s.trails.company.focus?;
        (self.campaign == s.campaign.to_string()
            && self.focus == node.id()
            && !node.selected(&s.skills))
        .then_some(node)
    }

    pub fn validate(&self, s: &State) -> Result<(), &'static str> {
        self.node(s).ok_or(CHANGED)?;
        let mut heroes = Vec::new();
        let mut starts = Vec::new();
        let roster = s.roster()?;
        for group in &self.groups {
            if group.slots == [0; 5]
                || guild_systems::grants::CURRENT
                    .reward(group.key())
                    .map(|r| r.gold)
                    != Some(group.expected)
            {
                return Err(CHANGED);
            }
            for id in group.slots().into_iter().flatten() {
                if heroes.contains(&id) || roster.hero(id).is_err() {
                    return Err(CHANGED);
                }
                heroes.push(id);
            }
            if let Some(start) = group.start {
                if start.assignment == 0
                    || start.assignment != start.attempt
                    || start.attempt > s.sequence()
                    || starts.contains(&start.assignment)
                {
                    return Err(CHANGED);
                }
                let present = s.target_departure(start.attempt).is_some()
                    || s.trails
                        .company
                        .series
                        .orders
                        .values()
                        .any(|o| o.id == start.assignment)
                    || s.trails.company.runs.contains_key(&start.attempt)
                    || s.last.is_some_and(|end| end.attempt == start.attempt)
                    || s.trails
                        .company
                        .previous
                        .iter()
                        .any(|row| row.end.attempt == start.attempt);
                // Вытеснение старого отчёта допустимо. Подмена ещё доступного
                // источника, строя или вида учёта не проходит при чтении.
                if present && group.credit(s, start).is_none() {
                    return Err(CHANGED);
                }
                if let Some(base) = start.baseline
                    && (base.losses != 0
                        || base.wins.checked_mul(group.expected) != Some(base.gold)
                        || base.wins == 0 && base.metal != 0)
                {
                    return Err(CHANGED);
                }
                starts.push(start.assignment);
            }
        }
        if starts.is_empty() || self.groups[0].route == self.groups[1].route {
            return Err(CHANGED);
        }
        Ok(())
    }

    pub fn contribution(&self, s: &State) -> Value {
        if self.validate(s).is_err() {
            return Value::Null;
        }
        let mut gold = 0u128;
        let mut metal = 0u128;
        let mut expected = 0u128;
        let mut complete = true;
        let mut known = false;
        let mut missing_receipt = false;
        let mut groups = Vec::new();
        for group in &self.groups {
            expected += u128::from(group.expected);
            let start = group.start;
            let evidence = start.and_then(|a| group.credit(s, a));
            let status = match (start, evidence) {
                (None, _) => "unstarted",
                (_, None) => {
                    complete = false;
                    "unknown"
                }
                (_, Some((_, Credit::Running))) => "running",
                (_, Some((_, Credit::Done))) => "done",
                (_, Some((_, Credit::MissingReceipt))) => {
                    complete = false;
                    missing_receipt = true;
                    "done"
                }
            };
            let totals = evidence.map(|(t, _)| t);
            if let Some(t) = totals {
                known = true;
                gold += u128::from(t.gold);
                metal += u128::from(t.metal);
            }
            groups.push(json!({
                "status":status,"assignment_id":start.map(|a|a.assignment.to_string()),
                "attempt_id":start.map(|a|a.attempt.to_string()),"series":start.is_some_and(|a|a.baseline.is_some()),
                "expected_gold":group.expected.to_string(),"gold":totals.map(|t|t.gold.to_string()),
                "metal":evidence.filter(|(_,status)|*status!=Credit::MissingReceipt).map(|(t,_)|t.metal.to_string()),"wins":totals.map(|t|t.wins.to_string()),
                "losses":totals.map(|t|t.losses.to_string())
            }));
        }
        let reason = match (known, complete) {
            (false, _) => "Итоги отправок больше недоступны.",
            (_, false) if missing_receipt => {
                "Часть данных недоступна. После новой отправки нельзя подтвердить металл от разбора."
            }
            (_, false) => "Часть итогов недоступна. Учтены только подтверждённые выдачи.",
            _ => "",
        };
        json!({"groups":groups,"gold":known.then(||gold.to_string()),"metal":(known && !missing_receipt).then(||metal.to_string()),
            "expected_gold":expected.to_string(),"complete":complete,"reason":reason})
    }
}

#[cfg(test)]
mod tests;
