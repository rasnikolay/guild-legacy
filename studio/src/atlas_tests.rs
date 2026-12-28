use super::*;
use crate::{ids::HeroId, inventory::Inventory};

fn first() -> Variant {
    get(0, 0).unwrap()
}

#[test]
fn первые_шесть_побед_должны_сохранить_прежние_гарантии() {
    let key = latest(0, 0).unwrap();
    for completed in 0..6 {
        let pool = table(key, completed).unwrap();
        assert_eq!(
            pool.entries(),
            &[(
                super::super::for_win(std::num::NonZeroU64::new(completed + 1).unwrap()),
                100
            )]
        );
    }
    assert_eq!(table(key, 6).unwrap().entries().len(), 6);
}

#[test]
fn повторная_отправка_не_должна_занять_ту_же_гарантию() {
    let key = latest(0, 0).unwrap();
    let mut wins = Wins::from([(key, 5)]);
    let offer = Offer::new("one", &wins, first(), false, true).unwrap();
    assert!(offer.key.is_empty());
    assert!(offer.loot[0].goal_key.is_empty());
    wins.insert(key, 6);
    assert!(
        !Offer::new("two", &wins, first(), false, true)
            .unwrap()
            .key
            .is_empty()
    );
}

#[test]
fn старая_карта_не_должна_выбрать_новую_цель_по_прежней_строке() {
    let old = Offer::new("a", &Wins::new(), first(), false, false).unwrap();
    let updated = Offer::new("a", &Wins::from([(old.grant, 1)]), first(), false, false).unwrap();
    assert!(updated.select(&old.loot[0].goal_key).is_none());
    let reopened = Offer::new("b", &Wins::new(), first(), false, false).unwrap();
    assert!(reopened.select(&old.key).is_none());
}

#[test]
fn сохранённая_отправка_должна_выдать_прежнюю_вещь_независимо_от_новых_побед() {
    let old = Offer::new("a", &Wins::new(), first(), false, false).unwrap();
    let departure = old.select(&old.loot[0].goal_key).unwrap();
    assert_eq!(
        departure.draw(NonZeroU128::MIN, 1).unwrap(),
        old.loot[0].spec
    );
    assert_eq!(departure.goal, Some(old.loot[0].spec));
    assert_ne!(
        table(old.grant, 1).unwrap().entries()[0].0,
        old.loot[0].spec
    );
}

#[test]
fn цель_должна_сверяться_по_всем_свойствам_и_номеру_выдачи() {
    let offer = Offer::new("a", &Wins::new(), first(), false, false).unwrap();
    let mut departure = offer.select(&offer.loot[0].goal_key).unwrap();
    let mut inventory = Inventory::new(HeroId::FIRST);
    let issued = inventory.issue(offer.loot[0].spec).unwrap();
    let copy = inventory.issue(issued.spec).unwrap();
    let item = inventory.item(issued.id).unwrap();
    let info = crate::sorting::automatic::ordinary_r02(item);
    assert!(departure.evidence(issued, item, info).unwrap().target);
    assert!(departure.evidence(copy, item, info).is_none());
    departure.goal.as_mut().unwrap().property = None;
    assert!(departure.pool().is_err());
}

#[test]
fn источник_должен_вести_только_на_доступный_маршрут() {
    assert_eq!(
        source(&Wins::new(), Amount { gold: 60, metal: 6 }, false),
        Some((0, 0))
    );
    assert_eq!(
        source(&Wins::new(), Amount { gold: 60, metal: 6 }, true),
        None
    );
}

fn check_tickets(route: u8, difficulty: u8, weights: &[u8]) {
    let key = latest(route, difficulty).unwrap();
    let pool = table(key, INTRO_WINS).unwrap();
    assert_eq!(
        pool.entries().iter().map(|(_, n)| *n).collect::<Vec<_>>(),
        weights
    );
    let mut start = 0u8;
    for &(spec, weight) in pool.entries() {
        let end = start.checked_add(weight).unwrap();
        assert!(weight > 0);
        for ticket in start..end {
            assert_eq!(pool.by_ticket(ticket), spec);
        }
        start = end;
    }
    assert_eq!(start, 100);
}

#[test]
fn прежние_таблицы_должны_сохранить_свои_интервалы() {
    check_tickets(0, 0, &[15, 5, 20, 20, 20, 20]);
    check_tickets(1, 0, &[10, 10, 20, 20, 20, 20]);
    check_tickets(2, 0, &[10, 10, 15, 15, 25, 25]);
}

#[test]
fn обычные_варианты_должны_покрыть_сто_билетов() {
    check_tickets(3, 0, &[70, 30]);
    check_tickets(4, 0, &[65, 35]);
}

#[test]
fn цель_из_карты_должна_остаться_в_сумке_при_авторазборе() {
    let wins = Wins::from([(latest(0, 0).unwrap(), 1)]);
    let offer = Offer::new("screen", &wins, get(3, 0).unwrap(), false, false).unwrap();
    check_target(&offer, 0);
}

fn check_target(offer: &Offer, index: usize) {
    use crate::{
        campaign::{ENCOUNTERS, EXPERIENCE, Outcome, State},
        growth::PersonalProgress,
        sorting::{Decision, History, Keep, Rule, Rules, automatic},
        treasury::Treasury,
    };
    let chosen = offer.select(&offer.loot[index].goal_key).unwrap();
    let mut state = State::new(NonZeroU128::MIN, "test", "А", "Б").unwrap();
    let after = state.inventory.last_item_id();
    let issued = state.inventory.issue(chosen.goal.unwrap()).unwrap();
    state.treasury = Treasury::from_validated(Amount { gold: 5, metal: 2 }, 1);
    state.progress = PersonalProgress::restore(EXPERIENCE, None).unwrap();
    state.last = Some(Outcome {
        attempt: 1,
        encounter: ENCOUNTERS,
        steps: 90,
        reward: Some(issued),
        salvaged: false,
    });
    state.trails.history = state.legacy_history().unwrap();
    state.sort_history = History::new(1);
    state.sort_rules = Rules {
        automatic: true,
        gray: Rule::Salvage,
        green: Rule::Salvage,
        ..Rules::default()
    };
    let result = state
        .sort_with_evidence(after, |item| {
            let facts = if chosen.key.route == CROSSFIRE.route && !CROSSFIRE_ENABLED {
                // До включения таблицы моделируем сведения источника явно.
                Some(Evidence {
                    part: crate::sorting::Part::Ordinary,
                    unique: false,
                    target: false,
                    busy: false,
                    returning: false,
                    excluded: false,
                })
            } else {
                automatic::ordinary_r02(item)
            };
            chosen.evidence(issued, item, facts)
        })
        .unwrap();
    assert_eq!(result.rows()[0].decision, Decision::Keep(Keep::Target));
    assert!(state.inventory.item(issued.id).is_some());
    assert_eq!(result.summary().metal, 0);
}

#[test]
fn повышенная_сложность_должна_использовать_свои_интервалы() {
    check_tickets(3, 1, &[70, 30]);
    check_tickets(4, 1, &[50, 50]);
}

#[test]
fn обычная_победа_должна_открыть_сложность_без_зачёта_её_прохождения() {
    let normal = latest(4, 0).unwrap();
    let hard = get(4, 1).unwrap();
    let mut wins = Wins::from([(latest(0, 0).unwrap(), 1)]);
    assert!(
        Offer::new("one", &wins, hard, false, false)
            .unwrap()
            .key
            .is_empty()
    );
    wins.insert(normal, 1);
    let offer = Offer::new("two", &wins, hard, false, false).unwrap();
    assert!(!offer.key.is_empty());
    assert_eq!(offer.start_speed(Defaults::default()), Speed::Normal);
    assert!(!offer.repeat_reason.is_empty());
    assert_eq!(
        offer.reward,
        Reward {
            gold: 9,
            experience: 50
        }
    );
}

#[test]
fn рекорд_должен_улучшаться_только_на_своей_сложности() {
    let mut records = Records::new();
    let normal = latest(4, 0).unwrap();
    let hard = latest(4, 1).unwrap();
    record_best(&mut records, normal, 90).unwrap();
    record_best(&mut records, hard, 140).unwrap();
    record_best(&mut records, hard, 105).unwrap();
    assert!(!record_best(&mut records, hard, 120).unwrap());
    assert_eq!(records, Records::from([((4, 0), 90), ((4, 1), 105)]));
}

#[test]
fn счётчик_должен_суммировать_версии_одной_сложности() {
    let key = latest(3, 0).unwrap();
    let wins = Wins::from([
        (key, 2),
        (Key { version: 3, ..key }, 4),
        (latest(3, 1).unwrap(), 1),
    ]);
    assert_eq!(completed(&wins, 3, 0), Some(6));
}

#[test]
fn итоговая_таблица_должна_покрыть_все_сто_билетов() {
    check_tickets(5, 0, &[75, 25]);
}

#[test]
fn допуск_к_повтору_должен_требовать_победу_и_исследование() {
    let v = get(5, 0).unwrap();
    let mut wins = Wins::from([(latest(4, 0).unwrap(), 1)]);
    let closed = Offer::new("one", &wins, v, true, false).unwrap();
    assert!(closed.loot.is_empty() && closed.key.is_empty());
    wins.insert(latest(4, 1).unwrap(), 1);
    let unlocked = Offer::new("two", &wins, v, true, false).unwrap();
    assert!(!unlocked.key.is_empty());
    assert!(!unlocked.repeat_reason.is_empty());
    wins.insert(unlocked.grant, 1);
    assert!(
        !Offer::new("three", &wins, v, false, false)
            .unwrap()
            .repeat_reason
            .is_empty()
    );
    assert!(
        Offer::new("four", &wins, v, true, false)
            .unwrap()
            .repeat_reason
            .is_empty()
    );
}

#[test]
fn неподдерживаемая_версия_не_должна_выбирать_текущую_таблицу() {
    let old = latest(0, 0).unwrap();
    assert!(table(Key { version: 0, ..old }, 0).is_none());
    assert!(
        table(
            Key {
                version: u16::MAX,
                ..old
            },
            0
        )
        .is_none()
    );
    assert!(table(Key { route: 3, ..old }, 0).is_none());
    assert!(latest(5, 1).is_none());
}

#[test]
fn все_новые_описания_должны_приниматься_инвентарём() {
    let mut inventory = Inventory::new(HeroId::FIRST);
    for v in VARIANTS.into_iter().filter(|v| v.route >= 3) {
        let pool = table(latest(v.route, v.difficulty).unwrap(), 0).unwrap();
        for &(spec, _) in pool.entries() {
            let issued = inventory.issue(spec).unwrap();
            assert_eq!(issued.spec, spec);
        }
    }
}

#[test]
fn повтор_после_отказа_должен_начислить_награду_таблицы_ровно_один_раз() {
    use crate::{
        growth::PersonalProgress,
        roster::{Hero, Roster, company::award_once},
        treasury::Treasury,
    };
    let founder = Hero {
        id: HeroId::FIRST,
        name: "А".into(),
        progress: PersonalProgress::default(),
    };
    let mut inventory = Inventory::new(founder.id);
    let (mut roster, formation) = Roster::migrate(founder, &inventory).unwrap();
    let mut treasury = Treasury::from_validated(Amount { gold: 5, metal: 2 }, 1);
    let mut paid = 0;
    let key = latest(3, 0).unwrap();
    let spec = table(key, 0).unwrap().entries()[0].0;
    let mut issue = |item| {
        award_once(
            &mut paid,
            1,
            &mut roster,
            &mut inventory,
            &mut treasury,
            &formation,
            reward(key).unwrap(),
            item,
        )
    };
    assert!(issue(ItemSpec { base: 0, ..spec }).is_err());
    let issued = issue(spec).unwrap().unwrap();
    assert_eq!(issue(spec), Ok(None));
    assert_eq!(inventory.storage().len(), 1);
    assert_eq!(inventory.last_item_id(), issued.id);
    assert_eq!(treasury.balance(), Amount { gold: 11, metal: 2 });
    assert_eq!(roster.heroes()[0].progress.total_experience(), 30);
}

mod practice {
    use super::*;
    fn offer(wins: &Wins, index: usize) -> Offer {
        Offer::with_training("new", wins, PRACTICE[index], false, false, true).unwrap()
    }

    #[test]
    fn варианты_должны_подключаться_вместе_без_изменения_прежних_ключей() {
        assert_eq!(
            variants().count(),
            8 + 2 * usize::from(PRACTICE_ENABLED)
                + usize::from(CROSSFIRE_ENABLED)
                + 2 * usize::from(APPROACHES_ENABLED)
                + usize::from(RETINUE_ENABLED)
                + ADDITIONS.len()
        );
        for v in PRACTICE {
            assert_eq!(get(v.route, v.difficulty), PRACTICE_ENABLED.then_some(v));
            assert_eq!(
                latest(v.route, v.difficulty),
                PRACTICE_ENABLED.then_some(grant_key(v))
            );
        }
        let wins = Wins::from([(latest(0, 0).unwrap(), 1)]);
        for v in VARIANTS {
            let old = Offer::new("new", &wins, v, false, false).unwrap();
            let next = Offer::with_training("new", &wins, v, false, false, true).unwrap();
            assert_eq!(old.key, next.key);
            assert_eq!(old.grant.version, if v.route < 3 { 1 } else { 2 });
            assert_eq!(old.select(&old.key), next.select(&old.key));
        }
    }

    #[test]
    fn без_тренировки_не_должно_быть_ни_ключей_ни_добычи() {
        let wins = Wins::from([(grant_key(PRACTICE[0]), 1)]);
        for v in PRACTICE {
            let locked = Offer::new("old", &wins, v, true, false).unwrap();
            assert!(!locked.locked_reason.is_empty());
            assert_eq!(locked.repeat_reason, locked.locked_reason);
            assert!(locked.loot.is_empty());
            assert!(locked.key.is_empty());
            assert!(locked.select("").is_none());
        }
    }

    #[test]
    fn повтор_должен_требовать_победу_именно_на_своей_сложности() {
        let mut wins = Wins::new();
        let base = offer(&wins, 0);
        assert!(base.locked_reason.is_empty());
        assert!(!base.repeat_reason.is_empty());
        assert!(offer(&wins, 1).key.is_empty());
        wins.insert(base.grant, 1);
        assert!(offer(&wins, 0).repeat_reason.is_empty());
        let hard = offer(&wins, 1);
        assert!(hard.locked_reason.is_empty());
        assert!(!hard.repeat_reason.is_empty());
        wins.insert(hard.grant, 1);
        assert!(offer(&wins, 1).repeat_reason.is_empty());
    }

    #[test]
    fn обе_выдачи_должны_совпасть_с_исходными_пулами_на_границах_интервалов() {
        let wins = Wins::from([(grant_key(PRACTICE[0]), 1)]);
        for (index, gold, experience, split, route) in [(0, 6, 30, 70, 3), (1, 9, 50, 65, 4)] {
            let o = offer(&wins, index);
            assert_eq!(
                o.grant,
                Key {
                    route: 6,
                    difficulty: index as u8,
                    version: 3
                }
            );
            assert_eq!(o.reward, Reward { gold, experience });
            assert_eq!(
                o.loot.iter().map(|r| r.percent).collect::<Vec<_>>(),
                [split, 100 - split]
            );
            let pool = table(o.grant, o.wins).unwrap();
            assert_eq!(
                pool.entries(),
                table(latest(route, 0).unwrap(), 0).unwrap().entries()
            );
            for ticket in [0, split - 1, split, 99] {
                assert_eq!(
                    pool.by_ticket(ticket),
                    o.loot[usize::from(ticket >= split)].spec
                );
            }
            assert!(
                table(
                    Key {
                        version: 2,
                        ..o.grant
                    },
                    0
                )
                .is_none()
            );
            assert!(table(Key { route, ..o.grant }, 0).is_none());
        }
    }

    #[test]
    fn источник_должен_исключать_закрытую_сложность() {
        let mut wins = Wins::new();
        let missing = Amount { gold: 9, metal: 1 };
        assert_eq!(source_from(&wins, missing, false, PRACTICE), None);
        assert_eq!(
            source_with_training(&wins, missing, false, PRACTICE, true),
            Some((6, 0))
        );
        wins.insert(grant_key(PRACTICE[0]), 1);
        assert_eq!(
            source_with_training(&wins, missing, false, PRACTICE, true),
            Some((6, 1))
        );
        assert_eq!(
            source_with_training(&wins, Amount::default(), false, PRACTICE, true),
            None
        );
    }

    #[test]
    fn цель_должна_защищать_только_полученный_экземпляр_своей_сложности() {
        let wins = Wins::from([(grant_key(PRACTICE[0]), 1)]);
        let base = offer(&wins, 0);
        let hard = offer(&wins, 1);
        let token = &hard.loot[1].goal_key;
        assert!(base.select(token).is_none());
        let d = hard.select(token).unwrap();
        let mut inv = Inventory::new(HeroId::FIRST);
        let found = inv.issue(hard.loot[1].spec).unwrap();
        let other = inv.issue(found.spec).unwrap();
        let item = inv.item(found.id).unwrap();
        let info = crate::sorting::automatic::ordinary_r02(item);
        assert!(d.evidence(found, item, info).unwrap().target);
        assert!(d.evidence(other, item, info).is_none());
        assert!(
            Departure {
                goal: Some(base.loot[0].spec),
                ..d
            }
            .pool()
            .is_err()
        );
    }
}

mod crossfire {
    use super::*;
    use crate::inventory::{ItemDef, Quality};

    fn offer(wins: &Wins) -> Offer {
        Offer::new("test", wins, CROSSFIRE, false, false).unwrap()
    }

    #[test]
    fn путь_должен_открыться_после_победы_а_повтор_после_собственного_прохождения() {
        assert_eq!(get(7, 0), CROSSFIRE_ENABLED.then_some(CROSSFIRE));
        let mut wins = Wins::from([(latest(0, 0).unwrap(), 1)]);
        let locked = offer(&wins);
        assert!(locked.key.is_empty() && locked.loot.is_empty());
        let missing = Amount { gold: 8, metal: 2 };
        assert_eq!(source_from(&wins, missing, false, [CROSSFIRE]), None);
        wins.insert(latest(1, 0).unwrap(), 1);
        assert_eq!(
            source_from(&wins, missing, false, [CROSSFIRE]),
            Some((7, 0))
        );
        let opened = offer(&wins);
        assert!(!opened.key.is_empty() && !opened.repeat_reason.is_empty());
        wins.insert(opened.grant, 1);
        assert!(offer(&wins).repeat_reason.is_empty());
    }

    #[test]
    fn выдача_должна_разделять_таблицу_поровну() {
        let o = offer(&Wins::from([(latest(1, 0).unwrap(), 1)]));
        assert_eq!(
            o.grant,
            Key {
                version: 4,
                route: 7,
                difficulty: 0
            }
        );
        assert_eq!(
            o.reward,
            Reward {
                gold: 8,
                experience: 45
            }
        );
        assert!(
            table(
                Key {
                    version: 3,
                    ..o.grant
                },
                0
            )
            .is_none()
        );
        let pool = table(o.grant, 0).unwrap();
        for (index, def) in [ItemDef::Chest, ItemDef::Boots].into_iter().enumerate() {
            let row = &o.loot[index];
            assert_eq!(
                (row.spec.def, row.spec.quality, row.spec.base, row.percent),
                (def, Quality::Green, 3, 50)
            );
            for ticket in [0, 49] {
                assert_eq!(pool.by_ticket(index as u8 * 50 + ticket), row.spec);
            }
        }
    }

    #[test]
    fn обе_цели_должны_сохраниться_при_разборе_зелёных_вещей() {
        let o = offer(&Wins::from([(latest(1, 0).unwrap(), 1)]));
        for index in 0..2 {
            check_target(&o, index);
        }
    }
}

mod approaches {
    use super::*;
    fn wins() -> Wins {
        Wins::from([(grant_key(CROSSFIRE), 1), (latest(4, 0).unwrap(), 1)])
    }
    #[test]
    fn источник_должен_требовать_обе_победы_а_повтор_свою() {
        for v in APPROACHES {
            assert_eq!(get(v.route, 0), APPROACHES_ENABLED.then_some(v));
            let offer = |w: &Wins| Offer::new("x", w, v, false, false).unwrap();
            let source = |w: &Wins| source_from(w, Amount { gold: 12, metal: 0 }, false, [v]);
            for k in wins().keys() {
                let mut w = wins();
                w.remove(k);
                assert!(offer(&w).key.is_empty());
                assert_eq!(source(&w), None);
            }
            let mut w = wins();
            assert_eq!(source(&w), Some((v.route, 0)));
            w.insert(grant_key(APPROACHES[usize::from(v.route == 8)]), 1);
            assert!(!offer(&w).repeat_reason.is_empty());
            w.insert(grant_key(v), 1);
            assert!(offer(&w).repeat_reason.is_empty());
        }
    }
    #[test]
    fn цель_должна_совпасть_с_прежним_описанием_и_половиной_билетов() {
        let old = table(latest(2, 0).unwrap(), 0).unwrap();
        for (v, indices) in APPROACHES.into_iter().zip([[3, 2], [0, 1]]) {
            let o = Offer::new("x", &wins(), v, false, false).unwrap();
            assert_eq!(
                (o.grant.version, o.reward.gold, o.reward.experience),
                (5, 12, 65)
            );
            assert!(
                reward(Key {
                    version: 4,
                    ..o.grant
                })
                .is_none()
            );
            for (i, j) in indices.into_iter().enumerate() {
                let target = old.entries()[j].0;
                let d = o.select(&o.loot[i].goal_key).unwrap();
                assert_eq!((d.goal, o.loot[i].percent), (Some(target), 50));
                for ticket in [0, 49] {
                    assert_eq!(d.pool().unwrap().by_ticket(ticket + 50 * i as u8), target);
                }
                check_target(&o, i);
            }
        }
    }
}

mod retinue {
    use super::*;
    fn offer(w: &Wins) -> Offer {
        Offer::new("test", w, RETINUE, false, false).unwrap()
    }
    #[test]
    fn повтор_должен_требовать_отдельную_победу() {
        let base = latest(2, 0).unwrap();
        let mut wins = Wins::from([(latest(1, 0).unwrap(), 1)]);
        let source = |w: &Wins| source_from(w, Amount { gold: 13, metal: 0 }, false, [RETINUE]);
        let locked = offer(&wins);
        assert!(locked.key.is_empty() && locked.loot.is_empty());
        assert_eq!(source(&wins), None);
        wins.insert(base, 3);
        let first = offer(&wins);
        assert_eq!(first.wins, 0);
        assert_eq!(source(&wins), Some((2, 1)));
        assert!(!first.repeat_reason.is_empty());
        assert_eq!(
            first.grant,
            Key {
                route: 2,
                difficulty: 1,
                version: 6
            }
        );
        assert_eq!(latest(2, 1), RETINUE_ENABLED.then_some(first.grant));
        wins.insert(first.grant, 1);
        let again = offer(&wins);
        assert!(again.repeat_reason.is_empty());
        assert_eq!(again.wins, 1);
        assert_eq!(completed(&wins, 2, 0), Some(3));
        assert!(again.select(&first.loot[0].goal_key).is_none());
    }
    #[test]
    fn прежняя_попытка_должна_сохранить_свою_выдачу() {
        let base = latest(2, 0).unwrap();
        assert_eq!(base.version, grants::ORIGINAL);
        let old = Departure {
            key: base,
            completed: 3,
            goal: None,
        };
        let old_pool = old.pool().unwrap();
        assert_eq!(
            reward(base),
            Some(Reward {
                gold: 10,
                experience: 60
            })
        );
        assert_eq!(
            old_pool.entries(),
            crate::drops::table(2, 3).unwrap().entries()
        );
        let next = grant_key(RETINUE);
        assert_eq!(
            reward(next),
            Some(Reward {
                gold: 13,
                experience: 70
            })
        );
        assert!(table(Key { version: 6, ..base }, 0).is_none());
        assert!(
            table(
                Key {
                    difficulty: 1,
                    ..base
                },
                0
            )
            .is_none()
        );
        let shoe = old_pool.entries()[2].0;
        assert!(
            Departure {
                key: next,
                completed: 0,
                goal: Some(shoe)
            }
            .pool()
            .is_err()
        );
        assert_eq!(
            old.draw(NonZeroU128::MIN, 9).unwrap(),
            old_pool.draw(NonZeroU128::MIN, 9, 2)
        );
    }
    #[test]
    fn границы_билетов_должны_различать_свойство_клинка_и_защищать_цель() {
        let o = offer(&Wins::from([(latest(2, 0).unwrap(), 1)]));
        let pool = table(o.grant, 0).unwrap();
        let normal = table(latest(2, 0).unwrap(), 0).unwrap();
        let pass = table(latest(1, 0).unwrap(), 0).unwrap();
        for (i, (spec, start, end)) in [
            (pass.entries()[0].0, 0, 29),
            (normal.entries()[0].0, 30, 59),
            (normal.entries()[4].0, 60, 99),
        ]
        .into_iter()
        .enumerate()
        {
            assert_eq!(pool.by_ticket(start), spec);
            assert_eq!(pool.by_ticket(end), spec);
            assert_eq!((o.loot[i].spec, o.loot[i].percent), (spec, end - start + 1));
            check_target(&o, i);
        }
    }
}

#[test]
fn новая_награда_должна_сохранить_надетый_предмет_первой_победы_при_повторе_итога() {
    use crate::{
        campaign::{Command, ENCOUNTERS, Error, State},
        forge::{self, Action},
        grants::{CURRENT, Catalogue},
    };

    // Та же вымышленная смена награды, что в wire::grants. Здесь сверяем
    // прежний экземпляр, когда last_grant уже указывает на другую выдачу.
    let key = Key {
        route: 0,
        difficulty: 0,
        version: 2,
    };
    let changed = Catalogue {
        additions: &[(
            key,
            Reward {
                experience: 30,
                gold: 6,
            },
        )],
    };
    let apply = |s: &State, cmd, rules| s.apply_in(s.revision, cmd, rules).unwrap().unwrap();
    let win = |s: &State, rules| {
        let mut next = apply(s, Command::Begin, rules);
        for _ in 1..ENCOUNTERS {
            let point = next.active.unwrap();
            next = apply(
                &next,
                Command::Finish {
                    point,
                    won: true,
                    steps: 10,
                },
                rules,
            );
        }
        let end = Command::Finish {
            point: next.active.unwrap(),
            won: true,
            steps: 10,
        };
        (apply(&next, end.clone(), rules), end)
    };
    let start = State::new(NonZeroU128::MIN, "test", "Г", "А").unwrap();
    let (mut old, _) = win(&start, CURRENT);
    let issued = old.last.unwrap().reward.unwrap();
    old = apply(&old, Command::Equip(issued.id), CURRENT);
    old = apply(&old, Command::Pin(issued.id, true), CURRENT);
    let offer = forge::preview(
        &old.inventory,
        &old.treasury,
        old.revision,
        issued.id,
        Action::Sharpen,
    )
    .unwrap();
    old = apply(&old, Command::Forge(Box::new(offer)), CURRENT);
    let item = *old.inventory.item(issued.id).unwrap();
    assert_eq!(item.issued(), issued);
    assert!(item.pinned() && item.level() == 1);
    let place = old.inventory.location(issued.id);
    let (saved, end) = win(&old, changed);
    let grant = saved.trails.history.last_grant.unwrap();
    assert_eq!((grant.key, grant.xp), (key, 30));
    assert_ne!(grant.item_id, issued.id);
    assert_eq!(saved.progress.total_experience(), 55);
    assert_eq!(saved.inventory.item(issued.id), Some(&item));
    assert_eq!(saved.inventory.location(issued.id), place);
    assert_eq!(
        saved.apply_in(saved.revision, end, changed),
        Err(Error::StaleResult)
    );
}

#[test]
fn дополнения_каталога_должны_ссылаться_на_существующие_условия_без_циклов() {
    let mut pairs = std::collections::BTreeSet::new();
    for v in variants() {
        assert!(pairs.insert((v.route, v.difficulty)));
    }
    let mut versions = std::collections::BTreeSet::new();
    for row in ADDITIONS {
        assert!(row.version > RETINUE_VERSION && versions.insert(row.version));
        let v = row.variant;
        assert_eq!(latest(v.route, v.difficulty), Some(row.key()));
        assert!(table(row.key(), 0).is_some());
        assert!(VARIANTS.iter().any(|base| (
            base.location_id,
            base.scene_id,
            base.battle_id,
            base.condition,
            base.difficulty
        ) == (
            v.location_id,
            v.scene_id,
            v.battle_id,
            v.condition,
            v.difficulty
        )));
        let mut path = std::collections::BTreeSet::new();
        let mut next = Some((v.route, v.difficulty));
        while let Some((r, d)) = next {
            assert!(path.insert((r, d)));
            next = get(r, d).unwrap().unlock;
        }
    }
}

#[test]
fn дополнение_каталога_должно_проверять_всю_версию_выдачи() {
    let key = Key {
        route: 10,
        difficulty: 0,
        version: 7,
    };
    assert_eq!(latest(10, 0), Some(key));
    assert_eq!(
        reward(key),
        Some(Reward {
            gold: 6,
            experience: 30
        })
    );
    check_tickets(10, 0, &[50, 50]);
    let old = latest(4, 1).unwrap();
    assert_eq!(
        table(key, 0).unwrap().entries(),
        table(old, 0).unwrap().entries()
    );
    assert_eq!(
        reward(old),
        Some(Reward {
            gold: 9,
            experience: 50
        })
    );
    for wrong in [
        Key { version: 2, ..key },
        Key {
            difficulty: 1,
            ..key
        },
        Key { route: 4, ..key },
    ] {
        assert!(reward(wrong).is_none());
        assert!(table(wrong, 0).is_none());
    }
}

#[test]
fn дополнение_каталога_должно_открывать_повтор_после_своей_победы() {
    let v = get(10, 0).unwrap();
    let mut wins = Wins::from([(latest(4, 0).unwrap(), 1)]);
    let offer = |wins: &Wins| Offer::new("map", wins, v, false, false).unwrap();
    let hidden = offer(&wins);
    assert!(!hidden.visible_on_map() && hidden.detail().is_none());
    assert!(hidden.key.is_empty() && hidden.loot.is_empty());
    wins.insert(latest(4, 1).unwrap(), 1);
    let next = offer(&wins);
    assert!(next.visible_on_map() && next.detail().is_some());
    assert!(hidden.select(&next.key).is_none());
    assert!(next.select(&next.key).is_some());
    assert!(!next.repeat_reason.is_empty());
    wins.insert(next.grant, 1);
    assert!(offer(&wins).repeat_reason.is_empty());
}

#[test]
fn конструктор_добавок_должен_воспроизвести_обычный_вариант_без_старого_обработчика() {
    use crate::inventory::{ItemDef, Quality};
    let key = Key {
        route: 3,
        difficulty: 0,
        version: 2,
    };
    let base = || base_variants().filter(|v| (v.route, v.difficulty) != (3, 0));
    assert!(
        resolve(
            checked_additions(base(), grants::ORIGINAL, &[]).unwrap(),
            key
        )
        .is_none()
    );
    let rows = [Addition {
        variant: VARIANTS[3],
        version: 2,
        reward: Reward {
            gold: 6,
            experience: 30,
        },
        detail: "",
    }];
    let row = resolve(
        checked_additions(base(), grants::ORIGINAL, &rows).unwrap(),
        key,
    )
    .unwrap();
    let v = row.variant;
    assert_eq!(
        (
            v.route,
            v.difficulty,
            v.condition,
            v.location_id,
            v.scene_id,
            v.battle_id
        ),
        (3, 0, "normal", 10, 3, 3)
    );
    let build = |wins: &Wins| Offer::build("map", wins, v, false, false, false, Some(row)).unwrap();
    let mut wins = Wins::new();
    assert!(build(&wins).key.is_empty());
    wins.insert(
        Key {
            route: 0,
            difficulty: 0,
            version: 1,
        },
        1,
    );
    let offer = build(&wins);
    assert_eq!(offer.select(&offer.key).unwrap().key, key);
    assert_eq!(
        offer.reward,
        Reward {
            gold: 6,
            experience: 30
        }
    );
    assert!(!offer.repeat_reason.is_empty());
    let pool = row.pool().unwrap();
    assert_eq!(
        offer
            .loot
            .iter()
            .map(|l| (l.spec, l.percent))
            .collect::<Vec<_>>(),
        pool.entries()
    );
    for ticket in 0..100 {
        let expected = if ticket < 70 {
            (ItemDef::Gloves, Quality::Gray)
        } else {
            (ItemDef::Chest, Quality::Green)
        };
        let spec = pool.by_ticket(ticket);
        assert_eq!(
            (spec.def, spec.quality, spec.base, spec.property),
            (expected.0, expected.1, 2, None)
        );
    }
    wins.insert(key, 1);
    assert!(build(&wins).repeat_reason.is_empty());
}

#[test]
fn конструктор_добавок_должен_отклонить_несуществующую_ссылку_до_показа() {
    let mut invalid = ADDITIONS[0];
    invalid.variant.unlock = Some((u8::MAX, 0));
    assert!(checked_additions(base_variants(), RETINUE_VERSION, &[invalid]).is_none());
}

#[test]
fn конструктор_добавок_должен_отклонить_зарезервированную_версию() {
    let mut invalid = ADDITIONS[0];
    invalid.version = RETINUE_VERSION;
    assert!(checked_additions(base_variants(), RETINUE_VERSION, &[invalid]).is_none());
}
