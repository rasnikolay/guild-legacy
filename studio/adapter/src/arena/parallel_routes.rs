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
        let enabled = Build::from_selection(build.hero_id, selected);
        let mut shielded = Target { shield: 12, hp: 30 };
        let (hit, bonus) =
            schools::strike(&mut shielded, ordinary, Move::Sunder, Some(enabled), false);
        assert_eq!((hit.shield_loss, hit.hp_loss, bonus), (12, 2, 6));
        assert_eq!(
            selected.sunder_preview(ordinary, 12),
            (hit.shield_loss, hit.hp_loss)
        );
    }
}

#[derive(Debug, PartialEq)]
struct Finish {
    won: bool,
    steps: u64,
    hp: Vec<Vec<u32>>,
}

fn finish_route(s: &State, route: u8, difficulty: u8, ids: &[u64]) -> Finish {
    use guild_systems::tempo::Playback;
    use scheduler::{Budget, Lane, advance_until_boundary};

    let (formation, members) = party(s, ids);
    let scenario = Scenario::for_departure(atlas_data::Departure {
        key: atlas_data::latest(route, difficulty).unwrap(),
        completed: 1,
        goal: None,
    })
    .unwrap()
    .with_tactics()
    .with_focused_power();
    // Общий остаток на все залы. Переход не округляет время заново.
    let mut budget = Budget::live(60 * 60, Playback::BACKGROUND).unwrap();
    let mut steps = 0;
    let mut hp = Vec::new();
    for room in 1..=3 {
        let plan =
            Plan::with_scenario(scenario.clone(), room, 17, &formation, members.clone()).unwrap();
        let mut state = plan.start().unwrap();
        let mut lane = Lane {
            run_id: ids[0],
            cycle: 1,
            state: &mut state,
            budget: &mut budget,
        };
        let row = advance_until_boundary(std::slice::from_mut(&mut lane), None)
            .unwrap()
            .pop()
            .unwrap();
        let result = row.result.unwrap();
        assert_eq!((row.room, row.used), (room, result.steps));
        steps += row.used;
        // На ×2 один шаг боя занимает две единицы из 240 в секунде.
        assert_eq!(row.at, u128::from(steps) * 2);
        let reports = state.member_reports();
        assert!(
            reports
                .iter()
                .map(|r| r.hero_id.get())
                .eq(ids.iter().copied())
        );
        hp.push(reports.iter().map(|r| r.hero_hp).collect());
        if !result.won {
            return Finish {
                won: false,
                steps,
                hp,
            };
        }
    }
    Finish {
        won: true,
        steps,
        hp,
    }
}

#[test]
fn разделение_должно_учитывать_время_обоих_финишей_и_здоровье_каждого() {
    let state = prepared();
    let together = [
        finish_route(&state, 2, 1, &[1, 2]),
        finish_route(&state, 3, 0, &[1, 2]),
    ];
    let separate = [
        finish_route(&state, 2, 1, &[1]),
        finish_route(&state, 3, 0, &[2]),
    ];
    assert_eq!(
        together,
        [
            Finish {
                won: true,
                steps: 971,
                hp: vec![vec![16, 30], vec![20, 24], vec![9, 26]]
            },
            Finish {
                won: true,
                steps: 483,
                hp: vec![vec![26, 30], vec![24, 26], vec![30, 30]]
            },
        ]
    );
    assert_eq!(
        separate,
        [
            Finish {
                won: false,
                steps: 723,
                hp: vec![vec![6], vec![0]]
            },
            Finish {
                won: true,
                steps: 711,
                hp: vec![vec![24], vec![18], vec![26]]
            },
        ]
    );
}

#[test]
fn выбор_защиты_должен_отсрочить_выбытие_одиночки_во_втором_зале() {
    let mut s = prepared();
    s.loadouts[0].set_selection(Selection::from_ids([2, 0, 0]).unwrap());
    s.skills.validate(&s.loadouts, s.progress.level()).unwrap();
    let result = finish_route(&s, 2, 1, &[1]);
    assert_eq!(
        result,
        Finish {
            won: false,
            steps: 810,
            hp: vec![vec![10], vec![0]]
        }
    );
}
