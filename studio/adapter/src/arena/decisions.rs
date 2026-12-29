//! Факты одного зала. Существующие потери, поглощение, прерывания и лечение
//! остаются в BattleReport и ThreatReport. История событий для отчёта не нужна.
use super::*;
use guild_systems::room::ThreatReport;
use serde::{Deserialize, Serialize};

#[derive(Clone, Copy, Debug, Eq, PartialEq, Serialize, Deserialize)]
#[serde(transparent)]
pub struct Recipient(
    #[serde(
        serialize_with = "hero_string",
        deserialize_with = "support::read_hero"
    )]
    pub guild_systems::ids::HeroId,
);

/// Первый срыв тяжёлого замаха этим героем. contact_tick — план врага,
/// не состоявшийся контакт и не оценка предотвращённого урона.
#[derive(Clone, Copy, Debug, Eq, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct HeavyStagger {
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub victim_id: Option<Recipient>,
    pub tick: u64,
    pub contact_tick: u64,
    pub action_id: u64,
    pub by_action_id: u64,
    pub(super) by_attack: Move,
}

impl HeavyStagger {
    pub fn by_attack(&self) -> &'static str {
        self.by_attack.label()
    }

    fn valid(self) -> bool {
        self.tick >= WINDUP_TICKS
            && self.contact_tick > self.tick
            && self.contact_tick - self.tick < Intent::HEAVY_TICKS
            && self.action_id != 0
            && self.by_action_id != 0
            && self.action_id != self.by_action_id
            && !matches!(self.by_attack, Move::Mend | Move::Counter)
    }
}

/// Контакт, снявший последнюю единицу щита. Автор задан личной строкой.
#[derive(Clone, Copy, Debug, Eq, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct ShieldBreak {
    pub tick: u64,
    pub action_id: u64,
    pub victim_id: u32,
    pub hp: u32,
}

/// Один контакт с союзником. absorbed уже входит в blocked у получателя.
#[derive(Clone, Copy, Debug, Eq, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct BestGuard {
    pub tick: u64,
    pub action_id: u64,
    pub by_action_id: u64,
    pub by_attack: Secondary,
    pub victim_id: Recipient,
    pub absorbed: u32,
    pub blocked: u32,
    pub hp_loss: u32,
}

impl BestGuard {
    fn valid(self, explicit: bool) -> bool {
        // В явном наборе защита может быть первым замахом вместо усиления.
        self.tick > WINDUP_TICKS
            && (explicit || self.tick >= WINDUP_TICKS * 2 + RECOVERY_TICKS)
            && self.action_id > 0
            && self.by_action_id > 0
            && self.action_id != self.by_action_id
            && matches!(self.by_attack, Secondary::BraceHit | Secondary::Cover)
            && (1..=2).contains(&self.absorbed)
            && self.absorbed <= self.blocked
            && self.blocked.checked_add(self.hp_loss).is_some()
    }
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct DecisionFacts {
    /// Ячейки на момент отправки. Отсутствие в старой строке не доказывает
    /// пустую ячейку. Количество применений остаётся в BattleReport.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub secondary: Option<Secondary>,
    #[serde(
        default,
        deserialize_with = "skills::read_belt",
        skip_serializing_if = "Option::is_none"
    )]
    pub belt: Option<[u8; 5]>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub reserve: Option<Secondary>,
    pub hp_dealt: u32,
    pub shield_removed: u32,
    /// None означает прежний отчёт, где количество контактов не измеряли.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub shield_contacts: Option<u32>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub shield_break: Option<ShieldBreak>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub best_heal: Option<BestHeal>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub best_guard: Option<BestGuard>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub heavy_stagger: Option<HeavyStagger>,
    pub simultaneous_loss: u32,
    pub rear_loss: u32,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub rear_reply: Option<RearReply>,
    pub shielded_followups: u32,
    pub shield_left: u32,
    pub guard_equipped: bool,
    pub sunder_equipped: bool,
}

impl DecisionFacts {
    /// Приёмы отчёта в порядке мест, затем однократный резерв.
    pub fn secondaries(&self) -> impl Iterator<Item = Secondary> {
        self.belt
            .unwrap_or([self.secondary.map_or(0, Secondary::code), 0, 0, 0, 0])
            .into_iter()
            .filter_map(|id| match skills::Active::from_code(id)? {
                skills::Active::Skill(skill) => Some(skill),
                skills::Active::Power => None,
            })
            .chain(self.reserve)
    }

    pub fn has_secondary(&self, skill: Secondary) -> bool {
        self.belt.map_or(self.secondary == Some(skill), |slots| {
            slots.contains(&skill.code())
        })
    }

    fn valid_belt(&self) -> bool {
        if self
            .reserve
            .is_some_and(|r| !options::valid_reserve(self.secondary, self.belt, r))
        {
            return false;
        }
        let Some(slots) = self.belt else {
            return true;
        };
        let Ok(b) = Build::from_slots(FOUNDER, slots) else {
            return false;
        };
        self.secondary == b.secondary
            && self.guard_equipped == b.has_passive(Passive::FormationGuard)
            && self.sunder_equipped == b.has_secondary(Secondary::Sunder)
            && (self.best_heal.is_none() || b.has_secondary(Secondary::Mend))
            && self.heavy_stagger.is_none_or(|hit| match hit.by_attack {
                Move::Basic => true,
                Move::Power => b.has_power(),
                Move::Sweep => {
                    b.has_secondary(Secondary::Sweep) || self.reserve == Some(Secondary::Sweep)
                }
                Move::BraceHit => {
                    b.has_secondary(Secondary::BraceHit)
                        || self.reserve == Some(Secondary::BraceHit)
                }
                Move::Cover => b.has_secondary(Secondary::Cover),
                Move::Sunder => b.has_secondary(Secondary::Sunder),
                Move::Counter | Move::Mend => false,
            })
    }

    /// Только обычный зал, одна личная строка. Для нулевого счётчика
    /// нужны полные фактические остатки его залпа, не прогноз следующего.
    pub fn mastery_reason(
        &self,
        skill: Secondary,
        useful: u32,
        gained: u32,
        remaining: Option<&[Remaining]>,
    ) -> Option<&'static str> {
        let reserve = self.reserve == Some(skill);
        if gained != useful.min(MASTERY_LIMIT)
            || !self.valid_belt()
            || (!self.has_secondary(skill) && !reserve)
            || (reserve && useful > 1)
        {
            return None;
        }
        if useful > 0 {
            return if reserve {
                Some("reserve_spent")
            } else {
                (gained == MASTERY_LIMIT).then_some("room_limit")
            };
        }
        let rows = remaining?;
        if !(1..=5).contains(&rows.len())
            || rows.iter().enumerate().any(|(i, r)| {
                !(1..=5).contains(&r.id)
                    || rows[..i].iter().any(|other| other.id == r.id)
                    || (r.hp == 0 && r.shield > 0)
            })
        {
            return None;
        }
        Opening::exclusion_for(rows.iter().filter(|r| r.hp > 0).count(), skill)
    }

    /// Локальные границы для дополнительной строки при чтении личного отчёта.
    pub fn consistent_with(&self, report: &ThreatReport) -> bool {
        let rows = [report.pressure, report.flank, report.heavy];
        let loss: u64 = rows.iter().map(|r| u64::from(r.hp_loss)).sum();
        let contacts: u64 = rows.iter().map(|r| u64::from(r.contacts)).sum();
        self.rear_loss <= report.flank.hp_loss
            && self.valid_belt()
            && self.rear_reply.is_none_or(|reply| reply.valid(self))
            && self.best_heal.is_none_or(|heal| heal.valid())
            && self.best_guard.is_none_or(|guard| {
                guard.valid(self.belt.is_some())
                    && (self.has_secondary(guard.by_attack)
                        || self.reserve == Some(guard.by_attack))
            })
            && self.heavy_stagger.is_none_or(HeavyStagger::valid)
            && u64::from(self.simultaneous_loss) <= loss
            && (self.simultaneous_loss == 0 || contacts >= 2)
            && self.shielded_followups <= self.shield_removed
            && self.shield_contacts.is_none_or(|n| {
                (n == 0) == (self.shield_removed == 0)
                    && self.shielded_followups <= n
                    && n <= self.shield_removed
            })
            && self.shield_break.is_none_or(|hit| {
                self.shield_left == 0
                    && self
                        .shield_contacts
                        .is_some_and(|n| n > self.shielded_followups)
                    && hit.tick >= WINDUP_TICKS
                    && hit.action_id > 0
                    && (1..=5).contains(&hit.victim_id)
            })
    }
}

impl Arena {
    /// Только завершённая тактическая встреча, в порядке member_reports.
    pub fn decision_facts(&self) -> Vec<DecisionFacts> {
        if self.result().is_none() || !self.plan.tactical() {
            return vec![];
        }
        let shield_left = self.visible.alive().map(|f| f.health.shield).sum();
        let last = self.visible.last_break.filter(|_| shield_left == 0);
        self.visible
            .heroes
            .iter()
            .map(|h| DecisionFacts {
                secondary: h.build.and_then(|b| b.secondary),
                belt: h.build.and_then(|b| b.belt),
                reserve: self.plan.reserve_for(h.id()),
                shield_left,
                shield_break: last.and_then(|(actor, hit)| (actor == h.actor).then_some(hit)),
                guard_equipped: h
                    .build
                    .is_some_and(|b| b.has_passive(Passive::FormationGuard)),
                sunder_equipped: h.build.is_some_and(|b| b.has_secondary(Secondary::Sunder)),
                ..h.facts
            })
            .collect()
    }
}

/// Равенство сохраняется. Последний удар сам по себе не определяет главную угрозу.
pub fn leading_threats(report: &ThreatReport) -> Vec<&'static str> {
    let losses = [
        ("pressure", report.pressure.hp_loss),
        ("flank", report.flank.hp_loss),
        ("heavy", report.heavy.hp_loss),
    ];
    let max = losses.iter().map(|(_, n)| *n).max().unwrap_or_default();
    losses
        .into_iter()
        .filter_map(|(name, n)| (n != 0 && n == max).then_some(name))
        .collect()
}

/// Для подсказок нужен личный отчёт, а не сумма отряда. Старые записи без
/// фактов позволяют назвать источник потерь, но не восстановить совпадение.
pub fn decision_hints(
    won: bool,
    report: &ThreatReport,
    facts: Option<&DecisionFacts>,
) -> Vec<&'static str> {
    let Some(f) = facts else {
        return vec![];
    };
    if won || report.fatal.is_none() || !f.consistent_with(report) {
        return vec![];
    }
    let leaders = leading_threats(report);
    if leaders.is_empty() {
        return vec![];
    }
    let mut hints = vec![];
    if f.rear_loss > 0 && leaders.contains(&"flank") {
        hints.push("rear_support");
    }
    if f.simultaneous_loss > 0 && !f.guard_equipped {
        hints.push("guard_victim");
    }
    if f.shielded_followups > 0 && f.shield_left > 0 && !f.sunder_equipped {
        hints.push("compare_sunder");
    }
    hints
}
