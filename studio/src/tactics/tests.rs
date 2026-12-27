use super::*;

const A: HeroId = HeroId::FIRST;
fn second() -> HeroId {
    HeroId::new(2).unwrap()
}
const AID: Skill = Skill(7);
const HIT: Skill = Skill(3);
const STOP: Skill = Skill(4);
const GUARD: Skill = Skill(1);
const SLOT: Slot = Slot(1);

fn item(id: u128) -> ItemId {
    ItemId::new(id).unwrap()
}

fn setup() -> Setup {
    let formation = Formation::restore(
        [Some(A), None, Some(second()), None, None],
        Roster {
            available: &[A, second()],
            limit: 2,
        },
    )
    .unwrap();
    let skills = BTreeMap::from([
        (AID, Purpose::Aid),
        (HIT, Purpose::Strike),
        (STOP, Purpose::Interrupt),
        (GUARD, Purpose::Guard),
    ]);
    Setup {
        generation: 1,
        revision: 12,
        next_encounter: NonZeroU64::new(8).unwrap(),
        phase: Phase::BetweenAttempts,
        limits: Limits {
            known: BTreeMap::from([(A, skills.clone()), (second(), skills)]),
            ..Limits::default()
        },
        plan: Plan {
            formation,
            equipment: BTreeMap::from([((A, SLOT), item(1)), ((second(), SLOT), item(2))]),
            policy: Policy::default(),
        },
    }
}

fn request(goal: Goal) -> Request {
    Request {
        goal,
        candidates: Vec::new(),
        overrides: BTreeMap::new(),
    }
}

fn exchange(s: &Setup) -> Request {
    let mut positions = s.plan.formation.slots();
    positions.swap(0, 2);
    Request {
        candidates: vec![Candidate {
            positions,
            equipment: BTreeMap::from([((A, SLOT), item(2)), ((second(), SLOT), item(1))]),
            safety: 8,
            tempo: 4,
        }],
        ..request(Goal::Reliable)
    }
}

fn custom(rules: Vec<Rule>) -> Request {
    Request {
        overrides: BTreeMap::from([(A, rules)]),
        ..request(Goal::Balanced)
    }
}

fn rule(skill: Skill) -> Rule {
    Rule {
        skill,
        when: Condition::Always,
    }
}

fn ready() -> Frame {
    Frame {
        ready: BTreeSet::from([HIT, STOP, GUARD, AID]),
        ally_wounded: true,
        incoming_threat: true,
        interruptible: true,
        legacy_skill: Some(AID),
    }
}

fn begin(req: Request) -> Controls {
    let mut s = setup();
    s.preview(req).unwrap().confirm(&mut s).unwrap();
    s.begin(s.next_encounter).unwrap()
}

#[test]
fn просмотр_не_должен_менять_план_до_согласия() {
    let s = setup();
    let before = s.clone();
    let p = s.preview(exchange(&s)).unwrap();
    assert_eq!(p.before(), &before.plan);
    assert_eq!(p.after().formation.hero_at(Position::F1), Some(second()));
    assert_eq!(p.after().equipment[&(A, SLOT)], item(2));
    drop(p);
    assert_eq!(s, before);
}

#[test]
fn подтверждение_должно_применить_ровно_показанный_план_один_раз() {
    let mut s = setup();
    let offer = s.preview(exchange(&s)).unwrap();
    let repeat = s.preview(exchange(&s)).unwrap();
    let expected = offer.after().clone();
    offer.confirm(&mut s).unwrap();
    assert_eq!(s.plan, expected);
    assert_eq!(repeat.confirm(&mut s).unwrap_err(), Conflict::Stale);
    assert_eq!(s.revision, 13);
    assert_eq!(s.plan, expected);
}

fn stale(change: impl FnOnce(&mut Setup)) {
    let mut s = setup();
    let p = s.preview(exchange(&s)).unwrap();
    change(&mut s);
    let at_confirmation = s.clone();
    assert_eq!(p.confirm(&mut s).unwrap_err(), Conflict::Stale);
    assert_eq!(s, at_confirmation);
}

#[test]
fn другая_ревизия_должна_исключать_частичную_запись() {
    stale(|s| s.revision += 1);
}

#[test]
fn смена_сеанса_должна_отменить_просмотр() {
    stale(|s| s.generation += 1);
}

#[test]
fn новое_закрепление_должно_отменить_просмотр() {
    stale(|s| {
        s.limits.pinned.insert(item(2));
    });
}

#[test]
fn смена_встречи_должна_отменить_просмотр() {
    stale(|s| s.next_encounter = NonZeroU64::new(9).unwrap());
}

#[test]
fn переполнение_не_должно_менять_план() {
    let mut s = setup();
    s.revision = u64::MAX;
    let before = s.clone();
    assert_eq!(
        s.preview(exchange(&s))
            .unwrap()
            .confirm(&mut s)
            .unwrap_err(),
        Conflict::RevisionExhausted
    );
    assert_eq!(s, before);
}

#[test]
fn отмена_должна_вернуть_прежний_план_новой_ревизией() {
    let mut s = setup();
    let before = s.plan.clone();
    let undo = s.preview(exchange(&s)).unwrap().confirm(&mut s).unwrap();
    undo.revert(&mut s).unwrap();
    assert_eq!(s.plan, before);
    assert_eq!(s.revision, 14);
}

#[test]
fn отмена_не_должна_стирать_более_новое_решение() {
    let mut s = setup();
    let undo = s.preview(exchange(&s)).unwrap().confirm(&mut s).unwrap();
    s.preview(request(Goal::Risk))
        .unwrap()
        .confirm(&mut s)
        .unwrap();
    let current = s.clone();
    assert_eq!(undo.revert(&mut s), Err(Conflict::Stale));
    assert_eq!(s, current);
}

#[test]
fn обмен_должен_учитывать_закрепление_второго_владельца() {
    let mut s = setup();
    s.limits.pinned.insert(item(2));
    assert_eq!(
        s.preview(exchange(&s)).unwrap_err(),
        Conflict::Pinned(item(2))
    );
}

#[test]
fn занятый_предмет_не_должен_переходить_к_другому_герою() {
    let mut s = setup();
    s.limits.busy.insert(item(1));
    assert_eq!(
        s.preview(exchange(&s)).unwrap_err(),
        Conflict::Occupied(item(1))
    );
}

#[test]
fn обмен_не_должен_дублировать_экземпляр() {
    let s = setup();
    let mut req = exchange(&s);
    req.candidates[0].equipment.insert((A, SLOT), item(1));
    assert_eq!(s.preview(req).unwrap_err(), Conflict::InvalidEquipment);
}

#[test]
fn совет_не_должен_подменять_участника() {
    let s = setup();
    let mut req = exchange(&s);
    let outsider = HeroId::new(9).unwrap();
    req.candidates[0].positions[0] = Some(outsider);
    assert_eq!(
        s.preview(req).unwrap_err(),
        Conflict::Formation(FormationError::Unavailable(outsider))
    );
}

#[test]
fn совет_не_должен_переставлять_закреплённого_героя() {
    let mut s = setup();
    s.limits.fixed_heroes.insert(second());
    assert_eq!(
        s.preview(exchange(&s)).unwrap_err(),
        Conflict::FixedHero(second())
    );
}

#[test]
fn текущая_попытка_должна_защищать_строй() {
    let mut s = setup();
    s.phase = Phase::ActiveAttempt;
    assert_eq!(
        s.preview(exchange(&s)).unwrap_err(),
        Conflict::ActiveAttempt
    );
}

#[test]
fn совет_должен_объяснить_почему_пропустил_лучший_вариант() {
    let mut s = setup();
    s.limits.fixed_positions.push(Position::F1);
    let mut req = exchange(&s);
    req.candidates.push(Candidate {
        positions: s.plan.formation.slots(),
        equipment: s.plan.equipment.clone(),
        safety: 2,
        tempo: 3,
    });
    let p = s.preview(req).unwrap();
    assert_eq!(p.rejected, [(0, Conflict::FixedPosition(Position::F1))]);
    assert_eq!(p.after().formation, s.plan.formation);
}

#[test]
fn цель_должна_определять_выбор_при_равенстве_побеждает_первый() {
    let s = setup();
    let mut req = exchange(&s);
    for (safety, tempo) in [(6, 6), (1, 9), (0, 7), (8, 4)] {
        req.candidates.push(Candidate {
            safety,
            tempo,
            ..req.candidates[0].clone()
        });
    }
    for (index, goal) in [Goal::Reliable, Goal::Balanced, Goal::Risk, Goal::Challenge]
        .into_iter()
        .enumerate()
    {
        req.goal = goal;
        let p = s.preview(req.clone()).unwrap();
        assert!(matches!(p.assessment, Assessment::Rated { index: i, .. } if i == index));
    }
}

#[test]
fn все_профили_должны_сохранить_состав_закрепления_и_запреты() {
    let mut s = setup();
    s.limits.pinned.extend([item(1), item(2)]);
    s.limits.forbidden.insert((A, HIT));
    for goal in [Goal::Reliable, Goal::Balanced, Goal::Risk, Goal::Challenge] {
        let p = s.preview(request(goal)).unwrap();
        assert_eq!(p.after().formation, s.plan.formation);
        assert_eq!(p.after().equipment, s.plan.equipment);
        assert!(
            !p.after()
                .policy
                .rules(A)
                .unwrap()
                .iter()
                .any(|r| r.skill == HIT)
        );
        assert_eq!(p.assessment, Assessment::InsufficientData);
    }
}

#[test]
fn прежний_профиль_должен_сохранить_снаряжение_и_обычное_действие() {
    let s = setup();
    let before = s.clone();
    let mut battle = s.begin(s.next_encounter).unwrap();
    let decision = battle.decide(A, &ready()).unwrap();
    assert_eq!(decision.action, Action::Use(AID));
    assert_eq!(decision.source, Source::Legacy);
    assert_eq!(s.plan.policy.effective_from(), None);
    assert_eq!(s, before);
}

#[test]
fn новые_правила_должны_вступать_в_силу_только_со_следующей_встречи() {
    let mut s = setup();
    let previous = NonZeroU64::new(7).unwrap();
    let mut active = s.begin(previous).unwrap();
    s.phase = Phase::ActiveAttempt;
    let p = s.preview(request(Goal::Risk)).unwrap();
    assert_eq!(p.after().policy.effective_from(), Some(s.next_encounter));
    p.confirm(&mut s).unwrap();
    assert_eq!(active.decide(A, &ready()).unwrap().action, Action::Use(AID));
    assert_eq!(
        s.begin(previous).unwrap_err(),
        Conflict::TooEarly(s.next_encounter)
    );
    let mut next = s.begin(s.next_encounter).unwrap();
    assert_eq!(next.decide(A, &ready()).unwrap().action, Action::Use(HIT));
}

#[test]
fn один_выбранный_герой_должен_остаться_в_своём_слоте() {
    let mut s = setup();
    s.plan.formation = Formation::restore(
        [None, None, None, Some(second()), None],
        Roster {
            available: &[A, second()],
            limit: 2,
        },
    )
    .unwrap();
    s.plan.equipment.remove(&(A, SLOT));
    let p = s.preview(request(Goal::Reliable)).unwrap();
    assert_eq!(p.after().formation, s.plan.formation);
    assert!(p.after().policy.rules(A).is_none());
    assert!(p.after().policy.rules(second()).is_some());
}

#[test]
fn правило_не_должно_включать_запрещённое_умение() {
    let mut s = setup();
    s.limits.forbidden.insert((A, HIT));
    assert_eq!(
        s.preview(custom(vec![rule(HIT)])).unwrap_err(),
        Conflict::Forbidden(A, HIT)
    );
}

#[test]
fn правило_не_должно_включать_неизвестное_умение() {
    let unknown = Skill(42);
    assert_eq!(
        setup().preview(custom(vec![rule(unknown)])).unwrap_err(),
        Conflict::UnknownSkill(A, unknown)
    );
}

#[test]
fn четвёртое_правило_должно_отклонить_весь_план() {
    let s = setup();
    let req = custom(vec![rule(AID), rule(STOP), rule(GUARD), rule(HIT)]);
    assert_eq!(s.preview(req).unwrap_err(), Conflict::TooManyRules(A));
}

#[test]
fn три_правила_должны_проверяться_сверху_вниз_до_выполнимого() {
    let mut battle = begin(custom(vec![
        Rule {
            when: Condition::Interruptible,
            skill: STOP,
        },
        rule(AID),
        rule(HIT),
    ]));
    let frame = Frame {
        ready: BTreeSet::from([HIT, STOP]),
        ..Frame::default()
    };
    let choice = battle.decide(A, &frame).unwrap();
    assert_eq!(choice.action, Action::Use(HIT));
    assert_eq!(choice.source, Source::Rule(2));
    assert_eq!(
        choice.skipped,
        [
            (Source::Rule(0), Skip::Condition),
            (Source::Rule(1), Skip::Unavailable(Conflict::NotReady(AID))),
        ]
    );
}

#[test]
fn первое_выполнимое_правило_должно_остановить_поиск() {
    let mut battle = begin(custom(vec![rule(GUARD), rule(HIT)]));
    assert_eq!(
        battle.decide(A, &ready()).unwrap().action,
        Action::Use(GUARD)
    );
}

#[test]
fn пустой_список_должен_оставить_базовую_атаку() {
    let mut battle = begin(custom(Vec::new()));
    assert_eq!(battle.decide(A, &ready()).unwrap().action, Action::Attack);
}

#[test]
fn ручной_приказ_должен_опередить_правила_одного_героя_один_раз() {
    let mut battle = begin(request(Goal::Reliable));
    battle.order(second(), Action::Use(HIT)).unwrap();
    assert_eq!(battle.decide(A, &ready()).unwrap().source, Source::Rule(0));
    let manual = battle.decide(second(), &ready()).unwrap();
    assert_eq!(manual.source, Source::Manual);
    assert_eq!(manual.action, Action::Use(HIT));
    assert_eq!(
        battle.decide(second(), &ready()).unwrap().action,
        Action::Use(AID)
    );
}

#[test]
fn второй_приказ_не_должен_заменять_выбор_героя() {
    let mut battle = begin(request(Goal::Balanced));
    battle.order(A, Action::Attack).unwrap();
    assert_eq!(
        battle.order(second(), Action::Attack),
        Err(Conflict::ManualPending(A))
    );
    assert_eq!(battle.decide(A, &ready()).unwrap().source, Source::Manual);
}

#[test]
fn ручной_приказ_не_должен_обходить_запрет() {
    let mut s = setup();
    s.limits.forbidden.insert((A, GUARD));
    let mut battle = s.begin(s.next_encounter).unwrap();
    assert_eq!(
        battle.order(A, Action::Use(GUARD)),
        Err(Conflict::Forbidden(A, GUARD))
    );
}

#[test]
fn недоступный_приказ_должен_быть_отклонён_однократно() {
    let mut battle = begin(request(Goal::Reliable));
    battle.order(A, Action::Use(HIT)).unwrap();
    let mut frame = ready();
    frame.ready.remove(&HIT);
    let first = battle.decide(A, &frame).unwrap();
    assert_eq!(
        first.skipped,
        [(Source::Manual, Skip::Unavailable(Conflict::NotReady(HIT)))]
    );
    assert_eq!(first.source, Source::Rule(0));
    assert_eq!(battle.decide(A, &ready()).unwrap().source, Source::Rule(0));
}

#[test]
fn недоступные_умения_должны_уступить_базовой_атаке() {
    let mut controls = begin(request(Goal::Reliable));
    let frame = Frame {
        ready: BTreeSet::new(),
        ..ready()
    };
    let choice = controls.decide(A, &frame).unwrap();
    assert_eq!(choice.action, Action::Attack);
    assert_eq!(choice.source, Source::Fallback);
    assert_eq!(choice.skipped.len(), MAX_RULES);
}

#[test]
fn ручной_выбор_не_должен_добавлять_участника() {
    let mut controls = begin(request(Goal::Balanced));
    let outsider = HeroId::new(9).unwrap();
    assert_eq!(
        controls.order(outsider, Action::Attack),
        Err(Conflict::Outsider(outsider))
    );
}
