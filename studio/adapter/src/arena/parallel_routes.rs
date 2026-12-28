//! Один и тот же комплект до покупки школы. Вещи между героями не передаются.
use super::*;
use guild_systems::{
    campaign::Command,
    drops,
    formation::{Formation, Roster},
    roster::company::Change,
    stats::Target,
};
use std::num::NonZeroU64;

fn prepared() -> State {
    let second = HeroId::new(2).unwrap();
    let mut s = State::new(NonZeroU128::MIN, "test", "Г", "А").unwrap();
    s = s
        .apply(s.revision, Command::Company(Change::Join(second)))
        .unwrap()
        .unwrap();
    s.skills.training = true;
    for id in [FOUNDER, second] {
        let blade = s.inventory.issue(drops::for_win(NonZeroU64::MIN)).unwrap();
        s.inventory.equip(id, blade.id).unwrap();
    }
    s
}

fn party(s: &State, ids: &[u64]) -> (Formation, Vec<(Stats, Build)>) {
    let available = [FOUNDER, HeroId::new(2).unwrap()];
    let [first, second] = available.map(|id| ids.contains(&id.get()).then_some(id));
    let formation = Formation::restore(
        [first, second, None, None, None],
        Roster {
            available: &available,
            limit: 2,
        },
    )
    .unwrap();
    let members =
        crate::company::members(&s.roster().unwrap(), &s.inventory, &s.loadouts, &formation)
            .unwrap();
    assert!(
        members
            .iter()
            .map(|(_, b)| b.hero_id.get())
            .eq(ids.iter().copied())
    );
    (formation, members)
}

#[test]
fn второй_приём_должен_изменить_потери_одиночной_цели_только_при_выборе() {
    let (_, members) = party(&prepared(), &[1, 2]);
    let selected = Selection::from_ids([4, 0, 0]).unwrap();
    for (stats, build) in members {
        assert!(build.secondary.is_none() && build.passive.is_none() && build.branch.is_none());
        assert_eq!((stats.start_hp(30), stats.basic(2, false)), (30, 11));
        let mut target = Target { shield: 12, hp: 30 };
        let ordinary = stats.basic(1, true);
        stats.basic_contact(1, &mut target);
        assert_eq!((ordinary, target.shield, target.hp), (8, 4, 30));
        assert_eq!(selected.sunder_preview(ordinary, 12), (12, 2));
    }
}
