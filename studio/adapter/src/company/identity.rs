//! Боевой класс описывает текущий выбор приёма для следующего похода.
//! Имя и положение в гильдии на него не влияют.
use guild_systems::{
    campaign::{FOUNDER, State},
    ids::HeroId,
    inventory::Slot,
    roster::{Hero, company::guest},
    skills::{Branch, Secondary, Selection},
};
use serde_json::{Value, json};

pub(crate) fn name(hero: &Hero) -> &str {
    name_for(hero.id, &hero.name)
}

pub(super) fn name_for(id: HeroId, saved: &str) -> &str {
    guest(id.get()).map_or(saved, |guest| guest.name)
}

pub(crate) fn brace_capacity(selection: Selection) -> Option<u8> {
    (selection.secondary == Some(Secondary::BraceHit)).then_some(
        if selection.branch == Some(Branch::Defense) {
            2
        } else {
            1
        },
    )
}

pub fn role(s: &State, hero: HeroId) -> Value {
    let Some(sets) = s.loadouts.iter().find(|sets| sets.owner() == hero) else {
        return Value::Null;
    };
    if s.inventory
        .equipped(hero)
        .and_then(|gear| gear.get(Slot::Blade))
        .is_none()
    {
        return Value::Null;
    }
    let active = sets
        .effective(s)
        .ok()
        .flatten()
        .map(|mode| super::specialties::labels(Some(mode)).1)
        .unwrap_or_default();
    let mut role = combat_role(sets.selection().secondary);
    if let Some(hits) = brace_capacity(sets.selection()) {
        role["brace_hits"] = hits.into();
        if hits == 2 {
            role["effect"] = if sets.reaction() == Some(Branch::Defense) {
                "После приёма поглощает до 2 урона от каждого из двух следующих ударов. Раз за зал заряд может защитить союзника."
            } else {
                "После приёма поглощает до 2 урона от каждого из двух следующих ударов по герою."
            }.into();
        }
    }
    role["active_specialty"] = active.into();
    role["guild_role"] = json!(if hero == FOUNDER {
        "Основатель"
    } else {
        "Участник гильдии"
    });
    role
}

pub(crate) fn combat_role(secondary: Option<Secondary>) -> Value {
    let (id, title, effect) = match secondary {
        None => (
            "swordsman",
            "Мечник",
            "Обычный и мощный удары бьют по одной цели. Мощный удар может сорвать замах врага.",
        ),
        Some(Secondary::Sweep) => (
            "sweeper",
            "Рубака",
            "Размах бьёт двоих, когда есть вторая цель.",
        ),
        Some(Secondary::BraceHit) => (
            "defender",
            "Защитник",
            "После приёма поглощает до 2 урона от следующего удара.",
        ),
        Some(Secondary::Cover) => (
            "guard",
            "Страж",
            "Против нескольких врагов прикрывает союзника или себя.",
        ),
        Some(Secondary::Sunder) => (
            "breaker",
            "Пробойник",
            "Против одного врага пробой сильнее повреждает щит.",
        ),
        Some(Secondary::Mend) => (
            "healer",
            "Лекарь",
            "Может вылечить себя или союзника, если недостаёт хотя бы 3 здоровья.",
        ),
    };
    json!({"id":id,"title":title,"effect":effect})
}

#[cfg(test)]
mod tests {
    use super::*;
    use guild_systems::loadouts::{Loadout, Preset};
    #[test]
    fn боевая_роль_должна_следовать_активному_приёму_а_не_имени_или_записи() {
        let mut s = State::new(std::num::NonZeroU128::MIN, "test", "Г", "Страж").unwrap();
        s.skills.training = true;
        let mut set = Loadout::capture("Страж", s.inventory.equipped(FOUNDER).unwrap());
        set.selection.secondary = Some(Secondary::Sweep);
        s.loadouts[0]
            .save(Preset::Second, set, &s.inventory)
            .unwrap();
        assert_eq!(role(&s, FOUNDER)["id"], "swordsman");
        s.loadouts[0].activate(Preset::Second);
        let current = role(&s, FOUNDER);
        assert_eq!(current["id"], "sweeper");
        assert_eq!(current["guild_role"], "Основатель");
        assert_eq!(current["active_specialty"], "");
        s.loadouts.clear();
        assert!(role(&s, FOUNDER).is_null());
    }
}
