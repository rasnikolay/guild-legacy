use guild_systems::{
    assignments::{
        Assignments, Error,
        Group::{Active, Background},
        Member,
    },
    campaign::{Checkpoint, FOUNDER, State},
    elapsed::{Elapsed, Event},
    formation::{Formation, Roster, Slots},
    ids::HeroId,
    inventory::{Inventory, Item},
};
use std::num::NonZeroU128;

fn formation(inventory: &Inventory, slots: Slots) -> Formation {
    let available: Vec<_> = inventory.heroes().map(|(hero, _)| hero).collect();
    Formation::restore(
        slots,
        Roster {
            available: &available,
            limit: 2,
        },
    )
    .unwrap()
}

fn members(inventory: &Inventory, formation: &Formation) -> Vec<Member> {
    formation
        .participants()
        .map(|hero| Member {
            hero,
            equipped: inventory
                .equipped(hero)
                .unwrap()
                .items()
                .map(Item::id)
                .collect(),
        })
        .collect()
}

fn split() -> (State, Formation, Assignments) {
    // После переноса следующие номера выходят за u64. Один совпадает с первым по младшим 64 битам.
    let mut inventory = Inventory::migrate(FOUNDER, (1, 3), [(u64::MAX, 4)]).unwrap();
    let partner = HeroId::new(2).unwrap();
    let other = HeroId::new(3).unwrap();
    inventory.add_hero(partner).unwrap();
    inventory.add_hero(other).unwrap();

    let active = formation(&inventory, [None, Some(partner), None, Some(FOUNDER), None]);
    let background = formation(&inventory, [Some(other), None, None, None, None]);
    let mut groups = Assignments::default();
    let attempt = groups.start(Active, members(&inventory, &active)).unwrap();
    groups
        .start(Background, members(&inventory, &background))
        .unwrap();

    let state = State {
        campaign: NonZeroU128::MIN,
        story: "test".into(),
        guild: "test".into(),
        founder: "test".into(),
        revision: 1,
        treasury: Default::default(),
        progress: Default::default(),
        loadouts: vec![guild_systems::loadouts::Loadouts::migrate(FOUNDER, &inventory).unwrap()],
        inventory,
        active: Some(Checkpoint {
            attempt: attempt.get(),
            encounter: 1,
            completed_steps: 7,
        }),
        last: None,
        journal: None,
        trails: Default::default(),
        skills: Default::default(),
        circle: Default::default(),
        sort_rules: Default::default(),
        sort_history: Default::default(),
    };
    (state, active, groups)
}

#[test]
fn обмен_на_копии_не_должен_передать_активному_отряду_вещь_фонового() {
    let (state, active, mut groups) = split();
    let before = groups.snapshot().clone();
    let attempt = groups.group(Active).unwrap().attempt;
    let owner = &groups.group(Background).unwrap().members[0];
    let reserved = owner.equipped[0];
    assert!(reserved.get() > u128::from(u64::MAX));
    let current = state
        .inventory
        .equipped(FOUNDER)
        .unwrap()
        .items()
        .next()
        .unwrap()
        .id();
    let mut candidate = state.clone();
    candidate
        .inventory
        .exchange(owner.hero, FOUNDER, reserved, Some(current))
        .unwrap();

    assert_eq!(
        groups.refit_active_at_home(attempt, members(&candidate.inventory, &active)),
        Err(Error::ItemBusy(reserved))
    );
    assert_eq!(groups.snapshot(), &before);
    assert_eq!(groups.item_group(current), Some(Active));
    assert_eq!(groups.item_group(reserved), Some(Background));
}

#[test]
fn возврат_после_вмешательства_должен_позволить_сменить_вещи_прежнего_состава() {
    let (state, active, mut groups) = split();
    let background = groups.group(Background).unwrap().attempt;
    groups.intervene(background).unwrap();

    let mut copy = Inventory::restore(
        state.inventory.last_item_id(),
        state
            .inventory
            .heroes()
            .map(|(hero, gear)| (hero, gear.clone())),
        state.inventory.storage().to_vec(),
    )
    .unwrap();
    let restored = formation(&copy, active.slots());
    let mut loaded = Assignments::restore(groups.snapshot().clone()).unwrap();
    assert_eq!(loaded.controlled_group(), Some(Background));
    loaded.return_control(background).unwrap();
    assert_eq!(loaded.controlled_group(), Some(Active));
    let attempt = loaded.group(Active).unwrap().attempt;
    assert_eq!(attempt.get(), state.active.unwrap().attempt);
    assert_eq!(restored.slots(), active.slots());
    assert_eq!(
        loaded.group(Active).unwrap().members,
        members(&copy, &restored)
    );

    let replacement = copy.storage()[0].id();
    copy.equip(FOUNDER, replacement).unwrap();
    loaded
        .refit_active_at_home(attempt, members(&copy, &restored))
        .unwrap();
    assert_eq!(loaded.item_group(replacement), Some(Active));
    assert_eq!(loaded.item_group(copy.storage()[0].id()), None);
    assert_eq!(loaded.group(Background), groups.group(Background));
    assert_eq!(groups.item_group(replacement), None);
}

#[test]
fn завершение_активного_похода_не_должно_повторно_зачесть_интервал_фона() {
    let (state, _, mut groups) = split();
    let background = groups.group(Background).unwrap();
    let attempt = background.attempt;
    let hero = background.members[0].hero;
    let clock = Elapsed::default().propose(100, Event::Enable).next;
    let interval = clock.propose(140, Event::Continue);
    assert_eq!(interval.credited_secs, 40);

    let active = groups.group(Active).unwrap().attempt;
    groups.finish(Active, active).unwrap();
    // Время сохраняем с номером фоновой попытки, независимо от управляемого отряда.
    let saved = (
        attempt,
        interval.next.confirmed_through(),
        interval.next.interval_start(),
    );
    let loaded = Assignments::restore(groups.snapshot().clone()).unwrap();
    let (owner, through, start) = saved;
    assert_eq!(loaded.group(Background).unwrap().attempt, owner);
    let elapsed = Elapsed::restore(through, start).unwrap();
    for item in state.inventory.equipped(hero).unwrap().items() {
        assert_eq!(loaded.item_group(item.id()), Some(Background));
    }
    let retry = elapsed.propose(140, Event::Continue);
    assert_eq!(retry.credited_secs, 0);
    assert_eq!(retry.next.propose(141, Event::Continue).credited_secs, 1);
}
