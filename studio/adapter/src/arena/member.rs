//! Один герой в текущем зале. Положение и идентификатор участника не меняются
//! при гибели соседа. Расходы и награды остаются в кампании.
use super::skills::Active;
use super::*;
use guild_systems::ids::HeroId;

#[derive(Clone)]
pub(super) struct Member {
    pub actor: u32,
    pub slot: u8,
    pub build: Option<Build>,
    pub hero: Target,
    pub hero_max: u32,
    pub selected: u32,
    pub focused_power: bool,
    pub cooldown_until: u64,
    pub power_total: u64,
    pub secondary_total: u64,
    pace: u8,
    echo_ready: bool,
    echo_pending: Option<Active>,
    // Ускорения меняют только последний запущенный вторичный приём.
    pub secondary_until: u64,
    last_secondary: Option<Secondary>,
    other_until: [u64; 5],
    pub brace: Brace,
    pub cover: schools::Cover,
    pub effects: specializations::Effects,
    pub brace_blocked: u32,
    pub shield_bonus: u32,
    pub healing: Healing,
    pub damage_taken: u32,
    pub useful: Uses,
    pub school_uses: [u32; 2],
    pub blocked: u32,
    pub interrupted: u32,
    pub evidence: tactics::Evidence,
    pub options: options::Options,
    pub pair: pairs::Effect,
    pub facts: DecisionFacts,
    pub pending_reply: Option<RearReply>,
    pub first_brace: Option<std::sync::Arc<schools::BraceBlock>>,
    pub sweep: Option<std::sync::Arc<[VolleyHit; 2]>>,
}

impl Member {
    pub fn new(
        actor: u32,
        slot: u8,
        stats: &Stats,
        build: Option<Build>,
        base: u32,
    ) -> Result<Self, String> {
        if let Some(b) = build {
            b.validate()?;
        }
        let hero_max = stats
            .start_hp(base)
            .saturating_add(build.map_or(0, Build::health_bonus));
        if hero_max == 0 || stats.attack() == 0 {
            return Err("Недопустимые параметры героя.".into());
        }
        let (pace, echo_ready) = stats.guild_timing().unwrap_or_default();
        Ok(Self {
            actor,
            slot,
            build,
            hero: Target {
                hp: hero_max,
                shield: 0,
            },
            hero_max,
            selected: HERO,
            focused_power: false,
            cooldown_until: 0,
            power_total: Self::interval(COOLDOWN_TICKS, pace),
            secondary_total: Self::interval(SECONDARY_TICKS, pace),
            pace,
            echo_ready,
            echo_pending: None,
            secondary_until: 0,
            last_secondary: build.and_then(|b| b.secondary),
            other_until: [0; 5],
            brace: Brace::default(),
            cover: schools::Cover::default(),
            effects: Default::default(),
            brace_blocked: 0,
            shield_bonus: 0,
            healing: Healing::default(),
            damage_taken: 0,
            useful: Uses::default(),
            school_uses: [0; 2],
            blocked: 0,
            interrupted: 0,
            evidence: tactics::Evidence::default(),
            options: Default::default(),
            pair: Default::default(),
            facts: DecisionFacts {
                shield_contacts: Some(0),
                ..Default::default()
            },
            pending_reply: None,
            first_brace: None,
            sweep: None,
        })
    }

    pub fn id(&self) -> HeroId {
        self.build.map_or(FOUNDER, |b| b.hero_id)
    }

    pub fn priority(&self, targets: &[Foe]) -> Option<u32> {
        Self::priority_at(self.slot, targets)
    }

    pub(super) fn priority_at(slot: u8, targets: &[Foe]) -> Option<u32> {
        let living = targets.iter().filter(|e| e.health.hp > 0);
        // Передний ряд сдерживает самую опасную цель, задний добивает раненых.
        if slot < 2 {
            living.min_by_key(|e| (std::cmp::Reverse(e.base.damage), e.health.hp, e.base.id))
        } else {
            living.min_by_key(|e| (e.health.hp, std::cmp::Reverse(e.base.damage), e.base.id))
        }
        .map(|e| e.base.id)
    }

    fn ready_at(&self, skill: Secondary) -> u64 {
        if self.last_secondary == Some(skill) {
            self.secondary_until
        } else {
            self.other_until[skill as usize]
        }
    }

    // В прежнем поле интерфейса остаётся откат именно первого приёма.
    pub(super) fn secondary_ticks(&self, tick: u64) -> u64 {
        self.build
            .and_then(|b| b.secondary)
            .map_or(0, |skill| self.ready_at(skill).saturating_sub(tick))
    }

    fn interval(base: u64, pace: u8) -> u64 {
        // Округление до ближайшего шага общей шкалы боя.
        (base * u64::from(100 - pace) + 50) / 100
    }

    fn interval_after(&mut self, skill: Active, base: u64) -> u64 {
        // Первый активный приём готов к повтору на следующем решении.
        // Остальные отсчёты независимы, даже если цель повтора пока недоступна.
        if std::mem::take(&mut self.echo_ready) {
            self.echo_pending = Some(skill);
            return 0;
        }
        let interval = Self::interval(base, self.pace);
        if self.echo_pending == Some(skill) {
            self.echo_pending = None;
            2 * interval
        } else {
            interval
        }
    }

    pub(super) fn start_secondary(&mut self, skill: Secondary, tick: u64) {
        if let Some(previous) = self.last_secondary.replace(skill)
            && previous != skill
        {
            self.other_until[previous as usize] = self.secondary_until;
        }
        let cooldown = self.effects.cooldown();
        self.secondary_total = self.interval_after(Active::Skill(skill), cooldown);
        self.secondary_until = tick + self.secondary_total;
    }

    pub(super) fn describe_slots(&self, view: &mut Value, tick: u64) {
        if let Some(slots) = self.build.and_then(|b| b.belt) {
            view["slot_ticks"] = json!(slots.map(|code| {
                match Active::from_code(code) {
                    Some(Active::Power) => self.cooldown_until,
                    Some(Active::Skill(skill)) => self.ready_at(skill),
                    None => 0,
                }
                .saturating_sub(tick)
            }));
        }
    }

    pub(super) fn next_active(&self, targets: &[Foe], tick: u64, wounded: bool) -> Option<Active> {
        let Some(build) = self.build else {
            return (tick >= self.cooldown_until).then_some(Active::Power);
        };
        let group = targets.iter().filter(|e| e.health.hp > 0).nth(1).is_some();
        build.actions().find(|action| match action {
            Active::Power => tick >= self.cooldown_until,
            Active::Skill(skill) => {
                tick >= self.ready_at(*skill) && skill.available(group, wounded)
            }
        })
    }

    pub fn prepare(&mut self, targets: &[Foe], tick: u64) -> (Move, Vec<u32>) {
        self.effects.note_decision(tick, self.secondary_until);
        let primary = self.selected;
        match self.next_active(targets, tick, false) {
            Some(Active::Power) => {
                self.power_total = self.interval_after(Active::Power, COOLDOWN_TICKS);
                self.cooldown_until = tick + self.power_total;
                let others = targets
                    .iter()
                    .filter(|e| !self.focused_power && e.health.hp > 0 && e.base.id != primary)
                    .map(|e| e.base.id);
                return (
                    Move::Power,
                    std::iter::once(primary).chain(others).collect(),
                );
            }
            Some(Active::Skill(skill)) => {
                if let Some(attack) = self.secondary_attack(Some(skill), targets) {
                    self.start_secondary(skill, tick);
                    return attack;
                }
            }
            None => {}
        }
        (Move::Basic, vec![primary])
    }

    pub(super) fn secondary_attack(
        &self,
        choice: Option<Secondary>,
        targets: &[Foe],
    ) -> Option<(Move, Vec<u32>)> {
        let primary = self.selected;
        let other = targets
            .iter()
            .find(|e| e.health.hp > 0 && e.base.id != primary)
            .map(|e| e.base.id);
        match choice.filter(|skill| skill.available(other.is_some(), false))? {
            Secondary::Sweep => other.map(|id| (Move::Sweep, vec![primary, id])),
            Secondary::BraceHit => Some((Move::BraceHit, vec![primary])),
            Secondary::Cover => Some((Move::Cover, vec![primary])),
            Secondary::Sunder => Some((Move::Sunder, vec![primary])),
            Secondary::Mend => None,
        }
    }

    pub fn receive(
        &mut self,
        damage: u32,
        guard: &mut bool,
        simultaneous: bool,
        flank: bool,
        ally: Option<&mut Member>,
        event: &mut Value,
    ) -> (guild_systems::stats::Contact, schools::Protection) {
        let brace = self.brace.absorb(
            if self.hero.hp == 0 { 0 } else { damage },
            &mut self.useful,
            event,
        );
        self.brace_blocked += brace;
        let automatic = u32::from(*guard && damage - brace > 1);
        *guard &= automatic == 0;
        let (extra, cover) = self.school_block(damage - brace - automatic, simultaneous, event);
        let mut protection = schools::Protection {
            cover,
            brace: (brace > 0).then_some((self.actor, self.brace.action_id, brace)),
        };
        let mut blocked = brace + automatic + extra;
        if flank && self.hero.hp > 0 {
            blocked += self.pair.absorb(damage - blocked, event);
            if brace == 0
                && let Some(owner) = ally
            {
                let saved = owner.share_brace(damage - blocked, event);
                if saved > 0 {
                    protection.brace = Some((owner.actor, owner.brace.action_id, saved));
                }
                blocked += saved;
                self.brace_blocked += saved;
            }
        }
        self.blocked += blocked;
        if !event.is_null() {
            event["blocked"] = blocked.into();
        }
        let hit = self.hero.hit(damage - blocked);
        self.damage_taken += hit.hp_loss;
        (hit, protection)
    }

    pub fn credit(&mut self, action: &Action, useful: bool) {
        if action.skill == Move::BraceHit {
            self.brace.start(
                action.id,
                self.build
                    .is_some_and(|b| b.branch == Some(Branch::Defense)),
                useful,
            );
            self.brace.tick = action.contact;
        }
        if useful {
            match action.skill {
                Move::Basic => self.useful.basic += 1,
                Move::Power => self.useful.power_strike += 1,
                Move::Sweep => self.useful.sweep += 1,
                Move::BraceHit => self.useful.brace_hit += 1,
                Move::Cover => self.school_uses[0] += 1,
                Move::Sunder => self.school_uses[1] += 1,
                Move::Mend => unreachable!("лечение учитывается отдельно"),
                Move::Counter => unreachable!("герой не выполняет встречный удар"),
            }
        }
    }

    pub fn report(&self, won: bool, steps: u64) -> BattleReport {
        BattleReport {
            hero_id: self.id(),
            brace_blocked: self.brace_blocked,
            shield_bonus: self.shield_bonus,
            won,
            steps,
            hero_hp: self.hero.hp,
            damage_taken: self.damage_taken,
            healing: self.healing,
            blocked: self.blocked,
            interrupted: self.interrupted,
            useful: self.useful,
            school_uses: self.school_uses,
            school_mastery: self.school_uses.map(|count| count.min(MASTERY_LIMIT)),
            mastery: self.useful.mastery(),
        }
    }
}
