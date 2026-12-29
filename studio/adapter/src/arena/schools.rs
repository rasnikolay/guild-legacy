//! Эффекты выбранных ячеек. Кампания отдельно проверяет допуск к ним.
use super::*;
use guild_systems::stats::Contact;

pub(super) fn empty(counts: &[u32; 2]) -> bool {
    *counts == [0; 2]
}

pub(super) fn strike(
    target: &mut Target,
    damage: u32,
    skill: Move,
    build: Option<Build>,
    finish: bool,
) -> (Contact, u32) {
    // Бонус расходуется первым и не может перейти в здоровье.
    let bonus = if skill == Move::Sunder {
        let cap = if build.is_some_and(|b| b.branch == Some(Branch::Breaker)) {
            10
        } else {
            6
        };
        target.shield.min(cap - if finish { 2 } else { 0 })
    } else {
        0
    };
    target.shield -= bonus;
    let mut hit = target.hit(damage);
    hit.shield_loss += bonus;
    (hit, bonus)
}

#[derive(Clone, Copy, Default)]
pub(super) struct Cover {
    actor: u32,
    action: u64,
    remaining: u8,
    credited: bool,
}

impl Cover {
    pub(super) fn last_charge(&self) -> Option<u32> {
        (self.remaining == 1).then_some(self.actor)
    }

    fn absorb(&mut self, incoming: u32, event: &mut Value) -> u32 {
        if self.remaining == 0 || incoming == 0 {
            return 0;
        }
        self.remaining -= 1;
        let blocked = incoming.min(2);
        if !event.is_null() {
            event["cover_actor_id"] = self.actor.into();
            event["cover_action_id"] = self.action.into();
            event["cover_blocked"] = blocked.into();
        }
        blocked
    }
}

/// Первый фактический блок приёма за зал. В профиль не записывается.
#[derive(serde::Serialize)]
pub(crate) struct BraceBlock {
    pub actor_id: u32,
    pub action_id: u64,
    pub tick: u64,
    pub victim_id: Recipient,
    pub counter_id: u64,
    pub blocked_at: u64,
    pub absorbed: u32,
}

impl Arena {
    pub(crate) fn brace_block(&self, id: guild_systems::ids::HeroId) -> Option<&BraceBlock> {
        self.visible
            .heroes
            .iter()
            .find(|h| h.id() == id)?
            .first_brace
            .as_deref()
    }
}

/// Источники поглощения одного контакта, в том числе в фоновом расчёте.
#[derive(Default)]
pub(super) struct Protection {
    pub cover: Option<(Cover, u32)>,
    pub brace: Option<(u32, u64, u32)>,
}

impl Protection {
    pub fn credit(&self) -> Option<Cover> {
        self.cover.map(|(source, _)| source).filter(|c| !c.credited)
    }

    pub fn record(
        self,
        state: &mut Snapshot,
        victim: usize,
        action: &Action,
        blocked: u32,
        hp_loss: u32,
    ) {
        if self.cover.is_none() && self.brace.is_none() {
            return;
        }
        let cover = self
            .cover
            .map(|(c, n)| (c.actor, c.action, Secondary::Cover, n));
        let brace = self
            .brace
            .map(|(actor, id, n)| (actor, id, Secondary::BraceHit, n));
        let victim_id = Recipient(state.heroes[victim].id());
        for (actor, by_action_id, by_attack, absorbed) in [cover, brace].into_iter().flatten() {
            let Some(i) = state.hero_index(actor) else {
                continue;
            };
            let owner = &mut state.heroes[i];
            if by_attack == Secondary::BraceHit
                && owner.first_brace.is_none()
                && owner.brace.action_id == by_action_id
                && owner.brace.tick > 0
                && owner.brace.tick <= action.contact
            {
                owner.first_brace = Some(
                    BraceBlock {
                        actor_id: actor,
                        action_id: by_action_id,
                        tick: owner.brace.tick,
                        victim_id,
                        counter_id: action.id,
                        blocked_at: action.contact,
                        absorbed,
                    }
                    .into(),
                );
            }
            let best = &mut owner.facts.best_guard;
            if i != victim && best.is_none_or(|old| absorbed > old.absorbed) {
                *best = Some(BestGuard {
                    tick: action.contact,
                    action_id: action.id,
                    by_action_id,
                    by_attack,
                    victim_id,
                    absorbed,
                    blocked,
                    hp_loss,
                });
            }
        }
    }
}

impl Member {
    pub(super) fn school_block(
        &mut self,
        incoming: u32,
        simultaneous: bool,
        event: &mut Value,
    ) -> (u32, Option<(Cover, u32)>) {
        if self.hero.hp == 0 {
            return (0, None);
        }
        let cover = self.cover.absorb(incoming, event);
        let source = (cover > 0).then_some((self.cover, cover));
        let formation = simultaneous
            && incoming > cover
            && self
                .build
                .is_some_and(|b| b.passive == Some(Passive::FormationGuard));
        if formation && !event.is_null() {
            event["formation_blocked"] = 1.into();
        }
        (cover + u32::from(formation), source)
    }

    pub(super) fn describe_school(&self, view: &mut Value) {
        if self
            .build
            .is_some_and(|b| b.secondary == Some(Secondary::Mend))
        {
            view["useful_actions"]["mend"] = self.healing.uses.into();
            view["mastery"]["mend"] = self.healing.mastery.into();
        }
        if !self.healing.empty() {
            view["healing"] = json!(self.healing);
        }
        if self.cover.action != 0 {
            view["cover_remaining"] = self.cover.remaining.into();
            view["cover_actor_id"] = self.cover.actor.into();
            view["cover_action_id"] = self.cover.action.into();
        }
        if self
            .build
            .is_some_and(|b| matches!(b.secondary, Some(Secondary::Cover | Secondary::Sunder)))
        {
            for (name, count) in ["cover", "sunder"].into_iter().zip(self.school_uses) {
                view["useful_actions"][name] = count.into();
                view["mastery"][name] = count.min(MASTERY_LIMIT).into();
            }
        }
    }
}

impl Snapshot {
    pub(super) fn apply_cover(
        &mut self,
        index: usize,
        action: &Action,
        credited: bool,
        event: Option<&mut Value>,
    ) {
        let warden = self.heroes[index]
            .build
            .is_some_and(|b| b.branch == Some(Branch::Warden));
        let mut recipients = [None; 3];
        let mut charges = [2; 3];
        // Участники уже упорядочены по местам строя. Самого защитника
        // выбираем, когда живых союзников для оставшегося места нет.
        let others = self
            .heroes
            .iter()
            .enumerate()
            .filter(|(i, h)| *i != index && h.hero.hp > 0)
            .map(|(i, _)| i);
        let owner = (self.heroes[index].hero.hp > 0).then_some(index);
        for (slot, i) in others
            .chain(owner)
            .take(if warden { 2 } else { 1 })
            .enumerate()
        {
            recipients[slot] = Some(i);
        }
        let rescue = self.heroes[index].effects.choice == Some(Specialization::Rescue);
        if rescue && owner.is_some() && self.heroes[index].cover.remaining < 2 {
            // Один личный заряд сохраняется, второй получает раненый союзник.
            // Не заменяем два уже действующих заряда одним.
            let wounded = self
                .heroes
                .iter()
                .enumerate()
                .filter(|(i, h)| {
                    *i != index && h.hero.hp > 0 && h.hero.hp < h.hero_max && h.cover.remaining == 0
                })
                .min_by_key(|(_, h)| (std::cmp::Reverse(h.hero_max - h.hero.hp), h.slot));
            if let Some((i, _)) = wounded {
                let other = recipients
                    .iter()
                    .copied()
                    .flatten()
                    .find(|&j| j != i && j != index);
                // Если Страж уже прикрывает обоих в паре, оставляем полную защиту.
                if !warden || other.is_some() {
                    recipients = [owner, Some(i), other.filter(|_| warden)];
                    charges = [1, 1, 2];
                }
            }
        }
        if let Some(event) = event {
            if rescue {
                event["cover_charges"] = json!(&charges[..recipients.iter().flatten().count()]);
            }
            event["cover_ids"] = Value::Array(
                recipients
                    .iter()
                    .flatten()
                    .map(|&i| self.heroes[i].actor.into())
                    .collect(),
            );
        }
        for (i, remaining) in recipients.into_iter().flatten().zip(charges) {
            self.heroes[i].cover = Cover {
                actor: action.actor,
                action: action.id,
                remaining,
                credited,
            };
        }
    }

    pub(super) fn credit_cover(&mut self, source: Cover) {
        // Один action_id может прикрыть нескольких героев. Первая фактическая
        // защита закрывает зачёт сразу на всех оставшихся копиях эффекта.
        for h in &mut self.heroes {
            if h.actor == source.actor {
                h.school_uses[0] += 1;
            }
            if h.cover.action == source.action {
                h.cover.credited = true;
            }
        }
    }
}
