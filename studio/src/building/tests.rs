use super::*;

const A: BuildingId = BuildingId(1);
const B: BuildingId = BuildingId(2);
const X: PlotId = PlotId(1);
const Y: PlotId = PlotId(2);
const Z: PlotId = PlotId(3);
const FIRST: RoomId = RoomId(1);
const SECOND: RoomId = RoomId(2);
const LEFT: Place = Place {
    building: A,
    slot: 1,
};
const RIGHT: Place = Place {
    building: B,
    slot: 1,
};
const EXTRA: Place = Place {
    building: A,
    slot: 2,
};
const HERO: Resident = Resident::Hero(HeroId::FIRST);
const GROUP: Resident = Resident::Group(NonZeroU64::MIN);

struct Fixture {
    rules: Rules,
    residents: BTreeMap<Resident, Presence>,
}

fn terms(amount: u64) -> Terms {
    Terms {
        cost: Cost::from([(1, amount), (2, 1)]),
        fame: 1,
        min_guild_level: 2,
    }
}

fn fixture() -> Fixture {
    let slot = SlotPlan {
        compatible: BTreeSet::from([FIRST, SECOND]),
        unlock: None,
    };
    let building = BuildingPlan {
        name_key: "a".into(),
        plots: BTreeSet::from([X, Y, Z]),
        slots: BTreeMap::from([
            (1, slot.clone()),
            (
                2,
                SlotPlan {
                    unlock: Some(terms(4)),
                    ..slot
                },
            ),
        ]),
        purchase: terms(9),
    };
    let other = BuildingPlan {
        name_key: "b".into(),
        plots: BTreeSet::from([Y]),
        ..building.clone()
    };
    let room = |name: &str| RoomPlan {
        name_key: name.into(),
        levels: [3, 5, 7]
            .into_iter()
            .map(|amount| Level {
                effect_key: format!("{name}.{amount}"),
                terms: terms(amount),
            })
            .collect(),
    };
    Fixture {
        rules: Rules {
            buildings: BTreeMap::from([(A, building), (B, other)]),
            rooms: BTreeMap::from([(FIRST, room("a")), (SECOND, room("b"))]),
        },
        residents: BTreeMap::from([(HERO, Presence::Home), (GROUP, Presence::Home)]),
    }
}

impl Fixture {
    fn ctx(&self) -> Context<'_> {
        Context {
            rules: &self.rules,
            guild_level: 2,
            residents: &self.residents,
        }
    }

    fn legacy(&self) -> Village {
        Village::from_legacy(
            BTreeMap::from([(A, X), (B, Y)]),
            [(FIRST, LEFT), (SECOND, RIGHT)],
            self.ctx(),
        )
        .unwrap()
    }

    fn apply(&self, village: &Village, action: Action) -> Proposal {
        let preview = village
            .preview(village.snapshot().revision, action, self.ctx())
            .unwrap();
        village.confirm(preview, self.ctx()).unwrap()
    }

    fn reject(&self, village: &Village, action: Action, reason: Error) {
        let before = village.snapshot().clone();
        assert_eq!(
            village.preview(before.revision, action, self.ctx()),
            Err(reason)
        );
        assert_eq!(village.snapshot(), &before);
    }
}

#[test]
fn должен_показать_условия_покупки_до_подтверждения() {
    let f = fixture();
    let empty = Village::restore(Snapshot::default(), f.ctx()).unwrap();
    let building = f.apply(&empty, Action::Build(A, X));
    assert_eq!(building.terms, terms(9));
    let v = building.next;
    let action = Action::Buy(FIRST, LEFT);
    let preview = v.preview(1, action, f.ctx()).unwrap();
    assert_eq!(preview.action(), action);
    assert_eq!(preview.terms(), &terms(3));
    assert!(v.snapshot().rooms.is_empty());
    let after = preview.after().clone();
    let proposal = v.confirm(preview, f.ctx()).unwrap();
    assert_eq!(proposal.terms, terms(3));
    assert_eq!(proposal.next.snapshot(), &after);
    assert_eq!(
        after.rooms[&FIRST],
        Room {
            place: LEFT,
            level: 1,
            invested: terms(3).cost
        }
    );
    assert!(v.snapshot().rooms.is_empty());
}

#[test]
fn должен_учесть_только_новую_ступень_в_цене_улучшения() {
    let f = fixture();
    let v = Village::from_legacy(BTreeMap::from([(A, X)]), [], f.ctx()).unwrap();
    let v = f.apply(&v, Action::Buy(FIRST, LEFT)).next;
    let upgrade = f.apply(&v, Action::Upgrade(FIRST));
    assert_eq!(upgrade.terms, terms(5));
    let room = &upgrade.next.snapshot().rooms[&FIRST];
    assert_eq!(room.level, 2);
    assert_eq!(room.invested, Cost::from([(1, 8), (2, 2)]));
}

#[test]
fn не_должен_улучшать_сверх_предела_каталога() {
    let f = fixture();
    let v = f.apply(&f.legacy(), Action::Upgrade(FIRST)).next;
    let v = f.apply(&v, Action::Upgrade(FIRST)).next;
    f.reject(&v, Action::Upgrade(FIRST), Error::MaxLevel(FIRST));
}

#[test]
fn должен_перенести_ранее_открытую_комнату_без_расходов_и_славы() {
    let f = fixture();
    let v = f.legacy();
    let unlocked = f.apply(&v, Action::Unlock(EXTRA));
    assert_eq!(unlocked.terms, terms(4));
    let moved = f.apply(&unlocked.next, Action::Move(FIRST, EXTRA));
    assert_eq!(moved.terms, Terms::default());
    assert_eq!(
        moved.next.snapshot().rooms[&FIRST],
        Room {
            place: EXTRA,
            level: 1,
            invested: Cost::new()
        }
    );
}

#[test]
fn не_должен_повторно_продавать_ранее_открытую_комнату() {
    let f = fixture();
    f.reject(
        &f.legacy(),
        Action::Buy(FIRST, LEFT),
        Error::AlreadyOwned(FIRST),
    );
}

#[test]
fn не_должен_молча_перезаписывать_дубликат_при_переносе() {
    let f = fixture();
    let result = Village::from_legacy(
        BTreeMap::from([(A, X), (B, Y)]),
        [(FIRST, LEFT), (FIRST, RIGHT)],
        f.ctx(),
    );
    assert_eq!(result, Err(Error::AlreadyOwned(FIRST)));
}

#[test]
fn не_должен_запрашивать_запись_при_переносе_на_прежнее_место() {
    let f = fixture();
    f.reject(&f.legacy(), Action::Move(FIRST, LEFT), Error::Unchanged);
}

#[test]
fn должен_сохранить_вложения_и_назначения_после_обмена_и_загрузки() {
    let f = fixture();
    let v = f.apply(&f.legacy(), Action::Upgrade(FIRST)).next;
    let v = f.apply(&v, Action::Assign(HERO, Some(FIRST))).next;
    let v = f.apply(&v, Action::Assign(GROUP, Some(SECOND))).next;
    let swap = f.apply(&v, Action::Swap(FIRST, SECOND));
    assert_eq!(swap.terms, Terms::default());
    let restored = Village::restore(swap.next.snapshot().clone(), f.ctx()).unwrap();
    assert_eq!(restored.location(HERO, f.ctx()), Some((Y, RIGHT)));
    assert_eq!(restored.location(GROUP, f.ctx()), Some((X, LEFT)));
    assert_eq!(restored.snapshot().bindings, v.snapshot().bindings);
    assert_eq!(
        restored.snapshot().rooms[&FIRST],
        Room {
            place: RIGHT,
            level: 2,
            invested: terms(5).cost
        }
    );
    assert_eq!(restored.snapshot().rooms[&SECOND].level, 1);
}

#[test]
fn не_должен_выполнять_половину_обмена_при_встречной_несовместимости() {
    let mut f = fixture();
    f.rules
        .buildings
        .get_mut(&A)
        .unwrap()
        .slots
        .get_mut(&1)
        .unwrap()
        .compatible
        .remove(&SECOND);
    f.reject(
        &f.legacy(),
        Action::Swap(FIRST, SECOND),
        Error::IncompatibleRoom(SECOND, LEFT),
    );
}

#[test]
fn не_должен_подменять_перенос_обменом() {
    let f = fixture();
    f.reject(
        &f.legacy(),
        Action::Move(FIRST, RIGHT),
        Error::Occupied(RIGHT),
    );
}

#[test]
fn не_должен_размещать_комнату_на_закрытом_месте() {
    let f = fixture();
    f.reject(
        &f.legacy(),
        Action::Move(FIRST, EXTRA),
        Error::Locked(EXTRA),
    );
}

#[test]
fn не_должен_повторно_продавать_открытое_место() {
    let f = fixture();
    let v = f.apply(&f.legacy(), Action::Unlock(EXTRA)).next;
    f.reject(&v, Action::Unlock(EXTRA), Error::AlreadyOpen(EXTRA));
}

#[test]
fn не_должен_продавать_место_без_нужного_уровня_гильдии() {
    let f = fixture();
    let ctx = Context {
        guild_level: 1,
        ..f.ctx()
    };
    assert_eq!(
        f.legacy().preview(0, Action::Unlock(EXTRA), ctx),
        Err(Error::GuildLevelRequired(2))
    );
}

#[test]
fn должен_перенести_здание_вместе_с_комнатой() {
    let f = fixture();
    let v = f
        .apply(&f.legacy(), Action::Assign(GROUP, Some(FIRST)))
        .next;
    let moved = f.apply(&v, Action::MoveBuilding(A, Z));
    assert_eq!(moved.terms, Terms::default());
    assert_eq!(moved.next.location(GROUP, f.ctx()), Some((Z, LEFT)));
}

#[test]
fn не_должен_ставить_здание_на_несовместимый_участок() {
    let f = fixture();
    f.reject(
        &f.legacy(),
        Action::MoveBuilding(B, Z),
        Error::IncompatiblePlot(B, Z),
    );
}

#[test]
fn не_должен_занимать_участок_дважды() {
    let f = fixture();
    f.reject(
        &f.legacy(),
        Action::MoveBuilding(A, Y),
        Error::OccupiedPlot(Y),
    );
}

#[test]
fn не_должен_показывать_уехавшего_героя_дома_до_возвращения() {
    let mut f = fixture();
    let v = f.apply(&f.legacy(), Action::Assign(HERO, Some(FIRST))).next;
    f.residents.insert(HERO, Presence::Away);
    let v = f.apply(&v, Action::Swap(FIRST, SECOND)).next;
    assert_eq!(v.location(HERO, f.ctx()), None);
    f.residents.insert(HERO, Presence::Home);
    assert_eq!(v.location(HERO, f.ctx()), Some((Y, RIGHT)));
}

#[test]
fn не_должен_подтверждать_назначение_после_отъезда() {
    let mut f = fixture();
    let v = f.legacy();
    let preview = v
        .preview(0, Action::Assign(HERO, Some(FIRST)), f.ctx())
        .unwrap();
    f.residents.insert(HERO, Presence::Away);
    assert_eq!(v.confirm(preview, f.ctx()), Err(Error::Away(HERO)));
}

#[test]
fn не_должен_принимать_прежнюю_цену_после_изменения_правил() {
    let mut f = fixture();
    let v = f.legacy();
    let preview = v.preview(0, Action::Upgrade(FIRST), f.ctx()).unwrap();
    f.rules.rooms.get_mut(&FIRST).unwrap().levels[1].terms = terms(11);
    assert_eq!(v.confirm(preview, f.ctx()), Err(Error::Stale));
    assert_eq!(f.apply(&v, Action::Upgrade(FIRST)).terms, terms(11));
}

#[test]
fn не_должен_подтверждать_обмен_после_смены_совместимости() {
    let mut f = fixture();
    let v = f.legacy();
    let preview = v.preview(0, Action::Swap(FIRST, SECOND), f.ctx()).unwrap();
    f.rules
        .buildings
        .get_mut(&B)
        .unwrap()
        .slots
        .get_mut(&1)
        .unwrap()
        .compatible
        .remove(&FIRST);
    assert_eq!(v.confirm(preview, f.ctx()), Err(Error::Stale));
}

#[test]
fn не_должен_повторно_применять_улучшение_после_восстановления() {
    let f = fixture();
    let v = f.legacy();
    let action = Action::Upgrade(FIRST);
    let retry = v.preview(0, action, f.ctx()).unwrap();
    let next = f.apply(&v, action).next;
    let restored = Village::restore(next.snapshot().clone(), f.ctx()).unwrap();
    assert_eq!(restored.confirm(retry, f.ctx()), Err(Error::Stale));
    assert_eq!(restored.preview(0, action, f.ctx()), Err(Error::Stale));
}

#[test]
fn не_должен_принимать_снимок_с_общим_местом_для_двух_комнат() {
    let f = fixture();
    let mut data = f.legacy().snapshot().clone();
    data.rooms.get_mut(&SECOND).unwrap().place = LEFT;
    assert_eq!(Village::restore(data, f.ctx()), Err(Error::Occupied(LEFT)));
}

#[test]
fn не_должен_загружать_несовместимую_планировку_по_новым_правилам() {
    let mut f = fixture();
    let data = f.legacy().snapshot().clone();
    f.rules.buildings.get_mut(&A).unwrap().plots.remove(&X);
    assert_eq!(
        Village::restore(data, f.ctx()),
        Err(Error::IncompatiblePlot(A, X))
    );
}

#[test]
fn не_должен_восстанавливать_назначение_без_комнаты() {
    let f = fixture();
    let mut data = f.legacy().snapshot().clone();
    data.bindings.insert(HERO, FIRST);
    data.rooms.remove(&FIRST);
    assert_eq!(
        Village::restore(data, f.ctx()),
        Err(Error::MissingRoom(FIRST))
    );
}

#[test]
fn не_должен_восстанавливать_неизвестную_группу() {
    let mut f = fixture();
    let mut data = f.legacy().snapshot().clone();
    data.bindings.insert(GROUP, FIRST);
    f.residents.remove(&GROUP);
    assert_eq!(
        Village::restore(data, f.ctx()),
        Err(Error::UnknownResident(GROUP))
    );
}

#[test]
fn не_должен_восстанавливать_нулевой_уровень() {
    let f = fixture();
    let mut data = f.legacy().snapshot().clone();
    data.rooms.get_mut(&FIRST).unwrap().level = 0;
    assert_eq!(
        Village::restore(data, f.ctx()),
        Err(Error::InvalidLevel(FIRST))
    );
}

#[test]
fn не_должен_терять_ресурс_при_переполнении_вложений() {
    let f = fixture();
    let mut data = f.legacy().snapshot().clone();
    data.rooms
        .get_mut(&FIRST)
        .unwrap()
        .invested
        .insert(2, u64::MAX);
    let v = Village::restore(data, f.ctx()).unwrap();
    f.reject(&v, Action::Upgrade(FIRST), Error::Overflow);
}

#[test]
fn не_должен_обнулять_ревизию_при_переполнении() {
    let f = fixture();
    let mut data = f.legacy().snapshot().clone();
    data.revision = u64::MAX;
    let v = Village::restore(data, f.ctx()).unwrap();
    f.reject(&v, Action::Swap(FIRST, SECOND), Error::Overflow);
}
