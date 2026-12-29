use super::*;
use crate::campaign::Command;
use std::num::NonZeroU128;

fn new_game() -> State {
    State::new(NonZeroU128::MIN, "test", "Север", "Эра").unwrap()
}
fn step(s: &State, cmd: Command) -> State {
    s.apply(s.revision, cmd).unwrap().unwrap()
}
fn learn(path: &[u16], quantity: u8) -> Command {
    Command::Circle(Change::Learn {
        path: path.to_vec(),
        quantity,
    })
}
fn fight(s: &State, won: bool) -> State {
    let mut next = step(s, Command::Begin);
    while let Some(point) = next.active {
        next = step(
            &next,
            Command::Finish {
                point,
                won,
                steps: 50,
            },
        );
    }
    next
}

#[test]
fn из_сердца_должны_быть_доступны_все_таланты_и_ранги() {
    let mut c = Circle::default();
    let mut edges = BTreeSet::new();
    for &(a, b, _) in &LINKS {
        assert_ne!(a, b);
        assert!(edges.insert((a.min(b), a.max(b))));
        assert!(a.max(b) < COUNT as u16);
    }
    while c.ranks.len() + 1 < COUNT {
        let n = c.ranks.len();
        for &(a, b, _) in &LINKS {
            let Some(id) = (match (c.rank(a), c.rank(b)) {
                (0, 1..) => Some(a),
                (1.., 0) => Some(b),
                _ => None,
            }) else {
                continue;
            };
            c.learn(5000, &[id], TALENTS[id as usize].max).unwrap();
        }
        assert!(c.ranks.len() > n);
    }
    c.validate(5000).unwrap();
    assert_eq!(c.spent(), ALL_POINTS);
    assert_eq!(c.points(u64::MAX), 0);
    assert_eq!(c.ranks().map(|(_, r)| u16::from(r)).sum::<u16>(), ALL_RANKS);
    assert!(c.bonuses(FOUNDER).echo);
    assert!(c.bonuses(HeroId::new(2).unwrap()).echo);
    assert!(c.harvest(2, true) > 0);
}

#[test]
fn путь_должен_списать_по_рангу_за_промежуточные_и_запрошенное_число_за_цель() {
    let s = step(&new_game(), learn(&[75, 1, 73], 1));
    assert_eq!(s.circle.spent(), 4);
    let s = step(&s, Command::Circle(Change::Reset));
    let s = step(&s, learn(&[75], 3));
    let s = step(&s, learn(&[75], 1));
    assert_eq!(s.circle.rank(75), 4);
    assert_eq!(s.circle.points(0), 0);
}
#[test]
fn нехватка_очков_не_должна_изучать_начало_пути() {
    let mut c = Circle::default();
    assert_eq!(c.learn(0, &[75, 1, 73], 2), Err(COST));
    assert!(c.is_empty());
}
#[test]
fn путь_не_должен_позволять_перескакивать_или_повторять_узлы() {
    let mut c = Circle::default();
    for path in [&[1][..], &[75, 110], &[75, 1, 75], &[0], &[], &[373]] {
        assert_eq!(
            c.learn(100, path, 1),
            Err(if path.is_empty() { RANK } else { ROUTE })
        );
        assert!(c.is_empty());
    }
}
#[test]
fn ранг_не_должен_превысить_предел_или_стать_нулевым() {
    let mut c = Circle::default();
    for q in [0, 11, 255] {
        assert_eq!(c.learn(100, &[75], q), Err(RANK));
    }
    c.learn(100, &[75], 10).unwrap();
    assert_eq!(c.learn(100, &[75], 1), Err(RANK));
}
#[test]
fn чтение_не_должно_принимать_остров_без_пути_к_сердцу() {
    assert_eq!(Circle::restore(&[(1, 1), (110, 1)], 1, 0, 0), Err(INVALID));
}
#[test]
fn проверка_не_должна_пропускать_лишние_очки_или_дважды_указанный_узел() {
    for ranks in [
        &[(75, 5)][..],
        &[(75, 1), (75, 1)],
        &[(75, 0)],
        &[(0, 1)],
        &[(373, 1)],
    ] {
        assert_eq!(Circle::restore(ranks, 1, 0, 0), Err(INVALID));
    }
}
#[test]
fn основатель_и_спутники_должны_получать_свои_прибавки_поверх_общей() {
    let mut c = Circle::default();
    let ally = HeroId::new(2).unwrap();
    c.learn(0, &[146], 1).unwrap();
    let base = c.bonuses(FOUNDER);
    assert_eq!(base, c.bonuses(ally));
    assert_eq!(base.health, 3);
    c.learn(0, &[75], 1).unwrap();
    let leader = c.bonuses(FOUNDER);
    assert_ne!(leader, base);
    assert_eq!(c.bonuses(ally), base);
    c.learn(0, &[110], 1).unwrap();
    assert_eq!(c.bonuses(FOUNDER), leader);
    assert_ne!(c.bonuses(ally), base);
}
#[test]
fn изменение_круга_должно_дождаться_возвращения_отряда() {
    let s = step(&new_game(), learn(&[146], 1));
    let s = step(&s, Command::Begin);
    assert!(s.apply(s.revision, learn(&[110], 1)).is_err());
    assert!(s.apply(s.revision, Command::Circle(Change::Reset)).is_err());
}
#[test]
fn старые_победы_должны_дать_очки_без_изменения_боя_до_первой_покупки() {
    let s = fight(&new_game(), true);
    assert_eq!(s.circle.points(s.treasury.wins()), 5);
    assert_eq!(s.circle.bonuses(FOUNDER), Bonuses::default());
    let s = step(&s, learn(&[146], 1));
    assert_eq!(s.circle.bonuses(FOUNDER).pace, 2);
}
#[test]
fn добыча_должна_начисляться_только_после_победы_и_сохранять_остаток_после_сброса() {
    let s = step(&new_game(), learn(&[178], 4));
    let s = fight(&s, false);
    assert_eq!(s.circle.metal_parts(), 0);
    let s = fight(&s, true);
    assert_eq!(s.circle.metal_parts(), 20);
    assert_eq!(s.circle.attuned(), 2);
    let s = step(&s, Command::Circle(Change::Reset));
    assert_eq!(s.circle.metal_parts(), 20);
    assert_eq!(s.circle.points(1), 5);
    let mut s = step(&s, learn(&[178], 4));
    let start = s.treasury.balance().metal;
    for _ in 0..4 {
        s = fight(&s, true);
    }
    assert_eq!(s.circle.metal_parts(), 0);
    assert_eq!(s.treasury.balance().metal, start + 1);
}

#[test]
fn ключевые_таланты_добычи_должны_различать_состав_группы() {
    let mut c = Circle::default();
    for (id, gain) in [(70, [200, 0, 0]), (71, [100, 100, 100]), (72, [0, 0, 200])] {
        c.ranks = BTreeMap::from([(id, 1)]);
        assert_eq!(
            [c.harvest(1, true), c.harvest(2, false), c.harvest(2, true)],
            gain
        );
    }
}

#[test]
fn старую_выплату_нельзя_перенести_на_поражение() {
    let mut s = fight(&new_game(), false);
    s.circle.payouts.insert(s.last.unwrap().attempt, 1);
    assert!(s.validate().is_err());
}

#[test]
fn устаревшие_отметки_должны_исчезнуть_вместе_с_отчётом() {
    let mut s = step(&new_game(), learn(&[178], 4));
    for _ in 0..5 {
        s = fight(&s, true);
    }
    let n = s.last.unwrap().attempt;
    assert_eq!(s.circle.payout(n), 1);
    let next = fight(&s, false);
    assert_eq!(next.circle.payout(n), 0);
}
