//! Только финал (2,1). Щит появляется между шагами удара, поэтому
//! складывать весь урон отряда перед применением защиты нельзя.
use super::*;

const LEADER: u32 = 1;
const ARMOR: u32 = 36;

pub(super) fn enemies() -> Vec<Enemy> {
    [
        (LEADER, 92, 3),
        (2, 22, 3),
        (3, 28, 2),
        (4, 12, 1),
        (5, 16, 1),
    ]
    .into_iter()
    .map(|(id, hp, damage)| Enemy { id, hp, damage })
    .collect()
}

pub(super) fn clock(id: u32) -> Clock {
    let (start, threat) = match id {
        LEADER => (56, Threat::Heavy),
        2 => (72, Threat::Flank),
        3 => (70, Threat::Pressure),
        4 => (32, Threat::Pressure),
        5 => (40, Threat::Pressure),
        _ => unreachable!("состав закреплён сценарием"),
    };
    Clock::new(id, 60)
        .delayed(start)
        .with_pattern(timeline::Pattern::First(threat))
}

/// Вызывать только после всех контактов шага. max_shield сохраняется
/// после пробития и исключает повторное начисление при новом контакте.
pub(super) fn raise(foes: &mut [Foe]) -> bool {
    if foes.iter().any(|f| f.base.id != LEADER && f.health.hp > 0) {
        return false;
    }
    let Some(leader) = foes
        .iter_mut()
        .find(|f| f.base.id == LEADER && f.health.hp > 0 && f.max_shield == 0)
    else {
        return false;
    };
    leader.health.shield = ARMOR;
    leader.max_shield = ARMOR;
    true
}

impl Snapshot {
    pub(super) fn finish_contacts(&mut self, events: &mut Option<Vec<Value>>) {
        if self.retinue
            && raise(&mut self.targets)
            && let Some(out) = events
        {
            out.push(
                json!({"kind":"shield_raised","actor_id":LEADER,"target_id":LEADER,"shield":ARMOR}),
            );
        }
    }
}

/// Первые контакты героев приходятся на разные шаги 16, 20 и 24.
/// До шага 25 противники не действуют, других источников урона нет.
pub(super) fn opening(
    setup: Setup,
    members: &[(Stats, Build)],
    aims: &[Option<u32>; 3],
) -> Opening {
    let mut foes = setup
        .enemies
        .into_iter()
        .map(|base| Foe {
            health: Target {
                hp: base.hp,
                shield: 0,
            },
            max_shield: 0,
            base,
        })
        .collect::<Vec<_>>();
    for (i, (stats, build)) in members.iter().enumerate() {
        if !build.opens_with_power(true) {
            continue;
        }
        for f in foes
            .iter_mut()
            .filter(|f| aims[i].is_none_or(|id| id == f.base.id))
        {
            f.health.hit(scenarios::power_damage(stats));
        }
        raise(&mut foes);
    }
    let targets = foes.iter().filter(|f| f.health.hp > 0).count();
    let mut row = Opening {
        room: ENCOUNTERS,
        targets,
        sweep_excluded: Opening::sweep_reason(targets),
        shield: foes.iter().map(|f| f.health.shield).sum(),
        remaining: [None; 5],
        risk: Some(OpeningRisk::default()),
        first_threat: None,
        first_target: None,
        first_exchange: None,
    };
    for (slot, f) in foes.iter().enumerate() {
        row.remaining[slot] = Some(Remaining {
            id: f.base.id,
            hp: f.health.hp,
            shield: f.health.shield,
        });
        if f.health.hp > 0 {
            row.include_threat(clock(f.base.id), f, false, &[]);
        }
    }
    row
}
