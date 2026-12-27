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
) -> (Contact, u32) {
    // Бонус расходуется первым и не может перейти в здоровье.
    let bonus = if skill == Move::Sunder {
        let cap = if build.is_some_and(|b| b.branch == Some(Branch::Breaker)) {
            10
        } else {
            6
        };
        target.shield.min(cap)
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

impl Member {
    pub(super) fn school_block(
        &mut self,
        incoming: u32,
        simultaneous: bool,
        event: &mut Value,
    ) -> (u32, Option<Cover>) {
        if self.hero.hp == 0 {
            return (0, None);
        }
        let cover = self.cover.absorb(incoming, event);
        let source = (cover > 0 && !self.cover.credited).then_some(self.cover);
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
        let mut recipients = [None; 2];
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
        if let Some(event) = event {
            event["cover_ids"] = Value::Array(
                recipients
                    .iter()
                    .flatten()
                    .map(|&i| self.heroes[i].actor.into())
                    .collect(),
            );
        }
        for i in recipients.into_iter().flatten() {
            self.heroes[i].cover = Cover {
                actor: action.actor,
                action: action.id,
                remaining: 2,
                credited,
            };
        }
    }

    pub(super) fn credit_cover(&mut self, source: Cover) {
        // Один action_id может прикрыть двух получателей. Первая фактическая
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
