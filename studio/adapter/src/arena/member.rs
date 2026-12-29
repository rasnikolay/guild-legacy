//! Один герой в текущем зале. Положение и идентификатор участника не меняются
//! при гибели соседа. Расходы и награды остаются в кампании.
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
    pub secondary_until: u64,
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
        let hero_max = stats
            .start_hp(base)
            .saturating_add(build.map_or(0, Build::health_bonus));
        if hero_max == 0 || stats.attack() == 0 {
            return Err("Недопустимые параметры героя.".into());
        }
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
            secondary_until: 0,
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

    pub fn prepare(&mut self, targets: &[Foe], tick: u64) -> (Move, Vec<u32>) {
        self.effects.note_decision(tick, self.secondary_until);
        let primary = self.selected;
        let others = targets
            .iter()
            .filter(|e| e.health.hp > 0 && e.base.id != primary)
            .map(|e| e.base.id);
        if tick >= self.cooldown_until {
            self.cooldown_until = tick + COOLDOWN_TICKS;
            if self.focused_power {
                return (Move::Power, vec![primary]);
            }
            return (
                Move::Power,
                std::iter::once(primary).chain(others).collect(),
            );
        }
        if tick >= self.secondary_until
            && let Some(attack) =
                self.secondary_attack(self.build.and_then(|b| b.secondary), targets)
        {
            self.secondary_until = tick + self.effects.cooldown();
            return attack;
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
        match choice {
            Some(Secondary::Sweep) => other.map(|id| (Move::Sweep, vec![primary, id])),
            Some(Secondary::BraceHit) => Some((Move::BraceHit, vec![primary])),
            Some(Secondary::Cover) if other.is_some() => Some((Move::Cover, vec![primary])),
            Some(Secondary::Sunder) if other.is_none() => Some((Move::Sunder, vec![primary])),
            Some(Secondary::Cover | Secondary::Sunder | Secondary::Mend) | None => None,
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
